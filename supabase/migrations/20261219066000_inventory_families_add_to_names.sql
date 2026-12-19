-- 065000 confundía encontrar la familia con conocer todos sus integrantes.
-- Conservamos la búsqueda por nombre y sumamos los hallazgos de ficha ANTES
-- de contar, valorar, ordenar y paginar. Misma RPC, mismos permisos.
-- Pruebas: inventory_families_add_to_names.sql e inventory_vocabulary_keeps_name_hits.sql
-- Recuperación: rollback_20261219066000_inventory_families_add_to_names.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Aceptar sólo la instalación revisada o su repetición. Si cambió la
-- búsqueda, un reemplazo parcial podría dejar los totales incoherentes.
do $guard$
begin
  if exists (select from pg_proc p where
    (p.oid='public.assistant_search_inventory_v9(text,text,text,jsonb,jsonb,text,text,integer,text,text)'::regprocedure
      and md5(p.prosrc) not in ('9839c25afa7f4f9f438b2ff4be250389','24fb10b39d6dc05eb85d67f10b4ae34d'))
    or (p.oid='assistant_runtime.inventory_dimensions_internal_v1(uuid,uuid[],jsonb,jsonb)'::regprocedure
      and md5(p.prosrc) not in ('8c01a030ce48803cbddd94c0d7f06c57','6b891b4dc68480f8fca604a1fa8dc512'))) then
    raise exception 'Revisar los cambios de búsqueda posteriores a 065000';
  end if;
end
$guard$;

-- Para búsquedas sin medida, v8 delega en v7. De esa misma definición
-- obtenemos sólo las identidades, sin recortar a diez, sin volver a leer
-- la ficha para mostrarla y sin exponer una RPC nueva. El llamador ya
-- validó los argumentos. La comprobación de autoridad sigue dentro.
do $names$
declare
  src text;
  a int;
  b int;
begin
  select prosrc into strict src from pg_proc where oid =
    'public.assistant_search_inventory_v7(text,text,text,jsonb,jsonb,text,text,integer,text)'::regprocedure;
  if md5(src)<>'885b21b16e9eb5195daaee380c68fcb8' then
    raise exception 'Revisar la definición de v7 antes de obtener las coincidencias por nombre';
  end if;
  a := strpos(src,'    ), numbered as (');
  b := strpos(src,'    exit when v_total > 0;');
  src := overlay(src placing $ids$
    )
    select coalesce(jsonb_object_agg(entity_id,technical_match),'{}'::jsonb), count(*)
      into v_items,v_total from matched;
$ids$ from a for b-a);
  src := left(src,strpos(src,'  return public.assistant_tool_envelope_internal_v1(')-1)
    || '  return v_items; end;';
  execute $ddl$create or replace function assistant_runtime.inventory_name_hits_internal_v1(
    p_query text,p_category text,p_availability text,p_technical_predicates jsonb,
    p_operational_predicates jsonb,p_sort_field text,p_sort_direction text,p_limit integer,
    p_selection_mode text
  ) returns jsonb language plpgsql stable security invoker
    set search_path=pg_catalog,public,pg_temp as $ddl$ || quote_literal(src);
end
$names$;
revoke all on function assistant_runtime.inventory_name_hits_internal_v1(text,text,text,jsonb,jsonb,text,text,integer,text)
  from public,anon,authenticated,service_role;

-- Que se destaque una medida en la tienda no prueba cuál de varios campos
-- del mismo tipo se pidió. Por ejemplo, el ancho de caja y el largo del eje
-- se pueden escribir en cualquier orden. Mantener los empates como tales.
do $measures$
declare
  fn regprocedure := 'assistant_runtime.inventory_dimensions_internal_v1(uuid,uuid[],jsonb,jsonb)'::regprocedure;
  src text := pg_get_functiondef(fn);
begin
  execute replace(src, 'when d.store_highlight is not null then 1 else 0 end score',
    'else 0 end score');
end
$measures$;

