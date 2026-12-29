
create or replace function private.lab_guard_inventory_lot_write()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
declare v_item public.lab_inventory_items%rowtype;
begin
 if auth.uid() is null or not private.lab_has_role(new.organization_id,array['owner','admin','technician']) then
  raise exception 'No tienes permisos para registrar o editar este lote.';
 end if;
 if tg_op='INSERT' then
  if nullif(trim(coalesce(new.lot_code,'')),'') is null or new.received_on is null or new.quantity_received is null or new.quantity_received<=0 then
   raise exception 'Código, fecha y cantidad positiva son obligatorios.';
  end if;
  if new.expires_on is not null and (new.expires_on<new.received_on or new.expires_on<current_date) then
   raise exception 'No se puede ingresar un lote vencido o con caducidad anterior a su recepción.';
  end if;
  if new.unit_cost is not null and new.unit_cost<0 then raise exception 'El costo unitario no puede ser negativo.'; end if;
  select * into v_item from public.lab_inventory_items where organization_id=new.organization_id and id=new.item_id for share;
  if not found or not v_item.is_active then raise exception 'El insumo no existe o está inactivo.'; end if;
  new.quantity_remaining:=0;
  new.status:='available';
  new.updated_at:=now();
  return new;
 else
  if new.organization_id is distinct from old.organization_id or new.item_id is distinct from old.item_id
     or new.quantity_received is distinct from old.quantity_received
     or new.quantity_remaining is distinct from old.quantity_remaining then
   raise exception 'La organización, el insumo y los saldos del lote solo se modifican mediante operaciones contables autorizadas.';
  end if;
  if new.expires_on is not null and new.expires_on<new.received_on then raise exception 'La caducidad no puede ser anterior a la recepción.'; end if;
  if new.unit_cost is not null and new.unit_cost<0 then raise exception 'El costo unitario no puede ser negativo.'; end if;
  if new.status is distinct from old.status then
   if old.status='available' and new.status='quarantined' then null;
   elsif old.status='quarantined' and new.status='available' then
    if old.quantity_remaining<=0 then raise exception 'No se puede liberar un lote agotado.'; end if;
    if old.expires_on is not null and old.expires_on<current_date then raise exception 'No se puede liberar un lote vencido.'; end if;
   else raise exception 'Transición de estado de lote no permitida.'; end if;
  end if;
  new.updated_at:=now();
  return new;
 end if;
end;
$$;
revoke all on function private.lab_guard_inventory_lot_write() from public,anon,authenticated;
drop trigger if exists lab_inventory_lots_guard_write on public.lab_inventory_lots;
create trigger lab_inventory_lots_guard_write before insert or update on public.lab_inventory_lots
for each row execute function private.lab_guard_inventory_lot_write();

create or replace function private.lab_opening_inventory_movement()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
begin
 insert into public.lab_inventory_movements(organization_id,item_id,lot_id,movement_type,quantity,movement_date,reference,reason,recorded_by)
 values(new.organization_id,new.item_id,new.id,'adjustment_in',new.quantity_received,
        (new.received_on::timestamp at time zone 'America/Guayaquil'),
        'Ingreso inicial de lote '||new.lot_code,
        'Ingreso inicial de existencias. Cantidad recibida: '||new.quantity_received::text,
        auth.uid());
 return new;
end;
$$;
revoke all on function private.lab_opening_inventory_movement() from public,anon,authenticated;
drop trigger if exists lab_inventory_lots_opening_movement on public.lab_inventory_lots;
create trigger lab_inventory_lots_opening_movement after insert on public.lab_inventory_lots
for each row execute function private.lab_opening_inventory_movement();

create or replace function private.lab_guard_purchase_order_write()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
begin
 if auth.uid() is null or not private.lab_has_role(new.organization_id,array['owner','admin','technician']) then
  raise exception 'No tienes permisos para gestionar esta orden.';
 end if;
 if tg_op='INSERT' then
  if nullif(trim(coalesce(new.order_code,'')),'') is null or new.ordered_on is null or new.status<>'draft' then
   raise exception 'Una orden nueva debe tener código, fecha y estado borrador.';
  end if;
  if new.expected_on is not null and new.expected_on<new.ordered_on then raise exception 'La fecha esperada no puede ser anterior a la orden.'; end if;
  if not exists(select 1 from public.lab_suppliers s where s.organization_id=new.organization_id and s.id=new.supplier_id and s.is_active) then
   raise exception 'El proveedor no existe o está inactivo.';
  end if;
  new.created_by:=auth.uid();
  return new;
 else
  if new.organization_id is distinct from old.organization_id or new.supplier_id is distinct from old.supplier_id
     or new.order_code is distinct from old.order_code or new.ordered_on is distinct from old.ordered_on
     or new.expected_on is distinct from old.expected_on or new.currency is distinct from old.currency
     or new.notes is distinct from old.notes or new.created_by is distinct from old.created_by then
   raise exception 'Los datos de la orden no se pueden modificar mediante esta transición.';
  end if;
  if new.status is distinct from old.status then
   if old.status<>'draft' or new.status<>'submitted' then raise exception 'Solo se permite enviar una orden que esté en borrador.'; end if;
   if not exists(select 1 from public.lab_purchase_order_lines l where l.organization_id=old.organization_id and l.purchase_order_id=old.id) then
    raise exception 'No se puede enviar una orden sin líneas.';
   end if;
  end if;
  new.updated_at:=now();
  return new;
 end if;
