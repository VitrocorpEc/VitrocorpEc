
alter function public.create_lab_inventory_lot(uuid,uuid,text,text,date,date,numeric,numeric,text,text) set schema private;
alter function public.set_lab_inventory_lot_status(uuid,text) set schema private;
alter function public.create_lab_purchase_order(uuid,uuid,text,date,date,text,jsonb) set schema private;
alter function public.receive_lab_purchase_order(uuid,uuid,text,date,jsonb,text) set schema private;
alter function public.register_lab_media_preparation(uuid,text,uuid,text,numeric,date,numeric,text,numeric,integer,timestamptz,text,text,jsonb) set schema private;

grant usage on schema private to authenticated;
revoke all on function private.create_lab_inventory_lot(uuid,uuid,text,text,date,date,numeric,numeric,text,text) from public,anon;
revoke all on function private.set_lab_inventory_lot_status(uuid,text) from public,anon;
revoke all on function private.create_lab_purchase_order(uuid,uuid,text,date,date,text,jsonb) from public,anon;
revoke all on function private.receive_lab_purchase_order(uuid,uuid,text,date,jsonb,text) from public,anon;
revoke all on function private.register_lab_media_preparation(uuid,text,uuid,text,numeric,date,numeric,text,numeric,integer,timestamptz,text,text,jsonb) from public,anon;
grant execute on function private.create_lab_inventory_lot(uuid,uuid,text,text,date,date,numeric,numeric,text,text) to authenticated;
grant execute on function private.set_lab_inventory_lot_status(uuid,text) to authenticated;
grant execute on function private.create_lab_purchase_order(uuid,uuid,text,date,date,text,jsonb) to authenticated;
grant execute on function private.receive_lab_purchase_order(uuid,uuid,text,date,jsonb,text) to authenticated;
grant execute on function private.register_lab_media_preparation(uuid,text,uuid,text,numeric,date,numeric,text,numeric,integer,timestamptz,text,text,jsonb) to authenticated;

create function public.create_lab_inventory_lot(
 p_organization_id uuid,p_item_id uuid,p_lot_code text,p_supplier text,p_received_on date,p_expires_on date,
 p_quantity numeric,p_unit_cost numeric,p_storage_location text,p_notes text
) returns uuid language sql security invoker set search_path='' as $$
 select private.create_lab_inventory_lot($1,$2,$3,$4,$5,$6,$7,$8,$9,$10);
$$;
create function public.set_lab_inventory_lot_status(p_lot_id uuid,p_status text)
returns uuid language sql security invoker set search_path='' as $$
 select private.set_lab_inventory_lot_status($1,$2);
$$;
create function public.create_lab_purchase_order(
 p_organization_id uuid,p_supplier_id uuid,p_order_code text,p_ordered_on date,p_expected_on date,p_notes text,p_lines jsonb
) returns uuid language sql security invoker set search_path='' as $$
 select private.create_lab_purchase_order($1,$2,$3,$4,$5,$6,$7);
$$;
create function public.receive_lab_purchase_order(
 p_organization_id uuid,p_purchase_order_id uuid,p_receipt_code text,p_received_on date,p_lines jsonb,p_notes text default null
) returns uuid language sql security invoker set search_path='' as $$
 select private.receive_lab_purchase_order($1,$2,$3,$4,$5,$6);
$$;
create function public.register_lab_media_preparation(
 p_organization_id uuid,p_preparation_code text,p_recipe_id uuid,p_recipe_name text,p_volume_ml numeric,p_prepared_on date,
 p_ph_measured numeric,p_sterilization_method text,p_sterilization_temperature numeric,p_sterilization_minutes integer,
 p_sterilized_at timestamptz,p_quality_status text,p_notes text,p_components jsonb
) returns uuid language sql security invoker set search_path='' as $$
 select private.register_lab_media_preparation($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14);
$$;
revoke all on function public.create_lab_inventory_lot(uuid,uuid,text,text,date,date,numeric,numeric,text,text) from public,anon;
revoke all on function public.set_lab_inventory_lot_status(uuid,text) from public,anon;
revoke all on function public.create_lab_purchase_order(uuid,uuid,text,date,date,text,jsonb) from public,anon;
revoke all on function public.receive_lab_purchase_order(uuid,uuid,text,date,jsonb,text) from public,anon;
revoke all on function public.register_lab_media_preparation(uuid,text,uuid,text,numeric,date,numeric,text,numeric,integer,timestamptz,text,text,jsonb) from public,anon;
grant execute on function public.create_lab_inventory_lot(uuid,uuid,text,text,date,date,numeric,numeric,text,text) to authenticated;
grant execute on function public.set_lab_inventory_lot_status(uuid,text) to authenticated;
grant execute on function public.create_lab_purchase_order(uuid,uuid,text,date,date,text,jsonb) to authenticated;
grant execute on function public.receive_lab_purchase_order(uuid,uuid,text,date,jsonb,text) to authenticated;
grant execute on function public.register_lab_media_preparation(uuid,text,uuid,text,numeric,date,numeric,text,numeric,integer,timestamptz,text,text,jsonb) to authenticated;
