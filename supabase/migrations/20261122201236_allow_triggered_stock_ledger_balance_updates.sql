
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
  if nullif(trim(coalesce(new.lot_code,'')),'') is null or new.received_on is null or new.quantity_received is null or new.quantity_received<=0 then raise exception 'Código, fecha y cantidad positiva son obligatorios.'; end if;
  if new.expires_on is not null and (new.expires_on<new.received_on or new.expires_on<current_date) then raise exception 'No se puede ingresar un lote vencido o con caducidad anterior a su recepción.'; end if;
  if new.unit_cost is not null and new.unit_cost<0 then raise exception 'El costo unitario no puede ser negativo.'; end if;
  select * into v_item from public.lab_inventory_items where organization_id=new.organization_id and id=new.item_id for share;
  if not found or not v_item.is_active then raise exception 'El insumo no existe o está inactivo.'; end if;
  new.quantity_remaining:=0; new.status:='available'; new.updated_at:=now();
  return new;
 else
  if pg_catalog.pg_trigger_depth()<=1 and (
     new.organization_id is distinct from old.organization_id or new.item_id is distinct from old.item_id
     or new.quantity_received is distinct from old.quantity_received or new.quantity_remaining is distinct from old.quantity_remaining
  ) then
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
