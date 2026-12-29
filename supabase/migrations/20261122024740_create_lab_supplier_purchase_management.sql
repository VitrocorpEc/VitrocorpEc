
create table public.lab_suppliers (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.lab_organizations(id) on delete cascade,
  supplier_code text not null,
  name text not null,
  tax_id text,
  contact_name text,
  email text,
  phone text,
  address text,
  payment_terms text,
  notes text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint lab_suppliers_org_id_unique unique (organization_id, id),
  constraint lab_suppliers_code_unique unique (organization_id, supplier_code),
  constraint lab_suppliers_name_nonempty check (char_length(trim(name)) > 0)
);

create table public.lab_purchase_orders (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.lab_organizations(id) on delete cascade,
  supplier_id uuid not null,
  order_code text not null,
  ordered_on date not null default current_date,
  expected_on date,
  status text not null default 'draft',
  currency text not null default 'USD',
  notes text,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint lab_purchase_orders_org_id_unique unique (organization_id, id),
  constraint lab_purchase_orders_supplier_fk foreign key (organization_id, supplier_id)
    references public.lab_suppliers(organization_id, id),
  constraint lab_purchase_orders_code_unique unique (organization_id, order_code),
  constraint lab_purchase_orders_status_check check (status in ('draft','submitted','partially_received','received','cancelled')),
  constraint lab_purchase_orders_currency_check check (currency ~ '^[A-Z]{3}$'),
  constraint lab_purchase_orders_dates_check check (expected_on is null or expected_on >= ordered_on)
);

create table public.lab_purchase_order_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.lab_organizations(id) on delete cascade,
  purchase_order_id uuid not null,
  item_id uuid not null,
  description text,
  quantity_ordered numeric(14,3) not null,
  quantity_received numeric(14,3) not null default 0,
  unit_cost numeric(14,4) not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint lab_po_lines_org_id_unique unique (organization_id, id),
  constraint lab_po_lines_order_fk foreign key (organization_id, purchase_order_id)
    references public.lab_purchase_orders(organization_id, id) on delete cascade,
  constraint lab_po_lines_item_fk foreign key (organization_id, item_id)
    references public.lab_inventory_items(organization_id, id),
  constraint lab_po_lines_quantity_check check (quantity_ordered > 0 and quantity_received >= 0 and quantity_received <= quantity_ordered),
  constraint lab_po_lines_cost_check check (unit_cost >= 0)
);

create table public.lab_purchase_receipts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.lab_organizations(id) on delete cascade,
  purchase_order_id uuid not null,
  receipt_code text not null,
  received_on date not null default current_date,
  notes text,
  received_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  constraint lab_purchase_receipts_org_id_unique unique (organization_id, id),
  constraint lab_receipts_order_fk foreign key (organization_id, purchase_order_id)
    references public.lab_purchase_orders(organization_id, id),
  constraint lab_receipts_code_unique unique (organization_id, receipt_code)
);

create table public.lab_purchase_receipt_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.lab_organizations(id) on delete cascade,
  receipt_id uuid not null,
  purchase_order_line_id uuid not null,
  quantity_received numeric(14,3) not null,
  lot_code text not null,
  expires_on date,
  storage_location text,
  notes text,
  inventory_lot_id uuid,
  created_at timestamptz not null default now(),
  constraint lab_receipt_lines_receipt_fk foreign key (organization_id, receipt_id)
    references public.lab_purchase_receipts(organization_id, id) on delete cascade,
  constraint lab_receipt_lines_order_line_fk foreign key (organization_id, purchase_order_line_id)
    references public.lab_purchase_order_lines(organization_id, id),
  constraint lab_receipt_lines_quantity_check check (quantity_received > 0),
  constraint lab_receipt_lines_lot_code_nonempty check (char_length(trim(lot_code)) > 0),
  constraint lab_receipt_lines_inventory_lot_fk foreign key (organization_id, inventory_lot_id)
    references public.lab_inventory_lots(organization_id, id)
);

create index lab_purchase_orders_supplier_idx on public.lab_purchase_orders(organization_id, supplier_id, ordered_on desc);
create index lab_purchase_order_lines_order_idx on public.lab_purchase_order_lines(organization_id, purchase_order_id);
create index lab_purchase_receipts_order_idx on public.lab_purchase_receipts(organization_id, purchase_order_id, received_on desc);
create index lab_purchase_receipt_lines_receipt_idx on public.lab_purchase_receipt_lines(organization_id, receipt_id);

alter table public.lab_suppliers enable row level security;
alter table public.lab_purchase_orders enable row level security;
alter table public.lab_purchase_order_lines enable row level security;
alter table public.lab_purchase_receipts enable row level security;
alter table public.lab_purchase_receipt_lines enable row level security;

create policy lab_suppliers_select on public.lab_suppliers for select to authenticated
using (private.lab_has_role(organization_id, array['owner','admin','technician','viewer']));
create policy lab_suppliers_insert on public.lab_suppliers for insert to authenticated
with check (private.lab_has_role(organization_id, array['owner','admin','technician']));
create policy lab_suppliers_update on public.lab_suppliers for update to authenticated
using (private.lab_has_role(organization_id, array['owner','admin','technician']))
with check (private.lab_has_role(organization_id, array['owner','admin','technician']));

create policy lab_purchase_orders_select on public.lab_purchase_orders for select to authenticated
using (private.lab_has_role(organization_id, array['owner','admin','technician','viewer']));
create policy lab_purchase_orders_insert on public.lab_purchase_orders for insert to authenticated
with check (private.lab_has_role(organization_id, array['owner','admin','technician']));
create policy lab_purchase_orders_update on public.lab_purchase_orders for update to authenticated
using (private.lab_has_role(organization_id, array['owner','admin','technician']))
with check (private.lab_has_role(organization_id, array['owner','admin','technician']));

create policy lab_purchase_order_lines_select on public.lab_purchase_order_lines for select to authenticated
using (private.lab_has_role(organization_id, array['owner','admin','technician','viewer']));
create policy lab_purchase_order_lines_insert on public.lab_purchase_order_lines for insert to authenticated
with check (private.lab_has_role(organization_id, array['owner','admin','technician']));
create policy lab_purchase_order_lines_update on public.lab_purchase_order_lines for update to authenticated
using (private.lab_has_role(organization_id, array['owner','admin','technician']))
with check (private.lab_has_role(organization_id, array['owner','admin','technician']));
create policy lab_purchase_order_lines_delete on public.lab_purchase_order_lines for delete to authenticated
using (private.lab_has_role(organization_id, array['owner','admin']));

create policy lab_purchase_receipts_select on public.lab_purchase_receipts for select to authenticated
using (private.lab_has_role(organization_id, array['owner','admin','technician','viewer']));
create policy lab_purchase_receipts_insert on public.lab_purchase_receipts for insert to authenticated
with check (private.lab_has_role(organization_id, array['owner','admin','technician']));

create policy lab_purchase_receipt_lines_select on public.lab_purchase_receipt_lines for select to authenticated
using (private.lab_has_role(organization_id, array['owner','admin','technician','viewer']));
create policy lab_purchase_receipt_lines_insert on public.lab_purchase_receipt_lines for insert to authenticated
with check (private.lab_has_role(organization_id, array['owner','admin','technician']));
