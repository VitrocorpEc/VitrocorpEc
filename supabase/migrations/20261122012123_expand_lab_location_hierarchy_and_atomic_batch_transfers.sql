
alter table public.lab_locations
  add column if not exists parent_location_id uuid references public.lab_locations(id) on delete restrict,
  add column if not exists location_code text,
  add column if not exists capacity_units integer,
  add column if not exists capacity_unit text not null default 'positions';

alter table public.lab_locations
  drop constraint if exists lab_locations_capacity_units_check;
alter table public.lab_locations
  add constraint lab_locations_capacity_units_check
  check (capacity_units is null or capacity_units >= 0);

create index if not exists lab_locations_parent_idx
  on public.lab_locations (organization_id, parent_location_id);
create unique index if not exists lab_locations_org_code_unique
  on public.lab_locations (organization_id, lower(location_code))
  where location_code is not null and btrim(location_code) <> '';

create or replace function public.move_batch_location(
  p_batch_id uuid,
  p_to_location_id uuid,
  p_event_date timestamptz,
  p_description text
)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_batch public.lab_production_batches%rowtype;
  v_to_location public.lab_locations%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if p_event_date is null then
    raise exception 'Movement date is required';
  end if;
  if p_description is null or char_length(btrim(p_description)) not between 1 and 1800 then
    raise exception 'A movement description between 1 and 1800 characters is required';
  end if;

  select * into v_batch
  from public.lab_production_batches
  where id = p_batch_id
  for update;

  if not found then
    raise exception 'Batch not found';
  end if;

  if p_to_location_id is not null then
    select * into v_to_location
    from public.lab_locations
    where id = p_to_location_id
      and organization_id = v_batch.organization_id
      and is_active = true;

    if not found then
      raise exception 'Destination location is unavailable';
    end if;
  end if;

  if v_batch.location_id is not distinct from p_to_location_id then
    raise exception 'The batch is already assigned to this location';
  end if;

  update public.lab_production_batches
  set location_id = p_to_location_id, updated_at = now()
  where id = p_batch_id;

  insert into public.lab_batch_events (
    organization_id, batch_id, event_type, event_date,
    from_location_id, to_location_id, description, recorded_by
  ) values (
    v_batch.organization_id, p_batch_id, 'location_change', p_event_date,
    v_batch.location_id, p_to_location_id, btrim(p_description), auth.uid()
  );
end;
$$;

revoke all on function public.move_batch_location(uuid, uuid, timestamptz, text) from public, anon;
grant execute on function public.move_batch_location(uuid, uuid, timestamptz, text) to authenticated;
