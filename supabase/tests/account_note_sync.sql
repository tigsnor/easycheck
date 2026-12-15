begin;
select '1..6';

insert into auth.users (id) values
  ('00000000-0000-4000-8000-000000000021'),
  ('00000000-0000-4000-8000-000000000022');

create function pg_temp.note_fixture(experiment uuid, title text, memo text)
returns jsonb language sql
as $$
  select jsonb_build_object(
    'id', experiment,
    'title', title,
    'projectName', 'Account project',
    'experimentType', 'Test protocol',
    'researcher', 'Test researcher',
    'status', 'inProgress',
    'createdAt', '2026-06-10T09:00:00Z',
    'updatedAt', '2026-06-10T09:10:00Z',
    'notes', memo,
    'completedAt', null,
    'tags', jsonb_build_array('Sync'),
    'resources', jsonb_build_array(jsonb_build_object(
      'id', 'equipment-1', 'type', 'equipment', 'name', 'Plate reader'
    )),
    'attachments', '[]'::jsonb,
    'tasks', jsonb_build_array(jsonb_build_object(
      'id', 'cell-seeding',
      'title', 'Cell seeding',
      'isCompleted', true,
      'startedAt', '2026-06-10T09:00:00Z',
      'completedAt', '2026-06-10T09:10:00Z',
      'plannedMinutes', 10,
      'reminderEnabled', false,
      'executionMetadata', jsonb_build_object(
        'completionRecordedAt', '2026-06-10T09:11:00Z'
      ),
      'executionHistory', jsonb_build_array(jsonb_build_object(
        'action', 'recordTimes',
        'recordedAt', '2026-06-10T09:11:00Z',
        'reason', 'Recorded after the run',
        'title', 'Cell seeding',
        'wasCompleted', false,
        'reminderEnabled', false
      ))
    )),
    'revisions', jsonb_build_array(jsonb_build_object(
      'id', 'note-revision-1',
      'summary', 'Protocol edited',
      'changedAt', '2026-06-10T08:59:00Z'
    ))
  );
$$;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000021","role":"authenticated"}';
insert into public.lab_experiments (id, title)
values ('10000000-0000-4000-8000-000000000021', 'Pre-existing experiment');

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000021';
  previous_note jsonb := public.load_lab_note(experiment);
  plate_before jsonb;
  note jsonb := pg_temp.note_fixture(experiment, 'Synced experiment', '휴대폰 관찰 메모');
  synced jsonb;
begin
  if previous_note->'revision' is distinct from '0'::jsonb
    or previous_note->'note' is distinct from 'null'::jsonb
    or previous_note->>'title' is distinct from 'Pre-existing experiment'
    or previous_note->>'created_at' is null then
    raise exception 'The pilot experiment did not open cleanly';
  end if;
  -- A different timezone spelling of the existing creation instant is valid.
  note := jsonb_set(note, '{createdAt}', to_jsonb(
    to_char(
      (previous_note->>'created_at')::timestamptz at time zone 'Asia/Seoul',
      'YYYY-MM-DD"T"HH24:MI:SS.US'
    ) || '+09:00'
  ));
  perform public.save_well_result(experiment, 'A1', 0, 'OD', 0);
  plate_before := public.load_lab_plate(experiment);
  if public.save_lab_note(experiment, 0, note) <> 1 then
    raise exception 'Unexpected note revision';
  end if;
  synced := public.load_lab_note(experiment);
  if synced->'note' is distinct from note
    or synced->'revision' is distinct from '1'::jsonb
    or synced->>'created_at' is distinct from previous_note->>'created_at'
    or synced->>'title' is distinct from note->>'title'
    or (select title from public.lab_experiments where id = experiment)
      is distinct from note->>'title'
    or public.load_lab_plate(experiment)->>'note_status' is distinct from 'inProgress'
    or public.load_lab_plate(experiment) - 'note_status' is distinct from plate_before - 'note_status' then
    raise exception 'Note metadata, execution records, renamed title or Plate results were lost';
  end if;
end;
$$;
select 'ok 1 - save one note without changing existing Plate results and find its title in the list';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000021';
  previous_note jsonb := public.load_lab_note(experiment);
  note jsonb := jsonb_set(previous_note->'note', '{notes}', '"PC 관찰 메모"');
