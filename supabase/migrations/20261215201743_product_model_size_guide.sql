-- Guía de tallas de un modelo (2026-12-15).
--
-- El dueño preguntó si el cuadro que se vende por tallas tenía guía (no
-- tenía) y aprobó el lienzo: cada talla dice la estatura para la que sirve,
-- una tabla corta con talla, estatura y reach, y una línea para quien queda
-- entre dos tallas. Sirve para cualquier modelo con tallas; sin estatura
-- declarada no hay guía.
--
-- Los datos son de cada variante y viven en su ficha (spec_facts), en
-- definiciones globales que ya existían y nadie llenaba:
-- * rider_height_min_cm y rider_height_max_cm: la estatura declarada;
-- * frame_geometry_measurements: el reach, en la fila «Alcance (reach)» de la
--   geometría del cuadro, junto a las otras medidas que se declaren ahí.
-- La talla no se copia a ninguna parte: es la opción de la variante en su
-- modelo (por eso no se llena frame_size_label).
--
-- La escribe el equipo en Inventario › ficha del producto › «Modelo y
-- variantes» › «Guía de tallas», una fila por talla
-- (product_model_size_guide_save_v1), y queda en todas las variantes de esa
-- talla. La tienda la recibe con el modelo (variants[].fit) y arma la guía
-- sola. La tienda publicada no lee la llave nueva: responde igual.
--
-- De paso, un modelo que otra persona guardó mientras tanto se rechaza con
-- PT409 y no con 40001: PostgREST repite un 40001 sin tope y la app recibía
-- un corte en vez del aviso (contrato de base, 2026-09-28).

begin;

set local lock_timeout = '5s';

-- ---------------------------------------------------------------------------
-- 1. Para quién es cada variante, de su propia ficha.
-- ---------------------------------------------------------------------------

-- {"height_min_cm":165,"height_max_cm":185,"reach_mm":470}, sólo con lo que
-- está declarado; un producto sin nada de esto no sale. El reach es la
-- primera fila «Alcance (reach)» con valor, en milímetros. Privada.
create or replace function public.product_size_fits_internal_v1(
  p_tenant_id uuid,
  p_product_ids uuid[]
)
returns table (
  product_id uuid,
  fit jsonb
)
language sql
stable
set search_path = public, pg_temp
as $function$
  select f.subject_id,
         jsonb_strip_nulls(jsonb_build_object(
           'height_min_cm',
             max(f.value_number) filter (where d.key = 'rider_height_min_cm'),
           'height_max_cm',
             max(f.value_number) filter (where d.key = 'rider_height_max_cm'),
           'reach_mm', max(reach.mm)))
    from public.spec_facts f
    join public.spec_definitions d
      on d.id = f.spec_definition_id
     and d.tenant_id is null
     and d.key in (
       'rider_height_min_cm', 'rider_height_max_cm', 'frame_geometry_measurements')
    left join lateral (
      select case cell.unit
               when 'mm' then cell.amount
               when 'cm' then cell.amount * 10
               when 'in' then cell.amount * 25.4
             end as mm
        from jsonb_array_elements(
               case when jsonb_typeof(f.value_json -> 'rows') = 'array'
                 then f.value_json -> 'rows' else '[]'::jsonb end
             ) with ordinality r(value, position)
        cross join lateral (
          select r.value -> 'values' ->> 'unit' as unit,
                 public.spec_rule_number_internal_v1(
                   r.value -> 'values' -> 'value') as amount
        ) cell
       where d.key = 'frame_geometry_measurements'
         and r.value -> 'values' ->> 'measure' = 'Alcance (reach)'
         and cell.unit in ('mm', 'cm', 'in')
         and cell.amount is not null
       order by r.position
       limit 1
    ) reach on true
   where f.tenant_id = p_tenant_id
     and f.subject_type = 'product'
     and f.subject_scope is null
     and f.subject_id = any(coalesce(p_product_ids, '{}'::uuid[]))
   group by f.subject_id
  having bool_or(f.value_number is not null or reach.mm is not null);
$function$;

revoke all on function public.product_size_fits_internal_v1(uuid, uuid[])
  from public, anon, authenticated, service_role;

