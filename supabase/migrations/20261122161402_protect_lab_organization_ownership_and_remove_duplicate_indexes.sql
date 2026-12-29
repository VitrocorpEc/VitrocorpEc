
-- Preserve organization ownership on updates for all mutable lab tables
DO $$
DECLARE
  tbl text;
BEGIN
  FOREACH tbl IN ARRAY ARRAY[
    'lab_inventory_items',
    'lab_inventory_lots',
    'lab_location_positions',
    'lab_media_preparations',
    'lab_media_protocols',
    'lab_media_recipe_components',
    'lab_media_recipes',
    'lab_purchase_order_lines',
    'lab_purchase_orders',
    'lab_suppliers'
  ]
  LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', tbl || '_org_immutable', tbl);
    EXECUTE format(
      'CREATE TRIGGER %I BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION private.lab_prevent_org_change()',
      tbl || '_org_immutable', tbl
    );
  END LOOP;
END
$$;

-- Remove only the two standalone duplicate indexes.
-- Constraint-backed indexes with foreign-key dependencies are retained.
DROP INDEX IF EXISTS public.lab_locations_org_id_id_key;
DROP INDEX IF EXISTS public.lab_production_batches_org_id_id_key;
