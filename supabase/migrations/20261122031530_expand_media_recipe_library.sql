
alter table public.lab_media_recipes
  add column if not exists species text,
  add column if not exists cultivar text,
  add column if not exists basal_medium text,
  add column if not exists medium_dilution text,
  add column if not exists recipe_version text not null default '1.0',
  add column if not exists validation_status text not null default 'draft',
  add column if not exists source_notion_url text,
  add column if not exists protocol_reference text,
  add column if not exists protocol_notes text;

alter table public.lab_media_recipes
  drop constraint if exists lab_media_recipes_validation_status_check;
alter table public.lab_media_recipes
  add constraint lab_media_recipes_validation_status_check
  check (validation_status in ('draft','pending_review','approved','obsolete'));

alter table public.lab_media_recipe_components
  alter column item_id drop not null,
  add column if not exists ingredient_name text,
  add column if not exists quantity_min numeric,
  add column if not exists quantity_max numeric,
  add column if not exists alternative_group text,
  add column if not exists is_optional boolean not null default false;

alter table public.lab_media_recipe_components
  drop constraint if exists lab_media_recipe_components_quantity_min_check;
alter table public.lab_media_recipe_components
  add constraint lab_media_recipe_components_quantity_min_check
  check (quantity_min is null or quantity_min > 0);
alter table public.lab_media_recipe_components
  drop constraint if exists lab_media_recipe_components_quantity_max_check;
alter table public.lab_media_recipe_components
  add constraint lab_media_recipe_components_quantity_max_check
  check (quantity_max is null or quantity_max > 0);
alter table public.lab_media_recipe_components
  drop constraint if exists lab_media_recipe_components_quantity_range_check;
alter table public.lab_media_recipe_components
  add constraint lab_media_recipe_components_quantity_range_check
  check (quantity_min is null or quantity_max is null or quantity_min <= quantity_max);

update public.lab_media_recipe_components c
set ingredient_name = i.name
from public.lab_inventory_items i
where c.item_id = i.id and c.organization_id = i.organization_id
  and (c.ingredient_name is null or btrim(c.ingredient_name) = '');

create index if not exists lab_media_recipes_org_status_idx
  on public.lab_media_recipes (organization_id, validation_status);
create index if not exists lab_media_recipes_species_idx
  on public.lab_media_recipes (organization_id, species, cultivar);
create index if not exists lab_media_recipe_components_recipe_idx
  on public.lab_media_recipe_components (organization_id, recipe_id, sequence);

create or replace function public.register_lab_media_preparation(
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
) returns uuid
language plpgsql
set search_path to 'public','private'
as $function$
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

revoke all on function public.register_lab_media_preparation(uuid,text,uuid,text,numeric,date,numeric,text,numeric,integer,timestamptz,text,text,jsonb) from public, anon;
grant execute on function public.register_lab_media_preparation(uuid,text,uuid,text,numeric,date,numeric,text,numeric,integer,timestamptz,text,text,jsonb) to authenticated;
