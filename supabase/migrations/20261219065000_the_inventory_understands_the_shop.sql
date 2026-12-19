-- La pieza se reconoce por el vocabulario del catálogo antes de filtrar por
-- nombre. Una medida pedida se comprueba en la plantilla de cada producto.
-- Prueba en supabase/tests/the_inventory_understands_the_shop.sql
-- Recuperación en supabase/manual_checks/recovery/rollback_20261219065000_the_inventory_understands_the_shop.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Una palabra genérica en broader no identifica la pieza. Se acepta una
-- frase sólo completa. El primer objeto gana al que acompaña («adaptador
-- para disco»), y en la misma posición gana la frase más larga.
create or replace function assistant_runtime.inventory_part_internal_v1(
  p_tenant uuid, p_query text, p_category text, p_request text
) returns jsonb language plpgsql stable
set search_path = pg_catalog, public, pg_temp as $part$
declare
  q text := regexp_replace(public.catalog_search_query_v2(p_query),'\m(de|del) +','','g');
  c text := regexp_replace(public.catalog_search_query_v2(p_category),'\m(de|del) +','','g');
  context_words text := regexp_replace(public.catalog_search_query_v2(left(p_request,1024)),'\m(de|del) +','','g');
  chosen record;
  pattern text;
  rest text;
  measure_text text;
  sizes jsonb;
  categories uuid[];
  templates uuid[];
  branch text;
