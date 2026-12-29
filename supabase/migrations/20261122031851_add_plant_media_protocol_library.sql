
create table if not exists public.lab_media_protocols (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.lab_organizations(id) on delete cascade,
 protocol_code text not null,
 title text not null,
 species text,
 target_stage text,
 protocol_version text not null default '1.0',
 validation_status text not null default 'draft' check (validation_status in ('draft','pending_review','approved','obsolete')),
 linked_recipe_id uuid,
 procedure_summary text not null,
 critical_parameters text,
 source_notion_url text,
 notes text,
 created_by uuid not null default auth.uid(),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique (organization_id, protocol_code),
 constraint lab_media_protocols_recipe_fk foreign key (organization_id,linked_recipe_id)
   references public.lab_media_recipes(organization_id,id) on delete set null
);
alter table public.lab_media_protocols enable row level security;
create policy lab_media_protocols_select on public.lab_media_protocols for select to authenticated
 using (private.lab_has_role(organization_id,array['owner','admin','technician','viewer']));
create policy lab_media_protocols_insert on public.lab_media_protocols for insert to authenticated
 with check (private.lab_has_role(organization_id,array['owner','admin','technician']));
create policy lab_media_protocols_update on public.lab_media_protocols for update to authenticated
 using (private.lab_has_role(organization_id,array['owner','admin','technician']))
 with check (private.lab_has_role(organization_id,array['owner','admin','technician']));
create policy lab_media_protocols_delete on public.lab_media_protocols for delete to authenticated
 using (private.lab_has_role(organization_id,array['owner','admin']));
create index lab_media_protocols_org_stage_idx on public.lab_media_protocols(organization_id,target_stage);
