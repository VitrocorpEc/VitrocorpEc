-- PARCHE PROPUESTO para el PR #2 (no aplicado a ninguna base).
-- Problema: una receta aprobada no puede pasar a 'obsolete' ni siquiera por el flujo previsto,
-- porque el CHECK exige approved_by nulo fuera de 'approved' y el trigger bloquea el UPDATE.
-- Solucion: estado obsoleto alcanzable solo por RPC (Owner/Admin, solo desde 'approved'),
-- conservando quien aprobo y cuando; 'obsolete' es terminal y queda tan inmutable como 'approved'.

ALTER TABLE public.lab_media_recipes DROP CONSTRAINT IF EXISTS lab_media_recipes_approval_metadata_check;
ALTER TABLE public.lab_media_recipes ADD CONSTRAINT lab_media_recipes_approval_metadata_check CHECK (
  (validation_status = 'approved' AND approved_by IS NOT NULL AND approved_at IS NOT NULL)
  OR (validation_status IN ('draft', 'pending_review') AND approved_by IS NULL AND approved_at IS NULL)
  OR validation_status = 'obsolete'
);

CREATE OR REPLACE FUNCTION private.lab_guard_media_recipe_review_fields()
RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $function$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.validation_status IS DISTINCT FROM 'draft' OR NEW.approved_by IS NOT NULL OR NEW.approved_at IS NOT NULL THEN
      RAISE EXCEPTION 'Toda formulación nueva debe iniciar como borrador.';
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.validation_status = 'obsolete' AND NEW IS DISTINCT FROM OLD THEN
    RAISE EXCEPTION 'Una formulación obsoleta no puede modificarse; crea una nueva versión.';
  END IF;

  -- Solo 'approved' -> 'obsolete', y conservando quién aprobó y cuándo (aunque la puerta esté abierta).
  IF NEW.validation_status = 'obsolete' AND OLD.validation_status IS DISTINCT FROM 'obsolete' THEN
    IF OLD.validation_status <> 'approved' THEN
      RAISE EXCEPTION 'Solo una formulación aprobada puede pasar a obsoleta.';
    END IF;
    IF NEW.approved_by IS DISTINCT FROM OLD.approved_by OR NEW.approved_at IS DISTINCT FROM OLD.approved_at THEN
      RAISE EXCEPTION 'La obsolescencia debe conservar quién aprobó y cuándo.';
    END IF;
  END IF;

  IF NEW.validation_status IS DISTINCT FROM OLD.validation_status
     OR NEW.approved_by IS DISTINCT FROM OLD.approved_by
     OR NEW.approved_at IS DISTINCT FROM OLD.approved_at THEN
    IF COALESCE(pg_catalog.current_setting('vitrocorp.lab_recipe_review', true), '') <> 'enabled' THEN
      RAISE EXCEPTION 'El estado de revisión solo puede cambiarse mediante el workflow de aprobación.';
    END IF;
  END IF;

  IF NEW.validation_status = 'approved' AND (NEW.approved_by IS NULL OR NEW.approved_at IS NULL) THEN
    RAISE EXCEPTION 'Una formulación aprobada debe registrar responsable y fecha.';
  END IF;
  IF NEW.validation_status IN ('draft', 'pending_review') AND (NEW.approved_by IS NOT NULL OR NEW.approved_at IS NOT NULL) THEN
    RAISE EXCEPTION 'Solo una formulación aprobada u obsoleta puede conservar datos de aprobación.';
  END IF;
  RETURN NEW;
END;
$function$;

-- 'obsolete' queda bloqueada igual que 'pending_review' y 'approved'.
CREATE OR REPLACE FUNCTION private.lab_prevent_approved_media_recipe_changes()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
BEGIN
  IF OLD.validation_status IN ('pending_review', 'approved', 'obsolete')
     AND NEW IS DISTINCT FROM OLD
     AND COALESCE(pg_catalog.current_setting('vitrocorp.lab_recipe_review', true), '') <> 'enabled' THEN
    RAISE EXCEPTION 'Una formulación en revisión o aprobada está bloqueada. Solicita que se devuelva a borrador o crea una nueva versión. Una formulación obsoleta es definitiva: crea una nueva versión.';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.lab_prevent_approved_media_component_changes()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
