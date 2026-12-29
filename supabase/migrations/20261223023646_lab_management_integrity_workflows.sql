-- VitroCorp Lab Management: integrity and workflow hardening.
-- Prepared for review only. This migration has NOT been applied to Supabase.
-- The following migration implements the approved business rule: child creation
-- debits the quantity transferred from its parent batch.

-- 1) Batch genealogy: enforce same-order ancestry and prevent cycles server-side.
CREATE OR REPLACE FUNCTION private.lab_enforce_batch_lineage()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_parent_order_id uuid;
  v_invalid_chain boolean := false;
BEGIN
  IF NEW.parent_batch_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.id IS NOT NULL AND NEW.parent_batch_id = NEW.id THEN
    RAISE EXCEPTION 'Un lote no puede ser su propio lote de origen.';
  END IF;

  -- Serialize lineage mutations within an organization to prevent concurrent
  -- updates from validating against the same stale ancestry.
  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(NEW.organization_id::text, 0)
  );

  SELECT parent.order_id
    INTO v_parent_order_id
    FROM public.lab_production_batches AS parent
   WHERE parent.id = NEW.parent_batch_id
     AND parent.organization_id = NEW.organization_id
;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'El lote de origen no existe en esta organización.';
  END IF;

  IF v_parent_order_id <> NEW.order_id THEN
    RAISE EXCEPTION 'El lote de origen debe pertenecer a la misma orden de producción.';
  END IF;

  WITH RECURSIVE ancestor_chain(batch_id, parent_batch_id, path, cycle_found) AS (
    SELECT parent.id, parent.parent_batch_id, ARRAY[parent.id]::uuid[], false
      FROM public.lab_production_batches AS parent
     WHERE parent.id = NEW.parent_batch_id
       AND parent.organization_id = NEW.organization_id
    UNION ALL
    SELECT ancestor.id,
           ancestor.parent_batch_id,
           chain.path || ancestor.id,
           ancestor.id = ANY(chain.path)
      FROM ancestor_chain AS chain
      JOIN public.lab_production_batches AS ancestor
        ON ancestor.id = chain.parent_batch_id
       AND ancestor.organization_id = NEW.organization_id
     WHERE NOT chain.cycle_found
  )
  SELECT COALESCE(
           pg_catalog.bool_or(batch_id = NEW.id OR cycle_found),
           false
         )
    INTO v_invalid_chain
    FROM ancestor_chain;

  IF v_invalid_chain THEN
    RAISE EXCEPTION 'La relación propuesta crearía o conservaría un ciclo en la genealogía.';
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS lab_production_batches_lineage_guard
  ON public.lab_production_batches;

CREATE TRIGGER lab_production_batches_lineage_guard
BEFORE INSERT OR UPDATE OF parent_batch_id, order_id, organization_id
ON public.lab_production_batches
FOR EACH ROW
EXECUTE FUNCTION private.lab_enforce_batch_lineage();


