-- El asistente contra las pantallas (inspección del 2026-12-15).
--
-- 1. Demanda: el riesgo de quiebre y «lo que nunca se vende» sumaban la línea
--    del trabajo MÁS la misma línea en su factura, y los presupuestos anulados,
--    borrados o sin facturar. Una sola función, con lo facturado que vale.
-- 2. Atención de mañana: lo que vence hoy salía «vencido».
-- 3. Ventas emitidas sin estado: sumaban las facturas anuladas.
-- 4. Compras: los totales y el saldo del período sumaban borradores y anuladas.
-- 5. Caja (v3): los cobros con tarjeta que Transbank no ha depositado salían
--    como fondos disponibles. La v2 queda hasta que el gateway use la v3.
begin;
set local lock_timeout = '5s';

create or replace function public.product_units_sold_internal_v1(
  p_tenant_id uuid, p_days integer)
returns table (product_id uuid, units numeric)
language sql
stable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  -- La línea de un trabajo terminado es la misma línea de su factura: contar
  -- las dos duplicaba, y contar la del trabajo sola trae lo que nadie aprobó.
  select (item.value ->> 'product_id')::uuid,
    sum(coalesce((item.value ->> 'quantity')::numeric, 0))
  from public.sales_invoices invoice
    cross join lateral jsonb_array_elements(
      case when jsonb_typeof(invoice.items) = 'array'
        then invoice.items else '[]'::jsonb end) item(value)
  where invoice.tenant_id = p_tenant_id
    and invoice.voided_at is null
    and lower(coalesce(invoice.status, '')) not in (
      'draft','borrador','cancelled','canceled','cancelado','cancelada','anulado','anulada')
    and public.tenant_business_date(p_tenant_id, invoice.date)
      >= public.tenant_business_date(p_tenant_id) - p_days
    and (item.value ->> 'product_id') ~ '^[0-9a-f-]{36}$'
  group by 1;
$function$;
revoke all on function public.product_units_sold_internal_v1(uuid, integer)
  from public, anon, authenticated, service_role;
comment on function public.product_units_sold_internal_v1(uuid, integer) is
  'Unidades de cada producto en facturas de venta vigentes de los últimos N días. Única definición de demanda del asistente; interna, quien la llama ya resolvió el taller.';