end;
$$;
revoke all on function private.lab_guard_purchase_order_write() from public,anon,authenticated;
drop trigger if exists lab_purchase_orders_guard_write on public.lab_purchase_orders;
create trigger lab_purchase_orders_guard_write before insert or update on public.lab_purchase_orders
for each row execute function private.lab_guard_purchase_order_write();

create or replace function private.lab_guard_purchase_order_line_insert()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
declare v_order public.lab_purchase_orders%rowtype;
begin
 if auth.uid() is null or not private.lab_has_role(new.organization_id,array['owner','admin','technician']) then raise exception 'No tienes permisos para añadir líneas a la orden.'; end if;
 select * into v_order from public.lab_purchase_orders where id=new.purchase_order_id and organization_id=new.organization_id for update;
 if not found or v_order.status<>'draft' then raise exception 'Las líneas solo se pueden añadir a una orden en borrador de la misma organización.'; end if;
 if new.quantity_ordered<=0 or new.quantity_received<>0 or new.unit_cost<0 then raise exception 'Cantidad o costo de línea no válido.'; end if;
 if not exists(select 1 from public.lab_inventory_items i where i.organization_id=new.organization_id and i.id=new.item_id and i.is_active) then raise exception 'El insumo no existe o está inactivo.'; end if;
 if exists(select 1 from public.lab_purchase_order_lines l where l.organization_id=new.organization_id and l.purchase_order_id=new.purchase_order_id and l.item_id=new.item_id) then raise exception 'El insumo ya está en esta orden.'; end if;
 return new;
end;
$$;
revoke all on function private.lab_guard_purchase_order_line_insert() from public,anon,authenticated;
drop trigger if exists lab_purchase_order_lines_guard_insert on public.lab_purchase_order_lines;
create trigger lab_purchase_order_lines_guard_insert before insert on public.lab_purchase_order_lines
for each row execute function private.lab_guard_purchase_order_line_insert();

create policy lab_purchase_orders_delete_draft on public.lab_purchase_orders
for delete to authenticated
using (
 status='draft'
 and private.lab_has_role(organization_id,array['owner','admin','technician'])
 and not exists(select 1 from public.lab_purchase_receipts r where r.organization_id=lab_purchase_orders.organization_id and r.purchase_order_id=lab_purchase_orders.id)
);

grant insert on public.lab_inventory_lots to authenticated;
grant update(status,updated_at,lot_code,supplier,received_on,expires_on,unit_cost,storage_location,notes) on public.lab_inventory_lots to authenticated;
grant insert on public.lab_purchase_orders to authenticated;
grant update(status,updated_at) on public.lab_purchase_orders to authenticated;
grant delete on public.lab_purchase_orders to authenticated;
grant insert on public.lab_purchase_order_lines to authenticated;

create or replace function private.create_lab_inventory_lot(
  p_organization_id uuid,p_item_id uuid,p_lot_code text,p_supplier text,p_received_on date,p_expires_on date,
  p_quantity numeric,p_unit_cost numeric,p_storage_location text,p_notes text
) returns uuid language plpgsql security definer set search_path='' as $$
declare v_item public.lab_inventory_items%rowtype; v_lot_id uuid;
begin
 if auth.uid() is null then raise exception 'Se requiere una sesión autenticada.' using errcode='28000'; end if;
 if not private.lab_has_role(p_organization_id,array['owner','admin','technician']) then raise exception 'No tienes permisos para registrar existencias.'; end if;
 if nullif(trim(coalesce(p_lot_code,'')),'') is null or p_received_on is null or p_quantity is null or p_quantity<=0 then raise exception 'Código, fecha y cantidad positiva son obligatorios.'; end if;
 if p_expires_on is not null and (p_expires_on<p_received_on or p_expires_on<current_date) then raise exception 'No se puede ingresar un lote vencido o con caducidad anterior a su recepción.'; end if;
 if p_unit_cost is not null and p_unit_cost<0 then raise exception 'El costo unitario no puede ser negativo.'; end if;
 select * into v_item from public.lab_inventory_items where organization_id=p_organization_id and id=p_item_id for share;
 if not found or not v_item.is_active then raise exception 'El insumo no existe o está inactivo.'; end if;
 insert into public.lab_inventory_lots(organization_id,item_id,lot_code,supplier,received_on,expires_on,quantity_received,quantity_remaining,unit_cost,storage_location,status,notes)
 values(p_organization_id,p_item_id,trim(p_lot_code),nullif(trim(coalesce(p_supplier,'')),''),p_received_on,p_expires_on,p_quantity,0,p_unit_cost,nullif(trim(coalesce(p_storage_location,'')),''),'available',nullif(trim(coalesce(p_notes,'')),''))
 returning id into v_lot_id;
 return v_lot_id;
