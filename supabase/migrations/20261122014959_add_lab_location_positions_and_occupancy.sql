create table public.lab_location_positions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  location_id uuid not null references public.lab_locations(id) on delete restrict,
  position_code text not null,
  label text,
  status text not null default 'available' check (status in ('available','occupied','out_of_service')),
  batch_id uuid references public.lab_production_batches(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint lab_location_positions_org_location_code_key unique (organization_id, location_id, position_code),
  constraint lab_location_positions_batch_status_check check (
    (batch_id is null and status <> 'occupied') or (batch_id is not null and status = 'occupied')
  )
);
create index lab_location_positions_location_idx on public.lab_location_positions(organization_id, location_id);
create index lab_location_positions_batch_idx on public.lab_location_positions(batch_id) where batch_id is not null;
alter table public.lab_location_positions enable row level security;
grant select, insert, update, delete on public.lab_location_positions to authenticated;
create policy lab_location_positions_select on public.lab_location_positions
for select to authenticated using (private.lab_has_role(organization_id, array['owner','admin','technician','viewer']));
create policy lab_location_positions_insert on public.lab_location_positions
for insert to authenticated with check (private.lab_has_role(organization_id, array['owner','admin']));
create policy lab_location_positions_update on public.lab_location_positions
for update to authenticated using (private.lab_has_role(organization_id, array['owner','admin']))
with check (private.lab_has_role(organization_id, array['owner','admin']));
create policy lab_location_positions_delete on public.lab_location_positions
for delete to authenticated using (private.lab_has_role(organization_id, array['owner','admin']));
create or replace function public.assign_batch_to_position(p_position_id uuid, p_batch_id uuid)
returns void language plpgsql security invoker set search_path = '' as $$
declare
  v_position public.lab_location_positions%rowtype;
  v_batch public.lab_production_batches%rowtype;
begin
  if (select auth.uid()) is null then raise exception 'Se requiere una sesión autenticada.'; end if;
  select * into v_position from public.lab_location_positions where id=p_position_id for update;
  if not found then raise exception 'La posición no existe.'; end if;
  if not private.lab_has_role(v_position.organization_id, array['owner','admin','technician']) then
    raise exception 'No tienes permisos para asignar material a esta posición.';
  end if;
  select * into v_batch from public.lab_production_batches where id=p_batch_id and organization_id=v_position.organization_id for update;
  if not found then raise exception 'El lote no existe en esta organización.'; end if;
  if v_position.status='out_of_service' then raise exception 'La posición está fuera de servicio.'; end if;
  if v_position.batch_id is not null then raise exception 'La posición ya está ocupada.'; end if;
  update public.lab_location_positions set batch_id=p_batch_id,status='occupied',updated_at=now() where id=p_position_id;
  update public.lab_production_batches set location_id=v_position.location_id,updated_at=now() where id=p_batch_id;
end; $$;
create or replace function public.release_batch_position(p_position_id uuid)
returns void language plpgsql security invoker set search_path = '' as $$
declare v_position public.lab_location_positions%rowtype;
begin
  if (select auth.uid()) is null then raise exception 'Se requiere una sesión autenticada.'; end if;
  select * into v_position from public.lab_location_positions where id=p_position_id for update;
  if not found then raise exception 'La posición no existe.'; end if;
  if not private.lab_has_role(v_position.organization_id, array['owner','admin','technician']) then
    raise exception 'No tienes permisos para liberar esta posición.';
  end if;
  update public.lab_location_positions set batch_id=null,status='available',updated_at=now() where id=p_position_id;
end; $$;
revoke all on function public.assign_batch_to_position(uuid,uuid) from public, anon;
revoke all on function public.release_batch_position(uuid) from public, anon;
grant execute on function public.assign_batch_to_position(uuid,uuid) to authenticated;
grant execute on function public.release_batch_position(uuid) to authenticated;