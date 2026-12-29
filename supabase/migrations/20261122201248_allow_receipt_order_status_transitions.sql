
create or replace function private.lab_guard_purchase_order_write()
returns trigger
language plpgsql
security definer
set search_path=''
as $$
declare v_expected_status text;
begin
 if auth.uid() is null or not private.lab_has_role(new.organization_id,array['owner','admin','technician']) then raise exception 'No tienes permisos para gestionar esta orden.'; end if;
 if tg_op='INSERT' then
  if nullif(trim(coalesce(new.order_code,'')),'') is null or new.ordered_on is null or new.status<>'draft' then raise exception 'Una orden nueva debe tener código, fecha y estado borrador.'; end if;
  if new.expected_on is not null and new.expected_on<new.ordered_on then raise exception 'La fecha esperada no puede ser anterior a la orden.'; end if;
  if not exists(select 1 from public.lab_suppliers s where s.organization_id=new.organization_id and s.id=new.supplier_id and s.is_active) then raise exception 'El proveedor no existe o está inactivo.'; end if;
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
   if old.status='draft' and new.status='submitted' then
    if not exists(select 1 from public.lab_purchase_order_lines l where l.organization_id=old.organization_id and l.purchase_order_id=old.id) then raise exception 'No se puede enviar una orden sin líneas.'; end if;
   elsif old.status in ('submitted','partially_received') and new.status in ('partially_received','received') then
    select case when pg_catalog.bool_and(l.quantity_received>=l.quantity_ordered) then 'received'
                when pg_catalog.bool_or(l.quantity_received>0) then 'partially_received' else 'submitted' end
    into v_expected_status from public.lab_purchase_order_lines l where l.organization_id=old.organization_id and l.purchase_order_id=old.id;
    if new.status is distinct from v_expected_status then raise exception 'El estado de la orden no coincide con las cantidades recibidas.'; end if;
   else raise exception 'Transición de estado de orden no permitida.'; end if;
  end if;
  new.updated_at:=now();
  return new;
 end if;
end;
$$;
