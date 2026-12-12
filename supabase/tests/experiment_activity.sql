begin;
select '1..4';

insert into auth.users (id) values
  ('00000000-0000-4000-8000-000000000031'),
  ('00000000-0000-4000-8000-000000000032');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000031","role":"authenticated"}';
insert into public.lab_experiments (id, title)
values ('10000000-0000-4000-8000-000000000031', 'Activity test');

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000031';
  note jsonb := public.load_lab_note(experiment);
begin
  perform public.load_lab_plate(experiment);
  if (select updated_at from public.lab_experiments where id = experiment) is not null then
    raise exception 'Creation or read was marked as an edit';
  end if;
  perform public.save_lab_note(experiment, 0, jsonb_build_object(
    'id', experiment, 'title', note->>'title', 'status', 'draft',
    'createdAt', note->'created_at', 'updatedAt', '2099-12-30T00:00:00Z', 'notes', 'Saved',
    'tasks', '[]'::jsonb, 'resources', '[]'::jsonb, 'revisions', '[]'::jsonb,
    'tags', '[]'::jsonb, 'attachments', '[]'::jsonb
  ));
  if not exists (
    select from public.lab_experiments where id = experiment
    and updated_at between created_at and clock_timestamp()
  ) then
    raise exception 'Note did not record the server save time';
  end if;
end;
$$;
select 'ok 1 - only saving marks activity, using server time';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000031';
  previous_time timestamptz := (select updated_at from public.lab_experiments where id = experiment);
  plate jsonb;
begin
  select jsonb_build_object(
    'id', 'plate', 'experimentId', experiment, 'rowCount', 8, 'columnCount', 12,
    'wells', jsonb_agg(jsonb_build_object('rowIndex', n / 12, 'columnIndex', n % 12))
  ) into plate from generate_series(0, 95) as idx(n);
  perform pg_sleep(0.01);
  perform public.save_lab_plate(experiment, 0, plate);
  if not exists (select from public.lab_experiments where id = experiment and updated_at > previous_time) then
    raise exception 'Plate write did not advance the save time';
  end if;
  select updated_at into previous_time from public.lab_experiments where id = experiment;
  perform pg_sleep(0.01);
  perform public.save_well_result(experiment, 'A1', 0, '', 0);
  if not exists (select from public.lab_experiments where id = experiment and updated_at > previous_time) then
    raise exception 'Legacy result write did not advance the save time';
  end if;
  select updated_at into previous_time from public.lab_experiments where id = experiment;
  begin
    perform public.save_lab_plate(experiment, 1, plate);
    raise exception 'Stale write was accepted';
  exception when sqlstate 'PT409' then null;
  end;
  if (select updated_at from public.lab_experiments where id = experiment) is distinct from previous_time then
    raise exception 'Conflict was marked as an edit';
  end if;
end;
$$;
select 'ok 2 - both Plate writers advance activity and rejected writes do not';

do $$
begin
  if has_column_privilege('public.lab_experiments', 'updated_at', 'INSERT')
    or has_column_privilege('public.lab_experiments', 'updated_at', 'UPDATE')
    or has_function_privilege('public.stamp_lab_experiment_activity()', 'EXECUTE') then
    raise exception 'Direct activity modification was granted';
  end if;
end;
$$;
select 'ok 3 - authenticated accounts cannot supply or override activity';

set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000032","role":"authenticated"}';
do $$
begin
  if exists (select updated_at from public.lab_experiments where id = '10000000-0000-4000-8000-000000000031') then
    raise exception 'Another account could read the activity';
  end if;
end;
$$;
select 'ok 4 - activity is visible only to the owning account';
rollback;