CREATE OR REPLACE FUNCTION public.assistant_find_inventory_risks_v1(p_query text, p_risk text, p_limit integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_authority record;
  v_query text;
  v_items jsonb;
  v_total integer;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_role, authority.permissions, authority.capabilities,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_require_capability_internal_v1(
    'ai.read.operational'
  ) authority;
  if octet_length(coalesce(p_query, '')) > 240
     or p_risk is null
     or p_risk not in ('any', 'low_stock', 'out_of_stock')
     or p_limit is null or p_limit not between 1 and 10 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_query := nullif(public.assistant_normalize_query_internal_v1(p_query), '');

  with demanda as materialized (
    select sold.product_id, sold.units
    from public.product_units_sold_internal_v1(v_authority.tenant_id, 90) sold
  ), ultimo_proveedor as materialized (
    select distinct on ((item ->> 'product_id')::uuid)
      (item ->> 'product_id')::uuid product_id,
      supplier.name supplier_name
    from public.purchase_invoices invoice
      cross join lateral jsonb_array_elements(invoice.items) item
      left join public.suppliers supplier
        on supplier.id = invoice.supplier_id
       and supplier.tenant_id = invoice.tenant_id
    where invoice.tenant_id = v_authority.tenant_id
      -- Un borrador o una compra anulada no es una compra a ese proveedor.
      and lower(coalesce(invoice.status, '')) not in (
        'draft','borrador','cancelled','canceled','cancelado','cancelada','anulado','anulada')
      and jsonb_typeof(invoice.items) = 'array'
      and (item ->> 'product_id') ~ '^[0-9a-f-]{36}$'
    order by (item ->> 'product_id')::uuid, invoice.date desc nulls last
  ), candidates as materialized (
    select product.id entity_id, product.name, product.sku,
      coalesce(product.category_name, product.category) category,
      case when coalesce(product.is_set, false)
        then public.get_full_sets_count(product.id)
        else coalesce(product.stock_quantity, product.inventory_qty, 0)
      end stock,
      greatest(coalesce(product.min_stock_level, 0), 0) minimum_stock,
      coalesce(product.is_set, false) is_set,
      product.updated_at,
      concat_ws(' ', product.name, product.sku, product.brand,
        product.category_name, product.category) searchable
    from public.products product
    where product.tenant_id = v_authority.tenant_id
      and product.is_active is true
      and coalesce(product.track_stock, true) is true
      and coalesce(product.is_service, false) is false
      and coalesce(product.purchase_treatment, 'inventory') = 'inventory'
  ), classified as materialized (
    select candidate.*, 
      case when candidate.stock <= 0 then 'out_of_stock' else 'low_stock' end risk,
      floor(coalesce(demanda.units, 0))::integer sold_recently,
      ultimo_proveedor.supplier_name
    from candidates candidate
      left join demanda on demanda.product_id = candidate.entity_id
      left join ultimo_proveedor on ultimo_proveedor.product_id = candidate.entity_id
    where candidate.stock <= 0 or candidate.stock <= candidate.minimum_stock
  ), matched as materialized (
    select classified.*,
      -- Para llegar al mínimo, o un mes de lo que se movió: lo que sea mayor.
      greatest(
        classified.minimum_stock - classified.stock,
        ceil(classified.sold_recently / 3.0)::integer,
        0
      ) suggested_order
    from classified
    where (p_risk = 'any' or classified.risk = p_risk)
      and (v_query is null or not exists (
        select 1 from regexp_split_to_table(v_query, ' +') token
        where position(token in public.assistant_normalize_query_internal_v1(
          classified.searchable
        )) = 0
      ))
  ), page as (
    -- El corte va ANTES de construir el resultado. Contando por ventana, el
    -- plan tenía que materializar, ordenar y numerar las 1.013 filas en cada
    -- llamada; en producción eso subió de ~400 ms a 2.5 s y una llamada murió
    -- a los 5.003 ms con `tool_source_unavailable`. El total se cuenta aparte,
    -- que es una agregación sin orden sobre el mismo CTE ya materializado.
    select matched.entity_id, matched.name, matched.sku, matched.category,
      matched.stock, matched.minimum_stock, matched.risk, matched.is_set,
      matched.updated_at, matched.sold_recently, matched.suggested_order,
      matched.supplier_name
    from matched
    order by
      case when matched.sold_recently > 0 then 0 else 1 end,
      case matched.risk when 'out_of_stock' then 0 else 1 end,
      matched.sold_recently desc,
      matched.stock,
      matched.minimum_stock desc,
      matched.updated_at desc nulls last,
      matched.name,
      matched.entity_id
    limit p_limit
  )
  select
    (
      select coalesce(jsonb_agg(jsonb_build_object(
        'entityId', page.entity_id,
        'name', public.assistant_truncate_utf8_internal_v1(page.name, 160),
        'sku', nullif(public.assistant_truncate_utf8_internal_v1(
          coalesce(page.sku, ''), 80), ''),
        'category', nullif(public.assistant_truncate_utf8_internal_v1(
          coalesce(page.category, ''), 100), ''),
        'stock', page.stock,
        'minimumStock', page.minimum_stock,
        'risk', page.risk,
        'isSet', page.is_set,
        'updatedAt', page.updated_at,
        'soldRecently', page.sold_recently,
        'suggestedOrder', page.suggested_order,
        'supplierName', nullif(public.assistant_truncate_utf8_internal_v1(
          coalesce(page.supplier_name, ''), 120), '')
      )), '[]'::jsonb)
      from page
    ),
    (select count(*) from matched)
  into v_items, v_total;

  return public.assistant_tool_envelope_internal_v1(
    v_authority.tenant_id, v_items, v_total > p_limit, v_total
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.assistant_search_inventory_v7(p_query text, p_category text, p_availability text, p_technical_predicates jsonb, p_operational_predicates jsonb, p_sort_field text, p_sort_direction text, p_limit integer, p_selection_mode text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_authority record;
  v_query text;
  v_category text;
  v_predicate jsonb;
  v_translated_values jsonb;
  v_untranslated integer;
  v_applied_predicates jsonb := '[]'::jsonb;
  v_dropped_predicates integer := 0;
  v_field text;
  v_operator text;
  v_values jsonb;
  v_definition record;
  v_fields text[] := array[]::text[];
  v_operational_predicate jsonb;
  v_operational_field text;
  v_operational_operator text;
  v_operational_values jsonb;
  v_operational_fields text[] := array[]::text[];
  v_items jsonb;
  v_total integer;
  v_inferred jsonb;
  v_inferred_predicates jsonb;
  v_inferred_categories uuid[];
  v_model_predicates jsonb := '[]'::jsonb;
  v_relaxations integer := 0;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_role, authority.permissions, authority.capabilities,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_require_capability_internal_v1(
    'ai.read.operational'
  ) authority;

  if octet_length(coalesce(p_query, '')) > 240
     or octet_length(coalesce(p_category, '')) > 160
     or p_availability is null
     or p_availability not in ('any', 'in_stock', 'low_stock', 'out_of_stock')
     or jsonb_typeof(p_technical_predicates) <> 'array'
     or jsonb_array_length(p_technical_predicates) > 8
     or jsonb_typeof(p_operational_predicates) <> 'array'
     or jsonb_array_length(p_operational_predicates) > 6
     or p_sort_field is null
     or p_sort_field not in ('relevance','name','stock','minimum_stock','price','margin','sold_recently')
     or p_sort_direction is null
     or p_sort_direction not in ('asc','desc')
     or (p_sort_field = 'relevance' and p_sort_direction <> 'desc')
     or p_limit not between 1 and 10
     or p_selection_mode is null
     or p_selection_mode not in ('all_matches','top_n') then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_query := nullif(public.assistant_normalize_query_internal_v1(p_query), '');
  v_category := nullif(
    public.assistant_normalize_query_internal_v1(p_category), ''
  );
  if v_category is not null and not exists (
    select 1
    from public.product_categories category
    where category.tenant_id = v_authority.tenant_id
      and category.is_active is true
      and (
        public.assistant_normalize_query_internal_v1(category.name) = v_category
        or public.assistant_normalize_query_internal_v1(category.full_path) = v_category
      )
  ) then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;

  for v_predicate in
    select value
    from jsonb_array_elements(p_technical_predicates) item(value)
  loop
    if jsonb_typeof(v_predicate) <> 'object'
       or not (
         v_predicate ? 'field' and v_predicate ? 'operator'
         and v_predicate ? 'values'
       )
       or jsonb_typeof(v_predicate -> 'field') <> 'string'
       or jsonb_typeof(v_predicate -> 'operator') <> 'string'
       or jsonb_typeof(v_predicate -> 'values') <> 'array'
       or exists (
         select 1 from jsonb_object_keys(v_predicate) key
         where key not in ('field', 'operator', 'values')
       ) then
      raise exception 'Invalid AI tool arguments' using errcode = '22023';
    end if;
    v_field := btrim(v_predicate ->> 'field');
    v_operator := v_predicate ->> 'operator';
    v_values := v_predicate -> 'values';
    select definition.data_type, definition.allowed_values
    into v_definition
    from public.spec_definitions definition
    where definition.key = v_field
      and (
        definition.tenant_id is null
        or definition.tenant_id = v_authority.tenant_id
      )
      and definition.is_filterable is true
    order by (definition.tenant_id is not null) desc
    limit 1;
    if not found
       or v_field !~ '^[a-z][a-z0-9_]{1,63}$'
       or v_field = any(v_fields)
       or v_operator not in (
         'eq','neq','lt','lte','gt','gte','between','in','contains'
       )
       or jsonb_array_length(v_values) not between 1 and 10
       or (v_operator = 'between' and jsonb_array_length(v_values) <> 2)
       or (
         v_operator not in ('between','in')
         and jsonb_array_length(v_values) <> 1
       )
       or (v_definition.data_type = 'number' and (
         v_operator not in ('eq','neq','lt','lte','gt','gte','between','in')
         or exists (
           select 1 from jsonb_array_elements(v_values) requested(value)
           where jsonb_typeof(requested.value) <> 'number'
         )
       ))
       or (v_definition.data_type = 'boolean' and (
         v_operator not in ('eq','neq')
         or exists (
           select 1 from jsonb_array_elements(v_values) requested(value)
           where jsonb_typeof(requested.value) <> 'boolean'
         )
       ))
       or (v_definition.data_type in ('single_select','multi_select') and (
         v_operator not in ('eq','neq','in','contains')
         or exists (
           select 1
           from jsonb_array_elements(v_values) requested(value)
           where jsonb_typeof(requested.value) <> 'string'
         )
       ))
       or (v_definition.data_type = 'text' and (
         v_operator not in ('eq','neq','in','contains')
         or exists (
           select 1 from jsonb_array_elements(v_values) requested(value)
           where jsonb_typeof(requested.value) <> 'string'
             or octet_length(requested.value #>> '{}') not between 1 and 120
         )
       ))
       or v_definition.data_type not in (
         'number','boolean','single_select','multi_select','text'
       ) then
      raise exception 'Invalid AI tool arguments' using errcode = '22023';
    end if;
    v_fields := array_append(v_fields, v_field);

    -- Interpretar antes de actuar. El operador habla como habla: «caja
    -- inglesa», «cuadrado», «hollowtech». El vocabulario guarda la entrada
    -- completa. Traducir eso es trabajo del buscador, no del operador: se
    -- resuelve contra `allowed_values` y recién ahí se filtra.
    if v_definition.data_type in ('single_select', 'multi_select')
       and v_operator in ('eq', 'neq', 'in')
       and jsonb_array_length(v_definition.allowed_values) > 0 then
      -- Un término que calza con varias entradas NO es un problema: es un
      -- filtro más ancho. «cuadrado» calza con JIS y con ISO, y los dos son
      -- cuadrados — se devuelven los dos. Rendirse ahí sería esconderle al
      -- operador stock que sí sirve.
      select jsonb_agg(distinct candidata), count(*) filter (where sin_traduccion)
      into v_translated_values, v_untranslated
      from (
        select
          jsonb_array_elements(
            public.assistant_resolve_select_value_internal_v1(
              v_definition.allowed_values, pedido.value #>> '{}'
            )
          ) as candidata,
          false as sin_traduccion
        from jsonb_array_elements(v_values) as pedido(value)
        union all
        select null::jsonb, true
        from jsonb_array_elements(v_values) as pedido(value)
        where jsonb_array_length(
          public.assistant_resolve_select_value_internal_v1(
            v_definition.allowed_values, pedido.value #>> '{}'
          )
        ) = 0
      ) resolucion
      where candidata is not null or sin_traduccion;

      -- Sólo se descarta el predicado cuando NINGÚN término se pudo traducir.
      -- Pedir tres cosas y equivocarse en una devuelve las otras dos.
      if v_translated_values is null
         or jsonb_array_length(v_translated_values) = 0 then
        v_dropped_predicates := v_dropped_predicates + 1;
        continue;
      end if;

      v_values := v_translated_values;
      -- Con más de una candidata la comparación pasa a ser de pertenencia.
      if v_operator = 'eq' and jsonb_array_length(v_values) > 1 then
        v_operator := 'in';
      end if;
    end if;

    v_applied_predicates := v_applied_predicates || jsonb_build_array(
      jsonb_build_object(
        'field', v_field, 'operator', v_operator, 'values', v_values
      )
    );
  end loop;

  -- El resto de la función filtra con los predicados ya traducidos.
  p_technical_predicates := v_applied_predicates;

  -- El operador escribe una frase, no predicados. Cuando el modelo no arma
  -- ninguno, el servidor traduce esa frase contra el registro de vocabulario y
  -- los hechos reales, y filtra con lo que reconoce. Las palabras que sobran se
  -- descartan: el filtro de texto exige que *cada* palabra esté en el nombre
  -- del producto, así que dejar «dame» o «caja» dentro devolvía cero.
  -- Los productos sin ficha no se pierden: el resolvedor de predicados admite
  -- `identity_fallback`, que reconoce la medida en el propio nombre.
  -- La traducción corre siempre que haya frase, no sólo cuando el modelo se
  -- abstuvo de armar predicados: lo que el modelo mande no puede decidir si el
  -- servidor entiende o no la frase del operador. Los predicados del modelo
  -- mandan sobre su propio campo; la frase sólo aporta los campos que él no
  -- tocó, y el texto libre se reduce a lo que no se pudo traducir.
  if v_query is not null then
    v_inferred := public.assistant_infer_technical_predicates_internal_v1(
      v_authority.tenant_id, p_query
    );
    v_inferred_predicates := coalesce(v_inferred -> 'predicates', '[]'::jsonb);
    -- La frase nombró una rama del catálogo —«discos de freno», «motores»—.
    -- Esas palabras se consumen para que no maten el filtro de texto, así que
    -- tienen que volver como lo que son: un filtro de categoría. Sin esto,
    -- «discos de freno de 160» calzaba 23 productos —siete rotores por ficha y
    -- dieciséis por traer «160» en el nombre, entre ellos bielas y cadenas—.
    select array_agg((category.value #>> '{}')::uuid)
    into v_inferred_categories
    from jsonb_array_elements(
      coalesce(v_inferred -> 'categories', '[]'::jsonb)
    ) category(value);

    v_model_predicates := p_technical_predicates;
    if jsonb_array_length(v_inferred_predicates) > 0 then
      -- Sobre un mismo campo manda el valor deducido, no el del modelo: el
      -- deducido salió de `spec_definition_values`, así que existe con
      -- certeza, mientras que el del modelo es una abreviatura suya —«BSA»
      -- por «BSA / Caja inglesa 34,8 mm (1.37\") x 24»— que al no traducir
      -- filtra a cero. Los campos que la frase no menciona los conserva él.
      select coalesce(jsonb_agg(kept.value), '[]'::jsonb)
      into p_technical_predicates
      from jsonb_array_elements(p_technical_predicates) kept(value)
      where not exists (
        select 1
        from jsonb_array_elements(v_inferred_predicates) inferred(value)
        where inferred.value ->> 'field' = kept.value ->> 'field'
      );
      v_model_predicates := p_technical_predicates;
      p_technical_predicates := v_model_predicates || v_inferred_predicates;
    end if;

    -- El texto se reemplaza por el residuo en cuanto la frase aportó ALGO:
    -- un filtro técnico o el nombre de una rama. «Cuáles son los 5 motores más
    -- caros» no tiene filtro técnico, pero «motores» sí nombra una rama; si el
    -- texto se conservaba, el buscador exigía la palabra «motores» dentro del
    -- nombre del producto y devolvía cero teniendo treinta y cuatro.
    --
    -- Sólo se toca el texto cuando algo se tradujo. Si no, «VP-BC73» sigue
    -- siendo una búsqueda por identidad y no se puede borrar.
    if jsonb_array_length(v_inferred_predicates) > 0
       or v_inferred_categories is not null then
      v_query := nullif(btrim(v_inferred ->> 'residual'), '');
    end if;
  end if;

  for v_operational_predicate in
    select value
    from jsonb_array_elements(p_operational_predicates) item(value)
  loop
    if jsonb_typeof(v_operational_predicate) <> 'object'
       or not (
         v_operational_predicate ? 'field'
         and v_operational_predicate ? 'operator'
         and v_operational_predicate ? 'values'
       )
       or jsonb_typeof(v_operational_predicate -> 'field') <> 'string'
       or jsonb_typeof(v_operational_predicate -> 'operator') <> 'string'
       or jsonb_typeof(v_operational_predicate -> 'values') <> 'array'
       or exists (
         select 1 from jsonb_object_keys(v_operational_predicate) key
         where key not in ('field', 'operator', 'values')
       ) then
      raise exception 'Invalid AI tool arguments' using errcode = '22023';
    end if;
    v_operational_field := btrim(v_operational_predicate ->> 'field');
    v_operational_operator := v_operational_predicate ->> 'operator';
    v_operational_values := v_operational_predicate -> 'values';
    if v_operational_field not in ('stock', 'minimum_stock', 'price', 'sold_recently')
       or v_operational_field = any(v_operational_fields)
       or v_operational_operator not in (
         'eq','neq','lt','lte','gt','gte','between','in'
       )
       or jsonb_array_length(v_operational_values) not between 1 and 10
       or (
         v_operational_operator = 'between'
         and jsonb_array_length(v_operational_values) <> 2
       )
       or (
         v_operational_operator not in ('between','in')
         and jsonb_array_length(v_operational_values) <> 1
       )
       or exists (
         select 1
         from jsonb_array_elements(v_operational_values) requested(value)
         where jsonb_typeof(requested.value) <> 'number'
       ) then
      raise exception 'Invalid AI tool arguments' using errcode = '22023';
    end if;
    v_operational_fields := array_append(
      v_operational_fields, v_operational_field
    );
  end loop;

  -- Si la combinación completa no calza nada, el filtro más débil sobra: se
  -- suelta y se vuelve a preguntar. Los predicados deducidos vienen ordenados
  -- por cuánta ficha tiene cargada cada campo, así que el último es siempre el
  -- que menos respalda el catálogo.
  --
  -- Caso real del dueño, 2026-08-21: «caja inglesa de 68 mm con eje cuadrado de
  -- 118 mm» deducía los cuatro filtros correctos y devolvía cero, porque
  -- `spindle_interface_accepted` tiene ficha en cinco productos y ninguno era
  -- un motor. Rendirse ahí es lo contrario de lo que el operador pidió.
  loop
    with recursive selected_category as materialized (
      select category.id, category.name, category.full_path
      from public.product_categories category
      where v_category is not null
        and category.tenant_id = v_authority.tenant_id
        and category.is_active is true
        and (
          public.assistant_normalize_query_internal_v1(category.name) = v_category
          or public.assistant_normalize_query_internal_v1(category.full_path) = v_category
        )
      order by (
        public.assistant_normalize_query_internal_v1(category.full_path) = v_category
      ) desc, category.level desc
      limit 1
    ), category_scope as (
      select selected.id from selected_category selected
      union
      select child.id
      from public.product_categories child
      join category_scope parent on child.parent_id = parent.id
      where child.tenant_id = v_authority.tenant_id
        and child.is_active is true
    ), scoped_families as materialized (
      select distinct mapping.technical_family
      from category_scope scope
      join public.category_spec_template_scope_internal_v1 mapping
        on mapping.tenant_id = v_authority.tenant_id
       and mapping.category_id = scope.id
       and mapping.status = 'active'
      where mapping.technical_family is not null
    ), requested_predicates as materialized (
      select predicate.value ->> 'field' field_key,
        predicate.value ->> 'operator' operator,
        predicate.value -> 'values' values
      from jsonb_array_elements(p_technical_predicates) predicate(value)
    ), requested_operational_predicates as materialized (
      select predicate.value ->> 'field' field_key,
        predicate.value ->> 'operator' operator,
        predicate.value -> 'values' values
      from jsonb_array_elements(p_operational_predicates) predicate(value)
    ), recent_demand as materialized (
      -- La MISMA demanda que usa la reposición, ahora de una sola función. Sin
      -- esto, «qué tengo en stock que nunca se vende» era una carencia
      -- declarada, y es plata parada.
      select sold.product_id, sold.units
      from public.product_units_sold_internal_v1(v_authority.tenant_id, 90) sold
    ), product_surfaces as materialized (
      select product.id entity_id, product.category_id,
        mapping.technical_family, product.name, product.sku, product.brand,
        product.category_name, product.category, product.price,
        -- El costo viaja para poder responder «cuál me deja más margen», que
        -- es una pregunta de negocio corriente y no se podía contestar: el
        -- buscador exponía el precio y no el costo, así que el asistente
        -- declaraba una carencia teniendo el dato en la misma fila.
        product.cost,
        floor(coalesce(demand.units, 0))::integer sold_recently,
        product.warehouse_location, product.updated_at,
        coalesce(product.track_stock, false) tracks_inventory,
        greatest(coalesce(product.min_stock_level, 0), 0) minimum_stock,
        public.inventory_available_quantity_v1(
          product.tenant_id, product.id
        ) available_stock,
        public.assistant_normalize_query_internal_v1(concat_ws(' ',
          product.name, product.sku, product.barcode, product.brand,
          product.model, product.manufacturer, product.category_name,
          product.category, product.description
        )) search_surface,
        public.assistant_normalize_query_internal_v1(concat_ws(' ',
          product.name, product.brand, product.model, product.manufacturer,
          product.category_name, product.category
        )) identity_surface,
        unaccent(lower(concat_ws(' ', product.name, product.brand,
          product.model, product.manufacturer, product.category_name,
          product.category))) identity_raw,
        public.assistant_normalize_query_internal_v1(product.sku) sku_exact,
        public.assistant_normalize_query_internal_v1(product.barcode) barcode_exact
      from public.products_with_sets product
        left join recent_demand demand on demand.product_id = product.id
      left join public.product_spec_bindings_internal_v1 mapping
        on mapping.tenant_id = product.tenant_id and mapping.product_id = product.id
      where product.tenant_id = v_authority.tenant_id
        and product.is_active is true
    ), scoped as materialized (
      select product.*, predicate_state.technical_match
      from product_surfaces product
      cross join lateral (
        select coalesce(bool_and(source.value in (
            'product_spec','identity_fallback'
          )), true) predicates_match,
          case
            when count(*) = 0 then 'not_applicable'
            when bool_and(source.value = 'product_spec') then 'product_spec'
            else 'identity_fallback'
          end technical_match
        from requested_predicates predicate
        cross join lateral (
          select public.assistant_inventory_technical_predicate_source_internal_v1(
            v_authority.tenant_id, product.entity_id, predicate.field_key,
            predicate.operator, predicate.values, product.identity_surface,
            product.identity_raw
          ) value
        ) source
      ) predicate_state
      where predicate_state.predicates_match
        and (
          v_inferred_categories is null
          or product.category_id = any(v_inferred_categories)
        )
        and (
          v_category is null
          or product.category_id in (select id from category_scope)
          or (
            product.technical_family is not null
            and product.technical_family in (
              select technical_family from scoped_families
            )
          )
        )
        and (
          v_query is null
          or not exists (
            select 1 from regexp_split_to_table(v_query, ' +') token
            where case
              when token ~ '[0-9]' then not (
                position(
                  ' ' || token || ' ' in ' ' || product.identity_surface || ' '
                ) > 0
                or (
                  token ~ '^[0-9]+$'
                  and product.identity_raw ~ (
                    '(^|[^0-9])' || token || '([^0-9]|$)'
                  )
                )
                or product.sku_exact = token
                or product.barcode_exact = token
              )
              else position(token in product.search_surface) = 0
            end
          )
        )
    ), matched as materialized (
      select scoped.*,
        case
          when not tracks_inventory then 'not_tracked'
          when available_stock <= 0 then 'out_of_stock'
          when available_stock <= minimum_stock then 'low_stock'
          else 'in_stock'
        end availability
      from scoped
      where (
        p_availability = 'any'
        or (
          p_availability = 'in_stock'
          and tracks_inventory and available_stock > 0
        )
        or (
          p_availability = 'low_stock'
          and tracks_inventory and available_stock > 0
          and available_stock <= minimum_stock
        )
        or (
          p_availability = 'out_of_stock'
          and tracks_inventory and available_stock <= 0
        )
      )
        and not exists (
          select 1
          from requested_operational_predicates predicate
          cross join lateral (
            select case predicate.field_key
              when 'stock' then scoped.available_stock::numeric
              when 'minimum_stock' then scoped.minimum_stock::numeric
              when 'price' then scoped.price::numeric
              when 'sold_recently' then scoped.sold_recently::numeric
              else null::numeric
            end actual_value
          ) actual
          where actual.actual_value is null
            or (
              predicate.field_key in ('stock', 'minimum_stock')
              and not scoped.tracks_inventory
            )
            or not case predicate.operator
              when 'eq' then
                actual.actual_value = (predicate.values ->> 0)::numeric
              when 'neq' then
                actual.actual_value <> (predicate.values ->> 0)::numeric
              when 'lt' then
                actual.actual_value < (predicate.values ->> 0)::numeric
              when 'lte' then
                actual.actual_value <= (predicate.values ->> 0)::numeric
              when 'gt' then
                actual.actual_value > (predicate.values ->> 0)::numeric
              when 'gte' then
                actual.actual_value >= (predicate.values ->> 0)::numeric
              when 'between' then actual.actual_value between
                least(
                  (predicate.values ->> 0)::numeric,
                  (predicate.values ->> 1)::numeric
                ) and greatest(
                  (predicate.values ->> 0)::numeric,
                  (predicate.values ->> 1)::numeric
                )
              when 'in' then exists (
                select 1
                from jsonb_array_elements_text(
                  predicate.values
                ) requested(value)
                where requested.value::numeric = actual.actual_value
              )
              else false
            end
        )
    ), numbered as (
      select *,
        count(*) over()::integer matched_count,
        count(*) filter (where tracks_inventory) over()::integer tracked_count,
        coalesce(sum(available_stock) filter (
          where tracks_inventory
        ) over(), 0)::integer total_stock,
        coalesce(sum(greatest(available_stock, 0) * price) filter (
          where tracks_inventory
        ) over(), 0)::numeric inventory_retail_value,
        -- Lo que el taller tiene INVERTIDO, que es otra pregunta que la de
        -- cuánto vale a precio de venta: sólo suma lo que tiene costo cargado,
        -- para no rebajar el total con ceros que en realidad son datos que
        -- faltan.
        coalesce(sum(greatest(available_stock, 0) * cost) filter (
          where tracks_inventory and coalesce(cost, 0) > 0
        ) over(), 0)::numeric inventory_cost_value,
        count(*) filter (
          where tracks_inventory and coalesce(cost, 0) > 0
        ) over()::integer costed_count,
        avg(price) over()::numeric average_price,
        min(price) over()::numeric minimum_price,
        max(price) over()::numeric maximum_price,
        row_number() over (order by
          case
            when p_sort_field = 'stock' and p_sort_direction = 'asc'
              then available_stock
          end asc nulls last,
          case
            when p_sort_field = 'stock' and p_sort_direction = 'desc'
              then available_stock
          end desc nulls last,
          case
            when p_sort_field = 'minimum_stock' and p_sort_direction = 'asc'
              then minimum_stock
          end asc nulls last,
          case
            when p_sort_field = 'minimum_stock' and p_sort_direction = 'desc'
              then minimum_stock
          end desc nulls last,
          case
            when p_sort_field = 'sold_recently' and p_sort_direction = 'desc'
              then sold_recently
          end desc nulls last,
          case
            when p_sort_field = 'sold_recently' and p_sort_direction = 'asc'
              then sold_recently
          end asc nulls last,
          case
            when p_sort_field = 'margin' and p_sort_direction = 'desc'
              then case
                when coalesce(price, 0) > 0 and coalesce(cost, 0) > 0
                  then (price - cost) / price
                else null
              end
          end desc nulls last,
          case
            when p_sort_field = 'margin' and p_sort_direction = 'asc'
              then case
                when coalesce(price, 0) > 0 and coalesce(cost, 0) > 0
                  then (price - cost) / price
                else null
              end
          end asc nulls last,
          case
            when p_sort_field = 'price' and p_sort_direction = 'asc'
              then price
          end asc nulls last,
          case
            when p_sort_field = 'price' and p_sort_direction = 'desc'
              then price
          end desc nulls last,
          case
            when p_sort_field = 'name' and p_sort_direction = 'asc'
              then public.assistant_normalize_query_internal_v1(name)
          end asc nulls last,
          case
            when p_sort_field = 'name' and p_sort_direction = 'desc'
              then public.assistant_normalize_query_internal_v1(name)
          end desc nulls last,
          case
            when p_sort_field = 'relevance' then (
              v_query is not null
              and public.assistant_normalize_query_internal_v1(sku) = v_query
            )
          end desc nulls last,
          case
            when p_sort_field = 'relevance' then (
              v_query is not null
              and position(
                v_query in public.assistant_normalize_query_internal_v1(name)
              ) > 0
            )
          end desc nulls last,
          case when p_sort_field = 'relevance' then updated_at end desc nulls last,
          public.assistant_normalize_query_internal_v1(name), entity_id
        ) ordinal
      from matched
    )
    select coalesce(jsonb_agg(jsonb_build_object(
        'entityId', entity_id,
        'name', public.assistant_truncate_utf8_internal_v1(name, 160),
        'sku', nullif(public.assistant_truncate_utf8_internal_v1(
          coalesce(sku, ''), 80
        ), ''),
        'brand', nullif(public.assistant_truncate_utf8_internal_v1(
          coalesce(brand, ''), 100
        ), ''),
        'category', nullif(public.assistant_truncate_utf8_internal_v1(
          coalesce(category_name, category, ''), 100
        ), ''),
        'price', price,
        'cost', cost,
        'soldRecently', sold_recently,
        -- Margen sobre el precio de venta, que es como lo mira el taller.
        -- Nulo cuando falta un dato: un margen inventado es peor que ninguno.
        'marginPercent', case
          when coalesce(price, 0) > 0 and coalesce(cost, 0) > 0
            then round(((price - cost) / price * 100)::numeric, 1)
          else null
        end,
        'stock', available_stock,
        'minimumStock', minimum_stock,
        'availability', availability,
        'tracksInventory', tracks_inventory,
        'location', nullif(public.assistant_truncate_utf8_internal_v1(
          coalesce(warehouse_location, ''), 120
        ), ''),
        'technicalMatch', technical_match,
      -- La ficha viaja con el producto. Sin esto el asistente podía FILTRAR
      -- por especificaciones pero no LEERLAS: ante «qué mano de rosca tiene
      -- esta cubeta» sacaba las medidas del nombre del producto —y cuando el
      -- nombre no las traía, se iba a buscar el dato a internet en vez de a su
      -- propia bodega (2026-08-21).
      'technicalSpecs', (
        select nullif(public.assistant_truncate_utf8_internal_v1(
          string_agg(
            spec.label || ': ' || spec.value,
            ' · ' order by spec.sort_order, spec.label
          ), 600
        ), '')
        from (
          select definition.label,
            min(definition.sort_order) sort_order,
            coalesce(
              string_agg(value_row.label, ', ' order by fact_value.position),
              fact.value_text,
              fact.value_number::text,
              case when fact.value_boolean then 'Sí' when fact.value_boolean=false then 'No' end
            ) value
          from public.spec_facts fact
          join public.spec_definitions definition
            on definition.id = fact.spec_definition_id
          left join public.spec_fact_values fact_value on fact_value.fact_id = fact.id
          left join public.spec_definition_values value_row
            on value_row.id = fact_value.value_id
          where fact.tenant_id = v_authority.tenant_id
            and fact.subject_type = 'product'
            and fact.subject_id = numbered.entity_id
            and fact.subject_scope is null
            and public.spec_product_definition_is_active_internal_v1(v_authority.tenant_id,numbered.entity_id,definition.id)
          group by definition.label, fact.value_text, fact.value_number,
            fact.value_boolean
        ) spec
      ),
        'matchedCount', matched_count,
        'trackedCount', tracked_count,
        'totalStock', total_stock,
        'inventoryRetailValue', inventory_retail_value,
        'inventoryCostValue', inventory_cost_value,
        'costedCount', costed_count,
        'averagePrice', average_price,
        'minimumPrice', minimum_price,
        'maximumPrice', maximum_price
      ) order by ordinal) filter (
        where ordinal <= p_limit
      ), '[]'::jsonb),
      coalesce(max(matched_count), 0)
    into v_items, v_total
    from numbered;
    exit when v_total > 0;
    exit when v_relaxations >= 3;
    exit when jsonb_array_length(v_inferred_predicates) <= 1;
    v_inferred_predicates := v_inferred_predicates
      - (jsonb_array_length(v_inferred_predicates) - 1);
    p_technical_predicates := v_model_predicates || v_inferred_predicates;
    v_relaxations := v_relaxations + 1;
  end loop;

  return public.assistant_tool_envelope_internal_v1(
    v_authority.tenant_id,
    v_items,
    p_selection_mode = 'all_matches' and v_total > p_limit
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.assistant_list_attention_items_v1(p_horizon text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_authority record;
  v_today date;
  v_target_date date;
  v_items jsonb;
  v_total integer;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_role, authority.permissions, authority.capabilities,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_require_capability_internal_v1(
    'ai.read.operational'
  ) authority;
  if p_horizon is null or p_horizon not in ('today', 'tomorrow') then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_today := public.tenant_business_date(v_authority.tenant_id);
  -- El horizonte dice hasta dónde mirar; «vencido» se decide siempre contra hoy.
  v_target_date := v_today
    + case when p_horizon = 'tomorrow' then 1 else 0 end;

  with candidates as materialized (
    select
      'workshop'::text source,
      case when public.tenant_business_date(job.tenant_id, job.deadline) < v_today
        then 'overdue' else 'due' end reason,
      public.assistant_truncate_utf8_internal_v1(
        concat(job.job_number, ' · ', customer.name), 160
      ) title,
      nullif(public.assistant_truncate_utf8_internal_v1(coalesce(job.client_request, ''), 500), '') detail,
      case upper(coalesce(job.priority, 'NORMAL'))
        when 'URGENTE' then 0 when 'ALTA' then 1 when 'NORMAL' then 2 else 3 end priority_rank,
      job.deadline due_at
    from public.workshop_active_jobs_internal_v1(v_authority.tenant_id) active
    join public.mechanic_jobs job
      on job.id = active.job_id and job.tenant_id = v_authority.tenant_id
    join public.customers customer
      on customer.id = job.customer_id and customer.tenant_id = job.tenant_id
    where job.deadline is not null
      and public.tenant_business_date(job.tenant_id, job.deadline) <= v_target_date
    union all
    select
      'task'::text source,
      case when public.tenant_business_date(task.tenant_id, task.due_date) < v_today
        then 'overdue' else 'due' end reason,
      public.assistant_truncate_utf8_internal_v1(task.title, 160) title,
      nullif(public.assistant_truncate_utf8_internal_v1(coalesce(task.description, ''), 500), '') detail,
      case lower(coalesce(task.priority, 'normal'))
        when 'urgent' then 0 when 'high' then 1 when 'normal' then 2 else 3 end priority_rank,
      task.due_date due_at
    from public.smart_tasks task
    where task.tenant_id = v_authority.tenant_id
      and public.smart_task_visible_to_internal_v1(
        task.visibility, task.created_by, task.assigned_to,
        v_authority.actor_user_id)
      and task.status not in ('completed', 'cancelled')
      and task.due_date is not null
      and public.tenant_business_date(task.tenant_id, task.due_date) <= v_target_date
    order by priority_rank, due_at, title
    limit 7
  ), numbered as (
    select source, reason, title, detail, priority_rank, due_at,
      row_number() over (
      order by priority_rank, due_at, title
    ) ordinal from candidates
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'source', source,
      'reason', reason,
      'title', title,
      'detail', detail,
      'priorityRank', priority_rank,
      'dueAt', due_at
    ) order by ordinal) filter (where ordinal <= 6), '[]'::jsonb),
    count(*)
  into v_items, v_total from numbered;
  return public.assistant_tool_envelope_internal_v1(
    v_authority.tenant_id, v_items, v_total > 6
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.assistant_analyze_sales_period_v2(p_basis text, p_range_mode text, p_relative_period text, p_start_date text, p_end_date text, p_invoice_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_authority record;
  v_timezone text;
  v_business_date date;
  v_start_date date;
  v_end_date date;
  v_item jsonb;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_role, authority.permissions, authority.capabilities,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.sales') authority;
  if p_basis not in ('issued','collected')
     or p_range_mode not in ('relative','absolute')
     or p_invoice_status not in ('any','open','paid','cancelled') then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  select coalesce(nullif(btrim(tenant.timezone), ''), 'America/Santiago')
  into strict v_timezone from public.tenants tenant
  where tenant.id = v_authority.tenant_id and tenant.is_active is true;
  if not exists (select 1 from pg_timezone_names zone where zone.name = v_timezone) then
    raise exception 'Tenant timezone is invalid' using errcode = '42501';
  end if;
  v_business_date := (statement_timestamp() at time zone v_timezone)::date;
  if p_range_mode = 'relative' then
    if p_relative_period not in ('today','yesterday','this_week','last_week',
        'last_7_days','this_month','last_month','this_year','last_year')
       or p_start_date is not null or p_end_date is not null then
      raise exception 'Invalid AI tool arguments' using errcode = '22023';
    end if;
    case p_relative_period
      when 'today' then v_start_date := v_business_date; v_end_date := v_business_date;
      when 'yesterday' then v_start_date := v_business_date - 1; v_end_date := v_business_date - 1;
      when 'this_week' then
        v_start_date := date_trunc('week', v_business_date::timestamp)::date;
        v_end_date := v_business_date;
      when 'last_week' then
        v_start_date := date_trunc('week', v_business_date::timestamp)::date - 7;
        v_end_date := date_trunc('week', v_business_date::timestamp)::date - 1;
      when 'last_7_days' then v_start_date := v_business_date - 6; v_end_date := v_business_date;
      when 'this_month' then
        v_start_date := date_trunc('month', v_business_date::timestamp)::date;
        v_end_date := v_business_date;
      when 'last_month' then
        v_start_date := (date_trunc('month', v_business_date::timestamp) - interval '1 month')::date;
        v_end_date := date_trunc('month', v_business_date::timestamp)::date - 1;
      when 'this_year' then
        v_start_date := date_trunc('year', v_business_date::timestamp)::date;
        v_end_date := v_business_date;
      else
        v_start_date := (date_trunc('year', v_business_date::timestamp) - interval '1 year')::date;
        v_end_date := date_trunc('year', v_business_date::timestamp)::date - 1;
    end case;
  else
    if p_relative_period is not null or p_start_date is null or p_end_date is null
       or p_start_date !~ '^\d{4}-\d{2}-\d{2}$'
       or p_end_date !~ '^\d{4}-\d{2}-\d{2}$' then
      raise exception 'Invalid AI tool arguments' using errcode = '22023';
    end if;
    begin v_start_date := p_start_date::date; v_end_date := p_end_date::date;
    exception when others then
      raise exception 'Invalid AI tool arguments' using errcode = '22023';
    end;
    if v_start_date > v_end_date or v_end_date - v_start_date > 366 then
      raise exception 'Invalid AI tool arguments' using errcode = '22023';
    end if;
  end if;

  with invoice_state as materialized (
    select invoice.id, invoice.invoice_number, invoice.customer_name,
      invoice.total, invoice.date, invoice.status,
      case
        when lower(coalesce(invoice.status, '')) in (
          'cancelled','cancelado','cancelada','anulado','anulada'
        ) then 'cancelled'
        when lower(coalesce(invoice.status, '')) in ('paid','pagado','pagada')
          or coalesce(invoice.balance, 0) <= 0 then 'paid'
        else 'open' end normalized_status
    from public.sales_invoices invoice
    where invoice.tenant_id = v_authority.tenant_id
      and lower(coalesce(invoice.status, '')) not in ('draft','borrador')
  ), period_rows as materialized (
    select invoice.id, invoice.invoice_number, invoice.customer_name,
      invoice.total invoice_total,
      case when p_basis = 'issued' then invoice.total
        else coalesce(sum(payment.amount), 0) end period_amount,
      case when p_basis = 'issued' then 1::bigint
        else count(payment.id) end event_count
    from invoice_state invoice
    left join public.sales_payments payment
      on p_basis = 'collected'
     and payment.invoice_id = invoice.id
     and payment.tenant_id = v_authority.tenant_id
     and payment.deleted_at is null and payment.amount > 0
     and (payment.date at time zone v_timezone)::date
       between v_start_date and v_end_date
    where (p_invoice_status = 'any' or invoice.normalized_status = p_invoice_status)
      and (
        -- «Emitido» sin estado es lo que vale: una anulada sólo sale si se pide.
        (p_basis = 'issued'
          and (p_invoice_status <> 'any' or invoice.normalized_status <> 'cancelled')
          and (invoice.date at time zone v_timezone)::date
          between v_start_date and v_end_date)
        or p_basis = 'collected'
      )
    group by invoice.id, invoice.invoice_number, invoice.customer_name,
      invoice.total, invoice.date
    having p_basis = 'issued' or count(payment.id) > 0
  ), ranked as materialized (
    select period_rows.id, period_rows.invoice_number,
      period_rows.customer_name, period_rows.invoice_total,
      period_rows.period_amount, period_rows.event_count,
      row_number() over (order by period_amount desc, invoice_total desc,
        invoice_number, id) ordinal
    from period_rows
  ), by_customer as materialized (
    -- El desglose por cliente vive DENTRO de esta herramienta a propósito.
    -- Existió como herramienta aparte —`rank_sales_customers`— y el modelo,
    -- teniéndola anunciada y nombrándola cuando se le preguntaba qué tenía,
    -- igual contestaba «no tengo herramienta» y nunca la ejecutó ni una vez
    -- (2026-08-21). Aquí no hay ninguna decisión nueva que tomar: es la misma
    -- herramienta que ya usa para cualquier pregunta de ventas del período.
    select coalesce(
        nullif(btrim(period_rows.customer_name), ''), 'Sin cliente registrado'
      ) customer_name,
      sum(period_rows.period_amount) amount,
      count(*)::integer invoice_count
    from period_rows
    group by 1
    having sum(period_rows.period_amount) > 0
  ), customer_rank as materialized (
    select customer_name, amount, invoice_count,
      row_number() over (order by amount desc, invoice_count desc, customer_name) ordinal
    from by_customer
  ), customer_summary as (
    select count(*)::integer customer_count,
      max(customer_name) filter (where ordinal = 1) top_customer_name,
      max(amount) filter (where ordinal = 1) top_customer_amount,
      max(invoice_count) filter (where ordinal = 1) top_customer_invoice_count,
      string_agg(
        customer_name || ' ' || to_char(amount, 'FM999G999G999') ||
          ' (' || invoice_count || ')',
        ' · ' order by ordinal
      ) filter (where ordinal <= 5) top_customers
    from customer_rank
  ), totals as (
    select count(*)::integer invoice_count,
      coalesce(sum(event_count), 0)::integer event_count,
      coalesce(sum(period_amount), 0) total_amount,
      coalesce(avg(period_amount), 0) average_per_invoice
    from ranked
  ), issued_totals as (
    -- La otra cifra del mismo período, siempre: «¿cuánto vendimos ayer?» es
    -- ambiguo en este negocio. El 2026-12-04 no se emitió ninguna factura y
    -- se cobraron $76.000 de trabajos facturados días antes; el asistente
    -- eligió lo emitido y contestó «$0».
    select count(*)::integer invoice_count,
      coalesce(sum(invoice.total), 0) total_amount
    from invoice_state invoice
    where (case when p_invoice_status = 'any'
        then invoice.normalized_status <> 'cancelled'
        else invoice.normalized_status = p_invoice_status end)
      and (invoice.date at time zone v_timezone)::date
        between v_start_date and v_end_date
  ), collected_totals as (
    select count(distinct payment.invoice_id)::integer invoice_count,
      count(payment.id)::integer event_count,
      coalesce(sum(payment.amount), 0) total_amount
    from public.sales_payments payment
    join invoice_state invoice on invoice.id = payment.invoice_id
    where payment.tenant_id = v_authority.tenant_id
      and payment.deleted_at is null and payment.amount > 0
      and (payment.date at time zone v_timezone)::date
        between v_start_date and v_end_date
      and (p_invoice_status = 'any' or invoice.normalized_status = p_invoice_status)
  )
  select jsonb_build_object(
    'basis', p_basis,
    'startDate', v_start_date,
    'endDate', v_end_date,
    'invoiceStatus', p_invoice_status,
    'invoiceCount', totals.invoice_count,
    'eventCount', totals.event_count,
    'totalAmount', totals.total_amount,
    'averagePerInvoice', totals.average_per_invoice,
    'highestInvoiceId', highest.id,
    'highestInvoiceNumber', highest.invoice_number,
    'highestInvoiceCustomerName', highest.customer_name,
    'highestInvoiceTotal', highest.invoice_total,
    'highestPeriodAmount', highest.period_amount,
    'customerCount', coalesce(customers.customer_count, 0),
    'topCustomerName', customers.top_customer_name,
    'topCustomerAmount', customers.top_customer_amount,
    'topCustomerInvoiceCount', coalesce(customers.top_customer_invoice_count, 0),
    'topCustomers', nullif(public.assistant_truncate_utf8_internal_v1(
      coalesce(customers.top_customers, ''), 480
    ), ''),
    'otherBasis', case when p_basis = 'issued' then 'collected' else 'issued' end,
    'otherBasisInvoiceCount', case when p_basis = 'issued'
      then collected.invoice_count else issued.invoice_count end,
    'otherBasisEventCount', case when p_basis = 'issued'
      then collected.event_count else issued.invoice_count end,
    'otherBasisTotalAmount', case when p_basis = 'issued'
      then collected.total_amount else issued.total_amount end
  ) into v_item
  from totals
  cross join issued_totals issued
  cross join collected_totals collected
  left join ranked highest on highest.ordinal = 1
  left join customer_summary customers on true;
  return public.assistant_tool_envelope_internal_v1(
    v_authority.tenant_id, jsonb_build_array(v_item), false
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.assistant_search_purchase_invoices_v1(p_query text, p_limit integer DEFAULT 10, p_relative_period text DEFAULT 'any'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare v_authority record; v_query text; v_items jsonb; v_total integer;
  v_timezone text; v_today date; v_start date; v_end date;
  v_matched_count integer; v_matched_total numeric; v_matched_balance numeric;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_role, authority.permissions, authority.capabilities,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_require_capability_internal_v1(
    'ai.read.purchases'
  ) authority;
  -- Un query vacío ya no es un error: significa «lístamelos». Sin esto,
  -- «qué proveedores tengo» era inexpresable y el asistente contestaba que
  -- no tenía herramienta, teniéndola (medido el 2026-08-21).
  if octet_length(coalesce(p_query, '')) > 240 or p_limit is null or p_limit not between 1 and 10 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  if p_relative_period is null or p_relative_period not in (
    'any', 'today', 'yesterday', 'this_week', 'last_week', 'last_7_days',
    'this_month', 'last_month', 'this_year', 'last_year'
  ) then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_query := public.assistant_normalize_query_internal_v1(p_query);

  -- Compras tenía búsqueda por texto pero ningún análisis por período, así que
  -- «qué le compré a mis proveedores este mes» no era expresable y el
  -- asistente contestaba que no tenía herramienta —y después mostraba facturas
  -- de otros meses—. El período y los totales verificados viven aquí, en la
  -- herramienta que el modelo ya usa para compras.
  select coalesce(nullif(btrim(tenant.timezone), ''), 'America/Santiago')
  into strict v_timezone from public.tenants tenant
  where tenant.id = v_authority.tenant_id and tenant.is_active is true;
  v_today := (statement_timestamp() at time zone v_timezone)::date;
  case p_relative_period
    when 'any' then v_start := null; v_end := null;
    when 'today' then v_start := v_today; v_end := v_today;
    when 'yesterday' then v_start := v_today - 1; v_end := v_today - 1;
    when 'this_week' then
      v_start := date_trunc('week', v_today::timestamp)::date; v_end := v_today;
    when 'last_week' then
      v_start := date_trunc('week', v_today::timestamp)::date - 7;
      v_end := date_trunc('week', v_today::timestamp)::date - 1;
    when 'last_7_days' then v_start := v_today - 6; v_end := v_today;
    when 'this_month' then
      v_start := date_trunc('month', v_today::timestamp)::date; v_end := v_today;
    when 'last_month' then
      v_start := (date_trunc('month', v_today::timestamp) - interval '1 month')::date;
      v_end := date_trunc('month', v_today::timestamp)::date - 1;
    when 'this_year' then
      v_start := date_trunc('year', v_today::timestamp)::date; v_end := v_today;
    else
      v_start := (date_trunc('year', v_today::timestamp) - interval '1 year')::date;
      v_end := date_trunc('year', v_today::timestamp)::date - 1;
  end case;

  with matched as materialized (
    select invoice.id entity_id, invoice.invoice_number, invoice.supplier_name, invoice.status,
      invoice.date, invoice.due_date, invoice.total, invoice.balance,
      invoice.receipt_state
    from public.purchase_invoice_list_read_model invoice
    where invoice.tenant_id = v_authority.tenant_id
      and (
        v_start is null
        or (invoice.date at time zone v_timezone)::date between v_start and v_end
      )
      and (v_query = '' or not exists (
      select 1 from regexp_split_to_table(v_query, ' +') token
      where position(token in public.assistant_normalize_query_internal_v1(
        concat_ws(' ', invoice.invoice_number, invoice.supplier_name, invoice.status,
          invoice.receipt_state)
      )) = 0))
    order by invoice.date desc, invoice.invoice_number limit p_limit + 1
  ), scope as materialized (
    -- Los totales se calculan sobre TODO lo que calza, no sobre la página.
    -- Un borrador o una anulada no es una compra ni una deuda: no suma, salvo
    -- que se busque justo ese estado, y nunca cuenta como saldo por pagar.
    select count(*)::integer n, coalesce(sum(invoice.total), 0) total,
      coalesce(sum(invoice.balance) filter (
        where lower(coalesce(invoice.status, '')) not in ('draft','cancelled')), 0) balance
    from public.purchase_invoice_list_read_model invoice
    where invoice.tenant_id = v_authority.tenant_id
      and (lower(coalesce(invoice.status, '')) not in ('draft','cancelled')
        or lower(invoice.status) = any (regexp_split_to_array(v_query, ' +')))
      and (
        v_start is null
        or (invoice.date at time zone v_timezone)::date between v_start and v_end
      )
      and (v_query = '' or not exists (
        select 1 from regexp_split_to_table(v_query, ' +') token
        where position(token in public.assistant_normalize_query_internal_v1(
          concat_ws(' ', invoice.invoice_number, invoice.supplier_name,
            invoice.status, invoice.receipt_state)
        )) = 0))
  ), numbered as (
    select entity_id, invoice_number, supplier_name, status, date, due_date, total, balance,
      row_number() over (order by date desc, invoice_number) ordinal
    from matched
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'entityId', entity_id,
      'invoiceNumber', public.assistant_truncate_utf8_internal_v1(invoice_number, 100),
      'supplierName', nullif(public.assistant_truncate_utf8_internal_v1(coalesce(supplier_name, ''), 160), ''),
      'status', public.assistant_truncate_utf8_internal_v1(status, 40), 'date', date, 'dueDate', due_date,
      'total', total, 'balance', balance,
      'matchedCount', (select n from scope),
      'matchedTotal', (select total from scope),
      'matchedBalance', (select balance from scope),
      'periodStart', v_start::text,
      'periodEnd', v_end::text
    ) order by ordinal) filter (where ordinal <= p_limit), '[]'::jsonb), count(*)
  into v_items, v_total from numbered;
  return public.assistant_tool_envelope_internal_v1(v_authority.tenant_id, v_items, v_total > p_limit);
end;
$function$;

CREATE OR REPLACE FUNCTION public.assistant_analyze_cash_and_receivables_v3(p_horizon text, p_limit integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_authority record; v_timezone text; v_business_date date; v_end_date date;
  v_cash_source_status text; v_book_liquid_funds_balance numeric;
  v_funds_to_receive_balance numeric;
  v_cash_account_count integer; v_receivables_source_status text;
  v_receivables_total numeric; v_overdue_receivables numeric;
  v_due_in_horizon_receivables numeric; v_no_due_date_receivables numeric;
  v_open_invoice_count integer; v_overdue_invoice_count integer;
  v_receivable_items jsonb := '[]'::jsonb; v_items jsonb;
  v_has_more boolean := false;
begin
  select authority.tenant_id, authority.actor_user_id,
    authority.authority_role, authority.permissions, authority.capabilities,
    authority.authority_fingerprint
  into strict v_authority
  from public.assistant_require_capability_internal_v1('ai.read.accounting') authority;
  if p_horizon not in ('today','next_7_days','next_30_days')
     or p_limit not between 1 and 8 then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  select coalesce(nullif(btrim(tenant.timezone), ''), 'America/Santiago')
  into strict v_timezone from public.tenants tenant
  where tenant.id = v_authority.tenant_id and tenant.is_active is true;
  if not exists (select 1 from pg_timezone_names zone where zone.name = v_timezone) then
    raise exception 'Tenant timezone is invalid' using errcode = '42501';
  end if;
  v_business_date := (statement_timestamp() at time zone v_timezone)::date;
  v_end_date := v_business_date + case p_horizon
    when 'today' then 0 when 'next_7_days' then 7 else 30 end;

  begin
    with liquid_accounts as materialized (
      -- La cuenta puente de la máquina de tarjetas (payment_terminal_profiles)
      -- es plata cobrada que Transbank todavía no deposita: se dice aparte.
      select distinct account.id, exists (
          select 1 from public.payment_terminal_profiles terminal
          where terminal.tenant_id = v_authority.tenant_id
            and terminal.clearing_account_id = account.id
        ) is_clearing
      from public.payment_methods payment_method
      join public.accounts account on account.id = payment_method.account_id
        and account.tenant_id = payment_method.tenant_id
      where payment_method.tenant_id = v_authority.tenant_id
        and payment_method.is_active is true and account.is_active is true
        and account.type = 'asset'
    ), balances as (
      select liquid_account.id, liquid_account.is_clearing,
        coalesce(sum(journal_line.debit_amount - journal_line.credit_amount)
          filter (where journal_entry.id is not null), 0) balance
      from liquid_accounts liquid_account
      left join public.journal_lines journal_line
        on journal_line.tenant_id = v_authority.tenant_id
       and journal_line.account_id = liquid_account.id
      left join public.journal_entries journal_entry
        on journal_entry.id = journal_line.entry_id
       and journal_entry.tenant_id = journal_line.tenant_id
       and lower(journal_entry.status) = 'posted'
       and journal_entry.entry_date <= statement_timestamp()
      group by liquid_account.id, liquid_account.is_clearing
    )
    select count(*)::integer,
      coalesce(sum(balance) filter (where not is_clearing), 0),
      coalesce(sum(balance) filter (where is_clearing), 0)
    into v_cash_account_count, v_book_liquid_funds_balance,
      v_funds_to_receive_balance from balances;
    v_cash_source_status := case when v_cash_account_count = 0
      then 'verifiedEmpty' else 'success' end;
  exception when others then
    v_cash_source_status := 'unavailable'; v_cash_account_count := null;
    v_book_liquid_funds_balance := null;
    v_funds_to_receive_balance := null;
  end;

  begin
    with payment_totals as materialized (
      select payment.invoice_id, public.clp_round(sum(payment.amount)) amount
      from public.sales_payments payment
      where payment.tenant_id = v_authority.tenant_id and payment.deleted_at is null
      group by payment.invoice_id
    ), credit_totals as materialized (
      select credit.sales_invoice_id invoice_id,
        public.clp_round(sum(credit.total_amount)) amount
      from public.sales_credit_notes credit
      where credit.tenant_id = v_authority.tenant_id and credit.status = 'posted'
      group by credit.sales_invoice_id
    ), refund_totals as materialized (
      select refund.sales_invoice_id invoice_id,
        public.clp_round(sum(refund.amount)) amount
      from public.sales_customer_refunds refund
      where refund.tenant_id = v_authority.tenant_id and refund.status = 'posted'
      group by refund.sales_invoice_id
    ), settlement as materialized (
      select invoice.id entity_id, invoice.invoice_number, invoice.due_date,
        case when invoice.due_date is null then null
          else (invoice.due_date at time zone v_timezone)::date end due_business_date,
        greatest(greatest(public.clp_round(invoice.total)
          - coalesce(credit.amount, 0), 0)
          - greatest(coalesce(payment.amount, 0) - coalesce(refund.amount, 0), 0), 0)
          balance
      from public.sales_invoices invoice
      left join payment_totals payment on payment.invoice_id = invoice.id
      left join credit_totals credit on credit.invoice_id = invoice.id
      left join refund_totals refund on refund.invoice_id = invoice.id
      where invoice.tenant_id = v_authority.tenant_id
        and lower(coalesce(invoice.status, '')) not in (
          'draft','borrador','cancelled','cancelado','cancelada','anulado','anulada'
        )
    ), open_receivables as materialized (
      select settlement.entity_id, settlement.invoice_number,
        settlement.due_date, settlement.due_business_date, settlement.balance,
        case when due_business_date is null then 'no_due_date'
          when due_business_date < v_business_date then 'overdue'
          when due_business_date = v_business_date then 'due_today'
          when due_business_date <= v_end_date then 'due_in_horizon'
          else 'later' end timing,
        case when due_business_date < v_business_date
          then v_business_date - due_business_date else null end days_overdue
      from settlement where balance > 0
    ), numbered as materialized (
      select open_receivables.entity_id, open_receivables.invoice_number,
        open_receivables.due_date, open_receivables.due_business_date,
        open_receivables.balance, open_receivables.timing,
        open_receivables.days_overdue,
        row_number() over (order by
        case timing when 'overdue' then 0 when 'due_today' then 1
          when 'due_in_horizon' then 2 when 'later' then 3 else 4 end,
        due_date nulls last, invoice_number, entity_id) ordinal
      from open_receivables
    )
    select count(*)::integer, coalesce(sum(balance), 0),
      coalesce(sum(balance) filter (where timing = 'overdue'), 0),
      coalesce(sum(balance) filter (where timing in ('due_today','due_in_horizon')), 0),
      coalesce(sum(balance) filter (where timing = 'no_due_date'), 0),
      count(*) filter (where timing = 'overdue')::integer,
      coalesce(jsonb_agg(jsonb_build_object(
        'kind','receivable','entityId',entity_id,
        'invoiceNumber',public.assistant_truncate_utf8_internal_v1(invoice_number,100),
        'balance',balance,'dueDate',due_business_date,
        'daysOverdue',days_overdue,'timing',timing
      ) order by ordinal) filter (where ordinal <= p_limit), '[]'::jsonb)
    into v_open_invoice_count, v_receivables_total, v_overdue_receivables,
      v_due_in_horizon_receivables, v_no_due_date_receivables,
      v_overdue_invoice_count, v_receivable_items
    from numbered;
    v_receivables_source_status := case when v_open_invoice_count = 0
      then 'verifiedEmpty' else 'success' end;
    v_has_more := v_open_invoice_count > p_limit;
  exception when others then
    v_receivables_source_status := 'unavailable'; v_receivables_total := null;
    v_overdue_receivables := null; v_due_in_horizon_receivables := null;
    v_no_due_date_receivables := null; v_open_invoice_count := null;
    v_overdue_invoice_count := null; v_receivable_items := '[]'::jsonb;
    v_has_more := false;
  end;
  v_items := jsonb_build_array(jsonb_build_object(
    'kind','summary','asOfDate',v_business_date,'horizon',p_horizon,
    'cashSourceStatus',v_cash_source_status,
    'bookLiquidFundsBalance',v_book_liquid_funds_balance,
    'fundsToReceiveBalance',v_funds_to_receive_balance,
    'cashAccountCount',v_cash_account_count,
    'receivablesSourceStatus',v_receivables_source_status,
    'receivablesTotal',v_receivables_total,
    'overdueReceivables',v_overdue_receivables,
    'dueInHorizonReceivables',v_due_in_horizon_receivables,
    'noDueDateReceivables',v_no_due_date_receivables,
    'openInvoiceCount',v_open_invoice_count,
    'overdueInvoiceCount',v_overdue_invoice_count
  )) || v_receivable_items;
  return public.assistant_tool_envelope_internal_v1(
    v_authority.tenant_id, v_items, v_has_more
  );
end;
$function$;

revoke all on function public.assistant_analyze_cash_and_receivables_v3(text, integer)
  from public, anon, service_role;
grant execute on function public.assistant_analyze_cash_and_receivables_v3(text, integer)
  to authenticated;
comment on function public.assistant_analyze_cash_and_receivables_v3(text, integer) is
  'Receivables plus book balance of cash and bank accounts; card money the terminal has not deposited yet comes apart in fundsToReceiveBalance.';

commit;
