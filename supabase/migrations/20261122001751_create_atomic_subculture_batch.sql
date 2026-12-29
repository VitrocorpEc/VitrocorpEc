
create or replace function public.create_subculture_batch(
  p_parent_batch_id uuid,
  p_event_date timestamptz,
  p_quantity numeric,
  p_quantity_unit text,
  p_stage text,
  p_description text
)
returns public.lab_production_batches
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  v_parent public.lab_production_batches%rowtype;
  v_order_code text;
  v_next_number integer;
  v_child public.lab_production_batches%rowtype;
  v_description text;
begin
  if auth.uid() is null then
    raise exception 'Se requiere una sesión autenticada.' using errcode = '28000';
  end if;

  if p_parent_batch_id is null or p_event_date is null then
    raise exception 'Selecciona el lote de origen y la fecha del subcultivo.';
  end if;

  if p_quantity is null or p_quantity <= 0 or p_quantity <> trunc(p_quantity) then
    raise exception 'La cantidad del nuevo lote debe ser un entero mayor que cero.';
  end if;

  if p_quantity_unit not in ('explants','shoots','plantlets','plants') then
    raise exception 'La unidad indicada no es válida.';
  end if;

  if p_stage not in ('establishment','multiplication','rooting','acclimatization','maintenance') then
    raise exception 'La etapa de destino no es válida para un subcultivo.';
  end if;

  if length(trim(coalesce(p_description,''))) < 1 or length(trim(p_description)) > 1800 then
    raise exception 'La descripción técnica debe tener entre 1 y 1800 caracteres.';
  end if;

  select b.*
    into v_parent
    from public.lab_production_batches b
   where b.id = p_parent_batch_id
   for update;

  if not found then
    raise exception 'No se encontró el lote de origen o no tienes permiso para acceder.';
  end if;

  if v_parent.status <> 'active' then
    raise exception 'Solo se pueden crear sublotes desde un lote con estado Activo. Actualiza el estado cuando comience el trabajo in vitro.';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(v_parent.order_id::text, 0));

  select o.order_code
    into v_order_code
    from public.lab_production_orders o
   where o.id = v_parent.order_id
     and o.organization_id = v_parent.organization_id;

  if v_order_code is null then
    raise exception 'No se encontró la orden de producción asociada.';
  end if;

  select coalesce(max((regexp_match(b.batch_code, '-L([0-9]+)$'))[1]::integer), 0) + 1
    into v_next_number
    from public.lab_production_batches b
   where b.organization_id = v_parent.organization_id
     and b.order_id = v_parent.order_id
     and b.batch_code ~ '-L[0-9]+$';

  insert into public.lab_production_batches (
    organization_id, order_id, parent_batch_id, batch_code, stage, status,
    quantity_started, quantity_current, quantity_unit, started_on,
    location_id, notes
  )
  values (
    v_parent.organization_id, v_parent.order_id, v_parent.id,
    v_order_code || '-L' || lpad(v_next_number::text, 3, '0'),
    p_stage, 'active', p_quantity, p_quantity, p_quantity_unit,
    (p_event_date at time zone 'America/Guayaquil')::date,
    v_parent.location_id,
    'Sublote generado por subcultivo desde ' || v_parent.batch_code || '.'
  )
  returning * into v_child;

  v_description := trim(p_description) || ' Sublote generado: ' || v_child.batch_code ||
    ' (' || p_quantity::text || ' ' || p_quantity_unit || ').';

  insert into public.lab_batch_events (
    organization_id, batch_id, event_type, event_date, description
  )
  values (
    v_parent.organization_id, v_parent.id, 'subculture', p_event_date, v_description
  );

  insert into public.lab_batch_events (
    organization_id, batch_id, event_type, event_date, description
  )
  values (
    v_child.organization_id, v_child.id, 'created', p_event_date,
    'Lote creado por subcultivo desde ' || v_parent.batch_code ||
    '. Cantidad inicial: ' || p_quantity::text || ' ' || p_quantity_unit || '.'
  );

  return v_child;
end;
$function$;

revoke all on function public.create_subculture_batch(uuid, timestamptz, numeric, text, text, text) from public;
revoke all on function public.create_subculture_batch(uuid, timestamptz, numeric, text, text, text) from anon;
grant execute on function public.create_subculture_batch(uuid, timestamptz, numeric, text, text, text) to authenticated;