DECLARE
  v_validation_status text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    SELECT recipe.validation_status INTO v_validation_status
      FROM public.lab_media_recipes AS recipe
     WHERE recipe.organization_id = NEW.organization_id AND recipe.id = NEW.recipe_id
     FOR KEY SHARE;
    IF v_validation_status IN ('pending_review', 'approved', 'obsolete') THEN
      RAISE EXCEPTION 'Los componentes de una formulación en revisión o aprobada están bloqueados. Las formulaciones obsoletas también están bloqueadas.';
    END IF;
    RETURN NEW;
  ELSIF TG_OP = 'DELETE' THEN
    SELECT recipe.validation_status INTO v_validation_status
      FROM public.lab_media_recipes AS recipe
     WHERE recipe.organization_id = OLD.organization_id AND recipe.id = OLD.recipe_id
     FOR KEY SHARE;
    IF v_validation_status IN ('pending_review', 'approved', 'obsolete') THEN
      RAISE EXCEPTION 'Los componentes de una formulación en revisión o aprobada están bloqueados. Las formulaciones obsoletas también están bloqueadas.';
    END IF;
    RETURN OLD;
  END IF;

  FOR v_validation_status IN
    SELECT recipe.validation_status
      FROM public.lab_media_recipes AS recipe
     WHERE (recipe.organization_id = OLD.organization_id AND recipe.id = OLD.recipe_id)
        OR (recipe.organization_id = NEW.organization_id AND recipe.id = NEW.recipe_id)
     ORDER BY recipe.organization_id, recipe.id
     FOR KEY SHARE
  LOOP
    IF v_validation_status IN ('pending_review', 'approved', 'obsolete') THEN
      RAISE EXCEPTION 'Los componentes de una formulación en revisión o aprobada están bloqueados. Las formulaciones obsoletas también están bloqueadas.';
    END IF;
  END LOOP;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.lab_prevent_approved_media_recipe_delete()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
BEGIN
  IF OLD.validation_status IN ('pending_review', 'approved', 'obsolete') THEN
    RAISE EXCEPTION 'No se puede eliminar una formulación en revisión o aprobada. Conserva su historial y crea una nueva versión. Las obsoletas tampoco se eliminan.';
  END IF;
  RETURN OLD;
END;
$function$;

CREATE OR REPLACE FUNCTION public.mark_lab_media_recipe_obsolete(p_recipe_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_recipe public.lab_media_recipes%rowtype;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Se requiere una sesión autenticada.' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO v_recipe FROM public.lab_media_recipes WHERE id = p_recipe_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No se encontró la formulación.';
  END IF;
  IF NOT private.lab_has_role(v_recipe.organization_id, ARRAY['owner', 'admin']::text[]) THEN
    RAISE EXCEPTION 'Solo Owner o Admin pueden marcar una formulación como obsoleta.';
  END IF;
  IF v_recipe.validation_status <> 'approved' THEN
    RAISE EXCEPTION 'Solo una formulación aprobada puede marcarse como obsoleta.';
  END IF;
  PERFORM pg_catalog.set_config('vitrocorp.lab_recipe_review', 'enabled', true);
  UPDATE public.lab_media_recipes
     SET validation_status = 'obsolete', updated_at = pg_catalog.now()
   WHERE id = v_recipe.id;
  -- Cerrar la puerta de inmediato para que no quede abierta el resto de la transacción.
  PERFORM pg_catalog.set_config('vitrocorp.lab_recipe_review', '', true);
END;
$function$;

REVOKE ALL ON FUNCTION public.mark_lab_media_recipe_obsolete(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_lab_media_recipe_obsolete(uuid) TO authenticated;