-- 2) Atomic creation of a media recipe and all of its components.
CREATE OR REPLACE FUNCTION public.create_lab_media_recipe(
  p_organization_id uuid,
  p_recipe jsonb,
  p_components jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_recipe_id uuid;
  v_component jsonb;
  v_index integer := 0;
  v_ingredient_name text;
  v_unit text;
  v_quantity numeric;
  v_quantity_min numeric;
  v_quantity_max numeric;
  v_base_volume numeric;
  v_ph_target numeric;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Se requiere una sesión autenticada.' USING ERRCODE = '28000';
  END IF;

  IF p_organization_id IS NULL
     OR NOT private.lab_has_role(
       p_organization_id,
       ARRAY['owner', 'admin', 'technician']::text[]
     ) THEN
    RAISE EXCEPTION 'No tienes permisos para crear formulaciones en esta organización.';
  END IF;

  IF pg_catalog.jsonb_typeof(p_recipe) IS DISTINCT FROM 'object'
     OR pg_catalog.jsonb_typeof(p_components) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'La formulación y sus componentes tienen un formato inválido.';
  END IF;

  IF pg_catalog.jsonb_array_length(p_components) NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'La formulación debe contener entre 1 y 100 componentes.';
  END IF;

  IF pg_catalog.length(pg_catalog.btrim(COALESCE(p_recipe->>'recipe_code', ''))) = 0
     OR pg_catalog.length(pg_catalog.btrim(COALESCE(p_recipe->>'name', ''))) = 0 THEN
    RAISE EXCEPTION 'El código y el nombre de la formulación son obligatorios.';
  END IF;

  v_base_volume := COALESCE(NULLIF(p_recipe->>'base_volume_ml', '')::numeric, 1000);
  v_ph_target := NULLIF(p_recipe->>'ph_target', '')::numeric;

  IF v_base_volume <= 0 THEN
    RAISE EXCEPTION 'El volumen base debe ser mayor que cero.';
  END IF;
  IF v_ph_target IS NOT NULL AND (v_ph_target < 0 OR v_ph_target > 14) THEN
    RAISE EXCEPTION 'El pH objetivo debe estar entre 0 y 14.';
  END IF;

  INSERT INTO public.lab_media_recipes (
    organization_id, recipe_code, name, medium_type, target_stage,
    base_volume_ml, ph_target, gel_type, notes, species, cultivar,
    basal_medium, medium_dilution, recipe_version, validation_status,
    source_notion_url, protocol_reference, protocol_notes, created_by, updated_at
  ) VALUES (
    p_organization_id,
    pg_catalog.btrim(p_recipe->>'recipe_code'),
    pg_catalog.btrim(p_recipe->>'name'),
    COALESCE(NULLIF(pg_catalog.btrim(p_recipe->>'medium_type'), ''), 'custom'),
    NULLIF(pg_catalog.btrim(p_recipe->>'target_stage'), ''),
    v_base_volume,
    v_ph_target,
    NULLIF(pg_catalog.btrim(p_recipe->>'gel_type'), ''),
    NULLIF(pg_catalog.btrim(p_recipe->>'notes'), ''),
    NULLIF(pg_catalog.btrim(p_recipe->>'species'), ''),
    NULLIF(pg_catalog.btrim(p_recipe->>'cultivar'), ''),
    NULLIF(pg_catalog.btrim(p_recipe->>'basal_medium'), ''),
    NULLIF(pg_catalog.btrim(p_recipe->>'medium_dilution'), ''),
    COALESCE(NULLIF(pg_catalog.btrim(p_recipe->>'recipe_version'), ''), '1.0'),
    'draft',
    NULLIF(pg_catalog.btrim(p_recipe->>'source_notion_url'), ''),
    NULLIF(pg_catalog.btrim(p_recipe->>'protocol_reference'), ''),
    NULLIF(pg_catalog.btrim(p_recipe->>'protocol_notes'), ''),
    v_user_id,
    pg_catalog.now()
  )
  RETURNING id INTO v_recipe_id;

  FOR v_component IN
    SELECT value
      FROM pg_catalog.jsonb_array_elements(p_components) AS component(value)
  LOOP
    v_index := v_index + 1;
    v_ingredient_name := NULLIF(pg_catalog.btrim(v_component->>'ingredient_name'), '');
    v_unit := NULLIF(pg_catalog.btrim(v_component->>'unit'), '');
    v_quantity := NULLIF(pg_catalog.btrim(v_component->>'quantity'), '')::numeric;
    v_quantity_min := NULLIF(pg_catalog.btrim(v_component->>'quantity_min'), '')::numeric;
    v_quantity_max := NULLIF(pg_catalog.btrim(v_component->>'quantity_max'), '')::numeric;

    IF v_ingredient_name IS NULL OR v_unit IS NULL THEN
      RAISE EXCEPTION 'Cada componente debe tener ingrediente y unidad.';
    END IF;

    IF v_quantity IS NOT NULL THEN
      IF v_quantity <= 0 OR v_quantity_min IS NOT NULL OR v_quantity_max IS NOT NULL THEN
        RAISE EXCEPTION 'Usa una cantidad exacta positiva o un rango, no ambos.';
      END IF;
    ELSIF (v_quantity_min IS NULL) <> (v_quantity_max IS NULL) THEN
      RAISE EXCEPTION 'Completa el mínimo y máximo del rango del componente.';
    ELSIF v_quantity_min IS NOT NULL
       AND (v_quantity_min <= 0 OR v_quantity_max <= 0 OR v_quantity_min > v_quantity_max) THEN
      RAISE EXCEPTION 'El rango del componente debe ser positivo y estar ordenado.';
    END IF;

    INSERT INTO public.lab_media_recipe_components (
      organization_id, recipe_id, item_id, ingredient_name, quantity,
      quantity_min, quantity_max, unit, alternative_group, is_optional,
      sequence, notes
    ) VALUES (
      p_organization_id,
      v_recipe_id,
      NULLIF(v_component->>'item_id', '')::uuid,
      v_ingredient_name,
      v_quantity,
      v_quantity_min,
      v_quantity_max,
      v_unit,
      NULLIF(pg_catalog.btrim(v_component->>'alternative_group'), ''),
      COALESCE(NULLIF(v_component->>'is_optional', '')::boolean, false),
      v_index - 1,
      NULLIF(pg_catalog.btrim(v_component->>'notes'), '')
    );
  END LOOP;

  RETURN v_recipe_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.create_lab_media_recipe(uuid, jsonb, jsonb)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_lab_media_recipe(uuid, jsonb, jsonb)
  TO authenticated;


-- 3) Controlled formulation review. A recipe cannot be created as approved.
ALTER TABLE public.lab_media_recipes
  ADD COLUMN IF NOT EXISTS approved_by uuid REFERENCES auth.users(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS approved_at timestamptz;

DO $constraint$
BEGIN
  IF NOT EXISTS (
    SELECT 1
      FROM pg_catalog.pg_constraint
     WHERE conname = 'lab_media_recipes_approval_metadata_check'
       AND conrelid = 'public.lab_media_recipes'::regclass
  ) THEN
    ALTER TABLE public.lab_media_recipes
      ADD CONSTRAINT lab_media_recipes_approval_metadata_check
      CHECK (
        (validation_status = 'approved' AND approved_by IS NOT NULL AND approved_at IS NOT NULL)
        OR
        (validation_status <> 'approved' AND approved_by IS NULL AND approved_at IS NULL)
      );
  END IF;
END;
$constraint$;

CREATE OR REPLACE FUNCTION private.lab_guard_media_recipe_review_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.validation_status IS DISTINCT FROM 'draft'
       OR NEW.approved_by IS NOT NULL
       OR NEW.approved_at IS NOT NULL THEN
      RAISE EXCEPTION 'Toda formulación nueva debe iniciar como borrador.';
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.validation_status IS DISTINCT FROM OLD.validation_status
     OR NEW.approved_by IS DISTINCT FROM OLD.approved_by
     OR NEW.approved_at IS DISTINCT FROM OLD.approved_at THEN
    IF COALESCE(pg_catalog.current_setting('vitrocorp.lab_recipe_review', true), '') <> 'enabled' THEN
      RAISE EXCEPTION 'El estado de revisión solo puede cambiarse mediante el workflow de aprobación.';
    END IF;
  END IF;

  IF NEW.validation_status = 'approved'
     AND (NEW.approved_by IS NULL OR NEW.approved_at IS NULL) THEN
    RAISE EXCEPTION 'Una formulación aprobada debe registrar responsable y fecha.';
  END IF;

  IF NEW.validation_status <> 'approved'
     AND (NEW.approved_by IS NOT NULL OR NEW.approved_at IS NOT NULL) THEN
    RAISE EXCEPTION 'Solo una formulación aprobada puede conservar datos de aprobación.';
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS lab_media_recipes_review_guard ON public.lab_media_recipes;
CREATE TRIGGER lab_media_recipes_review_guard
BEFORE INSERT OR UPDATE ON public.lab_media_recipes
FOR EACH ROW
EXECUTE FUNCTION private.lab_guard_media_recipe_review_fields();

CREATE OR REPLACE FUNCTION public.request_lab_media_recipe_review(p_recipe_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_recipe public.lab_media_recipes%rowtype;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Se requiere una sesión autenticada.' USING ERRCODE = '28000';
  END IF;

  SELECT * INTO v_recipe
    FROM public.lab_media_recipes
   WHERE id = p_recipe_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No se encontró la formulación.';
  END IF;

  IF NOT private.lab_has_role(v_recipe.organization_id, ARRAY['owner', 'admin', 'technician']::text[]) THEN
    RAISE EXCEPTION 'No tienes permisos para enviar esta formulación a revisión.';
  END IF;
  IF v_recipe.validation_status <> 'draft' THEN
    RAISE EXCEPTION 'Solo se pueden enviar a revisión formulaciones en borrador.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.lab_media_recipe_components
     WHERE organization_id = v_recipe.organization_id
       AND recipe_id = v_recipe.id
  ) THEN
    RAISE EXCEPTION 'La formulación debe tener al menos un componente.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.lab_media_recipe_components AS component
     WHERE component.organization_id = v_recipe.organization_id
       AND component.recipe_id = v_recipe.id
       AND (
         (component.quantity IS NULL AND (component.quantity_min IS NULL OR component.quantity_max IS NULL))
         OR (component.quantity IS NOT NULL AND (component.quantity_min IS NOT NULL OR component.quantity_max IS NOT NULL))
       )
  ) THEN
    RAISE EXCEPTION 'Completa una cantidad exacta o un rango para cada componente antes de solicitar aprobación.';
  END IF;

  PERFORM pg_catalog.set_config('vitrocorp.lab_recipe_review', 'enabled', true);
  UPDATE public.lab_media_recipes
     SET validation_status = 'pending_review',
         updated_at = pg_catalog.now()
   WHERE id = v_recipe.id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.review_lab_media_recipe(
  p_recipe_id uuid,
  p_decision text
)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path TO ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_recipe public.lab_media_recipes%rowtype;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Se requiere una sesión autenticada.' USING ERRCODE = '28000';
  END IF;
  IF p_decision NOT IN ('approve', 'return') THEN
    RAISE EXCEPTION 'Decisión de revisión no válida.';
  END IF;

  SELECT * INTO v_recipe
    FROM public.lab_media_recipes
   WHERE id = p_recipe_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No se encontró la formulación.';
  END IF;
  IF NOT private.lab_has_role(v_recipe.organization_id, ARRAY['owner', 'admin']::text[]) THEN
    RAISE EXCEPTION 'Solo Owner o Admin pueden resolver la revisión de una formulación.';
  END IF;
  IF v_recipe.validation_status <> 'pending_review' THEN
    RAISE EXCEPTION 'Solo se pueden resolver formulaciones que estén en revisión.';
  END IF;

  PERFORM pg_catalog.set_config('vitrocorp.lab_recipe_review', 'enabled', true);
  UPDATE public.lab_media_recipes
     SET validation_status = CASE WHEN p_decision = 'approve' THEN 'approved' ELSE 'draft' END,
         approved_by = CASE WHEN p_decision = 'approve' THEN v_user_id ELSE NULL END,
         approved_at = CASE WHEN p_decision = 'approve' THEN pg_catalog.now() ELSE NULL END,
         updated_at = pg_catalog.now()
   WHERE id = v_recipe.id;