-- La ficha de la tienda: el modelo con sus variantes, como antes
-- (20261120230000), y cada una con su «fit» si su ficha lo declara.
create or replace function public.get_public_product_model_v1(
  p_tenant_id uuid,
  p_product_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $function$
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
                   || case when sized.fit is null then '{}'::jsonb
                        else jsonb_build_object('fit', sized.fit) end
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
    left join public.product_size_fits_internal_v1(p_tenant_id, v_ids) sized
      on sized.product_id = visible.id
    cross join lateral (
      select p.website_name, p.website_price, p.website_price_mode,
             p.website_image_url, p.website_image_url_optimized,
             p.website_image_urls, p.price_currency
    ) fields;

  return v_doc;
end;
$function$;

revoke all on function public.get_public_product_model_v1(uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.get_public_product_model_v1(uuid, uuid)
  to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Lo que el equipo ve y escribe en el ERP.
-- ---------------------------------------------------------------------------

-- El modelo con todas sus variantes, como antes, y de cada una su «fit». Si
-- la ficha técnica de alguna lleva geometría (un cuadro, una bicicleta), el
-- reach corresponde y la guía ofrece su columna (reach_applies).
create or replace function public.product_model_detail_internal_v1(
  p_tenant_id uuid,
  p_model_id uuid
)
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $function$
  select jsonb_build_object(
           'id', pm.id,
           'name', pm.name,
           'axes', pm.axes,
           'updated_at', pm.updated_at,
           'reach_applies', exists (
             select 1
               from public.product_model_members mm
               join public.product_spec_bindings_internal_v1 binding
                 on binding.product_id = mm.product_id
                and binding.tenant_id = mm.tenant_id
               join public.spec_templates t on t.id = binding.template_id
               join public.spec_template_fields tf on tf.template_id = t.id
               join public.spec_definitions d
                 on d.id = tf.spec_definition_id
                and d.key = 'frame_geometry_measurements'
              where mm.tenant_id = p_tenant_id
                and mm.model_id = pm.id
                and coalesce(t.form_contract -> 'roles' ->> d.key, 'primary')
                    <> 'legacy'
           ),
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
                          nullif(btrim(p.image_url), '')),
                        'fit', sized.fit)
                      order by mm.position, p.name)
               from public.product_model_members mm
               join public.products p
                 on p.tenant_id = mm.tenant_id
                and p.id = mm.product_id
               left join public.product_size_fits_internal_v1(
                      p_tenant_id,
                      array(select every.product_id
                              from public.product_model_members every
                             where every.tenant_id = p_tenant_id
                               and every.model_id = p_model_id)) sized
                 on sized.product_id = mm.product_id
              where mm.tenant_id = p_tenant_id
                and mm.model_id = pm.id
           ), '[]'::jsonb)
         )
    from public.product_models pm
   where pm.tenant_id = p_tenant_id
     and pm.id = p_model_id;
$function$;

revoke all on function public.product_model_detail_internal_v1(uuid, uuid)
  from public, anon, authenticated, service_role;

-- Un número de la ficha de un producto, o nada (null lo quita). Lo que ya
-- dice lo mismo no se vuelve a escribir. Privada.
create or replace function public.product_sheet_number_put_internal_v1(
  p_tenant_id uuid,
  p_product_id uuid,
  p_definition_id uuid,
  p_value numeric
)
returns void
language plpgsql
set search_path = public, pg_temp
as $function$
begin
  if p_value is null then
    delete from public.spec_facts f
     where f.tenant_id = p_tenant_id
       and f.subject_type = 'product'
       and f.subject_id = p_product_id
       and f.subject_scope is null
       and f.spec_definition_id = p_definition_id;
    return;
  end if;
  insert into public.spec_facts as f (
    tenant_id, subject_type, subject_id, spec_definition_id,
    value_number, source, confirmed)
  values (
    p_tenant_id, 'product', p_product_id, p_definition_id,
    trim_scale(p_value), 'mechanic', false)
  on conflict (tenant_id, subject_type, subject_id, spec_definition_id,
               coalesce(subject_scope, ''))
  do update set value_number = excluded.value_number,
                source = excluded.source,
                confirmed = excluded.confirmed,
                updated_at = now()
   where f.value_number is distinct from excluded.value_number;
end;
$function$;

