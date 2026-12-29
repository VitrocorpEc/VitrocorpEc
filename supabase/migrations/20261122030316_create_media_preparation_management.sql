
create table public.lab_media_recipes (
 id uuid primary key default gen_random_uuid(), organization_id uuid not null references public.lab_organizations(id) on delete cascade,
 recipe_code text not null, name text not null, medium_type text not null default 'custom', target_stage text,
 base_volume_ml numeric(14,3) not null default 1000 check(base_volume_ml>0), ph_target numeric(5,2), gel_type text, notes text,
 is_active boolean not null default true, created_by uuid not null default auth.uid(), created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(), unique(organization_id,id), unique(organization_id,recipe_code)
);
create table public.lab_media_recipe_components (
 id uuid primary key default gen_random_uuid(), organization_id uuid not null references public.lab_organizations(id) on delete cascade,
 recipe_id uuid not null, item_id uuid not null, quantity numeric(14,6) not null check(quantity>0), unit text not null,
 sequence integer not null default 0, notes text, created_at timestamptz not null default now(),
 foreign key(organization_id,recipe_id) references public.lab_media_recipes(organization_id,id) on delete cascade,
 foreign key(organization_id,item_id) references public.lab_inventory_items(organization_id,id),
 unique(organization_id,recipe_id,item_id)
);
create table public.lab_media_preparations (
 id uuid primary key default gen_random_uuid(), organization_id uuid not null references public.lab_organizations(id) on delete cascade,
 preparation_code text not null, recipe_id uuid, recipe_name text not null, volume_ml numeric(14,3) not null check(volume_ml>0),
 prepared_on date not null default current_date, prepared_by uuid not null default auth.uid(), ph_measured numeric(5,2),
 sterilization_method text, sterilization_temperature numeric(6,2), sterilization_minutes integer check(sterilization_minutes is null or sterilization_minutes>0),
 sterilized_at timestamptz, quality_status text not null default 'pending' check(quality_status in ('pending','approved','rejected','quarantined')),
 notes text, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 unique(organization_id,id), unique(organization_id,preparation_code),
 foreign key(organization_id,recipe_id) references public.lab_media_recipes(organization_id,id) on delete restrict
);
create table public.lab_media_preparation_components (
 id uuid primary key default gen_random_uuid(), organization_id uuid not null references public.lab_organizations(id) on delete cascade,
 preparation_id uuid not null, item_id uuid not null, lot_id uuid not null, quantity_used numeric(14,6) not null check(quantity_used>0),
 unit text not null, movement_id uuid, created_at timestamptz not null default now(),
 foreign key(organization_id,preparation_id) references public.lab_media_preparations(organization_id,id) on delete cascade,
 foreign key(organization_id,item_id) references public.lab_inventory_items(organization_id,id),
 foreign key(organization_id,lot_id) references public.lab_inventory_lots(organization_id,id),
 foreign key(movement_id) references public.lab_inventory_movements(id)
);
create index lab_media_recipe_components_recipe_idx on public.lab_media_recipe_components(organization_id,recipe_id);
create index lab_media_preparations_date_idx on public.lab_media_preparations(organization_id,prepared_on desc);
create index lab_media_preparation_components_preparation_idx on public.lab_media_preparation_components(organization_id,preparation_id);
alter table public.lab_media_recipes enable row level security;
alter table public.lab_media_recipe_components enable row level security;
alter table public.lab_media_preparations enable row level security;
alter table public.lab_media_preparation_components enable row level security;
create policy "lab_media_recipes_select" on public.lab_media_recipes for select to authenticated using(private.lab_has_role(organization_id,array['owner','admin','technician','viewer']));
create policy "lab_media_recipes_insert" on public.lab_media_recipes for insert to authenticated with check(private.lab_has_role(organization_id,array['owner','admin','technician']));
create policy "lab_media_recipes_update" on public.lab_media_recipes for update to authenticated using(private.lab_has_role(organization_id,array['owner','admin','technician'])) with check(private.lab_has_role(organization_id,array['owner','admin','technician']));
create policy "lab_media_recipes_delete" on public.lab_media_recipes for delete to authenticated using(private.lab_has_role(organization_id,array['owner','admin']));
create policy "lab_media_recipe_components_select" on public.lab_media_recipe_components for select to authenticated using(private.lab_has_role(organization_id,array['owner','admin','technician','viewer']));
create policy "lab_media_recipe_components_insert" on public.lab_media_recipe_components for insert to authenticated with check(private.lab_has_role(organization_id,array['owner','admin','technician']));
create policy "lab_media_recipe_components_update" on public.lab_media_recipe_components for update to authenticated using(private.lab_has_role(organization_id,array['owner','admin','technician'])) with check(private.lab_has_role(organization_id,array['owner','admin','technician']));
create policy "lab_media_recipe_components_delete" on public.lab_media_recipe_components for delete to authenticated using(private.lab_has_role(organization_id,array['owner','admin']));
create policy "lab_media_preparations_select" on public.lab_media_preparations for select to authenticated using(private.lab_has_role(organization_id,array['owner','admin','technician','viewer']));
create policy "lab_media_preparations_insert" on public.lab_media_preparations for insert to authenticated with check(private.lab_has_role(organization_id,array['owner','admin','technician']));
create policy "lab_media_preparations_update" on public.lab_media_preparations for update to authenticated using(private.lab_has_role(organization_id,array['owner','admin','technician'])) with check(private.lab_has_role(organization_id,array['owner','admin','technician']));
create policy "lab_media_preparation_components_select" on public.lab_media_preparation_components for select to authenticated using(private.lab_has_role(organization_id,array['owner','admin','technician','viewer']));
create policy "lab_media_preparation_components_insert" on public.lab_media_preparation_components for insert to authenticated with check(private.lab_has_role(organization_id,array['owner','admin','technician']));
grant select,insert,update,delete on public.lab_media_recipes,public.lab_media_recipe_components to authenticated;
grant select,insert,update on public.lab_media_preparations to authenticated;
grant select,insert on public.lab_media_preparation_components to authenticated;
create or replace function public.register_lab_media_preparation(
 p_organization_id uuid,p_preparation_code text,p_recipe_id uuid,p_recipe_name text,p_volume_ml numeric,p_prepared_on date,
 p_ph_measured numeric,p_sterilization_method text,p_sterilization_temperature numeric,p_sterilization_minutes integer,
 p_sterilized_at timestamptz,p_quality_status text,p_notes text,p_components jsonb
) returns uuid language plpgsql security invoker set search_path=public,private as $$
declare v_preparation_id uuid; v_component jsonb; v_lot public.lab_inventory_lots%rowtype; v_item public.lab_inventory_items%rowtype;
 v_qty numeric(14,6); v_movement_id uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not private.lab_has_role(p_organization_id,array['owner','admin','technician']) then raise exception 'Insufficient permissions'; end if;
 if nullif(trim(p_preparation_code),'') is null or nullif(trim(p_recipe_name),'') is null then raise exception 'Preparation code and recipe name are required'; end if;
 if p_volume_ml is null or p_volume_ml<=0 then raise exception 'Volume must be positive'; end if;
 if p_quality_status not in ('pending','approved','rejected','quarantined') then raise exception 'Invalid quality status'; end if;
 if p_components is null or jsonb_typeof(p_components)<>'array' or jsonb_array_length(p_components)=0 then raise exception 'At least one component is required'; end if;
 insert into public.lab_media_preparations(organization_id,preparation_code,recipe_id,recipe_name,volume_ml,prepared_on,prepared_by,ph_measured,sterilization_method,sterilization_temperature,sterilization_minutes,sterilized_at,quality_status,notes)
 values(p_organization_id,trim(p_preparation_code),p_recipe_id,trim(p_recipe_name),p_volume_ml,coalesce(p_prepared_on,current_date),auth.uid(),p_ph_measured,nullif(trim(p_sterilization_method),''),p_sterilization_temperature,p_sterilization_minutes,p_sterilized_at,p_quality_status,nullif(trim(p_notes),'')) returning id into v_preparation_id;
 for v_component in select value from jsonb_array_elements(p_components) loop
  if nullif(v_component->>'lot_id','') is null or nullif(v_component->>'quantity_used','') is null then raise exception 'Each component requires lot_id and quantity_used'; end if;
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
end; $$;
revoke all on function public.register_lab_media_preparation(uuid,text,uuid,text,numeric,date,numeric,text,numeric,integer,timestamptz,text,text,jsonb) from public,anon;
grant execute on function public.register_lab_media_preparation(uuid,text,uuid,text,numeric,date,numeric,text,numeric,integer,timestamptz,text,text,jsonb) to authenticated;