begin
  if concat(q,c) = '' then return null; end if;
  with vocabulary as materialized (
    select distinct v.concept, name
    from public.catalog_search_terms v
    cross join lateral unnest(v.terms || v.phrases) name
    where v.kind='part' and (v.tenant_id is null or v.tenant_id=p_tenant)
  ), dictionary as (
    select concept, name, false literal from vocabulary
    union all
    -- Una categoría nueva también funciona antes de tener sinónimos.
    select null, public.catalog_search_text_v2(pc.name), true
      from public.product_categories pc where pc.tenant_id=p_tenant and pc.is_active
  ), entries as materialized (
    select e.*, array(
       select private.supplier_word_stem_v1(token)
       from unnest(string_to_array(name,' ')) token where token not in ('de','del')
    ) words from dictionary e where name <> ''
  ), phrases as (
    select src, phrase, array(
      select private.supplier_word_stem_v1(token) from unnest(string_to_array(phrase,' ')) token
    ) words from (values (1,q),(2,c),(3,context_words)) a(src,phrase)
  ), hits as (
    select p.src, p.phrase, e.*, pos
      from phrases p join entries e on cardinality(e.words)>0
      cross join lateral generate_series(1,cardinality(p.words)-cardinality(e.words)+1) pos
     where p.words[pos:pos+cardinality(e.words)-1] = e.words
  )
  select h.*,
    array(select distinct name from vocabulary where concept=h.concept) names,
    (select array_to_string((string_to_array(x.phrase,' '))[
            x.pos+cardinality(x.words):coalesce((
              select min(y.pos)-1 from hits y where y.src=3 and y.pos>=x.pos+cardinality(x.words)
                and y.concept is distinct from x.concept and not y.literal),cardinality(string_to_array(x.phrase,' ')))],' ')
       from hits x where x.src=3 and
         (x.concept=h.concept or (h.literal and x.name=h.name))
       order by x.pos,cardinality(x.words) desc limit 1) requested
    into chosen from hits h
    where h.src<3 or (q ~ '^[0-9.]+( ?[a-z]+)?$' and c='')
    order by h.src,h.pos,cardinality(h.words) desc,h.literal,h.name limit 1;
  if not found then return null; end if;
  -- Todos los componentes del patrón se normalizaron a palabras alfanuméricas.
  -- Ni la frase libre ni el identificador del concepto son expresiones regulares.
  select '^(?:'||string_agg(distinct replace(replace(regexp_replace(name,'\m(de|del) +','','g'),'.','\.'),' ',' (?:de |del )?'),'|')||')(?: |$)'
    into pattern from unnest(case when chosen.literal then array[chosen.name] else chosen.names end) name;
  if pattern is null then return null; end if;
  select array_agg(id), (array_agg(name order by length(name),id))[1]
    into categories,branch from public.product_categories
   where tenant_id=p_tenant and is_active and public.catalog_search_text_v2(name) ~ pattern;
  -- Una plantilla nombrada entera tiene prioridad sobre otra que sólo
  -- comparte el comienzo. «Rotor de cables» y «rotor» son objetos distintos.
  with candidates as (
    select t.id,t.technical_family,
      case when title ~ pattern and position(' '||title||' ' in ' '||q||' ')>0 then 3
           when t.technical_family=any(chosen.names) or public.catalog_search_text_v2(t.name)=any(chosen.names) then 2
           when title ~ pattern or exists (select 1 from public.category_tech_mappings m
             where m.tenant_id=p_tenant and m.status='active' and m.template_id=t.id
               and m.category_id=any(categories)) then 1 end priority
    from public.spec_templates t cross join lateral (
      select regexp_replace(public.catalog_search_text_v2(t.name),'\m(de|del) +','','g') title
    ) label
    where t.is_active and (t.tenant_id is null or t.tenant_id=p_tenant)
  )
  select array_agg(id) into templates from candidates
   where technical_family in (select technical_family from candidates
                             where priority=(select max(priority) from candidates));

  rest := q;
  measure_text := q;
  if chosen.src=1 then
    -- Una cantidad antes de la pieza no es otra dimensión de la ficha.
    measure_text := array_to_string((string_to_array(q,' '))[chosen.pos+cardinality(chosen.words):],' ');
    rest := btrim(concat_ws(' ',array_to_string((string_to_array(q,' '))[1:chosen.pos-1],' '),measure_text));
  end if;
  -- La pregunta completa puede recuperar una medida omitida en la búsqueda.
  -- No tomar números de un encargo de otra familia.
  if chosen.requested is not null and measure_text !~ '\m[0-9]' then measure_text:=chosen.requested; end if;
  select coalesce(jsonb_agg(distinct jsonb_build_object('n',parts[1]::numeric,'unit',coalesce(parts[2],''))), '[]')
    into sizes
    from regexp_matches(measure_text,
      '\m([0-9]{1,4}(?:\.[0-9]+)?)(?: *(mm|cm|kg|ml|v|t|g|l))?\M','g') parts;
  if jsonb_array_length(sizes)>8 then return null; end if;
  return jsonb_build_object('pattern',pattern,'categories',coalesce(categories,'{}'),
    'templates',coalesce(templates,'{}'),'branch',coalesce(branch,chosen.name),
    'rest',rest,'measureText',measure_text,'sizes',sizes);
end;
$part$;
revoke all on function assistant_runtime.inventory_part_internal_v1(uuid,text,text,text)
  from public,anon,authenticated,service_role;

