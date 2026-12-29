-- Transfer parent material atomically when creating a subculture child batch.
-- Conversion factor means: child units produced per one parent unit consumed.
-- This migration is intended for the isolated hardening branch; do not apply to production without staging validation.

DROP FUNCTION IF EXISTS public.create_subculture_batch(uuid, timestamptz, numeric, text, text, text);

CREATE OR REPLACE FUNCTION public.create_subculture_batch(
  p_parent_batch_id uuid,
  p_event_date timestamptz,
  p_quantity numeric,
  p_quantity_unit text,
  p_conversion_factor numeric,
  p_stage text,
  p_description text
)
RETURNS public.lab_production_batches
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
DECLARE
  v_parent public.lab_production_batches%rowtype;
  v_order_code text;
  v_next_number integer;
  v_child public.lab_production_batches%rowtype;
  v_description text;
  v_parent_quantity_to_transfer numeric;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Se requiere una sesión autenticada.' USING errcode = '28000';
  END IF;
  IF p_parent_batch_id IS NULL OR p_event_date IS NULL THEN
    RAISE EXCEPTION 'Selecciona el lote de origen y la fecha del subcultivo.';
  END IF;
  IF p_quantity IS NULL OR p_quantity <= 0 OR p_quantity <> trunc(p_quantity) THEN
    RAISE EXCEPTION 'La cantidad del nuevo lote debe ser un entero mayor que cero.';
  END IF;
  IF p_quantity_unit IS NULL OR p_quantity_unit NOT IN ('explants','shoots','plantlets','plants') THEN
    RAISE EXCEPTION 'La unidad indicada no es válida.';
  END IF;
  IF p_conversion_factor IS NULL OR p_conversion_factor <= 0 THEN
    RAISE EXCEPTION 'El factor de conversión debe ser mayor que cero.';
  END IF;
  IF p_stage IS NULL OR p_stage NOT IN ('establishment','multiplication','rooting','acclimatization','maintenance') THEN
    RAISE EXCEPTION 'La etapa de destino no es válida para un subcultivo.';
  END IF;
  IF length(trim(coalesce(p_description,''))) < 1 OR length(trim(p_description)) > 1800 THEN
    RAISE EXCEPTION 'La descripción técnica debe tener entre 1 y 1800 caracteres.';
  END IF;

  SELECT b.* INTO v_parent
    FROM public.lab_production_batches b
   WHERE b.id = p_parent_batch_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No se encontró el lote de origen o no tienes permiso para acceder.';
  END IF;
  IF v_parent.status <> 'active' THEN
    RAISE EXCEPTION 'Solo se pueden crear sublotes desde un lote con estado Activo. Actualiza el estado cuando comience el trabajo in vitro.';
  END IF;
  IF p_quantity_unit = v_parent.quantity_unit AND p_conversion_factor <> 1 THEN
    RAISE EXCEPTION 'Cuando las unidades de origen y destino son iguales, el factor de conversión debe ser 1.';
  END IF;

  v_parent_quantity_to_transfer := p_quantity / p_conversion_factor;
  IF v_parent_quantity_to_transfer <= 0 THEN
    RAISE EXCEPTION 'La cantidad equivalente a descontar debe ser mayor que cero.';
  END IF;
  IF v_parent_quantity_to_transfer <> trunc(v_parent_quantity_to_transfer) THEN
    RAISE EXCEPTION 'La conversión debe equivaler a una cantidad entera de unidades del lote de origen. Ajusta la cantidad o el factor.';
  END IF;
  IF v_parent_quantity_to_transfer > v_parent.quantity_current THEN
    RAISE EXCEPTION 'Saldo insuficiente en el lote de origen. Disponible: % %, requerido: % %.',
      v_parent.quantity_current, v_parent.quantity_unit,
      v_parent_quantity_to_transfer, v_parent.quantity_unit;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(v_parent.order_id::text, 0));
  SELECT o.order_code INTO v_order_code
    FROM public.lab_production_orders o
   WHERE o.id = v_parent.order_id
     AND o.organization_id = v_parent.organization_id;
  IF v_order_code IS NULL THEN
    RAISE EXCEPTION 'No se encontró la orden de producción asociada.';
  END IF;

  SELECT coalesce(max((regexp_match(b.batch_code, '-L([0-9]+)$'))[1]::integer), 0) + 1
    INTO v_next_number
    FROM public.lab_production_batches b
   WHERE b.organization_id = v_parent.organization_id
     AND b.order_id = v_parent.order_id
     AND b.batch_code ~ '-L[0-9]+$';

  UPDATE public.lab_production_batches
     SET quantity_current = quantity_current - v_parent_quantity_to_transfer,
         updated_at = now()
   WHERE id = v_parent.id
     AND organization_id = v_parent.organization_id
     AND quantity_current >= v_parent_quantity_to_transfer;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'El saldo del lote de origen cambió o es insuficiente. Actualiza la información e inténtalo de nuevo.';
  END IF;

  INSERT INTO public.lab_production_batches (
    organization_id, order_id, parent_batch_id, batch_code, stage, status,
    quantity_started, quantity_current, quantity_unit, started_on, location_id, notes
  )
  VALUES (
    v_parent.organization_id, v_parent.order_id, v_parent.id,
    v_order_code || '-L' || lpad(v_next_number::text, 3, '0'),
    p_stage, 'active', p_quantity, p_quantity, p_quantity_unit,
    (p_event_date AT TIME ZONE 'America/Guayaquil')::date,
    v_parent.location_id,
    'Sublote generado por subcultivo desde ' || v_parent.batch_code || '.'
  )
  RETURNING * INTO v_child;

  v_description := trim(p_description) || ' Transferencia desde ' || v_parent.batch_code ||
    ': ' || v_parent_quantity_to_transfer::text || ' ' || v_parent.quantity_unit ||
    ' convertidos a ' || p_quantity::text || ' ' || p_quantity_unit ||
    ' (factor: ' || p_conversion_factor::text || ' ' || p_quantity_unit ||
    ' por ' || v_parent.quantity_unit || '). Sublote generado: ' || v_child.batch_code || '.';

  INSERT INTO public.lab_batch_events (
    organization_id, batch_id, event_type, event_date, quantity_delta, quantity_unit, description
  )
  VALUES (
    v_parent.organization_id, v_parent.id, 'subculture', p_event_date,
    -v_parent_quantity_to_transfer, v_parent.quantity_unit, v_description
  );

  INSERT INTO public.lab_batch_events (
    organization_id, batch_id, event_type, event_date, quantity_delta, quantity_unit, description
  )
  VALUES (
    v_child.organization_id, v_child.id, 'created', p_event_date,
    p_quantity, p_quantity_unit,
    'Lote creado por subcultivo desde ' || v_parent.batch_code ||
    '. Cantidad inicial: ' || p_quantity::text || ' ' || p_quantity_unit ||
    '. Factor de conversión aplicado: ' || p_conversion_factor::text || ' ' ||
    p_quantity_unit || ' por ' || v_parent.quantity_unit || '.'
  );

  RETURN v_child;
