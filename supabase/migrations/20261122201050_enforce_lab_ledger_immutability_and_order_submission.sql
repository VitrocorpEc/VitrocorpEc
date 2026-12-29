
create or replace function private.submit_lab_purchase_order(p_purchase_order_id uuid)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare
 v_order public.lab_purchase_orders%rowtype;
begin
 if auth.uid() is null then raise exception 'Se requiere una sesión autenticada.' using errcode='28000'; end if;
 select * into v_order from public.lab_purchase_orders where id=p_purchase_order_id for update;
 if not found then raise exception 'Orden de compra no encontrada.'; end if;
 if not private.lab_has_role(v_order.organization_id,array['owner','admin','technician']) then raise exception 'No tienes permisos para enviar esta orden.'; end if;
 if v_order.status<>'draft' then raise exception 'Solo se pueden enviar órdenes en borrador.'; end if;
 if not exists(select 1 from public.lab_purchase_order_lines l where l.organization_id=v_order.organization_id and l.purchase_order_id=v_order.id) then
  raise exception 'No se puede enviar una orden sin líneas de insumos.';
 end if;
 update public.lab_purchase_orders set status='submitted',updated_at=now() where id=v_order.id;
 return v_order.id;
end;
$$;
revoke all on function private.submit_lab_purchase_order(uuid) from public,anon;
grant execute on function private.submit_lab_purchase_order(uuid) to authenticated;
create function public.submit_lab_purchase_order(p_purchase_order_id uuid)
returns uuid language sql security invoker set search_path='' as $$
 select private.submit_lab_purchase_order($1);
$$;
revoke all on function public.submit_lab_purchase_order(uuid) from public,anon;
grant execute on function public.submit_lab_purchase_order(uuid) to authenticated;

revoke update,delete on public.lab_purchase_orders from authenticated;
revoke delete on public.lab_purchase_order_lines from authenticated;
revoke update,delete on public.lab_purchase_receipts from authenticated;
revoke update,delete on public.lab_purchase_receipt_lines from authenticated;
revoke delete on public.lab_inventory_lots from authenticated;
revoke update,delete on public.lab_inventory_movements from authenticated;
revoke update,delete on public.lab_media_preparations from authenticated;
revoke insert,update,delete on public.lab_media_preparation_components from authenticated;

do $$
begin
 if not exists(select 1 from pg_constraint where conrelid='public.lab_inventory_lots'::regclass and conname='lab_inventory_lots_received_positive_check') then
  alter table public.lab_inventory_lots add constraint lab_inventory_lots_received_positive_check check(quantity_received>0);
 end if;
 if not exists(select 1 from pg_constraint where conrelid='public.lab_inventory_lots'::regclass and conname='lab_inventory_lots_remaining_nonnegative_check') then
  alter table public.lab_inventory_lots add constraint lab_inventory_lots_remaining_nonnegative_check check(quantity_remaining>=0);
 end if;
 if not exists(select 1 from pg_constraint where conrelid='public.lab_inventory_lots'::regclass and conname='lab_inventory_lots_expiry_after_receipt_check') then
  alter table public.lab_inventory_lots add constraint lab_inventory_lots_expiry_after_receipt_check check(expires_on is null or expires_on>=received_on);
 end if;
 if not exists(select 1 from pg_constraint where conrelid='public.lab_inventory_lots'::regclass and conname='lab_inventory_lots_cost_nonnegative_check') then
  alter table public.lab_inventory_lots add constraint lab_inventory_lots_cost_nonnegative_check check(unit_cost is null or unit_cost>=0);
 end if;
 if not exists(select 1 from pg_constraint where conrelid='public.lab_purchase_order_lines'::regclass and conname='lab_purchase_order_lines_quantity_check') then
  alter table public.lab_purchase_order_lines add constraint lab_purchase_order_lines_quantity_check check(quantity_ordered>0 and quantity_received>=0 and quantity_received<=quantity_ordered and unit_cost>=0);
 end if;
 if not exists(select 1 from pg_constraint where conrelid='public.lab_purchase_receipt_lines'::regclass and conname='lab_purchase_receipt_lines_quantity_positive_check') then
  alter table public.lab_purchase_receipt_lines add constraint lab_purchase_receipt_lines_quantity_positive_check check(quantity_received>0);
 end if;
 if not exists(select 1 from pg_constraint where conrelid='public.lab_media_preparation_components'::regclass and conname='lab_media_preparation_components_quantity_positive_check') then
  alter table public.lab_media_preparation_components add constraint lab_media_preparation_components_quantity_positive_check check(quantity_used>0);
 end if;
end $$;
