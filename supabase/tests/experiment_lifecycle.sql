begin;
select '1..10';

insert into auth.users (id) values
  ('00000000-0000-4000-8000-000000000051'),
  ('00000000-0000-4000-8000-000000000052');

create function pg_temp.status_change(note jsonb, target text, summary text, reason text default '')
returns jsonb language sql
as $$
  select note || jsonb_build_object(
    'status', target,
    'completedAt', coalesce(note->>'completedAt', '2026-12-14T10:00:00.123456Z'),
    'updatedAt', '2026-12-14T11:00:00.123456Z',
    'revisions', (note->'revisions') || jsonb_build_array(
      jsonb_build_object(
        'id', 'revision-' || jsonb_array_length(note->'revisions'),
        'summary', summary, 'reason', reason, 'changedAt', '2026-12-14T11:00:00.123456Z'
      ) || case when note->>'completedAt' is null then '{}'::jsonb
           else jsonb_build_object('before', note || '{"revisions":[]}'::jsonb) end
    )
  );
$$;

create function pg_temp.rejected(note jsonb, expected_state text, plate_revision bigint default null)
returns void language plpgsql
as $$
declare
  experiment uuid := (note->>'id')::uuid;
  loaded jsonb := public.load_lab_note(experiment);
begin
  begin
    perform public.save_lab_note(experiment, (loaded->>'revision')::bigint, note, plate_revision);
    raise exception 'Unexpectedly saved %', note->>'status';
  exception when others then
    if sqlstate <> expected_state then raise; end if;
  end;
  if public.load_lab_note(experiment) is distinct from loaded then
    raise exception 'A rejected transition changed the note';
  end if;
end;
$$;

create function pg_temp.plate(experiment uuid)
returns jsonb language sql
as $$
  select jsonb_build_object(
    'id', 'plate', 'experimentId', experiment, 'rowCount', 8, 'columnCount', 12,
    'wells', jsonb_agg(jsonb_build_object('rowIndex', n / 12, 'columnIndex', n % 12,
      'resultValue', case when n = 0 then 0 end, 'resultUnit', 'U') order by n)
  ) from generate_series(0, 95) as idx(n);
$$;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000051","role":"authenticated"}';
insert into public.lab_experiments (id, title)
values ('10000000-0000-4000-8000-000000000051', 'Test');

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000051';
  initial jsonb := public.load_lab_note(experiment);
  active jsonb := jsonb_build_object(
    'id', experiment, 'title', 'Test', 'status', 'inProgress',
    'createdAt', initial->'created_at', 'updatedAt', '2026-12-14T09:00:00Z',
    'notes', 'first', 'completedAt', null,
    'tasks', '[]'::jsonb, 'resources', '[]'::jsonb, 'revisions', '[]'::jsonb,
    'tags', '[]'::jsonb, 'attachments', '[]'::jsonb);
begin
  if initial->>'note_status' is distinct from 'draft'
    or has_column_privilege('public.lab_experiments', 'note_status', 'INSERT')
    or has_column_privilege('public.lab_experiments', 'note_status', 'UPDATE')
    or has_function_privilege('public.protect_locked_lab_plate()', 'EXECUTE')
    or has_function_privilege('public.lab_note_snapshot_matches(jsonb,jsonb)', 'EXECUTE') then
    raise exception 'Unexpected default or lifecycle privileges';
  end if;
  perform public.save_lab_note(experiment, 0, active);
  if (select note_status from public.lab_experiments where id = experiment) <> 'inProgress'
    or public.load_lab_note(experiment)->>'note_status' is distinct from 'inProgress'
    or public.load_lab_plate(experiment)->>'revision' <> '0' then
    raise exception 'Three-argument save did not synchronize status';
  end if;
  perform pg_temp.rejected(pg_temp.status_change(active, 'archived', '노트 보관'), '22023');
  perform pg_temp.rejected(pg_temp.status_change(active, 'correcting', '완료 후 정정 시작', 'reason'), '22023');
end;
$$;
select 'ok 1 - status defaults to draft, is RPC-managed and supports old clients';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000051';
  active jsonb := public.load_lab_note(experiment)->'note';
  done jsonb := pg_temp.status_change(active, 'completed', '실험 완료', '완료 전 점검: 0개 확인 항목');
