begin;
select '1..5';

insert into auth.users (id) values
  ('00000000-0000-4000-8000-000000000011'),
  ('00000000-0000-4000-8000-000000000012');

create function pg_temp.plate_fixture(experiment uuid) returns jsonb
language sql
as $$
  select jsonb_build_object(
    'id', 'test-plate', 'experimentId', experiment, 'name', 'Sync Plate',
    'rowCount', 8, 'columnCount', 12,
    'wells', jsonb_agg(jsonb_build_object(
      'rowIndex', row_index, 'columnIndex', column_index,
      'cellCondition', case when row_index = 0 and column_index = 0 then
        jsonb_build_object('name', 'Test cells', 'density', 1000, 'unit', 'cells/well') end,
      'assayCondition', case when row_index = 0 and column_index = 0 then
        jsonb_build_object('medium', 'Test medium', 'vehiclePercent', 0) end,
      'resultValue', case when row_index = 0 and column_index = 0 then 0 end,
      'resultUnit', case when row_index = 0 and column_index = 0 then 'OD' end
    ) order by row_index, column_index)
  )
  from generate_series(0, 7) as row_index
  cross join generate_series(0, 11) as column_index;
$$;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000011","role":"authenticated"}';

insert into public.lab_experiments (id, title)
values ('10000000-0000-4000-8000-000000000011', 'Plate sync');

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000011';
  plate jsonb := pg_temp.plate_fixture(experiment);
  before_load jsonb;
  after_load jsonb;
begin
  perform public.save_well_result(experiment, 'A1', 0, 'OD', 0);
  before_load := public.load_lab_plate(experiment);
  if before_load->'plate' is distinct from 'null'::jsonb
    or before_load#>>'{results,0,value}' is distinct from '0' then
    raise exception 'Pilot measurement is missing';
  end if;

  perform public.save_lab_plate(experiment, (before_load->>'revision')::bigint, plate);
  after_load := public.load_lab_plate(experiment);
  if after_load->'plate' is distinct from plate
    or after_load#>>'{results,0,revision}' is distinct from before_load#>>'{results,0,revision}' then
    raise exception 'Conditions or unchanged pilot revision were lost';
  end if;
  begin
    perform public.save_lab_plate(experiment, (before_load->>'revision')::bigint, plate);
    raise exception 'A stale whole-Plate edit succeeded';
  exception when sqlstate 'PT409' then null;
  end;
end;
$$;
select 'ok 1 - pilot zero, its revision, and complete Plate conditions survive the first full save';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000011';
  previous jsonb := public.load_lab_plate(experiment);
  latest jsonb;
  current_plate jsonb;
  pilot_revision bigint := (previous#>>'{results,0,revision}')::bigint;
begin
  perform public.save_well_result(experiment, 'A1', 3, 'OD', pilot_revision);
  latest := public.load_lab_plate(experiment);
  if latest#>>'{results,0,value}' is distinct from '3'
    or latest#>>'{plate,wells,0,cellCondition,name}' is distinct from 'Test cells' then
    raise exception 'The current measurement or saved conditions were lost';
  end if;
  begin
    perform public.save_lab_plate(experiment, (previous->>'revision')::bigint, previous->'plate');
    raise exception 'Full save overwrote a later pilot write';
  exception when sqlstate 'PT409' then null;
  end;

  pilot_revision := (latest#>>'{results,0,revision}')::bigint;
  current_plate := jsonb_set(latest->'plate', '{wells,0,resultValue}', 'null');
  current_plate := jsonb_set(current_plate, '{wells,0,resultUnit}', 'null');
  perform public.save_lab_plate(experiment, (latest->>'revision')::bigint, current_plate);
  if exists (select from public.lab_well_results where experiment_id = experiment and well = 'A1') then
    raise exception 'Pilot client still sees a cleared result';
  end if;
  perform public.save_well_result(experiment, 'A1', 1, '', 0);
  begin
    perform public.save_well_result(experiment, 'A1', 9, 'RFU', pilot_revision);
    raise exception 'A cleared and re-entered result reused an old revision';
  exception when sqlstate 'PT409' then null;
  end;
  latest := public.load_lab_plate(experiment);
  if latest#>>'{results,0,value}' is distinct from '1'
    or latest#>>'{results,0,unit}' is distinct from '' then
    raise exception 'The re-entered result or its empty unit was lost';
  end if;
end;
$$;
select 'ok 2 - pilot and full writes conflict safely, including cleared and re-entered results';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000011';
  previous jsonb := public.load_lab_plate(experiment);
  plate jsonb := pg_temp.plate_fixture(experiment);
  invalid_plate jsonb;
begin
  foreach invalid_plate in array array[
    null::jsonb,
    jsonb_set(plate, '{experimentId}', '"10000000-0000-4000-8000-000000000012"'),
    jsonb_set(plate, '{wells,1}', plate#>'{wells,0}'),
    jsonb_set(plate, '{wells,0,resultValue}', '"NaN"'),
    jsonb_set(plate, '{wells,0,resultUnit}', to_jsonb(repeat('a', 65))),
    jsonb_set(plate, '{wells,0,resultValue}', '1e1000'),
    plate || jsonb_build_object('notes', repeat('a', 4194304))
  ] loop
    begin
      perform public.save_lab_plate(experiment, (previous->>'revision')::bigint, invalid_plate);
      raise exception 'Invalid snapshot was accepted';
    exception when invalid_parameter_value or numeric_value_out_of_range then null;
    end;
  end loop;
  if public.load_lab_plate(experiment) is distinct from previous then
    raise exception 'Failed saves changed the version or content';
  end if;
end;
$$;
select 'ok 3 - invalid snapshots never change the existing Plate or measurements';

set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000012","role":"authenticated"}';
do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000011';
begin
  begin
    perform public.load_lab_plate(experiment);
    raise exception 'Another user loaded the Plate';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.save_lab_plate(experiment, 0, pg_temp.plate_fixture(experiment));
    raise exception 'Another user replaced the Plate';
  exception when insufficient_privilege then null;
  end;
  begin
    perform payload from public.lab_plates;
    raise exception 'A caller bypassed the RPC';
  exception when insufficient_privilege then null;
  end;
end;
$$;
select 'ok 4 - another account cannot read or replace the Plate';

set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
do $$
begin
  begin
    perform public.load_lab_plate('10000000-0000-4000-8000-000000000011');
    raise exception 'A signed-out caller loaded the Plate';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.save_lab_plate('10000000-0000-4000-8000-000000000011', 0, '{}'::jsonb);
    raise exception 'A signed-out caller replaced the Plate';
  exception when insufficient_privilege then null;
  end;
end;
$$;
select 'ok 5 - signed-out callers cannot load or save';
rollback;
