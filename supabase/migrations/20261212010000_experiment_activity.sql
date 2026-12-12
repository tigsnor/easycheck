-- Only the server knows when a write succeeded. Leave unknown historic save
-- times null so the list can use the creation date and label it accordingly.
alter table public.lab_experiments
  add column if not exists updated_at timestamptz;

-- The note, Plate and legacy single-well RPCs already advance a revision
-- on the owning experiment row. Stamp that same write inside its transaction.
create or replace function public.stamp_lab_experiment_activity()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  new.updated_at := clock_timestamp();
  return new;
end;
$$;

revoke all on function public.stamp_lab_experiment_activity()
  from public, anon, authenticated;

create or replace trigger stamp_lab_experiment_activity
  before update of note_revision, plate_revision on public.lab_experiments
  for each row
  when (old.note_revision is distinct from new.note_revision
     or old.plate_revision is distinct from new.plate_revision)
  execute function public.stamp_lab_experiment_activity();

notify pgrst, 'reload schema';