revoke all on function public.product_sheet_number_put_internal_v1(uuid, uuid, uuid, numeric)
  from public, anon, authenticated, service_role;

-- El reach de un producto en la geometría de su ficha: cambia la primera fila
-- «Alcance (reach)», la agrega si no hay, o la quita con null. Las otras
-- medidas que la ficha declara quedan como están. Privada.
create or replace function public.product_sheet_reach_put_internal_v1(
  p_tenant_id uuid,
  p_product_id uuid,
  p_reach_mm numeric
)
returns void
language plpgsql
set search_path = public, pg_temp
as $function$
declare
  v_definition uuid;
  v_version jsonb;
  v_now numeric;
  v_row jsonb;
  v_rows jsonb;
  v_next jsonb := '[]'::jsonb;
  v_found boolean := false;
  v_id text := 'reach';
  v_number integer := 1;
begin
  select (sized.fit ->> 'reach_mm')::numeric
    into v_now
    from public.product_size_fits_internal_v1(p_tenant_id, array[p_product_id]) sized;
  if v_now is not distinct from p_reach_mm then
    return;
  end if;

  select d.id, d.validation_rules -> 'rows_schema' -> 'version'
    into strict v_definition, v_version
    from public.spec_definitions d
   where d.key = 'frame_geometry_measurements'
     and d.tenant_id is null;
  select coalesce(f.value_json -> 'rows', '[]'::jsonb)
    into v_rows
    from public.spec_facts f
   where f.tenant_id = p_tenant_id
     and f.subject_type = 'product'
     and f.subject_id = p_product_id
     and f.subject_scope is null
     and f.spec_definition_id = v_definition;
  v_rows := coalesce(v_rows, '[]'::jsonb);

  for v_row in
    select r.value
      from jsonb_array_elements(v_rows) with ordinality r(value, position)
     order by r.position
  loop
    if v_row -> 'values' ->> 'measure' = 'Alcance (reach)' then
      continue when p_reach_mm is null;
      if not v_found then
        v_found := true;
        v_row := jsonb_set(v_row, '{values}', (v_row -> 'values')
          || jsonb_build_object('value', trim_scale(p_reach_mm)::text, 'unit', 'mm'));
      end if;
    end if;
    v_next := v_next || jsonb_build_array(v_row);
  end loop;
  if p_reach_mm is not null and not v_found then
    while exists (
      select 1 from jsonb_array_elements(v_next) r where r ->> 'id' = v_id) loop
      v_number := v_number + 1;
      v_id := 'reach_' || v_number;
    end loop;
    v_next := v_next || jsonb_build_array(jsonb_build_object(
      'id', v_id,
      'values', jsonb_build_object(
        'measure', 'Alcance (reach)',
        'value', trim_scale(p_reach_mm)::text,
        'unit', 'mm'),
      'sources', '[]'::jsonb));
  end if;

  if jsonb_array_length(v_next) = 0 then
    delete from public.spec_facts f
     where f.tenant_id = p_tenant_id
       and f.subject_type = 'product'
       and f.subject_id = p_product_id
       and f.subject_scope is null
       and f.spec_definition_id = v_definition;
    return;
  end if;
  insert into public.spec_facts as f (
    tenant_id, subject_type, subject_id, spec_definition_id,
    value_json, source, confirmed)
  values (
    p_tenant_id, 'product', p_product_id, v_definition,
    jsonb_build_object('schema_version', v_version, 'rows', v_next),
    'mechanic', false)
  on conflict (tenant_id, subject_type, subject_id, spec_definition_id,
               coalesce(subject_scope, ''))
  do update set value_json = excluded.value_json,
                source = excluded.source,
                confirmed = excluded.confirmed,
                updated_at = now();
end;
$function$;

revoke all on function public.product_sheet_reach_put_internal_v1(uuid, uuid, numeric)
  from public, anon, authenticated, service_role;

