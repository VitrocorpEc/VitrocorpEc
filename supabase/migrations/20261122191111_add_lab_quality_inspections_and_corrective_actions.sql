create table public.lab_quality_records (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  batch_id uuid null,
  record_type text not null,
  title text not null,
  observed_at timestamptz not null default now(),
  severity text not null default 'moderate',
  status text not null default 'open',
  findings text not null,
  action_plan text null,
  due_date date null,
  closed_at timestamptz null,
  created_by uuid not null default auth.uid() references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint lab_quality_records_type_check check (record_type in ('inspection','nonconformity','corrective_action')),
  constraint lab_quality_records_severity_check check (severity in ('low','moderate','high','critical')),
  constraint lab_quality_records_status_check check (status in ('open','in_progress','closed')),
  constraint lab_quality_records_title_check check (char_length(btrim(title)) between 3 and 180),
  constraint lab_quality_records_findings_check check (char_length(btrim(findings)) between 3 and 4000),
  constraint lab_quality_records_action_check check (action_plan is null or char_length(btrim(action_plan)) <= 4000),
  constraint lab_quality_records_org_batch_fkey foreign key (organization_id,batch_id)
    references public.lab_production_batches(organization_id,id) on delete restrict
);

create index lab_quality_records_org_observed_idx
  on public.lab_quality_records(organization_id,observed_at desc);
create index lab_quality_records_org_status_idx
  on public.lab_quality_records(organization_id,status,record_type);

alter table public.lab_quality_records enable row level security;

create policy lab_quality_records_select
  on public.lab_quality_records for select
  to authenticated
  using (private.lab_has_role(organization_id, array['owner','admin','technician','viewer']));

create policy lab_quality_records_insert
  on public.lab_quality_records for insert
  to authenticated
  with check (private.lab_has_role(organization_id, array['owner','admin','technician'])
    and created_by = (select auth.uid()));

create policy lab_quality_records_update
  on public.lab_quality_records for update
  to authenticated
  using (private.lab_has_role(organization_id, array['owner','admin','technician']))
  with check (private.lab_has_role(organization_id, array['owner','admin','technician']));

create trigger lab_quality_records_org_immutable
  before update on public.lab_quality_records
  for each row execute function private.lab_prevent_org_change();

grant select, insert, update on public.lab_quality_records to authenticated;
