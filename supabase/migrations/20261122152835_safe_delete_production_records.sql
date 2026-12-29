begin;

grant delete on table public.lab_production_orders to authenticated;
grant delete on table public.lab_production_batches to authenticated;

drop policy if exists lab_production_orders_delete_unused on public.lab_production_orders;
create policy lab_production_orders_delete_unused
on public.lab_production_orders
for delete
to authenticated
using (
  private.lab_has_role(organization_id, ARRAY['owner'::text, 'admin'::text])
  and not exists (
    select 1
    from public.lab_production_batches b
    where b.order_id = lab_production_orders.id
      and b.organization_id = lab_production_orders.organization_id
  )
);

drop policy if exists lab_production_batches_delete_unused on public.lab_production_batches;
create policy lab_production_batches_delete_unused
on public.lab_production_batches
for delete
to authenticated
using (
  private.lab_has_role(organization_id, ARRAY['owner'::text, 'admin'::text])
  and not exists (
    select 1 from public.lab_batch_containers c
    where c.batch_id = lab_production_batches.id
      and c.organization_id = lab_production_batches.organization_id
  )
  and not exists (
    select 1 from public.lab_batch_events e
    where e.batch_id = lab_production_batches.id
      and e.organization_id = lab_production_batches.organization_id
  )
  and not exists (
    select 1 from public.lab_contamination_events ce
    where ce.batch_id = lab_production_batches.id
      and ce.organization_id = lab_production_batches.organization_id
  )
  and not exists (
    select 1 from public.lab_location_position_events pe
    where pe.batch_id = lab_production_batches.id
      and pe.organization_id = lab_production_batches.organization_id
  )
  and not exists (
    select 1 from public.lab_location_positions lp
    where lp.batch_id = lab_production_batches.id
      and lp.organization_id = lab_production_batches.organization_id
  )
  and not exists (
    select 1 from public.lab_production_batches child
    where child.parent_batch_id = lab_production_batches.id
      and child.organization_id = lab_production_batches.organization_id
  )
);

commit;