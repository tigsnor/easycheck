-- The list and the note RPC expose the same owner-scoped status. Existing
-- accounts have no UPDATE privilege and may insert only the id and title.
alter table public.lab_experiments
  add column if not exists note_status text not null default 'draft'
    check (note_status in ('draft', 'planned', 'inProgress', 'completed', 'correcting', 'archived'));

update public.lab_experiments as e
set note_status = n.payload->>'status'
from public.lab_notes as n
where n.owner_id = e.owner_id and n.experiment_id = e.id
  and e.note_status is distinct from n.payload->>'status';

-- Every full Plate save and every pilot well save increments this counter
-- inside the same transaction. Raising here also rolls back a first insert.
create or replace function public.protect_locked_lab_plate()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  raise exception '완료·보관한 실험은 읽기 전용입니다. 실험 노트를 다시 열어 주세요.'
    using errcode = 'PT409';
end;
$$;

revoke all on function public.protect_locked_lab_plate() from public, anon, authenticated;

create or replace trigger protect_locked_lab_plate
  before update of plate_revision on public.lab_experiments
  for each row
  when (old.note_status in ('completed', 'archived')
    and old.note_revision = new.note_revision
    and old.plate_revision is distinct from new.plate_revision)
  execute function public.protect_locked_lab_plate();

create or replace function public.load_lab_note(p_experiment_id uuid) returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  loaded jsonb;
begin
  -- The title, creation time and note always belong to the same snapshot.
  select jsonb_build_object(
    'revision', experiments.note_revision,
    'note_status', experiments.note_status,
    'title', experiments.title,
    'created_at', experiments.created_at,
    'note', notes.payload
  ) into loaded
  from public.lab_experiments as experiments
  left join public.lab_notes as notes
    on notes.owner_id = experiments.owner_id
    and notes.experiment_id = experiments.id
  where experiments.owner_id = caller_id and experiments.id = p_experiment_id;

  if loaded is null then
    raise exception '이 실험에 접근할 수 없습니다.' using errcode = '42501';
  end if;
  return loaded;
end;
$$;

create or replace function public.load_lab_plate(p_experiment_id uuid) returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  loaded jsonb;
begin
  -- A reloaded Plate must observe the lock and its version together.
  select jsonb_build_object(
    'revision', experiments.plate_revision,
    'note_status', experiments.note_status,
    'plate', plates.payload,
    'results', coalesce((
      select jsonb_agg(jsonb_build_object(
        'well', results.well, 'value', results.value,
        'unit', results.unit, 'revision', results.revision
      ) order by results.well)
      from public.lab_well_results as results
      where results.owner_id = experiments.owner_id
        and results.experiment_id = experiments.id
    ), '[]'::jsonb)
  ) into loaded
  from public.lab_experiments as experiments
  left join public.lab_plates as plates
    on plates.owner_id = experiments.owner_id
    and plates.experiment_id = experiments.id
  where experiments.owner_id = caller_id and experiments.id = p_experiment_id;

  if loaded is null then
    raise exception '이 실험에 접근할 수 없습니다.' using errcode = '42501';
  end if;
  return loaded;
end;
$$;

-- Compare a snapshot with its server copy. Some web clients truncate UTC
-- timestamps when decoding a mobile snapshot. Never persist that truncation.
create or replace function public.lab_note_snapshot_matches(saved jsonb, submitted jsonb)
returns boolean
language sql
immutable
security invoker
set search_path = ''
as $$
  select case
    when saved is null or submitted is null then false
    when saved = submitted then true
    else submitted = regexp_replace(saved::text,
      '("[a-zA-Z]+At": "[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[.][0-9]{3})[0-9]{3}Z"',
      '\1Z"', 'g')::jsonb
    end;
$$;

revoke all on function public.lab_note_snapshot_matches(jsonb, jsonb)
  from public, anon, authenticated;

-- One signature keeps three-argument clients working without an ambiguous
-- PostgREST overload. Only completing a review requires a Plate version.
drop function if exists public.save_lab_note(uuid, bigint, jsonb);

create or replace function public.save_lab_note(
  p_experiment_id uuid,
  p_expected_revision bigint,
  p_note jsonb,
  p_expected_plate_revision bigint default null
) returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  current_revision bigint;
  plate_version bigint;
  old_status text;
  new_status text := p_note->>'status';
  prior jsonb;
  prior_revisions jsonb;
  prefix jsonb;
  additions jsonb;
  event jsonb;
  expected_summary text;
  completing boolean;
  locked boolean;
  experiment_created_at timestamptz;
  next_revision bigint;
  note_title text := p_note->>'title';