-- Una resolución por plantilla, no una por producto. Las claves salen de
-- las mismas definiciones activas de la ficha. Se respeta la unidad. Si dos
-- campos explican igual de bien una cifra no se elige uno por orden de carga.
create or replace function assistant_runtime.inventory_dimensions_internal_v1(
  p_tenant uuid, p_templates uuid[], p_sizes jsonb, p_predicates jsonb
) returns table(template_id uuid, ord bigint, definition_id uuid, ambiguous boolean)
language sql stable set search_path = pg_catalog,public,pg_temp as $dimensions$
with definitions as materialized (
  select t.id template_id,d.id,d.key,d.data_type,tf.store_highlight,
    lower(coalesce(d.unit,'')) unit,
    unaccent(lower(concat_ws(' ',d.label,tf.store_label,d.key))) label,
    count(*) over (partition by t.id,d.key) occurrences
    from public.spec_templates t
    join public.spec_template_fields tf on tf.template_id=t.id
    join public.spec_definitions d on d.id=tf.spec_definition_id
   where t.id=any(p_templates) and t.is_active
     and (t.tenant_id is null or t.tenant_id=p_tenant)
     and (tf.tenant_id is null or tf.tenant_id=p_tenant)
     and (d.tenant_id is null or d.tenant_id=p_tenant)
     and coalesce(t.form_contract->'roles'->>d.key,'primary') <> 'legacy'
     and d.data_type in ('number','single_select','multi_select')
), wanted as (
  select ord, (s->>'n')::numeric n, s->>'unit' unit
    from jsonb_array_elements(p_sizes) with ordinality x(s,ord)
), candidates as (
  select d.template_id, w.ord, d.id,
    case
      when exists (select 1 from jsonb_array_elements(p_predicates) p
          where p->>'field'=d.key and p->'values' @> jsonb_build_array(w.n)) then 3
      when exists (select 1 from public.spec_facts f
          join public.products p on p.tenant_id=f.tenant_id and p.id=f.subject_id and p.is_active
          where f.tenant_id=p_tenant and f.subject_type='product' and f.subject_scope is null
            and f.spec_definition_id=d.id and f.value_number=w.n and f.source<>'name_reading'
            and public.spec_template_resolution_internal_v1(
              p.tenant_id,p.category_id,p.spec_template_id)=d.template_id)
        or opt.matches then 2
      when d.store_highlight is not null then 1 else 0 end score
    from wanted w cross join definitions d
    cross join lateral (
      select exists (select 1 from public.spec_definition_values o
         where o.spec_definition_id=d.id and o.is_active
           and (o.tenant_id is null or o.tenant_id=p_tenant)
           and (regexp_match(public.catalog_search_query_v2(o.label),
             '^([0-9]+(?:\.[0-9]+)?)(?: ?(?:mm|cm|kg|ml|v|t|g|l))?$'))[1]::numeric=w.n) matches
    ) opt
   where d.occurrences=1 and (d.data_type='number' or opt.matches)
     and (w.unit='' or w.unit=d.unit
       or (w.unit='v' and d.label ~ 'velocidad|speed')
       or (w.unit='t' and d.label ~ 'diente|teeth')
       or (w.unit not in ('v','t') and d.unit='' and d.label ~ ('\m'||w.unit||'\M')))
), ranked as (
  select *,rank() over(partition by template_id,ord order by score desc) place from candidates
)
select template_id,ord, case when count(*)=1 then (array_agg(id))[1] end, count(*)>1
  from ranked where place=1 group by template_id,ord
$dimensions$;
revoke all on function assistant_runtime.inventory_dimensions_internal_v1(uuid,uuid[],jsonb,jsonb)
  from public,anon,authenticated,service_role;