end;
$$;

create or replace function private.receive_lab_purchase_order(
 p_organization_id uuid,p_purchase_order_id uuid,p_receipt_code text,p_received_on date,p_lines jsonb,p_notes text default null
) returns uuid language plpgsql security definer set search_path='' as $$
declare
 v_receipt_id uuid; v_supplier_name text; v_order_status text; v_line jsonb;
 v_order_line public.lab_purchase_order_lines%rowtype; v_item public.lab_inventory_items%rowtype;
 v_lot_id uuid; v_qty numeric(14,3); v_lot_code text; v_expires_on date; v_storage_location text;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not private.lab_has_role(p_organization_id,array['owner','admin','technician']) then raise exception 'Insufficient permissions'; end if;
 if p_lines is null or pg_catalog.jsonb_typeof(p_lines)<>'array' or pg_catalog.jsonb_array_length(p_lines)=0 then raise exception 'At least one receipt line is required'; end if;
 if nullif(trim(p_receipt_code),'') is null or p_received_on is null then raise exception 'Receipt code and date are required'; end if;
 select po.status,s.name into v_order_status,v_supplier_name
 from public.lab_purchase_orders po join public.lab_suppliers s on s.organization_id=po.organization_id and s.id=po.supplier_id
 where po.organization_id=p_organization_id and po.id=p_purchase_order_id for update of po;
 if not found then raise exception 'Purchase order not found'; end if;
 if v_order_status not in ('submitted','partially_received') then raise exception 'Only submitted or partially received orders can be received'; end if;
 insert into public.lab_purchase_receipts(organization_id,purchase_order_id,receipt_code,received_on,notes,received_by)
 values(p_organization_id,p_purchase_order_id,trim(p_receipt_code),p_received_on,nullif(trim(coalesce(p_notes,'')),''),auth.uid()) returning id into v_receipt_id;
 for v_line in select value from pg_catalog.jsonb_array_elements(p_lines) loop
  if nullif(v_line->>'purchase_order_line_id','') is null or nullif(v_line->>'quantity_received','') is null or nullif(trim(v_line->>'lot_code'),'') is null then raise exception 'Each line requires purchase_order_line_id, quantity_received and lot_code'; end if;
  v_qty:=(v_line->>'quantity_received')::numeric; v_lot_code:=trim(v_line->>'lot_code');
  v_expires_on:=nullif(v_line->>'expires_on','')::date; v_storage_location:=nullif(trim(v_line->>'storage_location'),'');
  if v_qty<=0 then raise exception 'Received quantity must be positive'; end if;
  if v_expires_on is not null and (v_expires_on<p_received_on or v_expires_on<current_date) then raise exception 'Cannot receive expired inventory'; end if;
  select * into v_order_line from public.lab_purchase_order_lines where organization_id=p_organization_id and id=(v_line->>'purchase_order_line_id')::uuid and purchase_order_id=p_purchase_order_id for update;
  if not found then raise exception 'Purchase order line not found in this order'; end if;
  if v_qty>(v_order_line.quantity_ordered-v_order_line.quantity_received) then raise exception 'Received quantity exceeds pending quantity'; end if;
  select * into v_item from public.lab_inventory_items where organization_id=p_organization_id and id=v_order_line.item_id;
  if not found or not v_item.is_active then raise exception 'Inventory item not found or inactive'; end if;
  insert into public.lab_inventory_lots(organization_id,item_id,lot_code,supplier,received_on,expires_on,quantity_received,quantity_remaining,unit_cost,storage_location,status,notes)
  values(p_organization_id,v_order_line.item_id,v_lot_code,v_supplier_name,p_received_on,v_expires_on,v_qty,0,v_order_line.unit_cost,v_storage_location,'available',pg_catalog.concat_ws(E'\n',nullif(v_line->>'notes',''),'Recepción: '||trim(p_receipt_code)))
  returning id into v_lot_id;
  insert into public.lab_purchase_receipt_lines(organization_id,receipt_id,purchase_order_line_id,quantity_received,lot_code,expires_on,storage_location,notes,inventory_lot_id)
  values(p_organization_id,v_receipt_id,v_order_line.id,v_qty,v_lot_code,v_expires_on,v_storage_location,nullif(v_line->>'notes',''),v_lot_id);
  update public.lab_purchase_order_lines set quantity_received=quantity_received+v_qty,updated_at=now()
  where id=v_order_line.id and organization_id=p_organization_id;
 end loop;
 select case when pg_catalog.bool_and(quantity_received>=quantity_ordered) then 'received'
             when pg_catalog.bool_or(quantity_received>0) then 'partially_received' else 'submitted' end
 into v_order_status from public.lab_purchase_order_lines where organization_id=p_organization_id and purchase_order_id=p_purchase_order_id;
 update public.lab_purchase_orders set status=v_order_status,updated_at=now() where organization_id=p_organization_id and id=p_purchase_order_id;
 return v_receipt_id;
end;
$$;