begin
  if public.save_lab_note(experiment, (previous_note->>'revision')::bigint, note) <> 2 then
    raise exception 'Unexpected revision after updating the memo';
  end if;
  begin
    perform public.save_lab_note(experiment, (previous_note->>'revision')::bigint, previous_note->'note');
    raise exception 'A stale note overwrote a newer memo';
  exception when sqlstate 'PT409' then null;
  end;
  if public.load_lab_note(experiment)->'note' is distinct from note then
    raise exception 'The winning memo or its history was lost';
  end if;
  perform public.save_well_result(experiment, 'A1', 1, 'OD', 1);
  if public.load_lab_note(experiment)->'revision' is distinct from '2'::jsonb then
    raise exception 'A Plate mutation advanced the note revision';
  end if;
end;
$$;
select 'ok 2 - stale edits conflict and edits to the same Plate keep the note revision intact';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000021';
  previous_note jsonb := public.load_lab_note(experiment);
  note jsonb := previous_note->'note';
  invalid_note jsonb;
begin
  foreach invalid_note in array array[
    null::jsonb,
    '{}'::jsonb,
    jsonb_set(note, '{id}', '"10000000-0000-4000-8000-000000000022"'),
    jsonb_set(note, '{createdAt}', '"2000-01-01T00:00:00Z"'),
    -- A timezone-free value would otherwise match the original instant in
    -- this session, but would be interpreted differently on another device.
    jsonb_set(note, '{createdAt}', to_jsonb(
      to_char((previous_note->>'created_at')::timestamptz, 'YYYY-MM-DD"T"HH24:MI:SS.US')
    )),
    jsonb_set(note, '{status}', '"completed"'),
    jsonb_set(note, '{tasks,0,completedAt}', '"not-a-time"'),
    jsonb_set(note, '{tasks}', jsonb_build_array(note#>'{tasks,0}', note#>'{tasks,0}')),
    jsonb_set(note, '{attachments}', '[{}]'),
    jsonb_set(note, '{revisions,0,before}', '{"attachments":[{}]}'),
    jsonb_set(note, '{notes}', to_jsonb(repeat('a', 4194304)))
  ] loop
    begin
      perform public.save_lab_note(experiment, (previous_note->>'revision')::bigint, invalid_note);
      raise exception 'Invalid note was accepted';
    exception when invalid_parameter_value then null;
    end;
  end loop;
  if public.load_lab_note(experiment) is distinct from previous_note then
    raise exception 'Rejected notes changed the title, note contents or revision';
  end if;
end;
$$;
select 'ok 3 - invalid notes, attachments and unsupported status changes are rejected atomically';

set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000022","role":"authenticated"}';
do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000021';
begin
  begin
    perform public.load_lab_note(experiment);
    raise exception 'Another account obtained the note';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.save_lab_note(experiment, 2, pg_temp.note_fixture(experiment, 'Wrong owner', ''));
    raise exception 'Another account overwrote the note';
  exception when insufficient_privilege then null;
  end;
  begin
    perform payload from public.lab_notes;
    raise exception 'An authenticated caller can bypass the RPC';
  exception when insufficient_privilege then null;
  end;
end;
$$;
select 'ok 4 - another account cannot view or edit a note using its experiment id';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000021';
  own_note jsonb := pg_temp.note_fixture(experiment, 'Separate experiment', 'Separate note');
begin
  insert into public.lab_experiments (id, title) values (experiment, 'Second account');
  own_note := jsonb_set(own_note, '{createdAt}', public.load_lab_note(experiment)->'created_at');
  if public.save_lab_note(experiment, 0, own_note) <> 1 then
    raise exception 'The second account did not receive its own revision';
  end if;
  if public.load_lab_note(experiment)->'note' is distinct from own_note then
    raise exception 'Two accounts sharing an experiment id could not save separately';
  end if;
end;
$$;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000021","role":"authenticated"}';
do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000021';
begin
  if public.load_lab_note(experiment)#>>'{note,notes}' is distinct from 'PC 관찰 메모' then
    raise exception 'Saving for another account changed the first account’s memo';
  end if;
end;
$$;
select 'ok 5 - even identical experiment ids belong to distinct accounts';

set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000021';
begin
  begin
    perform public.load_lab_note(experiment);
    raise exception 'A signed-out caller obtained the note';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.save_lab_note(experiment, 0, '{}'::jsonb);
    raise exception 'A signed-out caller changed the note';
  exception when insufficient_privilege then null;
  end;
end;
$$;
select 'ok 6 - signed-out callers cannot obtain or update notes';
rollback;
