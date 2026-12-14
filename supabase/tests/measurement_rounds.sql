begin;
select '1..6';

insert into auth.users (id) values ('00000000-0000-4000-8000-000000000041');
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000041","role":"authenticated"}';
insert into public.lab_experiments (id, title)
values ('10000000-0000-4000-8000-000000000041', 'Rounds test');

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000041';
  first_plate jsonb;
  second_plate jsonb;
  loaded jsonb;
begin
  select jsonb_build_object(
    'id', 'plate', 'experimentId', experiment, 'rowCount', 8, 'columnCount', 12,
    'wells', jsonb_agg(jsonb_build_object(
      'rowIndex', n / 12, 'columnIndex', n % 12,
      'resultValue', case when n = 0 then 0 end, 'resultUnit', 'OD'
    ) order by n)
  ) into first_plate from generate_series(0, 95) as idx(n);
  first_plate := jsonb_set(first_plate, '{wells,0,observations}',
    '[{"recordedAt":"2026-12-14T09:21:48.124789Z","text":"first"}]');
  perform public.save_lab_plate(experiment, 0, first_plate);
  second_plate := jsonb_set(first_plate, '{wells,0,resultValue}', 'null')
    || jsonb_build_object(
       'previousRounds', jsonb_build_array(jsonb_build_object(
          'label', '', 'startedAt', null, 'snapshot', first_plate - 'id' - 'experimentId')),
       'roundStartedAt', '2026-12-14T10:00:00.000Z', 'roundLabel', 'Second');
  perform public.save_lab_plate(experiment, 1, second_plate);
  loaded := public.load_lab_plate(experiment);
  if loaded->'plate' is distinct from second_plate or loaded->'results' <> '[]'::jsonb then
    raise exception 'Round one or the empty current projection did not survive rollover';
  end if;
end;
$$;
select 'ok 1 - appending a round archives zero and clears the live projection';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000041';
  previous jsonb := public.load_lab_plate(experiment)->'plate';
  edited jsonb := jsonb_set(previous, '{wells,0,resultValue}', '-0.5');
  loaded jsonb;
begin
  edited := jsonb_set(edited, '{previousRounds,0,snapshot,wells,0,resultValue}', '0.0');
  edited := jsonb_set(edited, '{previousRounds,0,snapshot,wells,0,observations,0,recordedAt}',
    '"2026-12-14T09:21:48.124Z"');
  perform public.save_lab_plate(experiment, 2, edited);
  loaded := public.load_lab_plate(experiment);
  if loaded#>'{plate,previousRounds}' is distinct from previous->'previousRounds'
     or loaded#>'{results,0,value}' is distinct from '-0.5'::jsonb then
    raise exception 'The archive lost precision or current results were not updated';
  end if;
end;
$$;
select 'ok 2 - preserving microsecond timestamps across a browser edit accepts numeric scale changes';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000041';
  previous jsonb := public.load_lab_plate(experiment);
  plate jsonb := previous->'plate';
  invalid jsonb;
begin
  foreach invalid in array array[
    plate - 'previousRounds' - 'roundStartedAt' - 'roundLabel',
    jsonb_set(plate, '{previousRounds}', '[]'),
    jsonb_set(plate, '{previousRounds}', 'null'),
    jsonb_set(plate, '{roundLabel}', '"other"'),
    jsonb_set(plate, '{previousRounds,0,snapshot,wells,0,resultValue}', '1'),
    jsonb_set(plate, '{previousRounds,0,snapshot,wells,0,observations,0,text}', '"other"'),
    jsonb_set(plate, '{previousRounds,0,snapshot,wells,0,observations,0,recordedAt}',
              '"2026-12-14T09:21:48.125Z"'),
    jsonb_set(plate, '{previousRounds}', (plate->'previousRounds') || '[{},{}]'::jsonb)
  ] loop
    begin
      perform public.save_lab_plate(experiment, 3, invalid);
      raise exception 'A client lost or rewrote existing rounds';
    exception when sqlstate 'PT409' or invalid_parameter_value then null;
    end;
  end loop;
  if public.load_lab_plate(experiment) is distinct from previous then
    raise exception 'Rejected writes changed the revision, payload, or current results';
  end if;
