begin;
select '1..5';
insert into auth.users(id) values ('00000000-0000-4000-8000-000000000091'), ('00000000-0000-4000-8000-000000000092');
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000091"}';
insert into public.lab_experiments(id,title) values ('10000000-0000-4000-8000-000000000091','Test');
do $$
declare
  e constant uuid := '10000000-0000-4000-8000-000000000091';
  a constant uuid := '20000000-0000-4000-8000-000000000091';
  item jsonb := jsonb_build_object('id',a,'fileName','원본.txt','description','sample',
    'digest',encode(sha256('abc'::bytea),'hex'),'byteLength',3,'scope','well','wellLabel','H12',
    'addedAt','2026-12-19T01:00:00Z');
  data jsonb;
begin
  begin
    perform public.save_lab_attachment(e,item,0,false,'YWJk');
    raise exception 'Invalid digest accepted';
  exception when sqlstate '22023' then null; end;
  data := public.save_lab_attachment(e,item,0,false,'YWJj');
  if data#>>'{items,0,fileName}' is distinct from '원본.txt'
     or public.read_lab_attachment(e,a) is distinct from 'YWJj'
     or (select note_revision from public.lab_experiments where id=e) <> 0 then
    raise exception 'Roundtrip failed';
  end if;
  begin
    perform public.save_lab_attachment(e,item,0,false,'YWJj');
    raise exception 'Stale edit accepted';
  exception when sqlstate 'PT409' then null; end;
  begin
    perform public.save_lab_attachment(e,item||'{"fileName":"changed"}',1,false,null);
    raise exception 'Changed original accepted';
  exception when sqlstate '22023' then null; end;
  perform public.save_lab_attachment(e,item||'{"description":"new"}',1,false,null);
  data := public.save_lab_attachment(e,item,2,true,null);
  if data#>>'{items,0,removed}' is distinct from 'true' then raise exception 'Removal failed'; end if;
  begin
    perform public.read_lab_attachment(e,a);
    raise exception 'Removed file available';
  exception when insufficient_privilege then null; end;
  data := public.save_lab_attachment(e,item,3,false,null);
  if data#>>'{items,0,description}' is distinct from 'new'
     or public.read_lab_attachment(e,a) is distinct from 'YWJj' then raise exception 'Restore failed'; end if;
end;
$$;
select 'ok 1 - verified original, independent note, conflict and removal/restore';
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000092"}';
insert into public.lab_experiments(id,title) values ('10000000-0000-4000-8000-000000000091','Same id');
do $$
declare e constant uuid := '10000000-0000-4000-8000-000000000091';
begin
  if public.load_lab_attachments(e)->'items' is distinct from '[]'::jsonb then raise exception 'Cross-account metadata'; end if;
  begin
    perform public.read_lab_attachment(e,'20000000-0000-4000-8000-000000000091');
    raise exception 'Cross-account file';
  exception when insufficient_privilege then null; end;
  begin
    perform 1 from public.lab_attachments;
    raise exception 'Direct access';
  exception when insufficient_privilege then null; end;
end;
$$;
select 'ok 2 - same experiment id never shares metadata or bytes';
reset role;
update public.lab_experiments set note_status='completed' where owner_id='00000000-0000-4000-8000-000000000091';
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000091"}';
do $$
declare e constant uuid := '10000000-0000-4000-8000-000000000091';
begin
  begin
    perform public.save_lab_attachment(e,public.load_lab_attachments(e)#>'{items,0}',4,true,null);
    raise exception 'Locked experiment edited';
  exception when sqlstate 'PT409' then null; end;
  if public.load_lab_attachments(e)->>'readOnly' is distinct from 'true' then raise exception 'Not locked'; end if;
end;
$$;
select 'ok 3 - completion locks attachments';
select case when not has_function_privilege('anon','public.load_lab_attachments(uuid)','execute') then 'ok 4 - no anonymous metadata' else 'not ok 4' end;
select case when not has_function_privilege('anon','public.read_lab_attachment(uuid,uuid)','execute') and not has_function_privilege('anon','public.save_lab_attachment(uuid,jsonb,bigint,boolean,text)','execute') then 'ok 5 - no anonymous file access' else 'not ok 5' end;
rollback;
