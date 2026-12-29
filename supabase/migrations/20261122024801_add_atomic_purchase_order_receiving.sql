
create or replace function public.receive_lab_purchase_order(
  p_organization_id uuid,
  p_purchase_order_id uuid,
  p_receipt_code text,
  p_received_on date,
  p_lines jsonb,
  p_notes text default null
)
returns uuid
language plpgsql
security invoker
set search_path = public, pg_temp
as $function$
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
  v_remaining numeric;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if not private.lab_has_role(p_organization_id, array['owner','admin','technician']) then
    raise exception 'Insufficient permissions';
  end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    raise exception 'At least one receipt line is required';
  end if;
  if nullif(trim(p_receipt_code), '') is null then
    raise exception 'Receipt code is required';
  end if;

  select po.status, s.name
    into v_order_status, v_supplier_name
  from public.lab_purchase_orders po
  join public.lab_suppliers s
    on s.organization_id = po.organization_id and s.id = po.supplier_id
  where po.organization_id = p_organization_id and po.id = p_purchase_order_id
  for update of po;

  if not found then
    raise exception 'Purchase order not found';
  end if;
  if v_order_status not in ('submitted','partially_received') then
    raise exception 'Only submitted or partially received orders can be received';
  end if;

  insert into public.lab_purchase_receipts
    (organization_id, purchase_order_id, receipt_code, received_on, notes, received_by)
  values
    (p_organization_id, p_purchase_order_id, trim(p_receipt_code), coalesce(p_received_on, current_date), p_notes, auth.uid())
  returning id into v_receipt_id;

  for v_line in select value from jsonb_array_elements(p_lines)
  loop
    if nullif(v_line->>'purchase_order_line_id','') is null
       or nullif(v_line->>'quantity_received','') is null
       or nullif(trim(v_line->>'lot_code'),'') is null then
      raise exception 'Each line requires purchase_order_line_id, quantity_received and lot_code';
    end if;

    v_qty := (v_line->>'quantity_received')::numeric;
    v_lot_code := trim(v_line->>'lot_code');
    v_expires_on := nullif(v_line->>'expires_on','')::date;
    v_storage_location := nullif(trim(v_line->>'storage_location'), '');

    select * into v_order_line
    from public.lab_purchase_order_lines
    where organization_id = p_organization_id
      and id = (v_line->>'purchase_order_line_id')::uuid
      and purchase_order_id = p_purchase_order_id
    for update;

    if not found then
      raise exception 'Purchase order line not found in this order';
    end if;
    if v_qty <= 0 or v_qty > (v_order_line.quantity_ordered - v_order_line.quantity_received) then
      raise exception 'Received quantity exceeds the pending quantity for line %', v_order_line.id;
    end if;

    select * into v_item
    from public.lab_inventory_items
    where organization_id = p_organization_id and id = v_order_line.item_id;

    if not found then
      raise exception 'Inventory item not found';
    end if;

    insert into public.lab_inventory_lots
      (organization_id, item_id, lot_code, supplier, received_on, expires_on,
       quantity_received, quantity_remaining, unit_cost, storage_location, status, notes)
    values
      (p_organization_id, v_order_line.item_id, v_lot_code, v_supplier_name,
       coalesce(p_received_on, current_date), v_expires_on, v_qty, v_qty,
       v_order_line.unit_cost, v_storage_location, 'available',
       concat_ws(E'\n', nullif(v_line->>'notes',''), 'Recepción: ' || trim(p_receipt_code)))
    returning id into v_lot_id;

    insert into public.lab_purchase_receipt_lines
      (organization_id, receipt_id, purchase_order_line_id, quantity_received,
       lot_code, expires_on, storage_location, notes, inventory_lot_id)
    values
      (p_organization_id, v_receipt_id, v_order_line.id, v_qty,
       v_lot_code, v_expires_on, v_storage_location, nullif(v_line->>'notes',''), v_lot_id);

    update public.lab_purchase_order_lines
      set quantity_received = quantity_received + v_qty, updated_at = now()
    where id = v_order_line.id and organization_id = p_organization_id;
  end loop;

  select case
    when bool_and(quantity_received >= quantity_ordered) then 'received'
    when bool_or(quantity_received > 0) then 'partially_received'
    else 'submitted'
  end
  into v_order_status
  from public.lab_purchase_order_lines
  where organization_id = p_organization_id and purchase_order_id = p_purchase_order_id;

  update public.lab_purchase_orders
    set status = v_order_status, updated_at = now()
  where organization_id = p_organization_id and id = p_purchase_order_id;

  return v_receipt_id;
end;
$function$;

revoke all on function public.receive_lab_purchase_order(uuid, uuid, text, date, jsonb, text) from public, anon;
grant execute on function public.receive_lab_purchase_order(uuid, uuid, text, date, jsonb, text) to authenticated;