-- Guarda la guía de tallas de un modelo, una fila por talla:
--   {"updated_at": …, "axis": "Talla",
--    "sizes": [{"value":"S2","height_min_cm":165,"height_max_cm":185,
--               "reach_mm":470}, …]}
-- y la deja en la ficha de todas las variantes de esa talla. Un dato en null
-- se quita; uno que no viene queda como está. Devuelve el modelo, como
-- product_model_for_product_v1, y en sheet_changes la versión de la ficha de
-- cada variante antes y después (y su geometría), para que una ficha abierta
-- en el ERP siga su edición sin pisar ni perder nada. Errores con código:
-- product_model_not_found, product_model_stale,
-- product_model_guide_invalid (detail: axis | sizes | la talla con el
-- problema).
create or replace function public.product_model_size_guide_save_v1(
  p_tenant_id uuid,
  p_model_id uuid,
  p_guide jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_axis text := btrim(coalesce(p_guide ->> 'axis', ''));
  v_expected timestamptz :=
    nullif(btrim(coalesce(p_guide ->> 'updated_at', '')), '')::timestamptz;
  v_sizes jsonb := p_guide -> 'sizes';
  v_current timestamptz;
  v_axes jsonb;
  v_values jsonb;
  v_size jsonb;
  v_name text;
  v_names text[] := '{}';
  v_key text;
  v_amount numeric;
  v_products uuid[];
  v_product uuid;
  v_before jsonb;
  v_min_definition uuid;
  v_max_definition uuid;
begin
  perform public.catalog_assert_editor_v1(p_tenant_id);

  select pm.updated_at, pm.axes
    into v_current, v_axes
    from public.product_models pm
   where pm.tenant_id = p_tenant_id
     and pm.id = p_model_id
     for update;
  if not found then
    raise exception 'product_model_not_found' using errcode = 'P0002';
  end if;
  if v_expected is not null and v_current is distinct from v_expected then
    raise exception 'product_model_stale' using errcode = 'PT409';
  end if;

  select axis.value -> 'values'
    into v_values
    from jsonb_array_elements(v_axes) axis(value)
   where axis.value ->> 'name' = v_axis;
  if v_values is null then
    raise exception 'product_model_guide_invalid' using errcode = '22023',
      detail = 'axis';
  end if;

  -- Las tallas: valores de ese eje, una vez cada una, con estatura en
  -- centímetros y reach en milímetros que una persona y un cuadro pueden
  -- tener.
  if jsonb_typeof(v_sizes) is distinct from 'array'
     or jsonb_array_length(v_sizes) = 0 then
    raise exception 'product_model_guide_invalid' using errcode = '22023',
      detail = 'sizes';
  end if;
  for v_size in select value from jsonb_array_elements(v_sizes) loop
    v_name := btrim(coalesce(v_size ->> 'value', ''));
    if jsonb_typeof(v_size) is distinct from 'object'
       or v_name = any(v_names)
       or not (v_values ? v_name)
       or exists (
         select 1 from jsonb_object_keys(v_size) k
          where k not in ('value', 'height_min_cm', 'height_max_cm', 'reach_mm')) then
      raise exception 'product_model_guide_invalid' using errcode = '22023',
        detail = 'sizes';
    end if;
    v_names := v_names || v_name;
    foreach v_key in array array['height_min_cm', 'height_max_cm', 'reach_mm'] loop
      continue when coalesce(jsonb_typeof(v_size -> v_key), 'null') = 'null';
      if jsonb_typeof(v_size -> v_key) <> 'number' then
        raise exception 'product_model_guide_invalid' using errcode = '22023',
          detail = v_name;
      end if;
      v_amount := (v_size ->> v_key)::numeric;
      if (v_key = 'reach_mm' and v_amount not between 100 and 1000)
         or (v_key <> 'reach_mm' and v_amount not between 50 and 250) then
        raise exception 'product_model_guide_invalid' using errcode = '22023',
          detail = v_name;
      end if;
    end loop;
  end loop;

  -- Las mismas llaves que toma quien guarda o lee la ficha de un producto,
  -- en orden, antes de tocar nada.
  select coalesce(array_agg(mm.product_id order by mm.product_id), '{}'::uuid[])
    into v_products
    from public.product_model_members mm
   where mm.tenant_id = p_tenant_id
     and mm.model_id = p_model_id
     and mm.options ->> v_axis = any(v_names);
  foreach v_product in array v_products loop
    perform pg_advisory_xact_lock(hashtextextended(
      p_tenant_id::text || ':spec_fact:' || v_product::text, 0));
  end loop;
  perform 1
     from public.products p
    where p.tenant_id = p_tenant_id
      and p.id = any(v_products)
    order by p.id
      for update;
  select coalesce(jsonb_object_agg(p.id::text, p.spec_revision), '{}'::jsonb)
    into v_before
    from public.products p
   where p.tenant_id = p_tenant_id
     and p.id = any(v_products);

  select d.id into strict v_min_definition
    from public.spec_definitions d
   where d.key = 'rider_height_min_cm' and d.tenant_id is null;
  select d.id into strict v_max_definition
    from public.spec_definitions d
   where d.key = 'rider_height_max_cm' and d.tenant_id is null;

  for v_size in select value from jsonb_array_elements(v_sizes) loop
    for v_product in
      select mm.product_id
        from public.product_model_members mm
       where mm.tenant_id = p_tenant_id
         and mm.model_id = p_model_id
         and mm.options ->> v_axis = btrim(v_size ->> 'value')
       order by mm.product_id
    loop
      if v_size ? 'height_min_cm' then
        perform public.product_sheet_number_put_internal_v1(
          p_tenant_id, v_product, v_min_definition,
          (v_size ->> 'height_min_cm')::numeric);
      end if;
      if v_size ? 'height_max_cm' then
        perform public.product_sheet_number_put_internal_v1(
          p_tenant_id, v_product, v_max_definition,
          (v_size ->> 'height_max_cm')::numeric);
      end if;
      if v_size ? 'reach_mm' then
        perform public.product_sheet_reach_put_internal_v1(
          p_tenant_id, v_product, (v_size ->> 'reach_mm')::numeric);
      end if;
    end loop;
  end loop;

  -- Un rango al revés, también cuando una punta venía y la otra ya estaba.
  select mm.options ->> v_axis
    into v_name
    from public.product_size_fits_internal_v1(p_tenant_id, v_products) sized
    join public.product_model_members mm
      on mm.tenant_id = p_tenant_id
     and mm.product_id = sized.product_id
   where (sized.fit ->> 'height_min_cm')::numeric
         > (sized.fit ->> 'height_max_cm')::numeric
   order by mm.position
   limit 1;
  if found then
    raise exception 'product_model_guide_invalid' using errcode = '22023',
      detail = v_name;
  end if;

  -- La ficha entera de cada variante sigue siendo válida; si no, se dice aquí
  -- y no al cerrar la transacción.
  foreach v_product in array v_products loop
    perform public.spec_validate_product_internal_v1(v_product);
  end loop;

  update public.product_models pm
     set updated_at = clock_timestamp(),
         updated_by = auth.uid()
   where pm.tenant_id = p_tenant_id
     and pm.id = p_model_id;

  return public.product_model_detail_internal_v1(p_tenant_id, p_model_id)
    || jsonb_build_object('sheet_changes', coalesce((
         select jsonb_agg(jsonb_build_object(
                  'product_id', p.id,
                  'revision_before', v_before -> p.id::text,
                  'revision_after', p.spec_revision,
                  'geometry', (
                    select f.value_json
                      from public.spec_facts f
                      join public.spec_definitions d
                        on d.id = f.spec_definition_id
                       and d.key = 'frame_geometry_measurements'
                       and d.tenant_id is null
                     where f.tenant_id = p_tenant_id
                       and f.subject_type = 'product'
                       and f.subject_id = p.id
                       and f.subject_scope is null))
                  order by p.id)
           from public.products p
          where p.tenant_id = p_tenant_id
            and p.id = any(v_products)
       ), '[]'::jsonb));
end;
$function$;

revoke all on function public.product_model_size_guide_save_v1(uuid, uuid, jsonb)
  from public, anon, authenticated, service_role;
grant execute on function public.product_model_size_guide_save_v1(uuid, uuid, jsonb)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Guardar el modelo, igual que antes, con el rechazo que la app recibe.
-- ---------------------------------------------------------------------------

create or replace function public.product_model_save_v1(p_tenant_id uuid, p_model jsonb)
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
      raise exception 'product_model_stale' using errcode = 'PT409';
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

revoke all on function public.product_model_save_v1(uuid, jsonb)
  from public, anon, authenticated, service_role;
grant execute on function public.product_model_save_v1(uuid, jsonb)
  to authenticated;

commit;
