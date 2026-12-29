drop policy if exists lab_location_positions_update on public.lab_location_positions;
create policy lab_location_positions_update on public.lab_location_positions
for update to authenticated using (private.lab_has_role(organization_id, array['owner','admin','technician']))
with check (private.lab_has_role(organization_id, array['owner','admin','technician']));
create index if not exists lab_location_positions_location_fk_idx on public.lab_location_positions(location_id);
create index if not exists lab_location_positions_batch_fk_idx on public.lab_location_positions(batch_id);