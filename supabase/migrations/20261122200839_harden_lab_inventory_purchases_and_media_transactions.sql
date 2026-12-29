
create or replace function public.create_lab_inventory_lot(
  p_organization_id uuid, p_item_id uuid, p_lot_code text, p_supplier text,
  p_received_on date, p_expires_on date, p_quantity numeric, p_unit_cost numeric,
  p_storage_location text, p_notes text
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item public.lab_inventory_items%rowtype;
  v_lot_id uuid;
begin
  if auth.uid() is null then raise exception 'Se requiere una sesión autenticada.' using errcode='28000'; end if;
  if not private.lab_has_role(p_organization_id, array['owner','admin','technician']) then
    raise exception 'No tienes permisos para registrar existencias.';
  end if;
  if nullif(trim(coalesce(p_lot_code,'')),'') is null then raise exception 'El código de lote es obligatorio.'; end if;
  if p_received_on is null or p_quantity is null or p_quantity <= 0 then raise exception 'Fecha y cantidad recibida son obligatorias; la cantidad debe ser positiva.'; end if;
  if p_expires_on is not null and p_expires_on < p_received_on then raise exception 'La caducidad no puede ser anterior a la fecha de ingreso.'; end if;
  if p_unit_cost is not null and p_unit_cost < 0 then raise exception 'El costo unitario no puede ser negativo.'; end if;
  select * into v_item from public.lab_inventory_items
   where organization_id=p_organization_id and id=p_item_id for share;
  if not found or not v_item.is_active then raise exception 'El insumo no existe o está inactivo.'; end if;

  insert into public.lab_inventory_lots(
    organization_id,item_id,lot_code,supplier,received_on,expires_on,
    quantity_received,quantity_remaining,unit_cost,storage_location,status,notes
  ) values (
    p_organization_id,p_item_id,trim(p_lot_code),nullif(trim(coalesce(p_supplier,'')),''),
    p_received_on,p_expires_on,p_quantity,0,p_unit_cost,
    nullif(trim(coalesce(p_storage_location,'')),''),'available',
    nullif(trim(coalesce(p_notes,'')),'')
  ) returning id into v_lot_id;

  insert into public.lab_inventory_movements(
    organization_id,item_id,lot_id,movement_type,quantity,movement_date,reference,reason,recorded_by
  ) values (
    p_organization_id,p_item_id,v_lot_id,'adjustment_in',p_quantity,
    (p_received_on::timestamp at time zone 'America/Guayaquil'),
    'Ingreso inicial de lote '||trim(p_lot_code),
    'Registro inicial de existencias. Cantidad recibida: '||p_quantity::text,
    auth.uid()
  );
  return v_lot_id;
end;
$$;

create or replace function public.set_lab_inventory_lot_status(p_lot_id uuid,p_status text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare v_lot public.lab_inventory_lots%rowtype;
begin
  if auth.uid() is null then raise exception 'Se requiere una sesión autenticada.' using errcode='28000'; end if;
  if p_status not in ('available','quarantined') then raise exception 'Estado solicitado no permitido.'; end if;
  select * into v_lot from public.lab_inventory_lots where id=p_lot_id for update;
  if not found then raise exception 'Lote de inventario no encontrado.'; end if;
  if not private.lab_has_role(v_lot.organization_id,array['owner','admin','technician']) then
    raise exception 'No tienes permisos para cambiar el estado del lote.';
  end if;
  if p_status='quarantined' then
    if v_lot.status <> 'available' then raise exception 'Solo se pueden poner en cuarentena lotes disponibles.'; end if;
  else
    if v_lot.status <> 'quarantined' then raise exception 'Solo se pueden liberar lotes en cuarentena.'; end if;
    if v_lot.quantity_remaining <= 0 then raise exception 'No se puede liberar un lote agotado.'; end if;
    if v_lot.expires_on is not null and v_lot.expires_on < current_date then raise exception 'No se puede liberar un lote vencido.'; end if;
  end if;
  update public.lab_inventory_lots set status=p_status,updated_at=now() where id=p_lot_id;
  return p_lot_id;
end;
$$;

create or replace function public.create_lab_purchase_order(
  p_organization_id uuid,p_supplier_id uuid,p_order_code text,p_ordered_on date,
  p_expected_on date,p_notes text,p_lines jsonb
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order_id uuid;
  v_line jsonb;
  v_item_id uuid;
  v_qty numeric;
  v_cost numeric;
  v_seen uuid[] := array[]::uuid[];
begin
  if auth.uid() is null then raise exception 'Se requiere una sesión autenticada.' using errcode='28000'; end if;
  if not private.lab_has_role(p_organization_id,array['owner','admin','technician']) then raise exception 'No tienes permisos para crear órdenes de compra.'; end if;
  if nullif(trim(coalesce(p_order_code,'')),'') is null or p_ordered_on is null then raise exception 'Código y fecha de la orden son obligatorios.'; end if;
  if p_expected_on is not null and p_expected_on < p_ordered_on then raise exception 'La fecha esperada no puede ser anterior a la fecha de orden.'; end if;
  if p_lines is null or jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'La orden debe contener al menos un insumo.'; end if;
  if not exists(select 1 from public.lab_suppliers s where s.organization_id=p_organization_id and s.id=p_supplier_id and s.is_active) then
    raise exception 'El proveedor no existe o está inactivo.';
  end if;

  insert into public.lab_purchase_orders(organization_id,supplier_id,order_code,ordered_on,expected_on,status,notes,created_by)
  values(p_organization_id,p_supplier_id,trim(p_order_code),p_ordered_on,p_expected_on,'draft',nullif(trim(coalesce(p_notes,'')),''),auth.uid())
  returning id into v_order_id;

  for v_line in select value from pg_catalog.jsonb_array_elements(p_lines) loop
    v_item_id := nullif(v_line->>'item_id','')::uuid;
    v_qty := nullif(v_line->>'quantity_ordered','')::numeric;
    v_cost := coalesce(nullif(v_line->>'unit_cost','')::numeric,0);
    if v_item_id is null or v_qty is null or v_qty<=0 or v_cost<0 then raise exception 'Cada línea requiere insumo, cantidad positiva y costo no negativo.'; end if;
    if v_item_id=any(v_seen) then raise exception 'No se permite repetir un insumo en la misma orden.'; end if;
    v_seen := array_append(v_seen,v_item_id);
    if not exists(select 1 from public.lab_inventory_items i where i.organization_id=p_organization_id and i.id=v_item_id and i.is_active) then
      raise exception 'Uno de los insumos no existe o está inactivo.';
    end if;
    insert into public.lab_purchase_order_lines(organization_id,purchase_order_id,item_id,quantity_ordered,unit_cost)
    values(p_organization_id,v_order_id,v_item_id,v_qty,v_cost);
  end loop;
  return v_order_id;
end;
$$;

create or replace function public.receive_lab_purchase_order(
  p_organization_id uuid,p_purchase_order_id uuid,p_receipt_code text,p_received_on date,
  p_lines jsonb,p_notes text default null
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_receipt_id uuid;
  v_supplier_name text;
  v_order_status text;
  v_line jsonb;
  v_order_line public.lab_purchase_order_lines%rowtype;
  v_item public.lab_inventory_items%rowtype;
  v_lot_id uuid;
  v_qty numeric(14,3);
  v_lot_code text;
  v_expires_on date;
  v_storage_location text;
begin
  if auth.uid() is null then raise exception 'Se requiere una sesión autenticada.' using errcode='28000'; end if;
  if not private.lab_has_role(p_organization_id,array['owner','admin','technician']) then raise exception 'No tienes permisos para recibir compras.'; end if;
  if p_lines is null or jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'La recepción requiere al menos una línea.'; end if;
  if nullif(trim(coalesce(p_receipt_code,'')),'') is null or p_received_on is null then raise exception 'Código y fecha de recepción son obligatorios.'; end if;

  select po.status,s.name into v_order_status,v_supplier_name
  from public.lab_purchase_orders po
  join public.lab_suppliers s on s.organization_id=po.organization_id and s.id=po.supplier_id
  where po.organization_id=p_organization_id and po.id=p_purchase_order_id
  for update of po;
  if not found then raise exception 'Orden de compra no encontrada.'; end if;
  if v_order_status not in ('submitted','partially_received') then raise exception 'Solo se reciben órdenes enviadas o parcialmente recibidas.'; end if;

  insert into public.lab_purchase_receipts(organization_id,purchase_order_id,receipt_code,received_on,notes,received_by)
  values(p_organization_id,p_purchase_order_id,trim(p_receipt_code),p_received_on,nullif(trim(coalesce(p_notes,'')),''),auth.uid())
  returning id into v_receipt_id;

  for v_line in select value from pg_catalog.jsonb_array_elements(p_lines) loop
    if nullif(v_line->>'purchase_order_line_id','') is null or nullif(v_line->>'quantity_received','') is null or nullif(trim(v_line->>'lot_code'),'') is null then
      raise exception 'Cada línea requiere referencia, cantidad y código de lote.';
    end if;
    v_qty := (v_line->>'quantity_received')::numeric;
    v_lot_code := trim(v_line->>'lot_code');
    v_expires_on := nullif(v_line->>'expires_on','')::date;
    v_storage_location := nullif(trim(v_line->>'storage_location'),'');
    if v_qty<=0 then raise exception 'La cantidad recibida debe ser positiva.'; end if;
    if v_expires_on is not null and v_expires_on<p_received_on then raise exception 'La caducidad no puede ser anterior a la recepción.'; end if;

    select * into v_order_line from public.lab_purchase_order_lines
    where organization_id=p_organization_id and id=(v_line->>'purchase_order_line_id')::uuid and purchase_order_id=p_purchase_order_id
    for update;
    if not found then raise exception 'La línea no pertenece a esta orden.'; end if;
    if v_qty>(v_order_line.quantity_ordered-v_order_line.quantity_received) then raise exception 'La cantidad supera el saldo pendiente de la línea %.',v_order_line.id; end if;

    select * into v_item from public.lab_inventory_items where organization_id=p_organization_id and id=v_order_line.item_id;
    if not found or not v_item.is_active then raise exception 'El insumo de la línea no existe o está inactivo.'; end if;

    insert into public.lab_inventory_lots(
      organization_id,item_id,lot_code,supplier,received_on,expires_on,quantity_received,quantity_remaining,
      unit_cost,storage_location,status,notes
    ) values(
      p_organization_id,v_order_line.item_id,v_lot_code,v_supplier_name,p_received_on,v_expires_on,v_qty,0,
      v_order_line.unit_cost,v_storage_location,'available',
      pg_catalog.concat_ws(E'\n',nullif(v_line->>'notes',''),'Recepción: '||trim(p_receipt_code))
    ) returning id into v_lot_id;

    insert into public.lab_inventory_movements(organization_id,item_id,lot_id,movement_type,quantity,movement_date,reference,reason,recorded_by)
    values(p_organization_id,v_order_line.item_id,v_lot_id,'adjustment_in',(v_qty)::numeric,
      (p_received_on::timestamp at time zone 'America/Guayaquil'),
      trim(p_receipt_code),'Ingreso por recepción de compra: '||trim(p_receipt_code),auth.uid());

    insert into public.lab_purchase_receipt_lines(
      organization_id,receipt_id,purchase_order_line_id,quantity_received,lot_code,expires_on,storage_location,notes,inventory_lot_id
    ) values(
      p_organization_id,v_receipt_id,v_order_line.id,v_qty,v_lot_code,v_expires_on,v_storage_location,
      nullif(v_line->>'notes',''),v_lot_id
    );

    update public.lab_purchase_order_lines set quantity_received=quantity_received+v_qty,updated_at=now()
    where id=v_order_line.id and organization_id=p_organization_id;
  end loop;

  select case when pg_catalog.bool_and(quantity_received>=quantity_ordered) then 'received'
              when pg_catalog.bool_or(quantity_received>0) then 'partially_received' else 'submitted' end
  into v_order_status from public.lab_purchase_order_lines
  where organization_id=p_organization_id and purchase_order_id=p_purchase_order_id;
  update public.lab_purchase_orders set status=v_order_status,updated_at=now()
  where organization_id=p_organization_id and id=p_purchase_order_id;
  return v_receipt_id;
end;
$$;

create or replace function public.register_lab_media_preparation(
 p_organization_id uuid,p_preparation_code text,p_recipe_id uuid,p_recipe_name text,
 p_volume_ml numeric,p_prepared_on date,p_ph_measured numeric,p_sterilization_method text,
 p_sterilization_temperature numeric,p_sterilization_minutes integer,p_sterilized_at timestamptz,
 p_quality_status text,p_notes text,p_components jsonb
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
 v_preparation_id uuid;
 v_component jsonb;
 v_lot public.lab_inventory_lots%rowtype;
 v_item public.lab_inventory_items%rowtype;
 v_qty numeric(14,6);
 v_movement_id uuid;
 v_unit text;
begin
 if auth.uid() is null then raise exception 'Se requiere una sesión autenticada.' using errcode='28000'; end if;
 if not private.lab_has_role(p_organization_id,array['owner','admin','technician']) then raise exception 'No tienes permisos para registrar preparaciones.'; end if;
 if nullif(trim(coalesce(p_preparation_code,'')),'') is null or nullif(trim(coalesce(p_recipe_name,'')),'') is null then raise exception 'Código de preparación y nombre de formulación son obligatorios.'; end if;
 if p_volume_ml is null or p_volume_ml<=0 then raise exception 'El volumen debe ser positivo.'; end if;
 if p_quality_status not in ('pending','approved','rejected','quarantined') then raise exception 'Estado de calidad no válido.'; end if;
 if p_components is null or pg_catalog.jsonb_typeof(p_components)<>'array' or pg_catalog.jsonb_array_length(p_components)=0 then raise exception 'La preparación debe consumir al menos un insumo de inventario.'; end if;
 if p_recipe_id is not null and not exists(select 1 from public.lab_media_recipes r where r.organization_id=p_organization_id and r.id=p_recipe_id) then raise exception 'La formulación no pertenece a esta organización.'; end if;

 insert into public.lab_media_preparations(organization_id,preparation_code,recipe_id,recipe_name,volume_ml,prepared_on,prepared_by,ph_measured,sterilization_method,sterilization_temperature,sterilization_minutes,sterilized_at,quality_status,notes)
 values(p_organization_id,trim(p_preparation_code),p_recipe_id,trim(p_recipe_name),p_volume_ml,coalesce(p_prepared_on,current_date),auth.uid(),p_ph_measured,nullif(trim(coalesce(p_sterilization_method,'')),''),p_sterilization_temperature,p_sterilization_minutes,p_sterilized_at,p_quality_status,nullif(trim(coalesce(p_notes,'')),''))
 returning id into v_preparation_id;

 for v_component in select value from pg_catalog.jsonb_array_elements(p_components) loop
  if nullif(v_component->>'lot_id','') is null or nullif(v_component->>'item_id','') is null or nullif(v_component->>'quantity_used','') is null then raise exception 'Cada consumo requiere insumo, lote y cantidad.'; end if;
  v_qty := (v_component->>'quantity_used')::numeric;
  if v_qty<=0 then raise exception 'La cantidad consumida debe ser positiva.'; end if;
  select * into v_lot from public.lab_inventory_lots where organization_id=p_organization_id and id=(v_component->>'lot_id')::uuid for update;
  if not found then raise exception 'Lote de inventario no encontrado.'; end if;
  if v_lot.item_id<>(v_component->>'item_id')::uuid then raise exception 'El insumo seleccionado no corresponde al lote.'; end if;
  select * into v_item from public.lab_inventory_items where organization_id=p_organization_id and id=v_lot.item_id;
  if not found or not v_item.is_active then raise exception 'El insumo no existe o está inactivo.'; end if;
  v_unit := nullif(trim(coalesce(v_component->>'unit','')),'');
  if v_unit is null or v_unit<>v_item.unit then raise exception 'La unidad de consumo debe coincidir con la unidad registrada del insumo.'; end if;
  if v_lot.status<>'available' or v_lot.quantity_remaining<v_qty or (v_lot.expires_on is not null and v_lot.expires_on<current_date) then raise exception 'Stock insuficiente, vencido o no disponible para el lote %.',v_lot.lot_code; end if;

  insert into public.lab_inventory_movements(organization_id,item_id,lot_id,movement_type,quantity,movement_date,reference,reason,recorded_by)
  values(p_organization_id,v_item.id,v_lot.id,'consumption',v_qty,coalesce(p_sterilized_at,now()),trim(p_preparation_code),'Consumo por preparación de medio: '||trim(p_recipe_name),auth.uid())
  returning id into v_movement_id;
  insert into public.lab_media_preparation_components(organization_id,preparation_id,item_id,lot_id,quantity_used,unit,movement_id)
  values(p_organization_id,v_preparation_id,v_item.id,v_lot.id,v_qty,v_unit,v_movement_id);
 end loop;
 return v_preparation_id;
end;
$$;

revoke all on function public.create_lab_inventory_lot(uuid,uuid,text,text,date,date,numeric,numeric,text,text) from public,anon;
grant execute on function public.create_lab_inventory_lot(uuid,uuid,text,text,date,date,numeric,numeric,text,text) to authenticated;
revoke all on function public.set_lab_inventory_lot_status(uuid,text) from public,anon;
grant execute on function public.set_lab_inventory_lot_status(uuid,text) to authenticated;
revoke all on function public.create_lab_purchase_order(uuid,uuid,text,date,date,text,jsonb) from public,anon;
grant execute on function public.create_lab_purchase_order(uuid,uuid,text,date,date,text,jsonb) to authenticated;
revoke all on function public.receive_lab_purchase_order(uuid,uuid,text,date,jsonb,text) from public,anon;
grant execute on function public.receive_lab_purchase_order(uuid,uuid,text,date,jsonb,text) to authenticated;
revoke all on function public.register_lab_media_preparation(uuid,text,uuid,text,numeric,date,numeric,text,numeric,integer,timestamptz,text,text,jsonb) from public,anon;
grant execute on function public.register_lab_media_preparation(uuid,text,uuid,text,numeric,date,numeric,text,numeric,integer,timestamptz,text,text,jsonb) to authenticated;

revoke insert,update on public.lab_inventory_lots from authenticated;
grant update(lot_code,supplier,received_on,expires_on,unit_cost,storage_location,notes,updated_at) on public.lab_inventory_lots to authenticated;
revoke insert on public.lab_purchase_orders from authenticated;
revoke insert,update on public.lab_purchase_order_lines from authenticated;
revoke insert on public.lab_purchase_receipts from authenticated;
revoke insert on public.lab_purchase_receipt_lines from authenticated;
revoke insert on public.lab_media_preparations from authenticated;
revoke insert,update,delete on public.lab_media_preparation_components from authenticated;