do $search$
declare
  fn regprocedure := 'public.assistant_search_inventory_v9(text,text,text,jsonb,jsonb,text,text,integer,text,text)'::regprocedure;
  src text := pg_get_functiondef(fn);
  a int;
  b int;
begin
  if strpos(src,'  v_name_hits jsonb')>0 then return; end if;
  src := replace(src,'  v_exact boolean;', $more$  v_exact boolean;
  v_name_hits jsonb := '{}';
  v_name_words text[];
  v_original text;
  v_explicit boolean;$more$);
  src := replace(src,'  if not v_exact then', $more$  v_original := v_query;
  v_explicit := jsonb_array_length(p_technical_predicates)>0;
  if not v_exact then$more$);
  src := replace(src,'  for v_operational_predicate in', $more$
  -- Los predicados escritos y la categoría pedida siguen siendo obligatorios.
  -- No reintroducir la búsqueda sin medida si el operador la dio y el
  -- modelo la omitió. Las cámaras ya se resolvieron con v8.
  if v_family is not null and v_original is not null and not v_explicit
     and v_family->'sizes'='[]'::jsonb then
    v_name_hits := assistant_runtime.inventory_name_hits_internal_v1(
      p_query,case when v_category is not null then p_category end,p_availability,
      '[]',p_operational_predicates,p_sort_field,p_sort_direction,p_limit,p_selection_mode);
  end if;

  -- El nombre también vale fuera de la rama que infirió v8. Para una
  -- búsqueda con medidas, exigir las palabras y comprobar los números
  -- por separado. Nunca recuperar una identidad desde una descripción.
  if not v_explicit and not v_exact and v_original is not null then
    select array_agg(distinct word) into v_name_words
    from unnest(string_to_array(public.catalog_search_query_v2(p_query),' ')) word
    where word not in ('','de','del') and (v_family is null or v_sizes='[]'
      or word !~ '^([0-9]+(\.[0-9]+)?(mm|cm|v|t|ml|kg|g|l)?|mm|cm|ml|kg)$')
      -- Conservar el nombre de la pieza, los códigos y los calificativos
      -- reales. Las palabras de la pregunta se distinguen con el catálogo,
      -- sin una lista de formas de preguntar.
      and (v_family is null or word<>all(string_to_array(v_family->>'rest',' '))
        or word ~ '[0-9]' or word=any(string_to_array(v_query,' '))
        or exists (select from public.products p where p.tenant_id=v_authority.tenant_id
           and p.is_active and word=any(string_to_array(public.assistant_normalize_query_internal_v1(p.name),' '))));
    -- Si la consulta llegó reducida al número, recuperar la pieza que
    -- motivó la elección de la familia, en las palabras del operador.
    if v_name_words is null and v_sizes<>'[]' then
      v_name_words := string_to_array(btrim((regexp_match(
        public.catalog_search_text_v2(left(p_request,1024)),
        '\m'||substr(v_family->>'pattern',2)))[1]),' ');
    end if;
  end if;

  for v_operational_predicate in$more$);

  -- Cada producto entra una vez, sea por la familia, por la selección
  -- anterior o por su nombre. Tener plantilla ajena no invalida el rótulo.
  src := replace(src,'mapping.template_id, product.name, product.sku,', $more$mapping.template_id,
        candidate.by_name, candidate.prior, candidate.in_family,
        product.name, product.sku,$more$);
  a := strpos(src,'      where product.tenant_id = v_authority.tenant_id');
  b := strpos(src,'    ), dimensions as materialized (');
  src := overlay(src placing $more$
      cross join lateral (
        select v_name_hits->>product.id::text prior,
          v_family is null or (not coalesce(product.is_service,false) and (
            mapping.template_id=any(v_templates)
            or (mapping.template_id is null and (
              product.category_id=any(v_categories)
              or public.catalog_search_text_v2(coalesce(product.category_name,product.category)) ~ (v_family->>'pattern')
              or public.catalog_search_text_v2(product.name) ~ (v_family->>'pattern')))
            or (cardinality(v_templates)=0 and product.category_id=any(v_categories))
          )) in_family,
          v_name_words is not null and (
            v_name_words <@ string_to_array(public.catalog_search_text_v2(
              case when v_sizes<>'[]' and v_original !~ '\mpara\M'
                then regexp_replace(product.name,'\mpara\M.*$','','i') else product.name end),' ')
            or (v_sizes='[]' and
                position(v_original in public.assistant_normalize_query_internal_v1(product.name))>0)
            or (product.is_service and v_sizes='[]' and
              position(' '||public.assistant_normalize_query_internal_v1(product.name)||' '
                in ' '||v_original||' ')>0)
          ) by_name
      ) candidate
      where product.tenant_id = v_authority.tenant_id
        and product.is_active is true
        and (not v_exact or lower(product.sku)=lower(p_query) or product.barcode=p_query)
        and (candidate.in_family or candidate.by_name or candidate.prior is not null)
$more$ from a for b-a);

  -- La evidencia real de ficha tiene prioridad en ambos sentidos. Si no
  -- sabemos a qué campo corresponde la medida, todavía se puede encontrar
  -- en el nombre, pero nunca presentarla como ficha confirmada.
  src := replace(src,$old$when d.ambiguous then 'unverified'$old$,
    $new$when d.ambiguous then
          case when label.matches then 'identity_fallback' else 'unverified' end$new$);
  src := replace(src,$old$regexp_replace(lower(p.name),'\m[a-z0-9]+(?:\.[0-9]+)?\s*[/\-]\s*[0-9]+(?:\.[0-9]+)?',' ','g')$old$,
    $new$regexp_replace(regexp_replace(lower(p.name),'\m[a-z]+[a-z0-9]*[-/][0-9]+(?:\.[0-9]+)?',' ','g'),
               '([0-9])m{3,}\M','\1mm','g')$new$);
  a := strpos(src,'        case when m.source=''unverified''');
  b := strpos(src,'      from product_surfaces product');
  src := overlay(src placing $more$        case
          when m.source='unverified' then 'unverified'
          when not predicate_state.predicates_match
            and not product.by_name and product.prior is null then 'unverified'
          when m.source='identity_fallback' then 'identity_fallback'
          when m.source='product_spec' and predicate_state.predicates_match
               and predicate_state.technical_match<>'identity_fallback' then 'product_spec'
          when product.by_name then 'identity_fallback'
          when product.prior is not null then product.prior
          else predicate_state.technical_match end technical_match
$more$ from a for b-a);

  -- Sólo la inferencia cede ante un rótulo. Ni la categoría explícita ni
  -- un filtro operativo se relajan. Una ficha en conflicto nunca se rescata.
  src := replace(src,'where (predicate_state.predicates_match or',
    'where (product.prior is not null or product.by_name or predicate_state.predicates_match or');
  -- Si sólo coincide una palabra fuera de la familia y la medida no
  -- aparece por ninguna parte, no la contamos siquiera como alternativa.
  src := replace(src,'and m.source is distinct from ''conflict''', $more$and m.source is distinct from 'conflict'
        and (product.in_family or m.source is distinct from 'unverified')$more$);
  src := replace(src,'          v_inferred_categories is null',
    '          product.by_name or product.prior is not null or v_inferred_categories is null');
  src := replace(src,'          v_query is null'||chr(10)||'          or not exists (',
    '          product.by_name or product.prior is not null or v_query is null'||chr(10)||'          or not exists (');
  src := replace(src,'row_number() over (order by', $more$row_number() over (order by
          case when p_sort_field='relevance' and v_sizes='[]'
            then by_name end desc nulls last,
          case when p_sort_field='relevance' and v_sizes='[]' and by_name
            then in_family end desc nulls last,$more$);
  execute src;
  if (select md5(prosrc) from pg_proc where oid=fn)<>'24fb10b39d6dc05eb85d67f10b4ae34d' then
    raise exception 'No se instaló la búsqueda completa';
  end if;
end
$search$;
commit;
