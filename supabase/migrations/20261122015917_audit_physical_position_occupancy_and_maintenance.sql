create unique index if not exists lab_location_positions_org_id_id_key on public.lab_location_positions(organization_id,id);
create table public.lab_location_position_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  location_id uuid not null,
  position_id uuid not null,
  batch_id uuid,
  event_type text not null check (event_type in ('created','assigned','released','status_changed')),
  previous_status text,
  new_status text,
  description text not null check (length(btrim(description)) between 1 and 1000),
  recorded_by uuid not null default auth.uid(),
  event_date timestamptz not null default now(),
  constraint lab_position_events_position_org_fkey foreign key (organization_id,position_id) references public.lab_location_positions(organization_id,id) on delete restrict,
  constraint lab_position_events_location_org_fkey foreign key (organization_id,location_id) references public.lab_locations(organization_id,id) on delete restrict,
  constraint lab_position_events_batch_org_fkey foreign key (organization_id,batch_id) references public.lab_production_batches(organization_id,id) on delete restrict
);
create index lab_position_events_org_date_idx on public.lab_location_position_events(organization_id,event_date desc);
create index lab_position_events_position_date_idx on public.lab_location_position_events(position_id,event_date desc);
create index lab_position_events_batch_idx on public.lab_location_position_events(batch_id) where batch_id is not null;
create unique index lab_location_positions_one_position_per_batch_idx on public.lab_location_positions(batch_id) where batch_id is not null;
alter table public.lab_location_position_events enable row level security;
grant select on public.lab_location_position_events to authenticated;
create policy lab_location_position_events_select on public.lab_location_position_events
for select to authenticated using (private.lab_has_role(organization_id,array['owner','admin','technician','viewer']));
create or replace function public.log_lab_location_position_event()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_type text; v_batch_id uuid; v_description text;
begin
  if tg_op='INSERT' then
    v_type := 'created'; v_batch_id := new.batch_id;
    v_description := 'Se registró la posición física ' || new.position_code || '.';
    insert into public.lab_location_position_events(organization_id,location_id,position_id,batch_id,event_type,previous_status,new_status,description,recorded_by)
    values(new.organization_id,new.location_id,new.id,v_batch_id,v_type,null,new.status,v_description,(select auth.uid()));
    return new;
  end if;
  if old.batch_id is distinct from new.batch_id then
    if new.batch_id is not null then
      v_type := 'assigned'; v_batch_id := new.batch_id;
      v_description := 'Se asignó el lote a la posición ' || new.position_code || '.';
    else
      v_type := 'released'; v_batch_id := old.batch_id;
      v_description := 'Se liberó la posición ' || new.position_code || '.';
    end if;
    insert into public.lab_location_position_events(organization_id,location_id,position_id,batch_id,event_type,previous_status,new_status,description,recorded_by)
    values(new.organization_id,new.location_id,new.id,v_batch_id,v_type,old.status,new.status,v_description,(select auth.uid()));
  elsif old.status is distinct from new.status then
    v_type := 'status_changed';
    v_description := 'Estado de la posición ' || new.position_code || ': ' || old.status || ' → ' || new.status || '.';
    insert into public.lab_location_position_events(organization_id,location_id,position_id,event_type,previous_status,new_status,description,recorded_by)
    values(new.organization_id,new.location_id,new.id,v_type,old.status,new.status,v_description,(select auth.uid()));
  end if;
  return new;
end; $$;
revoke all on function public.log_lab_location_position_event() from public,anon,authenticated;
create trigger lab_location_position_audit_trigger after insert or update of batch_id,status on public.lab_location_positions
for each row execute function public.log_lab_location_position_event();
create or replace function public.assign_batch_to_position(p_position_id uuid,p_batch_id uuid)
returns void language plpgsql security invoker set search_path='' as $$
declare v_position public.lab_location_positions%rowtype; v_batch public.lab_production_batches%rowtype; v_existing_position text;
begin
  if (select auth.uid()) is null then raise exception 'Se requiere una sesión autenticada.'; end if;
  select * into v_position from public.lab_location_positions where id=p_position_id for update;
  if not found then raise exception 'La posición no existe.'; end if;
  if not private.lab_has_role(v_position.organization_id,array['owner','admin','technician']) then raise exception 'No tienes permisos para asignar material a esta posición.'; end if;
  select * into v_batch from public.lab_production_batches where id=p_batch_id and organization_id=v_position.organization_id for update;
  if not found then raise exception 'El lote no existe en esta organización.'; end if;
  if v_position.status='out_of_service' then raise exception 'La posición está fuera de servicio.'; end if;
  if v_position.batch_id is not null then raise exception 'La posición ya está ocupada.'; end if;
  select p.position_code into v_existing_position from public.lab_location_positions p where p.batch_id=p_batch_id and p.organization_id=v_position.organization_id limit 1;
  if v_existing_position is not null then raise exception 'Este lote ya está asignado a la posición %.',v_existing_position; end if;
  update public.lab_location_positions set batch_id=p_batch_id,status='occupied',updated_at=now() where id=p_position_id;
  update public.lab_production_batches set location_id=v_position.location_id,updated_at=now() where id=p_batch_id;
  insert into public.lab_batch_events(organization_id,batch_id,event_type,event_date,from_location_id,to_location_id,description,recorded_by)
  values(v_batch.organization_id,v_batch.id,'location_change',now(),v_batch.location_id,v_position.location_id,'Asignación física a la posición '||v_position.position_code||'.',(select auth.uid()));
end; $$;
create or replace function public.release_batch_position(p_position_id uuid)
returns void language plpgsql security invoker set search_path='' as $$
declare v_position public.lab_location_positions%rowtype;
begin
  if (select auth.uid()) is null then raise exception 'Se requiere una sesión autenticada.'; end if;
  select * into v_position from public.lab_location_positions where id=p_position_id for update;
  if not found then raise exception 'La posición no existe.'; end if;
  if not private.lab_has_role(v_position.organization_id,array['owner','admin','technician']) then raise exception 'No tienes permisos para liberar esta posición.'; end if;
  if v_position.batch_id is null then raise exception 'La posición ya está disponible.'; end if;
  update public.lab_location_positions set batch_id=null,status='available',updated_at=now() where id=p_position_id;
end; $$;
create or replace function public.set_lab_position_status(p_position_id uuid,p_status text)
returns void language plpgsql security invoker set search_path='' as $$
declare v_position public.lab_location_positions%rowtype;
begin
  if (select auth.uid()) is null then raise exception 'Se requiere una sesión autenticada.'; end if;
  if p_status not in ('available','out_of_service') then raise exception 'Estado no permitido.'; end if;
  select * into v_position from public.lab_location_positions where id=p_position_id for update;
  if not found then raise exception 'La posición no existe.'; end if;
  if not private.lab_has_role(v_position.organization_id,array['owner','admin','technician']) then raise exception 'No tienes permisos para cambiar el estado.'; end if;
  if v_position.batch_id is not null then raise exception 'Libera el lote antes de cambiar el estado de la posición.'; end if;
  update public.lab_location_positions set status=p_status,updated_at=now() where id=p_position_id and status is distinct from p_status;
end; $$;
revoke all on function public.assign_batch_to_position(uuid,uuid) from public,anon;
revoke all on function public.release_batch_position(uuid) from public,anon;
revoke all on function public.set_lab_position_status(uuid,text) from public,anon;
grant execute on function public.assign_batch_to_position(uuid,uuid) to authenticated;
grant execute on function public.release_batch_position(uuid) to authenticated;
grant execute on function public.set_lab_position_status(uuid,text) to authenticated;