
create or replace function public.apply_lab_inventory_movement_to_stock()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_lot public.lab_inventory_lots%rowtype;
  v_delta numeric(14,3);
begin
  select * into v_lot
  from public.lab_inventory_lots
  where id = new.lot_id
  for update;
  if not found then raise exception 'Lote de inventario no encontrado'; end if;
  if not private.lab_has_role(v_lot.organization_id, array['owner','admin','technician']) then
    raise exception 'No tienes permisos para registrar movimientos';
  end if;
  if new.movement_type not in ('consumption','adjustment_in','adjustment_out','waste') or new.quantity <= 0 then
    raise exception 'Movimiento o cantidad no válida';
  end if;
  if new.reason is null or char_length(trim(new.reason)) < 3 then
    raise exception 'El motivo debe tener al menos 3 caracteres';
  end if;
  if v_lot.status = 'quarantined' then raise exception 'No se permiten movimientos de un lote en cuarentena'; end if;
  if v_lot.status = 'expired' or (v_lot.expires_on is not null and v_lot.expires_on < current_date) then
    raise exception 'No se permiten movimientos de un lote vencido';
  end if;

  v_delta := case when new.movement_type = 'adjustment_in' then new.quantity else -new.quantity end;
  update public.lab_inventory_lots
  set quantity_remaining = quantity_remaining + v_delta,
      status = case when quantity_remaining + v_delta = 0 then 'depleted' else 'available' end,
      updated_at = now()
  where id = new.lot_id and quantity_remaining + v_delta >= 0;
  if not found then raise exception 'Stock insuficiente para el movimiento solicitado'; end if;

  new.organization_id := v_lot.organization_id;
  new.item_id := v_lot.item_id;
  new.recorded_by := auth.uid();
  return new;
end;
$$;

drop trigger if exists lab_inventory_movement_stock_trigger on public.lab_inventory_movements;
create trigger lab_inventory_movement_stock_trigger
before insert on public.lab_inventory_movements
for each row execute function public.apply_lab_inventory_movement_to_stock();

create or replace function public.register_lab_inventory_movement(
  p_lot_id uuid,
  p_movement_type text,
  p_quantity numeric,
  p_reason text,
  p_movement_date timestamptz default now(),
  p_reference text default null
) returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_lot public.lab_inventory_lots%rowtype;
  v_movement_id uuid;
begin
  select * into v_lot from public.lab_inventory_lots where id = p_lot_id;
  if not found then raise exception 'Lote de inventario no encontrado'; end if;
  if not private.lab_has_role(v_lot.organization_id, array['owner','admin','technician']) then
    raise exception 'No tienes permisos para registrar movimientos';
  end if;
  insert into public.lab_inventory_movements
    (organization_id,item_id,lot_id,movement_type,quantity,movement_date,reference,reason,recorded_by)
  values
    (v_lot.organization_id,v_lot.item_id,p_lot_id,p_movement_type,p_quantity,
     coalesce(p_movement_date,now()),nullif(trim(p_reference),''),trim(p_reason),auth.uid())
  returning id into v_movement_id;
  return v_movement_id;
end;
$$;

revoke all on function public.register_lab_inventory_movement(uuid,text,numeric,text,timestamptz,text) from public, anon;
grant execute on function public.register_lab_inventory_movement(uuid,text,numeric,text,timestamptz,text) to authenticated;