-- En cámaras manda el intervalo por aro de v8. Los totales no se vuelven a
-- calcular con las filas de la primera página.
create or replace function assistant_runtime.inventory_tube_coverage_internal_v1(p_answer jsonb)
returns jsonb language sql immutable set search_path = pg_catalog,pg_temp as $tube$
  select p_answer || jsonb_build_object('inventoryCoverage',jsonb_build_object(
    'mode','tube','sheet',s->'count','nameOnly',n->'count',
    'unverified',u->'inStock','examples',p_answer#>'{tubeFit,examples}',
    'untracked',(s->>'untracked')::int+(n->>'untracked')::int+(u->>'untracked')::int,
    'units',(s->>'units')::bigint+(n->>'units')::bigint,
    'inStock',(s->>'inStock')::int+(n->>'inStock')::int,
    'omittedInStock',(s->>'inStock')::int+(n->>'inStock')::int-
      (select count(*) from jsonb_array_elements(p_answer->'items') i
        where (i->>'tracksInventory')::boolean and (i->>'stock')::int>0)))
  from (select p_answer#>'{tubeFit,sheet}' s, p_answer#>'{tubeFit,nameOnly}' n,
               p_answer#>'{tubeFit,unverified}' u) groups
$tube$;
revoke all on function assistant_runtime.inventory_tube_coverage_internal_v1(jsonb)
  from public,anon,authenticated,service_role;

-- Conservar el contrato y la valoración de v7 y delegar las medidas de cámara
-- a v8. Se comparte el código ya revisado al instalar, nunca SQL del operador.
do $install$
declare
  body text;
  tubes text;
  start_at integer;
  end_at integer;
begin
  select prosrc into strict body from pg_proc
    where oid='public.assistant_search_inventory_v7(text,text,text,jsonb,jsonb,text,text,integer,text)'::regprocedure;
  select prosrc into strict tubes from pg_proc
    where oid='public.assistant_search_inventory_v8(text,text,text,jsonb,jsonb,text,text,integer,text,text)'::regprocedure;
  if md5(body)<>'885b21b16e9eb5195daaee380c68fcb8' then
    raise exception 'Cambió la base de la búsqueda. Revisar v7 antes de instalar v9';
  end if;
  body := replace(body,'  v_authority record;', $sql$
  v_text jsonb;
  v_context jsonb;
  v_need jsonb;
  v_family jsonb;
  v_exact boolean;
  v_sizes jsonb := '[]';
  v_templates uuid[];
  v_categories uuid[];
  v_coverage jsonb;
  v_options jsonb;
  v_authority record;$sql$);

  -- Reconocer exactamente los casos que resuelve v8, incluida una pregunta
  -- que el modelo redujo sólo a la medida.
  start_at := strpos(tubes,'  v_text := public.assistant_tube_measure_internal_v1(p_query);');
  end_at := strpos(tubes,'  if not coalesce(v_need ?|');
  if start_at=0 or end_at<=start_at then raise exception 'Revisar la detección de cámaras de v8'; end if;
  body := replace(body,'  if v_category is not null and not exists (',
    substr(tubes,start_at,end_at-start_at) || $sql$
  if v_need ?| array['wheel','bsd','valve','stem'] then
    return assistant_runtime.inventory_tube_coverage_internal_v1(
      public.assistant_search_inventory_v8(p_query,p_category,p_availability,p_technical_predicates,
        p_operational_predicates,p_sort_field,p_sort_direction,p_limit,p_selection_mode,p_request));
  end if;
  -- Los números de un código exacto pertenecen al código, aunque lleve
  -- guiones. No buscar sus fragmentos como medidas por separado.
  v_exact := v_query is not null and exists (
    select 1 from public.products p where p.tenant_id=v_authority.tenant_id and p.is_active
      and (lower(p.sku)=lower(p_query) or p.barcode=p_query));
  if not v_exact then
    v_family := assistant_runtime.inventory_part_internal_v1(v_authority.tenant_id,p_query,p_category,p_request);
  end if;
  if v_family is not null then
    v_templates := array(select jsonb_array_elements_text(v_family->'templates')::uuid);
    v_categories := array(select jsonb_array_elements_text(v_family->'categories')::uuid);
    v_sizes := v_family->'sizes';
    if v_category ~ (v_family->>'pattern') and not exists (
      select 1 from public.product_categories pc where pc.tenant_id=v_authority.tenant_id and pc.is_active
        and public.assistant_normalize_query_internal_v1(pc.name)=v_category
    ) then v_category := null; end if;
  end if;
  if v_category is not null and not exists ($sql$);

  -- Sin una pieza reconocida se mantiene la búsqueda anterior, pero no se
  -- acredita un negativo. Con pieza, inferir por la rama real y conservar
  -- los otros filtros. Los números se resuelven por plantilla, sin relajarlos.
  start_at := strpos(body,'  -- El operador escribe una frase');
  end_at := strpos(body,'  for v_operational_predicate in');
  body := overlay(body placing $sql$
  if v_exact then
    v_query := null;
  elsif v_family is null then
$sql$ || substr(body,start_at,end_at-start_at) || $sql$
  else
    if v_dropped_predicates>0 then raise exception 'Invalid AI tool arguments' using errcode='22023'; end if;
    v_inferred := public.assistant_infer_technical_predicates_internal_v1(v_authority.tenant_id,
      concat_ws(' ',v_family->>'branch',v_family->>'rest'));
    v_inferred_predicates := v_inferred->'predicates';
    -- Una opción con número y sustantivo (p. ej. «6 pernos») es una
    -- condición completa. No asignar también ese número al diámetro.
    select coalesce(jsonb_agg(jsonb_build_object('field',key,'operator','in',
             'values',jsonb_build_array(label))), '[]') into v_options
      from (
        select min(d.key) key,o.label
          from public.spec_template_fields tf
          join public.spec_templates t on t.id=tf.template_id
          join public.spec_definitions d on d.id=tf.spec_definition_id
          join public.spec_definition_values o on o.spec_definition_id=d.id
         where tf.template_id=any(v_templates) and d.is_filterable and o.is_active
           and coalesce(t.form_contract->'roles'->>d.key,'primary')<>'legacy'
           and (tf.tenant_id is null or tf.tenant_id=v_authority.tenant_id)
           and (d.tenant_id is null or d.tenant_id=v_authority.tenant_id)
           and (o.tenant_id is null or o.tenant_id=v_authority.tenant_id)
           and o.label ~ '^[0-9]+ [[:alpha:]]'
           and position(' '||public.catalog_search_query_v2(o.label)||' '
                 in ' '||(v_family->>'measureText')||' ')>0
         group by o.label having count(distinct d.key)=1
      ) named;
    if v_options<>'[]' then
      select coalesce(jsonb_agg(s),'[]') into v_sizes from jsonb_array_elements(v_sizes) s
       where s->>'unit'<>'' or not exists (select 1 from jsonb_array_elements(v_options) o
         where split_part(o#>>'{values,0}',' ',1)=s->>'n');
      select p_technical_predicates||coalesce(jsonb_agg(o),'[]') into p_technical_predicates
        from jsonb_array_elements(v_options) o where not (o->>'field'=any(v_fields));
    end if;
    -- La inferencia general descarta palabras cortas. Un modelo alfanumérico
    -- identifica aunque tenga sólo dos caracteres. Conservarlo entero.
    select string_agg(distinct token,' ') into v_query from (
      select unnest(string_to_array(v_inferred->>'residual',' ')) token
      union all
      select code from unnest(string_to_array(v_family->>'rest',' ')) code
       where code ~ '^[a-z]+[0-9][a-z0-9]*$'
    ) words
     where token !~ '^[0-9]+(?:\.[0-9]+)?(?:mm|cm|v|t|ml|kg|g|l)?$'
       and token <> '' and token !~ (v_family->>'pattern');
    select p_technical_predicates || coalesce(jsonb_agg(p),'[]'::jsonb)
      into p_technical_predicates from jsonb_array_elements(v_inferred_predicates) p
     where not (p->>'field'=any(v_fields))
       and not (jsonb_array_length(v_sizes)>0 and p->'values'->>0 ~ '^[0-9]')
       and exists (
         select 1 from public.spec_template_fields tf
         join public.spec_definitions d on d.id=tf.spec_definition_id
         where tf.template_id=any(v_templates) and d.key=p->>'field'
           and (tf.tenant_id is null or tf.tenant_id=v_authority.tenant_id)
           and (d.tenant_id is null or d.tenant_id=v_authority.tenant_id));
  end if;
$sql$ from start_at for end_at-start_at);

  body := replace(body,'mapping.technical_family, product.name',
    'mapping.technical_family, mapping.template_id, product.name');
  start_at := strpos(body,'    ), scoped as materialized (');
  end_at := strpos(body,'      cross join lateral ('||chr(10)||'        select coalesce(bool_and(source.value');
  body := overlay(body placing $sql$
        and (not v_exact or lower(product.sku)=lower(p_query) or product.barcode=p_query)
        and (v_family is null or (not coalesce(product.is_service,false) and (
          mapping.template_id=any(v_templates)
          or (mapping.template_id is null and (
            product.category_id=any(v_categories)
            or public.catalog_search_text_v2(coalesce(product.category_name,product.category)) ~ (v_family->>'pattern')
            or public.catalog_search_text_v2(product.name) ~ (v_family->>'pattern')))
          or (cardinality(v_templates)=0 and product.category_id=any(v_categories))
        )))
    ), dimensions as materialized (
      -- Dos medidas que apuntan al mismo campo escalar no se pueden
      -- exigir juntas. Hace falta consultar cada alternativa por separado.
      select dim.template_id,dim.ord,dim.definition_id,dim.ambiguous or
        (dim.definition_id is not null and def.data_type<>'multi_select' and
         count(*) over (partition by dim.template_id,dim.definition_id)>1) ambiguous
      from assistant_runtime.inventory_dimensions_internal_v1(
        v_authority.tenant_id,v_templates,v_sizes,v_inferred_predicates) dim
      left join public.spec_definitions def on def.id=dim.definition_id
      where jsonb_array_length(v_sizes)>0
    ), evidence as (
      select p.entity_id, wanted.ord, case
        when d.ambiguous then 'unverified'
        when f.value_number is not null then
          case when f.value_number=(wanted.size->>'n')::numeric then 'product_spec' else 'conflict' end
        when options.known then case when options.matches then 'product_spec' else 'conflict' end
        -- No confundir un código, rango o referencia compuesta con una medida.
        -- Una lectura generada desde un nombre sólo vale si el rótulo actual
        -- todavía dice la medida. El SKU y el texto libre nunca la acreditan.
        when label.matches then 'identity_fallback'
        when label.other_measure then 'conflict'
        else 'unverified' end as source
      from product_surfaces p
      cross join jsonb_array_elements(v_sizes) with ordinality wanted(size,ord)
      left join dimensions d on d.template_id=p.template_id and d.ord=wanted.ord
      left join public.spec_definitions def on def.id=d.definition_id
      left join public.spec_facts f on f.tenant_id=v_authority.tenant_id
        and f.subject_type='product' and f.subject_id=p.entity_id and f.subject_scope is null
        and f.spec_definition_id=d.definition_id and f.source<>'name_reading'
      cross join lateral (
        select count(*)>0 as known, bool_or(
          (regexp_match(public.catalog_search_query_v2(o.label),
           '^([0-9]+(?:\.[0-9]+)?)(?: ?(?:mm|cm|kg|ml|v|t|g|l))?$'))[1]::numeric=(wanted.size->>'n')::numeric
        ) matches
        from public.spec_fact_values fv join public.spec_definition_values o on o.id=fv.value_id
        where fv.fact_id=f.id and o.spec_definition_id=d.definition_id and o.is_active
          and (o.tenant_id is null or o.tenant_id=v_authority.tenant_id)
      ) options
      cross join lateral (
        select bool_or(m[1]::numeric=(wanted.size->>'n')::numeric
                 and (m[2] is null or unit.expected is null or unit.expected=m[2])) matches,
               bool_or(m[2]=unit.expected and m[1]::numeric<>(wanted.size->>'n')::numeric) other_measure
        from regexp_matches(public.catalog_search_query_v2(
             regexp_replace(lower(p.name),'\m[a-z0-9]+(?:\.[0-9]+)?\s*[/\-]\s*[0-9]+(?:\.[0-9]+)?',' ','g')),
             '\m([0-9]{1,4}(?:\.[0-9]+)?)(?: *(mm|cm|kg|ml|v|t|g|l))?\M','g') m
        cross join lateral (select coalesce(nullif(wanted.size->>'unit',''),nullif(lower(def.unit),'')) expected) unit
      ) label
    ), measurements as (
      select entity_id,case when bool_or(source='conflict') then 'conflict'
        when bool_or(source='unverified') then 'unverified'
        when bool_or(source='identity_fallback') then 'identity_fallback'
        else 'product_spec' end as source from evidence group by entity_id
    ), scoped as materialized (
      select product.*,
        case when m.source='unverified' or not predicate_state.predicates_match then 'unverified'
             when predicate_state.technical_match='identity_fallback' then 'identity_fallback'
             else coalesce(m.source,predicate_state.technical_match) end technical_match
      from product_surfaces product
      left join measurements m using(entity_id)
$sql$ from start_at for end_at-start_at);
  body := replace(body,')), true) predicates_match,',
    ')), true) predicates_match, bool_or(source.value=''conflict'') has_conflict,');
  body := replace(body,'where predicate_state.predicates_match',
    $sql$where (predicate_state.predicates_match or
        (v_family is not null and not predicate_state.has_conflict))
        and m.source is distinct from 'conflict'$sql$);
  -- Una lectura vigente del rótulo es evidencia del nombre, no de ficha.
  body := replace(body,$from$'product_spec','identity_fallback'$from$,
                       $to$'product_spec','identity_fallback','name_reading'$to$);

  -- Stock por modelo disponible, independiente del tamaño de página y top_n.
  -- Lo que requiere medir nunca se incluye en precios, totales ni tarjetas.
  body := replace(body,'      from matched'||chr(10)||'    )',
    '      from matched where technical_match<>''unverified'''||chr(10)||'    )');
  body := replace(body,'row_number() over (order by', $sql$row_number() over (order by
          case when v_family is not null and p_sort_field='relevance'
            then tracks_inventory and available_stock>0 end desc nulls last,
          case when v_family is not null and p_sort_field='relevance'
            then technical_match='product_spec' end desc nulls last,$sql$);
  body := replace(body, $from$      coalesce(max(matched_count), 0)
    into v_items, v_total
    from numbered;
    exit when v_total > 0;$from$, $sql$      coalesce(max(matched_count),0),
      jsonb_build_object(
        -- Un modelo o marca que restringió la familia por texto tampoco
        -- puede probar que esté agotada toda la familia.
        'mode',case when v_family is null or v_query is not null or
                    (cardinality(v_templates)=0 and cardinality(v_categories)=0)
                    then 'text' else 'family' end,
        'sheet',count(*) filter(where technical_match='product_spec'),
        'nameOnly',count(*) filter(where technical_match='identity_fallback'),
        'inStock',count(*) filter(where tracks_inventory and available_stock>0),
        'units',coalesce(sum(available_stock) filter(where tracks_inventory and available_stock>0),0),
        'omittedInStock',count(*) filter(where ordinal>p_limit and tracks_inventory and available_stock>0),
        'untracked',(select count(*) from matched where not tracks_inventory),
        'unverified',(select count(*) from matched where technical_match='unverified'
                        and tracks_inventory and available_stock>0),
        'examples',array(select public.assistant_truncate_utf8_internal_v1(name,160) from matched
                       where technical_match='unverified' and tracks_inventory and available_stock>0
                       order by name,entity_id limit 3))
    into v_items,v_total,v_coverage from numbered;
    exit when v_exact or v_family is not null or v_total>0;$sql$);
  body := replace(body,$from$    p_selection_mode = 'all_matches' and v_total > p_limit
  );$from$, $sql$    p_selection_mode = 'all_matches' and v_total > p_limit
  ) || jsonb_build_object('inventoryCoverage',v_coverage);$sql$);
  if strpos(body,'''inventoryCoverage''')=0 or strpos(body,'''omittedInStock''')=0
    or strpos(body,'from matched where technical_match<>')=0 then
    raise exception 'No se instaló la cobertura de inventario';
  end if;
  execute $ddl$create or replace function public.assistant_search_inventory_v9(
    p_query text,p_category text,p_availability text,p_technical_predicates jsonb,
    p_operational_predicates jsonb,p_sort_field text,p_sort_direction text,p_limit integer,
    p_selection_mode text,p_request text default null
  ) returns jsonb language plpgsql stable security definer
  set search_path = pg_catalog,public,pg_temp set statement_timeout='4500ms' as $ddl$ || quote_literal(body);
end;
$install$;
revoke all on function public.assistant_search_inventory_v9(text,text,text,jsonb,jsonb,text,text,integer,text,text)
  from public,anon,authenticated,service_role;
grant execute on function public.assistant_search_inventory_v9(text,text,text,jsonb,jsonb,text,text,integer,text,text)
  to authenticated;
commit;
