-- Run against a disposable local Supabase database as postgres. All data rolls back.
begin;
select '1..4';

insert into auth.users (id) values
  ('00000000-0000-4000-8000-000000000001'),
  ('00000000-0000-4000-8000-000000000002');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}';

insert into public.lab_experiments (id, title)
values ('10000000-0000-4000-8000-000000000001', 'First experiment');

do $$
declare
  experiment_id constant uuid := '10000000-0000-4000-8000-000000000001';
begin
  if public.save_well_result(experiment_id, 'A1', 0, 'OD', 0) <> 1 or
     public.save_well_result(experiment_id, 'B1', -2.5, '', 0) <> 1 or
     public.save_well_result(experiment_id, 'A1', 0.5, 'OD', 1) <> 2 then
    raise exception 'Unexpected revision';
  end if;
  begin
    perform public.save_well_result(experiment_id, 'A1', 9, 'OD', 0);
    raise exception 'Duplicate creation overwrote A1';
  exception when sqlstate 'PT409' then null;
  end;
  begin
    perform public.save_well_result(experiment_id, 'A1', 9, 'OD', 1);
    raise exception 'Stale write overwrote A1';
  exception when sqlstate 'PT409' then null;
  end;
  if not exists (select from public.lab_well_results where well = 'A1' and value = 0.5 and revision = 2)
    or not exists (select from public.lab_well_results where well = 'B1' and value = -2.5 and revision = 1) then
    raise exception 'Saved data lost';
  end if;
  begin
    perform public.save_well_result(experiment_id, 'A13', 1, 'OD', 0);
    raise exception 'Invalid coordinate accepted';
  exception when check_violation then null;
  end;
  begin
    perform public.save_well_result(experiment_id, 'H12', 'NaN', '', 0);
    raise exception 'Invalid measurement accepted';
  exception when check_violation then null;
  end;
end;
$$;
select 'ok 1 - different wells retain independent revisions and stale writes preserve the saved value';

set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}';

do $$
begin
  if exists (select from public.lab_experiments) or exists (select from public.lab_well_results) then
    raise exception 'Another account can read the experiment';
  end if;
  begin
    perform public.save_well_result('10000000-0000-4000-8000-000000000001', 'A1', 1, '', 2);
    raise exception 'Another account can write the experiment';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.lab_experiments (owner_id, title)
    values ('00000000-0000-4000-8000-000000000001', 'Other owner');
    raise exception 'Caller can choose an arbitrary owner';
  exception when insufficient_privilege then null;
  end;
end;
$$;
select 'ok 2 - authenticated accounts have isolated reads and writes';

do $$
begin
  begin
    update public.lab_well_results set value = 100;
    raise exception 'Direct writes can bypass the revision check';
  exception when insufficient_privilege then null;
  end;
end;
$$;
select 'ok 3 - all well edits must use the revision-checked function';

set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
do $$
begin
  begin
    perform 1 from public.lab_experiments;
    raise exception 'Anonymous reads allowed';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.save_well_result('10000000-0000-4000-8000-000000000001', 'A1', 2, '', 2);
    raise exception 'Anonymous writes allowed';
  exception when insufficient_privilege then null;
  end;
end;
$$;
select 'ok 4 - signed-out callers have no data access';
rollback;