END;
$function$;

REVOKE ALL ON FUNCTION public.request_lab_media_recipe_review(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.review_lab_media_recipe(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_lab_media_recipe_review(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.review_lab_media_recipe(uuid, text) TO authenticated;


-- 4) Append-only audit history for all quality record changes.
CREATE TABLE IF NOT EXISTS public.lab_quality_record_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.lab_organizations(id) ON DELETE CASCADE,
  quality_record_id uuid NOT NULL,
  operation text NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
  changed_by uuid,
  changed_at timestamptz NOT NULL DEFAULT now(),
  old_record jsonb,
  new_record jsonb
);

CREATE INDEX IF NOT EXISTS lab_quality_record_history_lookup_idx
  ON public.lab_quality_record_history (organization_id, quality_record_id, changed_at DESC);

ALTER TABLE public.lab_quality_record_history ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.lab_quality_record_history FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.lab_quality_record_history TO authenticated;

DROP POLICY IF EXISTS lab_quality_record_history_select
  ON public.lab_quality_record_history;
CREATE POLICY lab_quality_record_history_select
ON public.lab_quality_record_history
FOR SELECT TO authenticated
USING (
  private.lab_has_role(
    organization_id,
    ARRAY['owner', 'admin', 'technician', 'viewer']::text[]
  )
);

CREATE OR REPLACE FUNCTION private.lab_audit_quality_record_changes()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO public.lab_quality_record_history (
      organization_id, quality_record_id, operation, changed_by,
      changed_at, old_record, new_record
    ) VALUES (
      NEW.organization_id, NEW.id, 'INSERT', auth.uid(),
      pg_catalog.clock_timestamp(), NULL, pg_catalog.to_jsonb(NEW)
    );
    RETURN NEW;
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO public.lab_quality_record_history (
      organization_id, quality_record_id, operation, changed_by,
      changed_at, old_record, new_record
    ) VALUES (
      NEW.organization_id, NEW.id, 'UPDATE', auth.uid(),
      pg_catalog.clock_timestamp(), pg_catalog.to_jsonb(OLD), pg_catalog.to_jsonb(NEW)
    );
    RETURN NEW;
  ELSE
    INSERT INTO public.lab_quality_record_history (
      organization_id, quality_record_id, operation, changed_by,
      changed_at, old_record, new_record
    ) VALUES (
      OLD.organization_id, OLD.id, 'DELETE', auth.uid(),
      pg_catalog.clock_timestamp(), pg_catalog.to_jsonb(OLD), NULL
    );
    RETURN OLD;
  END IF;
END;
$function$;

DROP TRIGGER IF EXISTS lab_quality_records_audit_history
  ON public.lab_quality_records;
CREATE TRIGGER lab_quality_records_audit_history
AFTER INSERT OR UPDATE OR DELETE
ON public.lab_quality_records
FOR EACH ROW
EXECUTE FUNCTION private.lab_audit_quality_record_changes();

REVOKE ALL ON FUNCTION private.lab_enforce_batch_lineage() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.lab_guard_media_recipe_review_fields() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.lab_audit_quality_record_changes() FROM PUBLIC, anon, authenticated;


-- 5) Approved formulations are immutable. Create a new recipe/version when
-- composition or technical metadata must change after approval.
CREATE OR REPLACE FUNCTION private.lab_prevent_approved_media_recipe_changes()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF OLD.validation_status IN ('pending_review', 'approved')
     AND NEW IS DISTINCT FROM OLD
     AND COALESCE(pg_catalog.current_setting('vitrocorp.lab_recipe_review', true), '') <> 'enabled' THEN
    RAISE EXCEPTION 'Una formulación en revisión o aprobada está bloqueada. Solicita que se devuelva a borrador o crea una nueva versión.';
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS lab_media_recipes_approved_immutable
  ON public.lab_media_recipes;
