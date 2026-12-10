-- Each account owns its pilot experiments. Different wells have independent revisions.
create table public.lab_experiments (
  owner_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id uuid not null default gen_random_uuid(),
  title text not null check (char_length(title) between 1 and 200 and btrim(title) <> ''),
  created_at timestamptz not null default now(),
  primary key (owner_id, id)
);

create index lab_experiments_owner_created_idx
  on public.lab_experiments (owner_id, created_at desc);

create table public.lab_well_results (
  owner_id uuid not null,
  experiment_id uuid not null,
  well text not null check (well ~ '^[A-H]([1-9]|1[0-2])$'),
  value double precision not null check (value not in ('NaN', 'Infinity', '-Infinity')),
  unit text not null check (char_length(unit) <= 64),
  revision bigint not null check (revision > 0),
  primary key (owner_id, experiment_id, well),
  foreign key (owner_id, experiment_id)
    references public.lab_experiments (owner_id, id) on delete cascade
);

alter table public.lab_experiments enable row level security;
alter table public.lab_well_results enable row level security;

create policy read_own_experiments on public.lab_experiments
  for select to authenticated using (owner_id = (select auth.uid()));
create policy create_own_experiments on public.lab_experiments
  for insert to authenticated with check (owner_id = (select auth.uid()));
create policy read_own_wells on public.lab_well_results
  for select to authenticated using (owner_id = (select auth.uid()));

revoke all on public.lab_experiments, public.lab_well_results from public, anon, authenticated;
grant select on public.lab_experiments, public.lab_well_results to authenticated;
grant insert (id, title) on public.lab_experiments to authenticated;

-- Writes go through this function so every caller uses the last observed revision.
create function public.save_well_result(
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
begin
  if caller_id is null then
    raise exception '로그인이 필요합니다.' using errcode = '42501';
  end if;
  if p_expected_revision is null or p_expected_revision < 0 then
    raise exception '유효하지 않은 측정값 버전입니다.' using errcode = '22023';
  end if;
  if not exists (
    select from public.lab_experiments where owner_id = caller_id and id = p_experiment_id
  ) then
    raise exception '이 실험에 접근할 수 없습니다.' using errcode = '42501';
  end if;

  if p_expected_revision = 0 then
    insert into public.lab_well_results (owner_id, experiment_id, well, value, unit, revision)
    values (caller_id, p_experiment_id, p_well, p_value, p_unit, 1)
    on conflict (owner_id, experiment_id, well) do nothing
    returning revision into saved_revision;
  else
    update public.lab_well_results
      set value = p_value, unit = p_unit, revision = revision + 1
      where owner_id = caller_id and experiment_id = p_experiment_id
        and well = p_well and revision = p_expected_revision
      returning revision into saved_revision;
  end if;

  if saved_revision is null then
    -- The stale revision requires a client review. PT409 returns HTTP 409
    -- without treating the same request as a retryable transaction failure.
    raise exception '이 well이 다른 기기에서 변경되었습니다. 최신 기록을 확인하세요.'
      using errcode = 'PT409';
  end if;
  return saved_revision;
end;
$$;

revoke all on function public.save_well_result(uuid, text, double precision, text, bigint)
  from public, anon, authenticated;
grant execute on function public.save_well_result(uuid, text, double precision, text, bigint)
  to authenticated;