begin
  perform pg_temp.rejected(done, 'PT409');
  perform pg_temp.rejected(jsonb_set(done, '{completedAt}', '"not-a-date"'), '22023', 0);
  perform pg_temp.rejected(jsonb_set(done, '{revisions}', '[]'), '22023', 0);
  perform pg_temp.rejected(jsonb_set(done, '{revisions,0,reason}', '"   "'), '22023', 0);
  perform public.save_well_result(experiment, 'A1', 0, 'U', 0);
  perform pg_temp.rejected(done, 'PT409', 0);
  perform public.save_lab_note(experiment, 1, done, 1);
  if public.load_lab_note(experiment)->'note' is distinct from done
    or public.load_lab_note(experiment)->>'note_status' is distinct from 'completed'
    or public.load_lab_plate(experiment)->>'note_status' is distinct from 'completed'
    or public.load_lab_plate(experiment)->>'revision' <> '2' then
    raise exception 'Completion did not lock reviewed state';
  end if;
end;
$$;
select 'ok 2 - completing requires a review record and an unchanged reviewed Plate revision';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000051';
  prior jsonb := public.load_lab_plate(experiment);
begin
  begin
    perform public.save_lab_plate(experiment, 2, pg_temp.plate(experiment));
    raise exception 'Locked experiment accepted full Plate insert';
  exception when sqlstate 'PT409' then null;
  end;
  begin
    perform public.save_well_result(experiment, 'A1', 8, 'U', 1);
    raise exception 'Pilot changed locked experiment';
  exception when sqlstate 'PT409' then null;
  end;
  if public.load_lab_plate(experiment) is distinct from prior then
    raise exception 'A rejected Plate write changed the projection';
  end if;
end;
$$;
select 'ok 3 - the latest version cannot overwrite a locked Plate or an individual result';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000051';
  done jsonb := public.load_lab_note(experiment)->'note';
  correction jsonb := pg_temp.status_change(done, 'correcting', '완료 후 정정 시작', 'typo');