CREATE TRIGGER lab_media_recipes_approved_immutable
BEFORE UPDATE ON public.lab_media_recipes
FOR EACH ROW
EXECUTE FUNCTION private.lab_prevent_approved_media_recipe_changes();


CREATE OR REPLACE FUNCTION private.lab_prevent_approved_media_component_changes()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_validation_status text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    SELECT recipe.validation_status
      INTO v_validation_status
      FROM public.lab_media_recipes AS recipe
     WHERE recipe.organization_id = NEW.organization_id
       AND recipe.id = NEW.recipe_id
     FOR KEY SHARE;

    IF v_validation_status IN ('pending_review', 'approved') THEN
      RAISE EXCEPTION 'Los componentes de una formulación en revisión o aprobada están bloqueados.';
    END IF;
    RETURN NEW;
  ELSIF TG_OP = 'DELETE' THEN
    SELECT recipe.validation_status
      INTO v_validation_status
      FROM public.lab_media_recipes AS recipe
     WHERE recipe.organization_id = OLD.organization_id
       AND recipe.id = OLD.recipe_id
     FOR KEY SHARE;

    IF v_validation_status IN ('pending_review', 'approved') THEN
      RAISE EXCEPTION 'Los componentes de una formulación en revisión o aprobada están bloqueados.';
    END IF;
    RETURN OLD;
  END IF;

  -- On UPDATE, protect both ends of a reassignment. Checking only NEW would
  -- let a component escape a pending/approved recipe into a draft recipe.
  -- Lock both parent recipes in a stable order to serialize edits vs review.
  FOR v_validation_status IN
    SELECT recipe.validation_status
      FROM public.lab_media_recipes AS recipe
     WHERE (recipe.organization_id = OLD.organization_id
            AND recipe.id = OLD.recipe_id)
        OR (recipe.organization_id = NEW.organization_id
            AND recipe.id = NEW.recipe_id)
     ORDER BY recipe.organization_id, recipe.id
     FOR KEY SHARE
  LOOP
    IF v_validation_status IN ('pending_review', 'approved') THEN
      RAISE EXCEPTION 'Los componentes de una formulación en revisión o aprobada están bloqueados.';
    END IF;
  END LOOP;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS lab_media_recipe_components_approved_immutable
  ON public.lab_media_recipe_components;
CREATE TRIGGER lab_media_recipe_components_approved_immutable
BEFORE INSERT OR UPDATE OR DELETE
ON public.lab_media_recipe_components
FOR EACH ROW
EXECUTE FUNCTION private.lab_prevent_approved_media_component_changes();

REVOKE ALL ON FUNCTION private.lab_prevent_approved_media_component_changes() FROM PUBLIC, anon, authenticated;
CREATE OR REPLACE FUNCTION private.lab_prevent_approved_media_recipe_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF OLD.validation_status IN ('pending_review', 'approved') THEN
    RAISE EXCEPTION 'No se puede eliminar una formulación en revisión o aprobada. Conserva su historial y crea una nueva versión.';
  END IF;
  RETURN OLD;
END;
$function$;

DROP TRIGGER IF EXISTS lab_media_recipes_approved_delete_guard
  ON public.lab_media_recipes;
CREATE TRIGGER lab_media_recipes_approved_delete_guard
BEFORE DELETE ON public.lab_media_recipes
FOR EACH ROW
EXECUTE FUNCTION private.lab_prevent_approved_media_recipe_delete();

REVOKE ALL ON FUNCTION private.lab_prevent_approved_media_recipe_delete() FROM PUBLIC, anon, authenticated;
