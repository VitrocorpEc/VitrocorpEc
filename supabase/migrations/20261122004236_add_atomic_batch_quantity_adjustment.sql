create or replace function public.adjust_batch_quantity(
  p_batch_id uuid,
  p_delta numeric,
  p_event_date timestamptz,
  p_description text
)
returns public.lab_production_batches
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  v_batch public.lab_production_batches%rowtype;
  v_new_quantity numeric;
begin
  if auth.uid() is null then
    raise exception 'Se requiere una sesión autenticada.' using errcode = '28000';
  end if;
  if p_batch_id is null or p_event_date is null then
    raise exception 'Selecciona el lote y la fecha del ajuste.';
  end if;
  if p_delta is null or p_delta = 0 then
    raise exception 'La variación debe ser distinta de cero.';
  end if;
  if length(trim(coalesce(p_description, ''))) < 1 or length(trim(p_description)) > 1800 then
    raise exception 'La justificación debe tener entre 1 y 1800 caracteres.';
  end if;

  select b.* into v_batch
    from public.lab_production_batches b
   where b.id = p_batch_id
   for update;
  if not found then
    raise exception 'No se encontró el lote o no tienes permiso para acceder.';
  end if;
  if v_batch.status not in ('active', 'paused', 'quarantined') then
    raise exception 'Solo se puede ajustar el saldo de lotes Activos, Pausados o en Cuarentena.';
  end if;

  v_new_quantity := v_batch.quantity_current + p_delta;
  if v_new_quantity < 0 then
    raise exception 'El ajuste supera el saldo disponible. Saldo actual: % %.',
      v_batch.quantity_current, v_batch.quantity_unit;
  end if;

  update public.lab_production_batches
     set quantity_current = v_new_quantity,
         updated_at = now()
   where id = v_batch.id
   returning * into v_batch;

  insert into public.lab_batch_events (
    organization_id, batch_id, event_type, event_date,
    quantity_delta, quantity_unit, description
  ) values (
    v_batch.organization_id, v_batch.id, 'count_update', p_event_date,
    p_delta, v_batch.quantity_unit, trim(p_description)
  );

  return v_batch;
end;
$function$;

revoke execute on function public.adjust_batch_quantity(uuid, numeric, timestamptz, text) from public, anon;
grant execute on function public.adjust_batch_quantity(uuid, numeric, timestamptz, text) to authenticated;