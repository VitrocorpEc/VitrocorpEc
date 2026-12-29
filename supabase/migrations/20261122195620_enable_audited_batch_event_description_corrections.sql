
create table public.lab_batch_event_corrections (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  batch_event_id uuid not null references public.lab_batch_events(id) on delete restrict,
  previous_description text not null,
  corrected_description text not null,
  corrected_by uuid not null references auth.users(id),
  corrected_at timestamptz not null default now()
);

create index lab_batch_event_corrections_event_idx
  on public.lab_batch_event_corrections (organization_id, batch_event_id, corrected_at desc);

alter table public.lab_batch_event_corrections enable row level security;

revoke all on table public.lab_batch_event_corrections from public, anon, authenticated;
grant select on table public.lab_batch_event_corrections to authenticated;

create policy lab_batch_event_corrections_select
  on public.lab_batch_event_corrections
  for select to authenticated
  using (private.lab_has_role(organization_id, ARRAY['owner','admin','technician','viewer']));

grant update (description) on public.lab_batch_events to authenticated;

create policy lab_batch_events_update_description
  on public.lab_batch_events
  for update to authenticated
  using (private.lab_has_role(organization_id, ARRAY['owner','admin']))
  with check (private.lab_has_role(organization_id, ARRAY['owner','admin']));

create or replace function private.lab_audit_batch_event_description_update()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
begin
  if (to_jsonb(new) - 'description') is distinct from (to_jsonb(old) - 'description') then
    raise exception 'Solo se permite corregir la descripción del movimiento; los demás campos son inmutables.';
  end if;

  if new.description is distinct from old.description then
    insert into public.lab_batch_event_corrections (
      organization_id,
      batch_event_id,
      previous_description,
      corrected_description,
      corrected_by
    ) values (
      new.organization_id,
      new.id,
      old.description,
      new.description,
      auth.uid()
    );
  end if;

  return new;
end;
$$;

revoke all on function private.lab_audit_batch_event_description_update() from public, anon, authenticated;

create trigger lab_batch_events_description_audit
  before update on public.lab_batch_events
  for each row execute function private.lab_audit_batch_event_description_update();