END;
$function$;

REVOKE ALL ON FUNCTION public.create_subculture_batch(uuid, timestamptz, numeric, text, numeric, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_subculture_batch(uuid, timestamptz, numeric, text, numeric, text, text) TO authenticated;

-- Keep the previous RPC signature during the frontend/database rolling deploy.
-- Older clients may still call the six-argument function. They can safely
-- transfer only when the source and destination units are identical; a
-- cross-unit conversion must wait for the updated UI to provide its factor.
CREATE OR REPLACE FUNCTION public.create_subculture_batch(
  p_parent_batch_id uuid,
  p_event_date timestamptz,
  p_quantity numeric,
  p_quantity_unit text,
  p_stage text,
  p_description text
)
RETURNS public.lab_production_batches
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
DECLARE
  v_parent_unit text;
BEGIN
  SELECT b.quantity_unit
    INTO v_parent_unit
    FROM public.lab_production_batches AS b
   WHERE b.id = p_parent_batch_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No se encontró el lote de origen o no tienes permiso para acceder.';
  END IF;

  IF p_quantity_unit IS DISTINCT FROM v_parent_unit THEN
    RAISE EXCEPTION 'La interfaz anterior solo admite subcultivos con la misma unidad del lote de origen. Actualiza la aplicación para usar el factor de conversión cuando cambies de unidad.';
  END IF;

  RETURN public.create_subculture_batch(
    p_parent_batch_id,
    p_event_date,
    p_quantity,
    p_quantity_unit,
    1,
    p_stage,
    p_description
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.create_subculture_batch(uuid, timestamptz, numeric, text, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_subculture_batch(uuid, timestamptz, numeric, text, text, text)
  TO authenticated;
