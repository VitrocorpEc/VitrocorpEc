CREATE OR REPLACE FUNCTION public.register_lab_media_preparation(
 p_organization_id uuid,
 p_preparation_code text,
 p_recipe_id uuid,
 p_recipe_name text,
 p_volume_ml numeric,
 p_prepared_on date,
 p_ph_measured numeric,
 p_sterilization_method text,
 p_sterilization_temperature numeric,
 p_sterilization_minutes integer,
 p_sterilized_at timestamp with time zone,
 p_quality_status text,
 p_notes text,
 p_components jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SET search_path TO 'public', 'private'
AS $function$
declare
 v_preparation_id uuid;
 v_component jsonb;
 v_lot public.lab_inventory_lots%rowtype;
 v_item public.lab_inventory_items%rowtype;
 v_qty numeric(14,6);
 v_movement_id uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not private.lab_has_role(p_organization_id,array['owner','admin','technician']) then raise exception 'Insufficient permissions'; end if;
 if nullif(trim(p_preparation_code),'') is null or nullif(trim(p_recipe_name),'') is null then raise exception 'Preparation code and recipe name are required'; end if;
 if p_volume_ml is null or p_volume_ml<=0 then raise exception 'Volume must be positive'; end if;
 if p_quality_status not in ('pending','approved','rejected','quarantined') then raise exception 'Invalid quality status'; end if;
 if p_components is not null and jsonb_typeof(p_components)<>'array' then raise exception 'Components must be a JSON array'; end if;

 insert into public.lab_media_preparations(organization_id,preparation_code,recipe_id,recipe_name,volume_ml,prepared_on,prepared_by,ph_measured,sterilization_method,sterilization_temperature,sterilization_minutes,sterilized_at,quality_status,notes)
 values(p_organization_id,trim(p_preparation_code),p_recipe_id,trim(p_recipe_name),p_volume_ml,coalesce(p_prepared_on,current_date),auth.uid(),p_ph_measured,nullif(trim(p_sterilization_method),''),p_sterilization_temperature,p_sterilization_minutes,p_sterilized_at,p_quality_status,nullif(trim(p_notes),'')) returning id into v_preparation_id;

 for v_component in select value from jsonb_array_elements(coalesce(p_components,'[]'::jsonb)) loop
  if nullif(v_component->>'lot_id','') is null or nullif(v_component->>'quantity_used','') is null then raise exception 'Each inventory consumption requires lot_id and quantity_used'; end if;
  v_qty:=(v_component->>'quantity_used')::numeric;
  if v_qty<=0 then raise exception 'Component quantity must be positive'; end if;
  select * into v_lot from public.lab_inventory_lots where organization_id=p_organization_id and id=(v_component->>'lot_id')::uuid for update;
  if not found then raise exception 'Inventory lot not found'; end if;
  if nullif(v_component->>'item_id','') is not null and (v_component->>'item_id')::uuid <> v_lot.item_id then
    raise exception 'Selected inventory item does not match the selected lot';
  end if;
  if v_lot.status<>'available' or v_lot.quantity_remaining<v_qty then raise exception 'Insufficient or unavailable stock for lot %',v_lot.lot_code; end if;
  select * into v_item from public.lab_inventory_items where organization_id=p_organization_id and id=v_lot.item_id;
  if not found then raise exception 'Inventory item not found'; end if;
  insert into public.lab_inventory_movements(organization_id,item_id,lot_id,movement_type,quantity,movement_date,reference,reason,recorded_by)
  values(p_organization_id,v_item.id,v_lot.id,'consumption',v_qty,coalesce(p_sterilized_at,now()),trim(p_preparation_code),'Consumo por preparación de medio: '||trim(p_recipe_name),auth.uid()) returning id into v_movement_id;
  insert into public.lab_media_preparation_components(organization_id,preparation_id,item_id,lot_id,quantity_used,unit,movement_id)
  values(p_organization_id,v_preparation_id,v_item.id,v_lot.id,v_qty,coalesce(nullif(v_component->>'unit',''),v_item.unit),v_movement_id);
 end loop;
 return v_preparation_id;
end;
$function$;