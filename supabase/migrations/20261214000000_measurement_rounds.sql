-- The existing save_lab_plate RPC locks the experiment and checks its revision.
-- An older client can still load that revision, drop the unknown archive on
-- decode, and submit a "current" edit. Guard the ordered prefix in the upsert.
create or replace function public.protect_lab_plate_rounds()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  saved jsonb := coalesce(old.payload->'previousRounds', '[]'::jsonb);
  incoming jsonb := coalesce(new.payload->'previousRounds', '[]'::jsonb);
  saved_count int;
  next_count int;
  prefix jsonb;
  archived jsonb;
begin
  if jsonb_typeof(saved) <> 'array' or jsonb_typeof(incoming) <> 'array' then
    raise exception 'Plate 회차 기록 형식을 확인하세요.' using errcode = '22023';
  end if;
  saved_count := jsonb_array_length(saved);
  next_count := jsonb_array_length(incoming);
  if next_count < saved_count or next_count > saved_count + 1 then
    raise exception '측정 회차를 삭제하거나 건너뛸 수 없습니다. 최신 앱에서 다시 열어 주세요.'
      using errcode = 'PT409';
  end if;
  if next_count = 0 then
    return new;
  end if;

  if jsonb_typeof(new.payload->'roundStartedAt') is distinct from 'string'
    or jsonb_typeof(new.payload->'roundLabel') is distinct from 'string' then
    raise exception '현재 회차 이름과 시작 시각을 확인하세요.' using errcode = '22023';
  end if;
  if next_count = saved_count then
    prefix := incoming;
    if new.payload->'roundStartedAt' is distinct from old.payload->'roundStartedAt'
      or new.payload->'roundLabel' is distinct from old.payload->'roundLabel' then
      raise exception '현재 측정 회차가 변경되었습니다.' using errcode = 'PT409';
    end if;
  else
    prefix := incoming - saved_count;
    archived := incoming->saved_count;
    -- Round one predates the metadata and has no known start time.
    if archived->'label' is distinct from coalesce(old.payload->'roundLabel', '""'::jsonb)
      or archived->'startedAt' is distinct from coalesce(old.payload->'roundStartedAt', 'null'::jsonb)
      or jsonb_typeof(archived#>'{snapshot,wells}') is distinct from 'array'
      or jsonb_array_length(archived#>'{snapshot,wells}') <> 96 then
      raise exception '저장하려는 회차와 기존 Plate가 일치하지 않습니다.' using errcode = 'PT409';
    end if;
  end if;

  -- jsonb equality handles numeric scale and key ordering. Some web builds
  -- truncate nested UTC timestamps to milliseconds. Accept just that loss of
  -- precision and keep the original microseconds in the stored archive.
  if prefix <> saved then
    if prefix <> regexp_replace(saved::text,
        '("(recordedAt|importedAt)": "[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[.][0-9]{3})[0-9]{3}Z"',
        '\1Z"', 'g')::jsonb then
      raise exception '이전 측정 회차는 수정할 수 없습니다.' using errcode = 'PT409';
    end if;
    new.payload := jsonb_set(new.payload, '{previousRounds}',
      case when archived is null then saved else saved || jsonb_build_array(archived) end);
    if octet_length(new.payload::text) > 4194304 then
      raise exception 'Plate 기록은 4MB까지 저장할 수 있습니다.' using errcode = '22023';
    end if;
  end if;
  return new;
end;
$$;

revoke all on function public.protect_lab_plate_rounds()
  from public, anon, authenticated;

create or replace trigger protect_lab_plate_rounds
  before update of payload on public.lab_plates
  for each row
  when (old.payload ? 'previousRounds' or new.payload ? 'previousRounds')
  execute function public.protect_lab_plate_rounds();

-- Both RPCs update the experiment's Plate revision after writing the result
-- rows. Compare once per transaction step, rather than decoding a potentially
-- large archive once per well. A pilot write has no round identifier, even
-- when its expected well revision is zero (an empty well in the new round).
create or replace function public.protect_lab_round_results()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  plate jsonb;
begin
  select payload into plate
  from public.lab_plates
  where owner_id = new.owner_id and experiment_id = new.id;
  if coalesce(jsonb_array_length(plate->'previousRounds'), 0) = 0 then
    return new;
  end if;

  -- save_lab_plate projects the current payload into lab_well_results.
  -- A legacy insert or update cannot introduce a measurement outside it.
  if exists (
    select well, value, unit
    from public.lab_well_results
    where owner_id = new.owner_id and experiment_id = new.id
    except
    select chr(65 + "rowIndex") || ("columnIndex" + 1),
      "resultValue", coalesce("resultUnit", '')
    from jsonb_to_recordset(plate->'wells')
      as current_wells("rowIndex" int, "columnIndex" int, "resultValue" double precision, "resultUnit" text)
    where "resultValue" is not null
  ) then
    raise exception '측정 회차가 있는 Plate입니다. 최신 앱에서 다시 열어 주세요.'
      using errcode = 'PT409';
  end if;
  return new;
end;
$$;

revoke all on function public.protect_lab_round_results()
  from public, anon, authenticated;

create or replace trigger protect_lab_round_results
  before update of plate_revision on public.lab_experiments
  for each row
  when (old.plate_revision is distinct from new.plate_revision)
  execute function public.protect_lab_round_results();
