-- Small originals and metadata commit together. Neither the note nor the
-- attachment list carries file contents. No public bucket or signed links.
begin;
create table if not exists public.lab_attachments (
  owner_id uuid not null,
  experiment_id uuid not null,
  id uuid not null,
  metadata jsonb not null,
  original bytea not null check (octet_length(original) between 1 and 10485760),
  revision bigint not null default 1 check (revision > 0),
  removed boolean not null default false,
  primary key (owner_id, experiment_id, id),
  foreign key (owner_id, experiment_id) references public.lab_experiments(owner_id,id) on delete cascade
);
alter table public.lab_attachments enable row level security;
revoke all on public.lab_attachments from public, anon, authenticated;

create or replace function public.load_lab_attachments(p_experiment_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  caller uuid := auth.uid();
  snapshot jsonb;
begin
  select jsonb_build_object(
    'readOnly', e.note_status in ('completed','archived'),
    'items', coalesce((select jsonb_agg(a.metadata ||
        jsonb_build_object('revision',a.revision,'removed',a.removed)
        order by a.metadata->>'addedAt' desc,a.id)
      from public.lab_attachments a where a.owner_id=caller and a.experiment_id=e.id), '[]'::jsonb))
    into snapshot from public.lab_experiments e
    where e.owner_id=caller and e.id=p_experiment_id;
  if not found then raise insufficient_privilege; end if;
  return snapshot;
end;
$$;

create or replace function public.read_lab_attachment(p_experiment_id uuid,p_id uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare encoded text;
begin
  select replace(encode(original,'base64'), E'\n', '') into encoded from public.lab_attachments
    where owner_id=auth.uid() and experiment_id=p_experiment_id and id=p_id and not removed;
  if not found then raise insufficient_privilege; end if;
  return encoded;
end;
$$;

create or replace function public.save_lab_attachment(
  p_experiment_id uuid, p_item jsonb, p_expected_revision bigint, p_removed boolean, p_content text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  caller uuid := auth.uid();
  status text;
  item_id uuid;
  prior jsonb;
  was_removed boolean;
  version bigint;
  bytes bytea;
  item jsonb;
begin
  -- Serialize against lifecycle changes before accepting any attachment edit.
  select note_status into status from public.lab_experiments
    where owner_id=caller and id=p_experiment_id for update;
  if not found then raise insufficient_privilege; end if;
  if status in ('completed','archived') then
    raise exception 'locked' using errcode='PT409';
  end if;
  if p_removed is null or p_item is null or octet_length(p_item::text)>32768
     or (p_item->>'id') is null or not pg_input_is_valid(p_item->>'id','uuid') then
    raise exception 'invalid attachment' using errcode='22023';
  end if;
  item_id := (p_item->>'id')::uuid;
  select metadata,revision,removed into prior,version,was_removed from public.lab_attachments
    where owner_id=caller and experiment_id=p_experiment_id and id=item_id;
  if coalesce(version,0) is distinct from p_expected_revision then
    raise exception 'stale attachment' using errcode='PT409';
  end if;
  if prior is not null and p_removed<>was_removed then
    -- A remove or restore operation cannot edit the metadata as a side effect.
    item := prior;
  else
    item := p_item - 'revision' - 'removed';
    if jsonb_typeof(item->'fileName') is distinct from 'string'
      or char_length(btrim(item->>'fileName')) not between 1 and 255
      or item->>'fileName' in ('.','..') or item->>'fileName' ~ '[[:cntrl:]/\\]'
      or item->>'id' is distinct from item_id::text
      or jsonb_typeof(item->'description') is distinct from 'string'
      or char_length(item->>'description')>4000
      or coalesce(item->>'scope','') not in ('experiment','plate','well')
      or (case when item->>'scope'='well' then coalesce(item->>'wellLabel','') !~ '^[A-H]([1-9]|1[0-2])$'
               else item->>'wellLabel' is not null end)
      or not coalesce(pg_input_is_valid(item->>'addedAt','timestamptz'),false)
      or item->>'addedAt' !~ '^\d{4}-\d{2}-\d{2}T.*Z$'
      or (item->>'observedAt' is not null and (not pg_input_is_valid(item->>'observedAt','timestamptz')
          or item->>'observedAt' !~ '^\d{4}-\d{2}-\d{2}T.*Z$'))
      or item - array['id','fileName','addedAt','observedAt','byteLength','scope','wellLabel','digest','description'] <> '{}'::jsonb then
      raise exception 'invalid metadata' using errcode='22023';
    end if;
  end if;
  if prior is null then
    if p_removed or p_content is null or length(p_content)>13981016 then
      raise exception 'invalid size' using errcode='22023';
    end if;
    bytes := decode(p_content,'base64');
    if octet_length(bytes) not between 1 and 10485760
       or item->'byteLength' is distinct from to_jsonb(octet_length(bytes))
       or item->>'digest' is distinct from encode(sha256(bytes),'hex') then
      raise exception 'invalid content' using errcode='22023';
    end if;
    -- The quota includes the recycle bin and concurrent uploads in other experiments.
    perform pg_advisory_xact_lock(hashtextextended(caller::text, 91));
    if (select coalesce(sum(octet_length(original)),0)+octet_length(bytes)>52428800
          or count(*)>=500 from public.lab_attachments where owner_id=caller) then
      raise exception 'attachment quota' using errcode='PT413';
    end if;
    insert into public.lab_attachments(owner_id,experiment_id,id,metadata,original)
      values(caller,p_experiment_id,item_id,item,bytes);
  else
    if p_content is not null or (was_removed and p_removed)
       or item - array['description','scope','wellLabel','observedAt']
         is distinct from prior - array['description','scope','wellLabel','observedAt'] then
      raise exception 'original is immutable' using errcode='22023';
    end if;
    update public.lab_attachments set metadata=item,revision=version+1,removed=p_removed
      where owner_id=caller and experiment_id=p_experiment_id and id=item_id;
  end if;
  update public.lab_experiments set updated_at=clock_timestamp() where owner_id=caller and id=p_experiment_id;
  return public.load_lab_attachments(p_experiment_id);
end;
$$;

revoke all on function public.load_lab_attachments(uuid), public.read_lab_attachment(uuid,uuid),
  public.save_lab_attachment(uuid,jsonb,bigint,boolean,text) from public,anon,authenticated;
grant execute on function public.load_lab_attachments(uuid), public.read_lab_attachment(uuid,uuid),
  public.save_lab_attachment(uuid,jsonb,bigint,boolean,text) to authenticated;
notify pgrst, 'reload schema';
commit;