begin
  perform pg_temp.rejected(done, 'PT409');
  perform pg_temp.rejected(jsonb_set(correction, '{revisions,0,reason}', '"changed"'), '22023');
  perform pg_temp.rejected(jsonb_set(correction, '{revisions,-1,reason}', '" "'), '22023');
  perform pg_temp.rejected(jsonb_set(correction, '{revisions,-1,before,notes}', '"forged"'), '22023');
  perform pg_temp.rejected(correction #- '{revisions,-1,before}', '22023');
  perform pg_temp.rejected(jsonb_set(correction, '{notes}', '"changed"'), '22023');
  perform pg_temp.rejected(jsonb_set(correction, '{title}', '"changed"'), '22023');
  perform pg_temp.rejected(jsonb_set(correction, '{completedAt}', '"2026-11-11T01:02:03Z"'), '22023');
  perform pg_temp.rejected(jsonb_set(correction, '{revisions,-1,summary}', '"노트 보관"'), '22023');
end;
$$;
select 'ok 4 - correction requires a reason and exact snapshot, with no simultaneous note edits';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000051';
  done jsonb := public.load_lab_note(experiment)->'note';
  archived jsonb := pg_temp.status_change(done, 'archived', '노트 보관');
  restored jsonb := pg_temp.status_change(archived, 'completed', '보관 해제');
begin
  perform public.save_lab_note(experiment, 2, archived);
  if public.load_lab_plate(experiment)->>'note_status' is distinct from 'archived' then
    raise exception 'A Plate reload did not report the archive lock';
  end if;
  perform pg_temp.rejected(pg_temp.status_change(archived, 'correcting', '완료 후 정정 시작', 'edit'), 'PT409');
  begin
    perform public.save_well_result(experiment, 'B1', 1, 'U', 0);
    raise exception 'Pilot inserted a new result while archived';
  exception when sqlstate 'PT409' then null;
  end;
  perform public.save_lab_note(experiment, 3, restored);
  if public.load_lab_note(experiment)->'note' is distinct from restored
    or public.load_lab_plate(experiment)->>'revision' <> '2' then
    raise exception 'Archive and restore lost locked contents';
  end if;
end;
$$;
select 'ok 5 - an archive restores only to completed, leaving the Plate locked';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000051';
  done jsonb := public.load_lab_note(experiment)->'note';
  correction jsonb := pg_temp.status_change(done, 'correcting', '완료 후 정정 시작', 'typo');
  loaded jsonb;
begin
  perform public.save_lab_note(experiment, 4, replace(correction::text, '.123456Z', '.123Z')::jsonb);
  loaded := public.load_lab_note(experiment);
  if loaded->>'note_status' is distinct from 'correcting'
    or public.load_lab_plate(experiment)->>'note_status' is distinct from 'correcting'
    or loaded#>'{note,revisions,0}' is distinct from done#>'{revisions,0}'
    or loaded#>'{note,revisions,-1,before}' is distinct from (done || '{"revisions":[]}'::jsonb)
    or loaded#>'{note,completedAt}' is distinct from done->'completedAt'
    or public.load_lab_plate(experiment)->>'revision' <> '3' then
    raise exception 'Correction lost timestamp precision or did not unlock';
  end if;
  begin
    perform public.save_lab_plate(experiment, 1, pg_temp.plate(experiment));
    raise exception 'A pre-completion editor crossed the lock';
  exception when sqlstate 'PT409' then null;
  end;
  begin
    perform public.save_well_result(experiment, 'B1', 1, 'U', 0);
    raise exception 'A pilot client crossed the lock';
  exception when sqlstate 'PT409' then null;
  end;
  perform public.save_lab_plate(experiment, 3, pg_temp.plate(experiment));
end;
$$;
select 'ok 6 - correction preserves precise history and rejects old Plate and pilot edits';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000051';
  current_note jsonb := public.load_lab_note(experiment)->'note';
  edited jsonb := pg_temp.status_change(current_note, 'correcting', '정정 내용 저장') || '{"notes":"edited"}';
begin
  perform pg_temp.rejected(current_note, '22023');
  perform pg_temp.rejected(jsonb_set(edited, '{revisions,-1,before,title}', '"other"'), '22023');
  perform pg_temp.rejected(jsonb_set(edited, '{completedAt}', '"2026-12-14T10:00:01Z"'), '22023');
  perform pg_temp.rejected(edited || '{"status":"draft","completedAt":null}', '22023');
  perform public.save_lab_note(experiment, 5, edited);
  if public.load_lab_note(experiment)->'note' is distinct from edited
    or public.load_lab_plate(experiment)->>'revision' <> '4' then
    raise exception 'Correction edit altered the Plate';
  end if;
end;
$$;
select 'ok 7 - every correction edit retains the previous note and original completion time';

do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000051';
  corrected jsonb := public.load_lab_note(experiment)->'note';
  done jsonb := pg_temp.status_change(corrected, 'completed', '정정 후 재검토 완료', 'review');
begin
  perform pg_temp.rejected(done, 'PT409', 3);
  perform pg_temp.rejected(done #- '{revisions,-1,reason}', '22023', 4);
  perform pg_temp.rejected(jsonb_set(done, '{revisions,-1,summary}', '"실험 완료"'), '22023', 4);
  perform public.save_lab_note(experiment, 6, done, 4);
  begin
    perform public.save_lab_plate(experiment, 5, pg_temp.plate(experiment));
    raise exception 'Locked Plate update succeeded';
  exception when sqlstate 'PT409' then null;
  end;
  if public.load_lab_note(experiment)->'note' is distinct from done
    or public.load_lab_plate(experiment)#>>'{results,0,value}' <> '0' then
    raise exception 'Re-completion lost note or current Plate result';
  end if;
end;
$$;
select 'ok 8 - reviewed correction re-locks an existing Plate atomically';

set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000052","role":"authenticated"}';
do $$
declare
  experiment constant uuid := '10000000-0000-4000-8000-000000000051';
begin
  if exists (select note_status from public.lab_experiments where id = experiment) then
    raise exception 'Foreign account read a status';
  end if;
  begin
    perform public.save_lab_note(experiment, 7, '{}'::jsonb, 5);
    raise exception 'Foreign account advanced lifecycle';
  exception when insufficient_privilege then null;
  end;
  insert into public.lab_experiments (id, title) values (experiment, 'Other test');
  perform public.save_well_result(experiment, 'B1', 0, 'U', 0);
  if public.load_lab_note(experiment)->>'note_status' is distinct from 'draft' then
    raise exception 'Different account inherited a locked note';
  end if;
end;
$$;
select 'ok 9 - the same experiment id in a second account cannot inherit the first lock';

set local role anon;
do $$
begin
  if has_function_privilege('public.save_lab_note(uuid,bigint,jsonb,bigint)', 'EXECUTE')
    or has_function_privilege('public.load_lab_note(uuid)', 'EXECUTE')
    or has_function_privilege('public.load_lab_plate(uuid)', 'EXECUTE')
    or has_function_privilege('public.save_well_result(uuid,text,double precision,text,bigint)', 'EXECUTE') then
    raise exception 'Anonymous access to account RPCs';
  end if;
end;
$$;
select 'ok 10 - lifecycle RPCs remain restricted to signed-in users';
rollback;
