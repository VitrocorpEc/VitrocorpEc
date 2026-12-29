create unique index if not exists lab_locations_org_id_id_key on public.lab_locations(organization_id,id);
create unique index if not exists lab_production_batches_org_id_id_key on public.lab_production_batches(organization_id,id);
alter table public.lab_location_positions drop constraint if exists lab_location_positions_location_id_fkey;
alter table public.lab_location_positions drop constraint if exists lab_location_positions_batch_id_fkey;
alter table public.lab_location_positions add constraint lab_location_positions_location_org_fkey
  foreign key (organization_id,location_id) references public.lab_locations(organization_id,id) on delete restrict;
alter table public.lab_location_positions add constraint lab_location_positions_batch_org_fkey
  foreign key (organization_id,batch_id) references public.lab_production_batches(organization_id,id) on delete restrict;