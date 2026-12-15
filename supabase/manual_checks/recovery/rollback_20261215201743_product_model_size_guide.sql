-- Vuelta atrás de 20261215201743_product_model_size_guide.
--
-- Devuelve los tres cuerpos exactos de antes y quita lo nuevo. Las estaturas
-- y el reach que el equipo ya guardó se quedan en la ficha de cada producto:
-- son datos suyos, y sin estas funciones nadie los lee. El ERP que ya sabe de
-- la guía muestra entonces su error al guardarla; la tienda deja de recibir
-- «fit» y no arma la guía.
begin;

CREATE OR REPLACE FUNCTION public.get_public_product_model_v1(p_tenant_id uuid, p_product_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_model_id uuid;
  v_name text;
  v_axes jsonb;
  v_ids uuid[];
  v_doc jsonb;
begin
  select pm.id, pm.name, pm.axes
    into v_model_id, v_name, v_axes
    from public.product_model_members mm
    join public.product_models pm
      on pm.tenant_id = mm.tenant_id
     and pm.id = mm.model_id
   where mm.tenant_id = p_tenant_id
     and mm.product_id = p_product_id;
  if v_model_id is null then
    return null;
  end if;

  select array_agg(mm.product_id)
    into v_ids
    from public.product_model_members mm
   where mm.tenant_id = p_tenant_id
     and mm.model_id = v_model_id;

  with visible as (
    select to_jsonb(product) - 'cost' - 'total_count' as row,
           product.id,
           product.name
      from public.get_public_products(
             p_tenant_id := p_tenant_id,
             p_product_ids := v_ids,
             p_only_in_stock := false,
             p_limit := 200
           ) product
  )
  select case
           when count(*) > 1 and bool_or(visible.id = p_product_id) then
             jsonb_build_object(
               'id', v_model_id,
               'name', v_name,
               'axes', v_axes,
               'variants', jsonb_agg(
                 visible.row
                   || to_jsonb(fields)
                   || jsonb_build_object(
                        'options', mm.options,
                        'position', mm.position)
                 order by mm.position, visible.name))
         end
    into v_doc
    from visible
    join public.product_model_members mm
      on mm.tenant_id = p_tenant_id
     and mm.product_id = visible.id
    join public.products p
      on p.tenant_id = p_tenant_id
     and p.id = visible.id
    cross join lateral (
      select p.website_name, p.website_price, p.website_price_mode,
             p.website_image_url, p.website_image_url_optimized,
             p.website_image_urls, p.price_currency
    ) fields;

  return v_doc;
end;
$function$;

CREATE OR REPLACE FUNCTION public.product_model_detail_internal_v1(p_tenant_id uuid, p_model_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object(
           'id', pm.id,
           'name', pm.name,
           'axes', pm.axes,
           'updated_at', pm.updated_at,
           'members', coalesce((
             select jsonb_agg(
                      jsonb_build_object(
                        'product_id', p.id,
                        'name', p.name,
                        'sku', p.sku,
                        'options', mm.options,
                        'position', mm.position,
                        'price', coalesce(p.website_price, p.price),
                        'stock', coalesce(p.stock_quantity, p.inventory_qty, 0),
                        'track_stock', coalesce(p.track_stock, true),
                        'is_active', coalesce(p.is_active, true),
                        'on_website', coalesce(p.is_published, false)
                          and coalesce(p.show_on_website, false),
                        'image', coalesce(
                          nullif(btrim(p.website_image_url_optimized), ''),
                          nullif(btrim(p.image_url_optimized), ''),
                          nullif(btrim(p.website_image_url), ''),
                          nullif(btrim(p.image_url), '')))
                      order by mm.position, p.name)
               from public.product_model_members mm
               join public.products p
                 on p.tenant_id = mm.tenant_id
                and p.id = mm.product_id
              where mm.tenant_id = p_tenant_id
                and mm.model_id = pm.id
           ), '[]'::jsonb)
         )
    from public.product_models pm
   where pm.tenant_id = p_tenant_id
     and pm.id = p_model_id;
$function$;

CREATE OR REPLACE FUNCTION public.product_model_save_v1(p_tenant_id uuid, p_model jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_actor uuid := auth.uid();
  v_id uuid := nullif(btrim(coalesce(p_model ->> 'id', '')), '')::uuid;
  v_expected timestamptz :=
    nullif(btrim(coalesce(p_model ->> 'updated_at', '')), '')::timestamptz;
  v_current timestamptz;
  v_name text := btrim(coalesce(p_model ->> 'name', ''));
  v_axes_in jsonb := coalesce(p_model -> 'axes', '[]'::jsonb);
  v_members_in jsonb := coalesce(p_model -> 'members', '[]'::jsonb);
  v_axes jsonb := '[]'::jsonb;
  v_axis jsonb;
  v_axis_name text;
  v_values jsonb;
  v_axis_names text[] := '{}';
  v_member jsonb;
  v_product uuid;
  v_options_in jsonb;
  v_options jsonb;
  v_members jsonb := '[]'::jsonb;
  v_seen uuid[] := '{}';
  v_taken uuid;
begin
  perform public.catalog_assert_editor_v1(p_tenant_id);

  if length(v_name) not between 1 and 160 then
    raise exception 'product_model_invalid' using errcode = '22023',
      detail = 'name';
  end if;

  -- Los ejes: uno a tres, cada uno con nombre y sus valores en orden, sin
  -- repetir. Se guardan sin espacios de sobra.
  if jsonb_typeof(v_axes_in) is distinct from 'array'
     or jsonb_array_length(v_axes_in) not between 1 and 3 then
    raise exception 'product_model_invalid' using errcode = '22023',
      detail = 'axes';
  end if;
  for v_axis in select value from jsonb_array_elements(v_axes_in) loop
    if jsonb_typeof(v_axis) is distinct from 'object'
       or jsonb_typeof(v_axis -> 'values') is distinct from 'array' then
      raise exception 'product_model_invalid' using errcode = '22023',
        detail = 'axes';
    end if;
    v_axis_name := btrim(coalesce(v_axis ->> 'name', ''));
    if length(v_axis_name) not between 1 and 40
       or v_axis_name = any(v_axis_names)
       or jsonb_array_length(v_axis -> 'values') not between 1 and 40
       or exists (
         select 1
           from jsonb_array_elements(v_axis -> 'values') val
          where jsonb_typeof(val) is distinct from 'string'
             or length(btrim(val #>> '{}')) not between 1 and 60) then
      raise exception 'product_model_invalid' using errcode = '22023',
        detail = 'axes';
    end if;
    select jsonb_agg(btrim(val #>> '{}') order by ord)
      into v_values
      from jsonb_array_elements(v_axis -> 'values') with ordinality e(val, ord);
    if (select count(distinct val) from jsonb_array_elements_text(v_values) val)
       <> jsonb_array_length(v_values) then
      raise exception 'product_model_invalid' using errcode = '22023',
        detail = 'axes';
    end if;
    v_axes := v_axes || jsonb_build_array(
      jsonb_build_object('name', v_axis_name, 'values', v_values));
    v_axis_names := v_axis_names || v_axis_name;
  end loop;

  -- Las variantes: un producto de esta tienda (no un servicio), una vez, con
  -- un valor de cada eje que esté en su lista.
  if jsonb_typeof(v_members_in) is distinct from 'array'
     or jsonb_array_length(v_members_in) > 60 then
    raise exception 'product_model_invalid' using errcode = '22023',
      detail = 'members';
  end if;
  for v_member in select value from jsonb_array_elements(v_members_in) loop
    v_product := nullif(btrim(coalesce(v_member ->> 'product_id', '')), '')::uuid;
    v_options_in := v_member -> 'options';
    if v_product is null
       or v_product = any(v_seen)
       or jsonb_typeof(v_options_in) is distinct from 'object'
       or not exists (
         select 1
           from public.products p
          where p.tenant_id = p_tenant_id
            and p.id = v_product
            and coalesce(p.product_type, 'product') <> 'service')
       or exists (
         select 1
           from jsonb_each(v_options_in) o
          where jsonb_typeof(o.value) is distinct from 'string') then
      raise exception 'product_model_member_invalid' using errcode = '22023',
        detail = coalesce(v_product::text, '');
    end if;
    select coalesce(jsonb_object_agg(btrim(o.key), btrim(o.value)), '{}'::jsonb)
      into v_options
      from jsonb_each_text(v_options_in) o;
    if (select count(*) from jsonb_object_keys(v_options)) <> cardinality(v_axis_names) then
      raise exception 'product_model_member_invalid' using errcode = '22023',
        detail = v_product::text;
    end if;
    foreach v_axis_name in array v_axis_names loop
      if not exists (
        select 1
          from jsonb_array_elements(v_axes) ax
          cross join lateral jsonb_array_elements_text(ax -> 'values') val
         where ax ->> 'name' = v_axis_name
           and val = v_options ->> v_axis_name) then
        raise exception 'product_model_member_invalid' using errcode = '22023',
          detail = v_product::text;
      end if;
    end loop;
    select mm.model_id
      into v_taken
      from public.product_model_members mm
     where mm.tenant_id = p_tenant_id
       and mm.product_id = v_product;
    if v_taken is not null and v_taken is distinct from v_id then
      raise exception 'product_model_member_taken' using errcode = '23505',
        detail = v_product::text;
    end if;
    v_seen := v_seen || v_product;
    v_members := v_members || jsonb_build_array(
      jsonb_build_object('product_id', v_product, 'options', v_options));
  end loop;

  if (select count(distinct m.value -> 'options') from jsonb_array_elements(v_members) m)
     <> jsonb_array_length(v_members) then
    raise exception 'product_model_duplicate_options' using errcode = '23505';
  end if;

  if v_id is null then
    if jsonb_array_length(v_members) = 0 then
      raise exception 'product_model_invalid' using errcode = '22023',
        detail = 'members';
    end if;
    insert into public.product_models (tenant_id, name, axes, created_by, updated_by)
    values (p_tenant_id, v_name, v_axes, v_actor, v_actor)
    returning id into v_id;
  else
    select pm.updated_at
      into v_current
      from public.product_models pm
     where pm.tenant_id = p_tenant_id
       and pm.id = v_id
       for update;
    if not found then
      raise exception 'product_model_not_found' using errcode = 'P0002';
    end if;
    if v_expected is not null and v_current is distinct from v_expected then
      raise exception 'product_model_stale' using errcode = '40001';
    end if;
    update public.product_models pm
       set name = v_name,
           axes = v_axes,
           updated_at = clock_timestamp(),
           updated_by = v_actor
     where pm.tenant_id = p_tenant_id
       and pm.id = v_id;
  end if;

  -- Las variantes se reemplazan enteras (borrar y escribir, para que la llave
  -- única de las opciones no choque al intercambiar dos).
  delete from public.product_model_members mm
   where mm.tenant_id = p_tenant_id
     and mm.model_id = v_id;
  insert into public.product_model_members (product_id, tenant_id, model_id, options, position)
  select (m.value ->> 'product_id')::uuid,
         p_tenant_id,
         v_id,
         m.value -> 'options',
         (m.ordinality - 1)::integer
    from jsonb_array_elements(v_members) with ordinality m(value, ordinality);

  if jsonb_array_length(v_members) = 0 then
    delete from public.product_models pm
     where pm.tenant_id = p_tenant_id
       and pm.id = v_id;
    return null;
  end if;

  return public.product_model_detail_internal_v1(p_tenant_id, v_id);
end;
$function$;

drop function if exists public.product_model_size_guide_save_v1(uuid, uuid, jsonb);
drop function if exists public.product_sheet_reach_put_internal_v1(uuid, uuid, numeric);
drop function if exists public.product_sheet_number_put_internal_v1(uuid, uuid, uuid, numeric);
drop function if exists public.product_size_fits_internal_v1(uuid, uuid[]);

commit;
