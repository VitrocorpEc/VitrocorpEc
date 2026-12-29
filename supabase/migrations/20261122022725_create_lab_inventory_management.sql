
create table public.lab_inventory_items (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  item_code text not null,
  name text not null,
  category text not null default 'other' check (category in ('media_component','plant_growth_regulator','chemical','consumable','glassware','packaging','other')),
  unit text not null default 'unit',
  minimum_stock numeric(14,3) not null default 0 check (minimum_stock >= 0),
  description text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, item_code),
  unique (organization_id, id),
  check (char_length(trim(item_code)) between 1 and 40),
  check (char_length(trim(name)) between 1 and 180),
  check (char_length(trim(unit)) between 1 and 24)
);

create table public.lab_inventory_lots (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  item_id uuid not null,
  lot_code text not null,
  supplier text,
  received_on date not null default current_date,
  expires_on date,
  quantity_received numeric(14,3) not null check (quantity_received > 0),
  quantity_remaining numeric(14,3) not null check (quantity_remaining >= 0 and quantity_remaining <= quantity_received),
  unit_cost numeric(14,4) check (unit_cost is null or unit_cost >= 0),
  storage_location text,
  status text not null default 'available' check (status in ('available','quarantined','depleted','expired')),
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (organization_id, item_id) references public.lab_inventory_items(organization_id,id),
  unique (organization_id, item_id, lot_code),
  unique (organization_id, id),
  check (expires_on is null or expires_on >= received_on),
  check (char_length(trim(lot_code)) between 1 and 80)
);

create table public.lab_inventory_movements (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  item_id uuid not null,
  lot_id uuid not null,
  movement_type text not null check (movement_type in ('consumption','adjustment_in','adjustment_out','waste')),
  quantity numeric(14,3) not null check (quantity > 0),
  movement_date timestamptz not null default now(),
  reference text,
  reason text not null,
  recorded_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  foreign key (organization_id,item_id) references public.lab_inventory_items(organization_id,id),
  foreign key (organization_id,lot_id) references public.lab_inventory_lots(organization_id,id)
);

create index lab_inventory_lots_item_idx on public.lab_inventory_lots(organization_id,item_id,expires_on);
create index lab_inventory_lots_expiry_idx on public.lab_inventory_lots(organization_id,expires_on) where expires_on is not null;
create index lab_inventory_movements_date_idx on public.lab_inventory_movements(organization_id,movement_date desc);
create index lab_inventory_movements_lot_idx on public.lab_inventory_movements(organization_id,lot_id,movement_date desc);

alter table public.lab_inventory_items enable row level security;
alter table public.lab_inventory_lots enable row level security;
alter table public.lab_inventory_movements enable row level security;

create policy lab_inventory_items_select on public.lab_inventory_items for select to authenticated
using (private.lab_has_role(organization_id, array['owner','admin','technician','viewer']));
create policy lab_inventory_items_insert on public.lab_inventory_items for insert to authenticated
with check (private.lab_has_role(organization_id, array['owner','admin','technician']));
create policy lab_inventory_items_update on public.lab_inventory_items for update to authenticated
using (private.lab_has_role(organization_id, array['owner','admin','technician']))
with check (private.lab_has_role(organization_id, array['owner','admin','technician']));

create policy lab_inventory_lots_select on public.lab_inventory_lots for select to authenticated
using (private.lab_has_role(organization_id, array['owner','admin','technician','viewer']));
create policy lab_inventory_lots_insert on public.lab_inventory_lots for insert to authenticated
with check (private.lab_has_role(organization_id, array['owner','admin','technician']));
create policy lab_inventory_lots_update on public.lab_inventory_lots for update to authenticated
using (private.lab_has_role(organization_id, array['owner','admin','technician']))
with check (private.lab_has_role(organization_id, array['owner','admin','technician']));

create policy lab_inventory_movements_select on public.lab_inventory_movements for select to authenticated
using (private.lab_has_role(organization_id, array['owner','admin','technician','viewer']));
create policy lab_inventory_movements_insert on public.lab_inventory_movements for insert to authenticated
with check (private.lab_has_role(organization_id, array['owner','admin','technician']));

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
  v_delta numeric(14,3);
begin
  if p_movement_type not in ('consumption','adjustment_in','adjustment_out','waste') then
    raise exception 'Tipo de movimiento no válido';
  end if;
  if p_quantity is null or p_quantity <= 0 then
    raise exception 'La cantidad debe ser mayor que cero';
  end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then
    raise exception 'El motivo debe tener al menos 3 caracteres';
  end if;

  select * into v_lot
  from public.lab_inventory_lots
  where id = p_lot_id
  for update;

  if not found then raise exception 'Lote de inventario no encontrado'; end if;
  if not private.lab_has_role(v_lot.organization_id, array['owner','admin','technician']) then
    raise exception 'No tienes permisos para registrar movimientos';
  end if;
  if v_lot.status = 'quarantined' then raise exception 'No se permiten movimientos de un lote en cuarentena'; end if;
  if v_lot.status = 'expired' or (v_lot.expires_on is not null and v_lot.expires_on < current_date) then
    raise exception 'No se permiten consumos de un lote vencido';
  end if;

  v_delta := case when p_movement_type = 'adjustment_in' then p_quantity else -p_quantity end;
  if v_lot.quantity_remaining + v_delta < 0 then
    raise exception 'Stock insuficiente. Disponible: %', v_lot.quantity_remaining;
  end if;

  update public.lab_inventory_lots
  set quantity_remaining = quantity_remaining + v_delta,
      status = case when quantity_remaining + v_delta = 0 then 'depleted' else 'available' end,
      updated_at = now()
  where id = p_lot_id;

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

grant select, insert, update on public.lab_inventory_items to authenticated;
grant select, insert, update on public.lab_inventory_lots to authenticated;
grant select, insert on public.lab_inventory_movements to authenticated;