end;
$$;
select 'ok 3 - a fresh revision cannot authorize a legacy overwrite, a skipped round or a rewritten archive';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000041';
  plate jsonb := public.load_lab_plate(experiment)->'plate';
  archive jsonb := plate->'previousRounds' || jsonb_build_array(jsonb_build_object(
    'label', plate->'roundLabel', 'startedAt', plate->'roundStartedAt',
    'snapshot', plate - 'previousRounds' - 'roundLabel' - 'roundStartedAt' - 'id' - 'experimentId'));
begin
  plate := jsonb_set(plate, '{wells,0,resultValue}', 'null') || jsonb_build_object(
    'roundLabel', '', 'roundStartedAt', '2026-12-14T11:00:00.000Z', 'previousRounds', archive);
  perform public.save_lab_plate(experiment, 3, plate);
  begin
    perform public.save_lab_plate(experiment, 4, jsonb_set(plate, '{previousRounds}',
      jsonb_build_array(archive->1, archive->0)));
    raise exception 'Archive order could be changed';
  exception when sqlstate 'PT409' then null;
  end;
  if public.load_lab_plate(experiment)->'plate' is distinct from plate
     or has_function_privilege('public.protect_lab_plate_rounds()', 'EXECUTE') then
    raise exception 'Unexpected payload or direct trigger privileges';
  end if;
end;
$$;
select 'ok 4 - appending another round preserves archive order and trigger privileges';
do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000041';
  previous jsonb := public.load_lab_plate(experiment);
begin
  begin
    perform public.save_well_result(experiment, 'A1', 1, 'OD', 0);
    raise exception 'Pilot inserted into a newly emptied well';
  exception when sqlstate 'PT409' then null;
  end;
  if public.load_lab_plate(experiment) is distinct from previous then
    raise exception 'Rejected pilot insert changed the Plate or revision';
  end if;
end;
$$;
select 'ok 5 - a pilot insert with expected revision zero cannot reach the next round';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000041';
  plate jsonb := public.load_lab_plate(experiment)->'plate';
  previous jsonb;
  revision bigint;
begin
  plate := jsonb_set(plate, '{wells,0,resultValue}', '0');
  plate := jsonb_set(plate, '{wells,95,resultValue}', '2');
  plate := jsonb_set(plate, '{wells,95,resultUnit}', 'null');
  perform public.save_lab_plate(experiment, 4, plate);
  previous := public.load_lab_plate(experiment);
  select r.revision into strict revision from public.lab_well_results r
    where r.experiment_id = experiment and r.well = 'A1';
  begin
    perform public.save_well_result(experiment, 'A1', 1, 'OD', revision);
    raise exception 'Pilot replaced a current value';
  exception when sqlstate 'PT409' then null;
  end;
  begin
    perform public.save_well_result(experiment, 'A1', 0, 'RFU', revision);
    raise exception 'Pilot changed a current unit';
  exception when sqlstate 'PT409' then null;
  end;
  if public.load_lab_plate(experiment) is distinct from previous
    or has_function_privilege('public.protect_lab_round_results()', 'EXECUTE') then
    raise exception 'Rejected pilot updates changed the Plate or direct trigger privileges were granted';
  end if;
  plate := jsonb_set(plate, '{wells,0,resultValue}', '1.25');
  plate := jsonb_set(plate, '{wells,95,resultValue}', 'null');
  perform public.save_lab_plate(experiment, 5, plate);
  if public.load_lab_plate(experiment)->'plate' is distinct from plate
    or jsonb_array_length(public.load_lab_plate(experiment)->'results') <> 1 then
    raise exception 'The current client could not edit and clear results';
  end if;
end;
$$;
select 'ok 6 - live pilot revisions cannot replace a value or unit and the full Plate still saves';
rollback;
