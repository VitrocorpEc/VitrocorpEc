begin;
grant update, delete on table public.lab_suppliers to authenticated;
drop policy if exists lab_suppliers_delete_unused on public.lab_suppliers;
create policy lab_suppliers_delete_unused
on public.lab_suppliers
for delete
to authenticated
using (
  private.lab_has_role(organization_id, ARRAY['owner'::text, 'admin'::text])
  and not exists (
    select 1
    from public.lab_purchase_orders po
    where po.supplier_id = lab_suppliers.id
      and po.organization_id = lab_suppliers.organization_id
  )
);
commit;