begin
  -- Both Plate writers and the note writer take this lock before any mutation.
  select note_revision, created_at, plate_revision, note_status
    into current_revision, experiment_created_at, plate_version, old_status
  from public.lab_experiments
  where owner_id = caller_id and id = p_experiment_id
  for update;
  if current_revision is null then
    raise exception '이 실험에 접근할 수 없습니다.' using errcode = '42501';
  end if;
  if p_expected_revision is null or p_expected_revision < 0 then
    raise exception '유효하지 않은 실험 노트 버전입니다.' using errcode = '22023';
  end if;
  if current_revision <> p_expected_revision then
    raise exception '다른 기기에서 실험 노트를 수정했습니다. 최신 기록을 확인하세요.'
      using errcode = 'PT409';
  end if;

  if p_note is null or octet_length(p_note::text) > 4194304 then
    raise exception '실험 노트는 4MB까지 저장할 수 있습니다.' using errcode = '22023';
  end if;
  if jsonb_typeof(p_note) is distinct from 'object'
    or jsonb_typeof(p_note->'id') is distinct from 'string'
    or p_note->>'id' is distinct from p_experiment_id::text
    or jsonb_typeof(p_note->'title') is distinct from 'string'
    or char_length(note_title) not between 1 and 200
    or note_title !~ '[^[:space:]]'
    or coalesce(new_status, '') not in ('draft', 'planned', 'inProgress', 'completed', 'correcting', 'archived')
    or jsonb_typeof(p_note->'createdAt') is distinct from 'string'
    or jsonb_typeof(p_note->'updatedAt') is distinct from 'string'
    or jsonb_typeof(p_note->'notes') is distinct from 'string'
    or jsonb_typeof(p_note->'tasks') is distinct from 'array'
    or jsonb_typeof(p_note->'resources') is distinct from 'array'
    or jsonb_typeof(p_note->'tags') is distinct from 'array'
    or jsonb_typeof(p_note->'revisions') is distinct from 'array'
    or p_note->'attachments' is distinct from '[]'::jsonb then
    raise exception '실험 노트 형식과 지원 상태를 확인하세요.' using errcode = '22023';
  end if;

  if p_note->>'createdAt' !~ '^\d{4}-\d{2}-\d{2}T'
    or p_note->>'createdAt' !~ '(Z|[+-]\d{2}:\d{2})$'
    or p_note->>'updatedAt' !~ '^\d{4}-\d{2}-\d{2}T'
    or not pg_input_is_valid(p_note->>'createdAt', 'timestamp with time zone')
    or not pg_input_is_valid(p_note->>'updatedAt', 'timestamp with time zone')
    or exists (
      select from jsonb_array_elements(p_note->'tasks') as source(task)
      where jsonb_typeof(task) is distinct from 'object'
        or jsonb_typeof(task->'id') is distinct from 'string'
        or btrim(task->>'id') = ''
        or jsonb_typeof(task->'title') is distinct from 'string'
        or btrim(task->>'title') = ''
        or jsonb_typeof(task->'isCompleted') is distinct from 'boolean'
        or jsonb_typeof(task->'executionHistory') is distinct from 'array'
        or (
          task->>'startedAt' is not null
          and (task->>'startedAt' !~ '^\d{4}-\d{2}-\d{2}T'
            or not pg_input_is_valid(task->>'startedAt', 'timestamp with time zone'))
        )
        or (
          task->>'completedAt' is not null
          and (task->>'completedAt' !~ '^\d{4}-\d{2}-\d{2}T'
            or not pg_input_is_valid(task->>'completedAt', 'timestamp with time zone'))
        )
    )
    or jsonb_array_length(p_note->'tasks') <> (
      select count(distinct task->>'id')
      from jsonb_array_elements(p_note->'tasks') as source(task)
    )
    or exists (
      select from jsonb_array_elements(p_note->'revisions') as source(revision)
      where jsonb_typeof(revision) is distinct from 'object'
        or jsonb_typeof(revision->'id') is distinct from 'string'
        or jsonb_typeof(revision->'summary') is distinct from 'string'
        or (revision ? 'reason' and jsonb_typeof(revision->'reason') is distinct from 'string')
        or jsonb_typeof(revision->'changedAt') is distinct from 'string'
        or revision->>'changedAt' !~ '^\d{4}-\d{2}-\d{2}T'
        or not pg_input_is_valid(revision->>'changedAt', 'timestamp with time zone')
    )
    or jsonb_path_exists(p_note, 'strict $.**.attachments ? (@.type() != "array" || @.size() > 0)') then
    raise exception '시각·단계·이력 형식을 확인하세요. 계정 노트는 첨부를 지원하지 않습니다.'
      using errcode = '22023';
  end if;
  if (p_note->>'createdAt')::timestamptz is distinct from experiment_created_at then
    raise exception '실험 노트의 생성 시각을 변경할 수 없습니다.' using errcode = '22023';
  end if;

  select payload into prior
  from public.lab_notes
  where owner_id = caller_id and experiment_id = p_experiment_id;
  locked := old_status in ('completed', 'archived');
  completing := not locked and new_status = 'completed';

  if new_status in ('completed', 'archived', 'correcting') then
    if jsonb_typeof(p_note->'completedAt') is distinct from 'string'
      or p_note->>'completedAt' !~ '^\d{4}-\d{2}-\d{2}T.*(Z|[+-]\d{2}:\d{2})$'
      or not pg_input_is_valid(p_note->>'completedAt', 'timestamp with time zone') then
      raise exception '최초 완료 시각을 확인해 주세요.' using errcode = '22023';
    end if;
  elsif coalesce(p_note->'completedAt', 'null'::jsonb) <> 'null'::jsonb then
    raise exception '미완료 노트에 완료 시각을 지정할 수 없습니다.' using errcode = '22023';
  end if;

  -- The existing history must be an ordered prefix. Restore that prefix from
  -- the database even when the client supplied a lower-precision copy.
  prior_revisions := coalesce(prior->'revisions', '[]'::jsonb);
  select coalesce(jsonb_agg(item order by n)
           filter (where n <= jsonb_array_length(prior_revisions)), '[]'::jsonb),
         coalesce(jsonb_agg(item order by n)
           filter (where n > jsonb_array_length(prior_revisions)), '[]'::jsonb)
    into prefix, additions
  from jsonb_array_elements(p_note->'revisions') with ordinality as incoming(item, n);
  if not public.lab_note_snapshot_matches(prior_revisions, prefix) then
    raise exception '기존 실험 변경 이력을 삭제하거나 수정할 수 없습니다.' using errcode = '22023';
  end if;
  event := additions->-1;

  if locked then
    expected_summary := case
      when old_status = 'completed' and new_status = 'correcting' then '완료 후 정정 시작'
      when old_status = 'completed' and new_status = 'archived' then '노트 보관'
      when old_status = 'archived' and new_status = 'completed' then '보관 해제'
    end;
    if expected_summary is null then
      raise exception '완료·보관한 실험의 상태를 확인해 주세요.' using errcode = 'PT409';
    end if;
    if jsonb_array_length(additions) <> 1 or not public.lab_note_snapshot_matches(
        prior - 'revisions' - 'status' - 'updatedAt',
        p_note - 'revisions' - 'status' - 'updatedAt') then
      raise exception '상태 전환 시 완료·보관한 노트 내용을 변경할 수 없습니다.' using errcode = '22023';
    end if;
    p_note := prior || jsonb_build_object('status', new_status, 'updatedAt', p_note->'updatedAt');
  elsif completing then
    if p_expected_plate_revision is distinct from plate_version then
      raise exception '점검한 Plate가 변경되었습니다. 완료 전 점검을 다시 진행해 주세요.'
        using errcode = 'PT409';
    end if;
    expected_summary := case when old_status = 'correcting' then '정정 후 재검토 완료' else '실험 완료' end;
  elsif old_status = 'correcting' and new_status = 'correcting' then
    expected_summary := event->>'summary';
    if expected_summary is null or not (
      expected_summary = '정정 내용 저장'
      or expected_summary like '정정 단계 기록 저장: %'
      or expected_summary like '정정 단계 관찰 메모 · %'
    ) then
      raise exception '정정 이력을 확인해 주세요.' using errcode = '22023';
    end if;
  elsif old_status = 'correcting' or new_status in ('correcting', 'archived') then
    raise exception '실험 완료 후 정정 또는 보관할 수 있습니다.' using errcode = '22023';
  end if;

  if old_status = 'correcting' then
    if not public.lab_note_snapshot_matches(
        jsonb_build_object('completedAt', prior->'completedAt'),
        jsonb_build_object('completedAt', p_note->'completedAt')) then
      raise exception '최초 완료 시각을 변경할 수 없습니다.' using errcode = '22023';
    end if;
    p_note := jsonb_set(p_note, '{completedAt}', prior->'completedAt');
  end if;

  if expected_summary is not null then
    if event->>'summary' is distinct from expected_summary
      or coalesce(event->>'id', '') !~ '[^[:space:]]'
      or event ? 'protocolAfterTasks'
      or ((completing or (locked and new_status = 'correcting'))
        and (jsonb_typeof(event->'reason') is distinct from 'string'
          or event->>'reason' !~ '[^[:space:]]')) then
      raise exception '완료 점검 기록 또는 정정 사유와 상태 변경 이력을 확인해 주세요.' using errcode = '22023';
    end if;
    if locked or old_status = 'correcting' then
      if not public.lab_note_snapshot_matches(prior || '{"revisions":[]}'::jsonb, event->'before') then
        raise exception '변경 전 실험 기록이 일치하지 않습니다.' using errcode = '22023';
      end if;
      additions := jsonb_set(additions, '{-1,before}', prior || '{"revisions":[]}'::jsonb);
    elsif event ? 'before' then
      raise exception '첫 완료 이력에는 정정 전 기록이 없습니다.' using errcode = '22023';
    end if;
  end if;

  -- A protocol change can accompany an edit. It must not hide an additional
  -- lifecycle event or insert one while the note remains in an active state.
  if exists (
    select from jsonb_array_elements(
      case when expected_summary is null then additions else additions - (-1) end
    ) as extra(item)
    where item->>'summary' in ('실험 완료', '정정 후 재검토 완료', '완료 후 정정 시작', '노트 보관', '보관 해제', '정정 내용 저장')
      or item->>'summary' like '정정 단계 기록 저장: %'
      or item->>'summary' like '정정 단계 관찰 메모 · %'
  ) then
    raise exception '상태에 맞지 않는 이력이 있습니다.' using errcode = '22023';
  end if;
  p_note := jsonb_set(p_note, '{revisions}', prior_revisions || additions);
  if octet_length(p_note::text) > 4194304 then
    raise exception '실험 노트는 4MB까지 저장할 수 있습니다.' using errcode = '22023';
  end if;

  next_revision := current_revision + 1;
  insert into public.lab_notes (owner_id, experiment_id, payload)
  values (caller_id, p_experiment_id, p_note)
  on conflict (owner_id, experiment_id) do update
    set payload = excluded.payload;

  -- Invalidate even a pre-completion Plate editor that stayed open until the
  -- next correction. Ordinary note edits never invalidate the Plate.
  update public.lab_experiments
  set note_revision = next_revision, title = note_title, note_status = new_status,
      plate_revision = plate_version + case when completing or (locked and new_status = 'correcting') then 1 else 0 end
  where owner_id = caller_id and id = p_experiment_id;
  return next_revision;
