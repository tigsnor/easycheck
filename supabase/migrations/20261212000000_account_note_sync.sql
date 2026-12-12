-- Note and Plate revisions are independent. Both writers lock the owner row.
alter table public.lab_experiments
  add column note_revision bigint not null default 0 check (note_revision >= 0);

create table public.lab_notes (
  owner_id uuid not null,
  experiment_id uuid not null,
  payload jsonb not null,
  primary key (owner_id, experiment_id),
  foreign key (owner_id, experiment_id)
    references public.lab_experiments (owner_id, id) on delete cascade
);

alter table public.lab_notes enable row level security;
revoke all on public.lab_notes from public, anon, authenticated;

create function public.load_lab_note(p_experiment_id uuid) returns jsonb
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

create function public.save_lab_note(
  p_experiment_id uuid,
  p_expected_revision bigint,
  p_note jsonb
) returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  current_revision bigint;
  experiment_created_at timestamptz;
  next_revision bigint;
  note_title text := p_note->>'title';
begin
  select note_revision, created_at into current_revision, experiment_created_at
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
    or coalesce(p_note->>'status', '') not in ('draft', 'planned', 'inProgress')
    or coalesce(p_note->'completedAt', 'null'::jsonb) <> 'null'::jsonb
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

  next_revision := current_revision + 1;
  insert into public.lab_notes (owner_id, experiment_id, payload)
  values (caller_id, p_experiment_id, p_note)
  on conflict (owner_id, experiment_id) do update
    set payload = excluded.payload;

  -- Keep the new title visible in the existing experiments list.
  update public.lab_experiments
  set note_revision = next_revision, title = note_title
  where owner_id = caller_id and id = p_experiment_id;
  return next_revision;
end;
$$;

revoke all on function public.load_lab_note(uuid), public.save_lab_note(uuid, bigint, jsonb)
  from public, anon, authenticated;
grant execute on function public.load_lab_note(uuid), public.save_lab_note(uuid, bigint, jsonb)
  to authenticated;
