
alter table public.lab_batch_event_corrections
  alter column corrected_by drop not null,
  add column correction_source text not null default 'application'
    check (correction_source in ('application','database_admin'));

create or replace function private.lab_audit_batch_event_description_update()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, private
as $$
begin
  if (to_jsonb(new) - 'description') is distinct from (to_jsonb(old) - 'description') then
    raise exception 'Solo se permite corregir la descripción del movimiento; los demás campos son inmutables.';
  end if;

  if new.description is distinct from old.description then
    insert into public.lab_batch_event_corrections (
      organization_id,
      batch_event_id,
      previous_description,
      corrected_description,
      corrected_by,
      correction_source
    ) values (
      new.organization_id,
      new.id,
      old.description,
      new.description,
      auth.uid(),
      case when auth.uid() is null then 'database_admin' else 'application' end
    );
  end if;

  return new;
end;
$$;