end;
$$;

revoke all on function public.load_lab_note(uuid), public.load_lab_plate(uuid),
  public.save_lab_note(uuid, bigint, jsonb, bigint)
  from public, anon, authenticated;
grant execute on function public.load_lab_note(uuid), public.load_lab_plate(uuid),
  public.save_lab_note(uuid, bigint, jsonb, bigint)
  to authenticated;

create or replace function public.save_well_result(
  p_experiment_id uuid,
  p_well text,
  p_value double precision,
  p_unit text,
  p_expected_revision bigint
) returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  saved_revision bigint;
  next_plate_revision bigint;
  has_plate boolean;
  current_status text;
begin
  if p_expected_revision is null or p_expected_revision < 0 then
    raise exception '유효하지 않은 측정값 버전입니다.' using errcode = '22023';
  end if;

  -- Both generations of the app serialize writes on the same experiment row.
  select plate_revision + 1, note_status into next_plate_revision, current_status
  from public.lab_experiments
  where owner_id = caller_id and id = p_experiment_id
  for update;
  if next_plate_revision is null then
    raise exception '이 실험에 접근할 수 없습니다.' using errcode = '42501';
  end if;

  -- A legacy edit has no Plate revision. Never carry a draft through a
  -- completion, even if the well did not exist and its revision is still zero.
  if current_status in ('completed', 'archived', 'correcting') then
    raise exception '정정은 최신 Plate 편집기에서 진행해 주세요.' using errcode = 'PT409';
  end if;

  select exists (
    select from public.lab_plates
    where owner_id = caller_id and experiment_id = p_experiment_id
  ) into has_plate;
  if p_expected_revision = 0 then
    insert into public.lab_well_results (owner_id, experiment_id, well, value, unit, revision)
    values (caller_id, p_experiment_id, p_well, p_value, p_unit,
      case when has_plate then next_plate_revision else 1 end)
    on conflict (owner_id, experiment_id, well) do nothing
    returning revision into saved_revision;
  else
    update public.lab_well_results
    set value = p_value, unit = p_unit,
      revision = case when has_plate then next_plate_revision else revision + 1 end
    where owner_id = caller_id and experiment_id = p_experiment_id
      and well = p_well and revision = p_expected_revision
    returning revision into saved_revision;
  end if;

  if saved_revision is null then
    raise exception '이 well이 다른 기기에서 변경되었습니다. 최신 기록을 확인하세요.'
      using errcode = 'PT409';
  end if;
  update public.lab_experiments set plate_revision = next_plate_revision
  where owner_id = caller_id and id = p_experiment_id;
  return saved_revision;
end;
$$;

revoke all on function public.save_well_result(uuid, text, double precision, text, bigint)
  from public, anon, authenticated;
grant execute on function public.save_well_result(uuid, text, double precision, text, bigint)
  to authenticated;

notify pgrst, 'reload schema';
