-- Keep a version for the complete Plate, including writes from the pilot client.
alter table public.lab_experiments
  add column plate_revision bigint not null default 0 check (plate_revision >= 0);

-- Seed the version above any revisions already issued by the pilot.
update public.lab_experiments as experiments
set plate_revision = revisions.latest
from (
  select owner_id, experiment_id, max(revision) as latest
  from public.lab_well_results
  group by owner_id, experiment_id
) as revisions
where experiments.owner_id = revisions.owner_id
  and experiments.id = revisions.experiment_id;

create table public.lab_plates (
  owner_id uuid not null,
  experiment_id uuid not null,
  payload jsonb not null,
  primary key (owner_id, experiment_id),
  foreign key (owner_id, experiment_id)
    references public.lab_experiments (owner_id, id) on delete cascade
);

alter table public.lab_plates enable row level security;
revoke all on public.lab_plates from public, anon, authenticated;

create function public.load_lab_plate(p_experiment_id uuid) returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  loaded jsonb;
begin
  -- Read the version, design and current measurements from one snapshot.
  select jsonb_build_object(
    'revision', experiments.plate_revision,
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

create function public.save_lab_plate(
  p_experiment_id uuid,
  p_expected_revision bigint,
  p_plate jsonb
) returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  current_revision bigint;
  next_revision bigint;
begin
  select plate_revision into current_revision
  from public.lab_experiments
  where owner_id = caller_id and id = p_experiment_id
  for update;
  if current_revision is null then
    raise exception '이 실험에 접근할 수 없습니다.' using errcode = '42501';
  end if;
  if p_expected_revision is null or p_expected_revision < 0 then
    raise exception '유효하지 않은 Plate 버전입니다.' using errcode = '22023';
  end if;
  if current_revision <> p_expected_revision then
    raise exception '다른 기기에서 Plate를 수정했습니다. 최신 기록을 확인하세요.'
      using errcode = 'PT409';
  end if;

  if p_plate is null or octet_length(p_plate::text) > 4194304 then
    raise exception 'Plate 기록은 4MB까지 저장할 수 있습니다.' using errcode = '22023';
  end if;
  if jsonb_typeof(p_plate) is distinct from 'object'
    or jsonb_typeof(p_plate->'id') is distinct from 'string'
    or btrim(p_plate->>'id') = ''
    or jsonb_typeof(p_plate->'experimentId') is distinct from 'string'
    or p_plate->>'experimentId' is distinct from p_experiment_id::text
    or p_plate->'rowCount' is distinct from '8'::jsonb
    or p_plate->'columnCount' is distinct from '12'::jsonb
    or jsonb_typeof(p_plate->'wells') is distinct from 'array' then
    raise exception '실험 정보 또는 96-well Plate 형식을 확인하세요.' using errcode = '22023';
  end if;
  if jsonb_array_length(p_plate->'wells') <> 96 or exists (
    select from jsonb_array_elements(p_plate->'wells') as source(well)
    where jsonb_typeof(well) is distinct from 'object'
      or jsonb_typeof(well->'rowIndex') is distinct from 'number'
      or jsonb_typeof(well->'columnIndex') is distinct from 'number'
      or well->>'rowIndex' !~ '^[0-7]$'
      or well->>'columnIndex' !~ '^([0-9]|1[01])$'
      or coalesce(jsonb_typeof(well->'resultValue'), 'null') not in ('number', 'null')
      or coalesce(jsonb_typeof(well->'resultUnit'), 'null') not in ('string', 'null')
      or char_length(well->>'resultUnit') > 64
  ) or (
    select count(distinct (well->>'rowIndex', well->>'columnIndex'))
    from jsonb_array_elements(p_plate->'wells') as source(well)
  ) <> 96 then
    raise exception 'well 좌표, 측정값과 결과 단위를 확인하세요.' using errcode = '22023';
  end if;

  next_revision := current_revision + 1;
  insert into public.lab_plates (owner_id, experiment_id, payload)
  values (caller_id, p_experiment_id, p_plate)
  on conflict (owner_id, experiment_id) do update
    set payload = excluded.payload;

  -- Keep measurements visible to the pilot client. Unchanged rows retain their
  -- version, and a cleared measurement gets a fresh version if entered again.
  delete from public.lab_well_results as results
  where results.owner_id = caller_id and results.experiment_id = p_experiment_id
    and not exists (
      select from jsonb_to_recordset(p_plate->'wells')
        as incoming("rowIndex" int, "columnIndex" int, "resultValue" double precision)
      where incoming."resultValue" is not null
        and results.well = chr(65 + incoming."rowIndex") || (incoming."columnIndex" + 1)
    );
  insert into public.lab_well_results as current_result
    (owner_id, experiment_id, well, value, unit, revision)
  select caller_id, p_experiment_id, chr(65 + "rowIndex") || ("columnIndex" + 1),
    "resultValue", coalesce("resultUnit", ''), next_revision
  from jsonb_to_recordset(p_plate->'wells')
    as incoming("rowIndex" int, "columnIndex" int, "resultValue" double precision, "resultUnit" text)
  where "resultValue" is not null
  on conflict (owner_id, experiment_id, well) do update
    set value = excluded.value, unit = excluded.unit, revision = excluded.revision
    where (current_result.value, current_result.unit) is distinct from (excluded.value, excluded.unit);

  update public.lab_experiments set plate_revision = next_revision
  where owner_id = caller_id and id = p_experiment_id;
  return next_revision;
end;
$$;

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
begin
  if p_expected_revision is null or p_expected_revision < 0 then
    raise exception '유효하지 않은 측정값 버전입니다.' using errcode = '22023';
  end if;

  -- Both generations of the app serialize writes on the same experiment row.
  select plate_revision + 1 into next_plate_revision
  from public.lab_experiments
  where owner_id = caller_id and id = p_experiment_id
  for update;
  if next_plate_revision is null then
    raise exception '이 실험에 접근할 수 없습니다.' using errcode = '42501';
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

revoke all on function public.load_lab_plate(uuid), public.save_lab_plate(uuid, bigint, jsonb)
  from public, anon, authenticated;
grant execute on function public.load_lab_plate(uuid), public.save_lab_plate(uuid, bigint, jsonb)
  to authenticated;
