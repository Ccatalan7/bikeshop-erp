-- 20261219067000. Una lectura de productos, una inferencia compartida y
-- un único resultado por producto antes de paginar. Instalación aditiva.
-- Prueba: inventory_search_one_pass.sql
-- Recuperación: rollback_20261219067000_inventory_search_one_pass.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- La proyección vive sólo durante la llamada. No guarda datos entre consultas.
do $projection$
begin
  if to_regtype('assistant_runtime.inventory_product_v10') is not null then return; end if;
  create type assistant_runtime.inventory_product_v10 as (
    entity_id uuid, name text, sku text, barcode text, brand text, model text,
    manufacturer text, category_id uuid, category_name text, category text, description text,
    template_id uuid, technical_family text, is_service boolean,
    price numeric, cost numeric, warehouse_location text, updated_at timestamptz,
    tracks_inventory boolean, minimum_stock integer, available_stock integer,
    plain_name text, raw_text text
  );
end
$projection$;
revoke all on type assistant_runtime.inventory_product_v10 from public,anon,authenticated,service_role;

-- Reproduce inventory_available_quantity_v1 por conjuntos de filas. La rama de conjuntos usa el saldo de sus componentes
-- (incluso inactivos), la de servicios conserva el saldo registrado.
create or replace function assistant_runtime.inventory_catalog_v10(
  p_tenant uuid, p_query text,
  out catalog assistant_runtime.inventory_product_v10[], out bindings jsonb, out exact_code boolean
) returns record language plpgsql stable security invoker
set search_path = pg_catalog, public, pg_temp
as $catalog$
begin
  with committed as (
    select product_id, sum(quantity)::int units
    from public.active_inventory_commitments_v1
    where tenant_id=p_tenant group by product_id
  ), source as materialized (
    select p.id,p.name,p.sku,p.barcode,p.brand,p.model,p.manufacturer,p.category_id,
           p.category_name,p.category,p.description,t.id template_id,t.technical_family,
           p.is_active,p.is_service,p.is_set,p.price,p.cost,p.warehouse_location,p.updated_at,
           coalesce(p.track_stock,false) tracked,greatest(coalesce(p.min_stock_level,0),0) minimum,
           coalesce(p.is_service,false) or coalesce(p.product_type,'product')='service'
             or not coalesce(p.track_stock,true) use_physical,
           greatest(coalesce(p.stock_quantity,p.inventory_qty,0),0) physical,
           coalesce(p.stock_quantity,p.inventory_qty,0)-coalesce(c.units,0) balance
    from public.products p
    left join committed c on c.product_id=p.id
    left join public.category_tech_mappings m on m.tenant_id=p.tenant_id
      and m.category_id=p.category_id and m.status='active' and p.spec_template_id is null
    left join public.spec_templates t on t.id=coalesce(p.spec_template_id,m.template_id)
      and (t.tenant_id is null or t.tenant_id=p_tenant) and t.is_active
    where p.tenant_id=p_tenant
  ), sets as (
    select k.set_product_id, min(greatest(floor(s.balance::numeric/k.quantity_in_set),0))::int units
    from public.product_set_components k join source s on s.id=k.component_product_id
    where k.tenant_id=p_tenant group by k.set_product_id
  )
  select array_agg(row(s.id,s.name,s.sku,s.barcode,s.brand,s.model,s.manufacturer,s.category_id,
         s.category_name,s.category,s.description,s.template_id,s.technical_family,s.is_service,
         s.price,s.cost,s.warehouse_location,s.updated_at,s.tracked,s.minimum,
         case when s.use_physical then s.physical when s.is_set then coalesce(k.units,0)
              else greatest(s.balance,0) end,
         public.assistant_normalize_query_internal_v1(s.name),
         unaccent(lower(concat_ws(' ',s.name,s.sku,s.barcode,s.brand,s.model,s.manufacturer,
                                      s.category_name,s.category,s.description))))::assistant_runtime.inventory_product_v10)
         filter (where s.is_active),
    coalesce(jsonb_object_agg(s.id,jsonb_build_array(s.template_id,s.category_id,s.is_active))
         filter (where s.template_id is not null),'{}'),
    coalesce(bool_or(lower(s.sku)=lower(p_query) or s.barcode=p_query) filter(where s.is_active),false)
  into catalog,bindings,exact_code
  from source s left join sets k on k.set_product_id=s.id;
end
$catalog$;
revoke all on function assistant_runtime.inventory_catalog_v10(uuid,text)
  from public,anon,authenticated,service_role;

-- Una inferencia para todas las frases de la misma búsqueda. El catálogo de
-- entrada ya resolvió la plantilla de cada producto. Los vínculos son un
-- objeto {id_producto: [id_plantilla, id_categoría, activo]} del taller.
-- La posición de cada respuesta corresponde a su frase. La RPC intersecta
-- las palabras residuales con los nombres que ya leyó del catálogo.
create or replace function assistant_runtime.inventory_infer_v10(
  p_tenant_id uuid, p_queries text[], p_bindings jsonb
) returns jsonb
language plpgsql stable security invoker
set search_path = pg_catalog, public, extensions, pg_temp
set jit = off
as $infer$
declare
  result jsonb;
  -- Sólo palabras del idioma. Las pistas técnicas proceden de las fichas.
  stop_words constant text[] := array[
    'con','sin','por','para','que','del','las','los','una','uno','unos','unas',
    'como','mas','muy','este','esta','esto','esos','esas','the','and','for','with'
  ];
begin
  if coalesce(cardinality(p_queries),0) = 0 then return '[]'::jsonb; end if;

  with phrases as materialized (
    select qid, coalesce(phrase,'') phrase
    from unnest(p_queries) with ordinality q(phrase,qid)
  ), raw_words as (
    select qid, pos, case when word ~ '^[0-9]+,[0-9]+$' then replace(word,',','.')
                          else btrim(word,'.,') end token
    from phrases
    cross join lateral unnest(string_to_array(
      regexp_replace(unaccent(lower(phrase)), '[^a-z0-9.,]+',' ','g'),' '))
      with ordinality w(word,pos)
    where btrim(word,'.,') <> ''
  ), tokens as materialized (
    -- La medida con unidad aporta otra lectura en la misma posición.
    select qid, pos, token from raw_words
    union all
    select qid, pos, m[1] from raw_words
    cross join lateral regexp_matches(token,'^([0-9]+(?:[.,][0-9]+)?)[a-z"]{1,10}$') m
  ), words as materialized (
    select qid, pos, token from tokens
    where token ~ '^[a-z]{3,}$' and token <> all(stop_words)
  ), numbers as materialized (
    select qid, pos, token, token::numeric amount from tokens
    where token ~ '^[0-9]+([.][0-9]+)?$'

  -- Plantillas y hechos compartidos por las frases. Una clave ambigua
  -- dentro de la misma plantilla no acredita un hecho para esa clave.
  ), bindings as materialized (
    select key::uuid product_id, (value->>0)::uuid template_id,
           (value->>1)::uuid category_id, (value->>2)::boolean is_active
    from jsonb_each(p_bindings)
  ), active_templates as materialized (
    select t.id, t.form_contract->'roles' roles
    from public.spec_templates t
    where t.is_active and (t.tenant_id is null or t.tenant_id=p_tenant_id)
  ), fields as materialized (
    select tf.template_id, d.id, d.key, d.label, d.data_type, d.tenant_id,
      d.is_filterable and (tf.tenant_id is null or tf.tenant_id=p_tenant_id) filterable
    from active_templates t
    join public.spec_template_fields tf on tf.template_id=t.id
    join public.spec_definitions d on d.id=tf.spec_definition_id
    where (d.tenant_id is null or d.tenant_id=p_tenant_id)
      and coalesce(t.roles->>d.key,'primary') <> 'legacy'
  ), active_fields as (
    -- spec_template_fields es única por plantilla y definición.
    select template_id, (array_agg(id))[1] id from fields
    group by template_id, key having count(*)=1
  ), scoped as materialized (
    select distinct on (key) id, key, label, data_type from fields
    where filterable and data_type in ('number','single_select','multi_select','text','boolean')
    order by key, (tenant_id is not null) desc, id

  -- Normalizar cada rótulo una sola vez con patrones fijos. Una palabra que
  -- nombra un campo jamás demuestra por sí sola un valor de otro campo.
  ), label_words as materialized (
    select distinct w.qid, w.pos, w.token, s.id, s.key, s.data_type
    from scoped s
    cross join lateral unnest(string_to_array(
      regexp_replace(unaccent(lower(s.label)), '[^a-z0-9]+',' ','g'),' ')) l(token)
    join words w on w.token=l.token
  ), options as materialized (
    select s.id, s.key, s.data_type, v.label, unaccent(lower(v.label)) raw
    from scoped s join public.spec_definition_values v on v.spec_definition_id=s.id
    where v.is_active and (v.tenant_id is null or v.tenant_id=p_tenant_id)
  ), candidates as materialized (
    select distinct w.qid, w.pos, o.id, o.key, o.label
    from options o
    cross join lateral unnest(string_to_array(
      regexp_replace(o.raw,'[^a-z0-9]+',' ','g'),' ')) l(token)
    join words w on w.token=l.token
    where not exists (select 1 from label_words lw where lw.token=w.token)
  ), numeric_options as materialized (
    select n.qid, n.pos, o.id, o.key, o.label
    from numbers n join options o on regexp_replace(o.raw,'[^a-z0-9.]','','g')=n.token
    where o.data_type in ('single_select','multi_select')

  ), relevant as (
    -- Sólo las definiciones con una lectura posible necesitan cobertura.
    select id from candidates
    union select id from numeric_options
    union select id from scoped where data_type='number' and exists(select 1 from numbers)
    union select id from label_words where data_type='boolean'
      and exists(select 1 from tokens where token in ('no','sin','ningun','ninguna'))
  ), tenant_facts as materialized (
    -- Separar los hechos del taller evita una búsqueda por combinación de
    -- producto y campo posible, aun cuando el producto no tenga esa ficha.
    select subject_id, spec_definition_id id, value_number from public.spec_facts
    join relevant r on r.id=spec_definition_id
    where tenant_id=p_tenant_id and subject_type='product' and subject_scope is null
  ), facts as materialized (
    select f.id, f.value_number from tenant_facts f
    join bindings b on b.product_id=f.subject_id
    join active_fields a on a.template_id=b.template_id and a.id=f.id
  ), coverage as materialized (
    -- spec_facts_subject_definition garantiza un hecho sin alcance por
    -- producto y campo. Cada producto aporta exactamente un vínculo.
    select id, count(*) n, min(value_number) lo, max(value_number) hi
    from facts group by id
  ), winning_values as (
    -- El campo más usado gana si tiene algún hecho y no hay empate.
    select c.*, dense_rank() over(partition by qid,pos order by n desc) place
    from candidates c join coverage cv on cv.id=c.id
  ), value_hits as materialized (
    select qid, pos, min(key) key, array_agg(label) labels
    from winning_values where place=1 group by qid,pos having count(distinct key)=1

  -- Si hay un valor inequívoco, su plantilla delimita el resto de la frase.
  -- Si no, sirven las ramas que la frase nombra. Los enlaces de producto se
  -- toman del mismo catálogo, también cuando la categoría es heterogénea.
  ), categories as materialized (
    select id, regexp_replace(unaccent(lower(full_path)),'[^a-z0-9]+',' ','g') path
    from public.product_categories where tenant_id=p_tenant_id and is_active
  ), category_hits as materialized (
    select w.qid, w.pos, c.id
    from tokens w join categories c on position(w.token in c.path)>0
    where w.token ~ '^[a-z]{4,}$'
  ), category_templates as (
    select category_id, template_id from public.category_tech_mappings
    where tenant_id=p_tenant_id and status='active'
    union
    select category_id, template_id from bindings where is_active and category_id is not null
  ), value_templates as materialized (
    select distinct v.qid, f.template_id from value_hits v
    join scoped s on s.key=v.key join fields f on f.id=s.id
  ), templates as (
    select qid, template_id from value_templates
    union
    select c.qid, t.template_id from category_hits c
    join category_templates t on t.category_id=c.id
    where not exists(select 1 from value_templates v where v.qid=c.qid)
  ), family as materialized (
    select distinct t.qid, f.id from templates t join fields f using(template_id)
  ), labels as materialized (
    select l.*, f.id is not null in_family from label_words l
    left join family f on f.qid=l.qid and f.id=l.id
    where f.id is not null or not exists (select 1 from family where qid=l.qid)

  -- Medidas en orden de fuerza. Primero la pista escrita al lado de un número
  -- dentro del rango real. Luego una opción exacta. Por último, el valor de
  -- un único campo numérico en las fichas de la familia.
  ), number_cues as (
    select qid, pos, min(key) key from labels
    group by qid,pos having count(distinct key)=1 and min(data_type)='number'
  ), by_cue as materialized (
    select distinct on (c.qid,c.key) c.qid, c.key, n.amount, n.pos, c.pos cue_pos
    from number_cues c join numbers n on n.qid=c.qid and n.pos between c.pos+1 and c.pos+4
    join scoped s on s.key=c.key join coverage cv on cv.id=s.id and n.amount between cv.lo and cv.hi
    order by c.qid,c.key,n.pos,c.pos
  ), by_option as materialized (
    select o.qid, o.pos, min(o.key) key, min(o.label) label
    from numeric_options o join family f using(qid,id)
    where not exists(select 1 from by_cue c where c.qid=o.qid and c.pos=o.pos)
    group by o.qid,o.pos having count(distinct o.key)=1
  ), by_fact as materialized (
    select n.qid, n.pos, n.amount, min(s.key) key
    from numbers n join facts a on a.value_number=n.amount
    join family f on f.qid=n.qid and f.id=a.id
    join scoped s on s.id=f.id and s.data_type='number'
    where not exists(select 1 from by_cue c where c.qid=n.qid and c.pos=n.pos)
      and not exists(select 1 from by_option o where o.qid=n.qid and o.pos=n.pos)
    group by n.qid,n.pos,n.amount having count(distinct s.key)=1
  ), boolean_cues as (
    select qid, pos, min(key) key from labels where in_family and data_type='boolean'
    group by qid,pos having count(distinct key)=1
  ), negatives as materialized (
    select distinct on (c.qid,c.key) c.qid, c.key, c.pos, t.pos neg_pos
    from boolean_cues c join tokens t on t.qid=c.qid and t.pos between c.pos-3 and c.pos-1
    where t.token in ('no','sin','ningun','ninguna')
    order by c.qid,c.key,c.pos,t.pos

  -- Conservar el orden de relajación de los filtros, de mayor a menor
  -- cobertura. Las palabras sin resolver siguen disponibles como identidad.
  ), predicates(qid,key,op,vals,pos) as (
    select qid, key, 'in', jsonb_agg(distinct to_jsonb(label)), min(pos)
    from value_hits cross join lateral unnest(labels) l(label) group by qid,key
    union all select qid,key,'eq',jsonb_build_array(amount),pos from by_cue
    union all select qid,key,'eq',jsonb_build_array(amount),pos from by_fact
    union all select qid,key,'in',jsonb_build_array(label),pos from by_option
    union all select qid,key,'eq',jsonb_build_array(false),pos from negatives
  ), ranked as (
    select p.*, row_number() over(partition by qid order by coalesce(cv.n,0) desc,pos,p.key) rn
    from predicates p join scoped s using(key) left join coverage cv on cv.id=s.id
  ), consumed as (
    select qid,pos from value_hits
    union all select qid,pos from by_cue
    union all select qid,cue_pos from by_cue
    union all select qid,pos from by_fact
    union all select qid,pos from by_option
    union all select qid,pos from negatives
    union all select qid,neg_pos from negatives
    union all select qid,pos from category_hits
    union all select qid,pos from labels
  ), residual as (
    select t.qid, string_agg(t.token,' ' order by t.pos,length(t.token) desc) terms
    from tokens t
    where not exists(select 1 from consumed c where c.qid=t.qid and c.pos=t.pos)
      and t.token ~ '^[a-z0-9]{3,}$' and (t.token ~ '[0-9]' or length(t.token)>=4)
      and t.token <> all(stop_words)
    group by t.qid
  )
  select jsonb_agg(jsonb_build_object(
    'categories', coalesce(c.ids,'[]'::jsonb),
    'predicates', coalesce(r.filters,'[]'::jsonb),
    'residual', coalesce(x.terms,'')
  ) order by q.qid) into result
  from phrases q
  left join (select qid, jsonb_agg(distinct id) ids from category_hits group by qid) c using(qid)
  left join (select qid, jsonb_agg(jsonb_build_object(
      'field',key,'operator',op,'values',vals) order by rn) filters
    from ranked where rn<=8 group by qid) r using(qid)
  left join residual x using(qid);
  return result;
end
$infer$;
revoke all on function assistant_runtime.inventory_infer_v10(uuid,text[],jsonb)
  from public,anon,authenticated,service_role;
-- Reconocer la pieza sólo en el vocabulario, las categorías y las plantillas.
-- La consulta manda sobre la categoría. El contexto completa las medidas,
-- y sólo decide la pieza si la consulta se reduce a una medida.
create or replace function assistant_runtime.inventory_part_v10(
  p_tenant uuid, p_query text, p_category text, p_request text
) returns jsonb
language plpgsql stable security invoker
set search_path = pg_catalog, public, pg_temp as $part$
declare
  q text := regexp_replace(public.catalog_search_query_v2(p_query), '\m(de|del) +', '', 'g');
  c text := regexp_replace(public.catalog_search_query_v2(p_category), '\m(de|del) +', '', 'g');
  request_words text := regexp_replace(public.catalog_search_query_v2(left(p_request, 1024)), '\m(de|del) +', '', 'g');
  chosen record;
  templates uuid[];
  rest text := q;
  measure_text text := q;
  sizes jsonb;
begin
  if concat(q, c) = '' then return null; end if;

  -- Calcular raíces una sola vez por frase. La unión por primera palabra
  -- evita probar todas las posiciones del pedido para cada sinónimo.
  with phrases as materialized (
    select src, string_to_array(phrase, ' ') tokens, array(
      select private.supplier_word_stem_v1(token)
      from unnest(string_to_array(phrase, ' ')) token
    ) roots
    from (values (1, q), (2, c), (3, request_words)) input(src, phrase)
  ), positions as (
    select src, tokens, roots, first_word, pos::int
    from phrases cross join lateral unnest(roots) with ordinality w(first_word, pos)
  ), vocabulary as materialized (
    select distinct v.concept, name
    from public.catalog_search_terms v cross join lateral unnest(v.terms || v.phrases) name
    where v.kind = 'part' and (v.tenant_id is null or v.tenant_id = p_tenant)
  ), categories as materialized (
    select id, name, public.catalog_search_text_v2(name) label
    from public.product_categories
    where tenant_id = p_tenant and is_active
  ), dictionary as (
    select concept, name, false literal from vocabulary
    union all
    select null, label, true from categories
  ), entries as materialized (
    select d.*, array(
      select private.supplier_word_stem_v1(token)
      from unnest(string_to_array(name, ' ')) token where token not in ('de', 'del')
    ) words
    from dictionary d where name <> ''
  ), hits as materialized (
    select p.src, p.tokens, p.pos, p.pos + cardinality(e.words) after_pos,
           e.concept, e.name, e.literal
    from positions p join entries e on e.words[1] = p.first_word
    where p.roots[p.pos:p.pos + cardinality(e.words) - 1] = e.words
  ), winner as (
    -- Primera pieza y, en la misma posición, frase completa más larga.
    select * from hits
    where src < 3 or (q ~ '^[0-9.]+( ?[a-z]+)?$' and c = '')
    order by src, pos, after_pos desc, literal, name limit 1
  ), part as materialized (
    select w.*, array(select distinct name from vocabulary where concept = w.concept) names,
      (select array_to_string(x.tokens[x.after_pos:coalesce((
          select min(y.pos) - 1 from hits y
          where y.src = 3 and y.pos >= x.after_pos
            and y.concept is distinct from x.concept and not y.literal
        ), cardinality(x.tokens))], ' ')
       from hits x
       where x.src = 3 and (x.concept = w.concept or (w.literal and x.name = w.name))
       order by x.pos, x.after_pos desc limit 1) requested
    from winner w
  ), named as materialized (
    -- Sólo palabras normalizadas del diccionario forman el patrón.
    select part.*, (
      select '^(?:' || string_agg(distinct replace(replace(
        regexp_replace(alias, '\m(de|del) +', '', 'g'), '.', '\.'), ' ', ' (?:de |del )?'), '|') || ')(?: |$)'
      from unnest(case when literal then array[name] else names end) alias
    ) pattern from part
  )
  select n.*, matches.ids, matches.branch into chosen
  from named n cross join lateral (
    select array_agg(id) ids, (array_agg(name order by length(name), id))[1] branch
    from categories where label ~ n.pattern
  ) matches;
  if not found or chosen.pattern is null then return null; end if;

  -- Cada plantilla se normaliza una vez. Una coincidencia de título completo
  -- gana a un prefijo. Conservar todas las plantillas de las familias ganadoras.
  with labels as materialized (
    select id, technical_family, public.catalog_search_text_v2(name) label
    from public.spec_templates
    where is_active and (tenant_id is null or tenant_id = p_tenant)
  ), titles as materialized (
    select *, regexp_replace(label, '\m(de|del) +', '', 'g') title from labels
  ), candidates as materialized (
    select t.id, t.technical_family,
      case when title ~ chosen.pattern and position(' ' || title || ' ' in ' ' || q || ' ') > 0 then 3
           when t.technical_family = any(chosen.names) or label = any(chosen.names) then 2
           when title ~ chosen.pattern or exists (
             select 1 from public.category_tech_mappings m
             where m.tenant_id = p_tenant and m.status = 'active'
               and m.template_id = t.id and m.category_id = any(chosen.ids)
           ) then 1
      end priority
    from titles t
  )
  select array_agg(id) into templates from candidates
  where technical_family in (
    select technical_family from candidates where priority = (select max(priority) from candidates)
  );

  -- Una cantidad antes de la pieza no es una dimensión de la ficha.
  if chosen.src = 1 then
    measure_text := array_to_string(chosen.tokens[chosen.after_pos:], ' ');
    rest := btrim(concat_ws(' ', array_to_string(chosen.tokens[1:chosen.pos - 1], ' '), measure_text));
  end if;
  if chosen.requested is not null and measure_text !~ '\m[0-9]' then
    measure_text := chosen.requested;
  end if;
  select coalesce(jsonb_agg(distinct jsonb_build_object(
    'n', parts[1]::numeric, 'unit', coalesce(parts[2], '')
  )), '[]') into sizes
  from regexp_matches(measure_text,
    '\m([0-9]{1,4}(?:\.[0-9]+)?)(?: *(mm|cm|kg|ml|v|t|g|l))?\M', 'g') parts;
  if jsonb_array_length(sizes) > 8 then return null; end if;
  return jsonb_build_object(
    'pattern', chosen.pattern, 'categories', coalesce(chosen.ids, '{}'),
    'templates', coalesce(templates, '{}'), 'branch', coalesce(chosen.branch, chosen.name),
    'rest', rest, 'measureText', measure_text, 'sizes', sizes
  );
end;
$part$;
revoke all on function assistant_runtime.inventory_part_v10(uuid,text,text,text)
  from public, anon, authenticated, service_role;
-- Comparaciones comunes a stock, demanda, precio y atributos numéricos.
create or replace function assistant_runtime.inventory_number_v10(
  actual numeric, op text, vals jsonb
) returns boolean language plpgsql immutable security invoker
set search_path=pg_catalog,pg_temp as $number$
declare
  a numeric := (vals->>0)::numeric;
  b numeric := (vals->>1)::numeric;
begin
  return case op
    when 'eq' then actual=a
    when 'neq' then actual<>a
    when 'lt' then actual<a
    when 'lte' then actual<=a
    when 'gt' then actual>a
    when 'gte' then actual>=a
    when 'between' then actual between least(a,b) and greatest(a,b)
    when 'in' then exists(select from jsonb_array_elements_text(vals) val where actual=val::numeric)
    else false end;
end
$number$;
revoke all on function assistant_runtime.inventory_number_v10(numeric,text,jsonb)
  from public,anon,authenticated,service_role;

-- Una fila por campo inequívoco de una plantilla disponible para el taller.
-- Las claves ambiguas y las marcadas legacy no están activas. La ficha puede
-- mostrar campos no filtrables, por eso is_filterable se exige sólo al filtrar.
create or replace function assistant_runtime.inventory_definitions_v10(p_tenant_id uuid)
returns table(template_id uuid, field_key text, definition_id uuid)
language plpgsql stable security invoker
set search_path = pg_catalog, public, pg_temp as $definitions$
begin
  return query
  select t.id, d.key::text, (array_agg(d.id))[1]
  from public.spec_templates t
  join public.spec_template_fields f on f.template_id = t.id
  join public.spec_definitions d on d.id = f.spec_definition_id
  where t.is_active and (t.tenant_id is null or t.tenant_id = p_tenant_id)
    and (d.tenant_id is null or d.tenant_id = p_tenant_id)
    and coalesce(t.form_contract->'roles'->>d.key, 'primary') <> 'legacy'
  group by t.id, d.key having count(distinct d.id) = 1;
end;
$definitions$;
revoke all on function assistant_runtime.inventory_definitions_v10(uuid)
  from public, anon, authenticated, service_role;

-- Recibe la definición activa y concat_ws(' ', name, description) desde la
-- misma lectura del catálogo. Sólo un hecho ausente o vencido permite recurrir
-- a la identidad. Un hecho contradictorio siempre prevalece sobre el nombre.
create or replace function assistant_runtime.inventory_source_v10(
  p_tenant_id uuid, p_product_id uuid, p_definition_id uuid,
  p_operator text, p_values jsonb, p_identity_surface text, p_identity_raw text,
  p_source_text text
) returns text
language plpgsql stable security invoker
set search_path = pg_catalog, public, pg_temp as $source$
declare
  fact record;
  matches boolean := false;
  valid boolean;
  labels text[];
  candidate text;
begin
  if p_definition_id is null then return 'unresolved'; end if;

  -- Un solo hecho por taller, sujeto, definición y ámbito. La lectura del
  -- nombre, si la hay, tiene como clave primaria el mismo identificador.
  select d.data_type, f.id, f.source, f.value_number, f.value_boolean, f.value_text,
         r.source_digest, r.vocabulary_digest
  into fact
  from public.spec_definitions d
  left join public.spec_facts f
    on f.spec_definition_id = d.id and f.tenant_id = p_tenant_id
   and f.subject_type = 'product' and f.subject_id = p_product_id
   and f.subject_scope is null
  left join public.spec_fact_readings r on r.fact_id = f.id
  where d.id = p_definition_id and (d.tenant_id is null or d.tenant_id = p_tenant_id)
    and d.is_filterable;
  if not found then return 'unresolved'; end if;

  valid := fact.id is not null;
  if valid and fact.source = 'name_reading' then
    valid := p_source_text is not null and fact.source_digest is not null
      and fact.source_digest = encode(sha256(convert_to(p_source_text, 'UTF8')), 'hex')
      and fact.vocabulary_digest is not null
      and fact.vocabulary_digest = public.spec_definition_vocabulary_digest_internal_v1(p_definition_id);
  end if;

  if valid then
    if fact.data_type = 'number' then
      if fact.value_number is null then return 'conflict'; end if;
      matches := assistant_runtime.inventory_number_v10(fact.value_number,p_operator,p_values);
    elsif fact.data_type = 'boolean' then
      if fact.value_boolean is null then return 'conflict'; end if;
      if p_operator = 'eq' then matches := fact.value_boolean = (p_values->>0)::boolean;
      elsif p_operator = 'neq' then matches := fact.value_boolean <> (p_values->>0)::boolean;
      end if;
    elsif fact.data_type in ('single_select', 'multi_select', 'text') then
      -- Una sola lectura de las etiquetas vigentes, con el orden original.
      select array_agg(sv.label order by fv.position) into labels
      from public.spec_fact_values fv
      join public.spec_definition_values sv on sv.id = fv.value_id
      where fv.fact_id = fact.id;
      if p_operator = 'contains' then
        candidate := public.assistant_normalize_query_internal_v1(p_values->>0);
        matches := position(candidate in public.assistant_normalize_query_internal_v1(
          concat_ws(' ', fact.value_text, array_to_string(labels, ', '), to_jsonb(labels)::text)
        )) > 0;
      else
        -- Incluye la representación de lista completa y cada valor suelto.
        -- La representación adicional vacía conserva el display_value histórico.
        matches := exists (
          select 1
          from jsonb_array_elements_text(p_values) requested(value)
          join unnest(array[fact.value_text, array_to_string(labels, ', '), ''] || labels) item(value)
            on public.assistant_normalize_query_internal_v1(requested.value)
             = public.assistant_normalize_query_internal_v1(item.value)
        );
        if p_operator = 'neq' then matches := not matches; end if;
      end if;
    end if;
    return case when not matches then 'conflict'
                when fact.source = 'name_reading' then 'name_reading'
                else 'product_spec' end;
  end if;

  -- La identidad respalda igualdad o pertenencia, nunca un rango. Una cifra
  -- debe coincidir con todo el bloque de dígitos y puntos del texto original.
  if p_operator in ('eq', 'in') then
    for candidate in
      select public.assistant_normalize_query_internal_v1(value)
      from jsonb_array_elements_text(p_values) requested(value)
    loop
      if position(' ' || candidate || ' ' in ' ' || coalesce(p_identity_surface, '') || ' ') > 0
         or (candidate ~ '^[0-9]+(?:[.][0-9]+)?$' and exists (
           select 1 from regexp_matches(p_identity_raw, '[0-9.]+', 'g') block
           where block[1] = candidate
         )) then
        return 'identity_fallback';
      end if;
    end loop;
  end if;
  return 'unresolved';
end;
$source$;
revoke all on function assistant_runtime.inventory_source_v10(uuid,uuid,uuid,text,jsonb,text,text,text)
  from public, anon, authenticated, service_role;
-- Seleccionar la dimensión dentro de cada plantilla. Toda duda se devuelve
-- como tal. El vínculo de un hecho se comprueba con la misma foto del catálogo.
create or replace function assistant_runtime.inventory_dimensions_v10(
  p_tenant uuid, p_templates uuid[], p_sizes jsonb, p_predicates jsonb, p_bindings jsonb
) returns table(template_id uuid,ord bigint,definition_id uuid,ambiguous boolean)
language plpgsql stable security invoker set search_path=pg_catalog,public,pg_temp
as $dimensions$
#variable_conflict use_column
begin
  if p_sizes='[]' then return; end if;
  return query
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
            where f.tenant_id=p_tenant and f.subject_type='product' and f.subject_scope is null
              and f.spec_definition_id=d.id and f.value_number=w.n and f.source<>'name_reading'
              and (p_bindings->f.subject_id::text->>0)::uuid=d.template_id
              and (p_bindings->f.subject_id::text->>2)::boolean)
          or opt.matches then 2
        else 0 end score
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
    from ranked where place=1 group by template_id,ord;
end
$dimensions$;
revoke all on function assistant_runtime.inventory_dimensions_v10(uuid,uuid[],jsonb,jsonb,jsonb)
  from public,anon,authenticated,service_role;

-- Comparar la identidad con la frase. Ningún patrón incorpora el nombre
-- de la fila. Los únicos patrones variables provienen de números del pedido.
create or replace function assistant_runtime.inventory_text_v10(
  p_query text, p_sku text, p_barcode text, p_raw_text text,
  p_identity text, p_raw text
) returns boolean language plpgsql stable security invoker
set search_path=pg_catalog,public,pg_temp as $text$
declare
  token text;
begin
  if p_query is null then return true; end if;
  foreach token in array string_to_array(p_query,' ') loop
    if token ~ '[0-9]' then
      if position(' '||token||' ' in ' '||p_identity||' ')=0
         and not (token ~ '^[0-9]+$' and p_raw ~ ('(^|[^0-9])'||token||'([^0-9]|$)'))
         and public.assistant_normalize_query_internal_v1(p_sku)<>token
         and public.assistant_normalize_query_internal_v1(p_barcode)<>token
      then return false; end if;
    -- Un token alfabético no contiene separadores. Su presencia se comprueba
    -- directamente en el texto sin acentos, sin rehacer la normalización.
    elsif position(token in p_raw_text)=0 then
      return false;
    end if;
  end loop;
  return true;
end
$text$;
revoke all on function assistant_runtime.inventory_text_v10(text,text,text,text,text,text)
  from public,anon,authenticated,service_role;

-- Las mismas restricciones para cualquier ruta. Las opciones se traducen
-- antes de cruzarlas con los predicados inferidos de la frase.
create or replace function assistant_runtime.inventory_validate_v10(
  p_tenant_id uuid, p_technical_predicates jsonb, p_operational_predicates jsonb,
  out translated jsonb, out fields text[], out dropped integer
) returns record language plpgsql stable security invoker
set search_path=pg_catalog,public,pg_temp as $validate$
declare
  v_predicate jsonb;
  v_translated_values jsonb;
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
begin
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
        or definition.tenant_id = p_tenant_id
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

    -- Una abreviatura puede representar más de una opción del catálogo.
    if v_definition.data_type in ('single_select', 'multi_select')
       and v_operator in ('eq', 'neq', 'in')
       and jsonb_array_length(v_definition.allowed_values) > 0 then
      select jsonb_agg(distinct options.candidate) into v_translated_values
        from jsonb_array_elements_text(v_values) requested(term)
        left join lateral jsonb_array_elements(
          public.assistant_resolve_select_value_internal_v1(v_definition.allowed_values,requested.term)
        ) options(candidate) on true;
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
  translated := v_applied_predicates;
  fields := v_fields;
  dropped := v_dropped_predicates;
end
$validate$;
revoke all on function assistant_runtime.inventory_validate_v10(uuid,jsonb,jsonb)
  from public,anon,authenticated,service_role;
-- Interpretar el pedido una sola vez. Las salidas distinguen la consulta
-- de familia de la frase original que puede recuperar nombres y servicios.
create or replace function assistant_runtime.inventory_plan_v10(
  v_tenant uuid, p_query text, p_category text, p_request text,
  v_catalog assistant_runtime.inventory_product_v10[], v_bindings jsonb, p_exact boolean,
  v_fields text[], v_dropped_predicates integer, inout filters jsonb,
  out is_tube boolean, out tube_fit jsonb, out part jsonb,
  out exact_code boolean, out name_words text[], out literal text,
  out sizes jsonb, out templates uuid[], out categories uuid[],
  out phrase text, out category_filter text, out inferred_predicates jsonb,
  out inferred_categories uuid[], out include_original boolean, out original_filters jsonb,
  out original_phrase text, out original_categories uuid[], out max_drop int
) returns record language plpgsql stable security invoker
set search_path=pg_catalog,public,pg_temp as $plan$
declare
  v_text jsonb;
  v_context jsonb;
  v_phrases text[] := '{}';
  v_analyses jsonb;
  v_inferred jsonb;
  v_explicit boolean := cardinality(v_fields)>0;
  v_options jsonb;
begin
  sizes := '[]';
  original_filters := '[]';
  include_original := false;
  max_drop := 0;
  phrase := nullif(public.assistant_normalize_query_internal_v1(p_query), '');
  category_filter := nullif(
    public.assistant_normalize_query_internal_v1(p_category), ''
  );
  v_text := public.assistant_tube_measure_internal_v1(p_query);
  -- Si el modelo abrevió «cámara …» a la medida o a la categoría, aún
  -- tenemos la pregunta del operador. Nunca convertir un código de pieza
  -- ni una consulta explícita de otra familia en una búsqueda de cámaras.
  v_context := public.assistant_tube_measure_internal_v1(left(p_request, 1024));
  if v_text->>'tube' = 'true' or category_filter ~ '\mcamaras?\M'
     or (category_filter is null and not coalesce(phrase ~ '\m(neumaticos?|cubiertas?|llantas?|ruedas?)\M',false)
         and ((v_context->>'tube' = 'true' and
               (phrase is null or v_text ?| array['wheel','bsd','valve','stem'])) or
           (v_text ? 'bsd' and v_text ? 'lo' and not (v_text ? 'rest')
            and not coalesce(lower(unaccent(p_request)) ~ '\m(neumaticos?|cubiertas?|llantas?|ruedas?)\M',false)))) then
    tube_fit := v_text - 'rest' - 'tube';
    if not (tube_fit ?| array['wheel','bsd']) or
       (not (tube_fit ? 'lo') and v_context ? 'lo' and tube_fit->>'bsd' = v_context->>'bsd') then
      tube_fit := (v_context - 'rest' - 'tube') || tube_fit;
    elsif v_context->>'tube' = 'true'
       and (v_context->>'bsd' is null or v_context->>'bsd'=tube_fit->>'bsd')
       and (v_context->>'lo' is null or v_context->'lo'=tube_fit->'lo') then
      tube_fit := (v_context - array['rest','tube','wheel','bsd','lo','hi']) || tube_fit;
    end if;
  end if;

  is_tube := coalesce(tube_fit ?| array['wheel','bsd','valve','stem'],false);
  exact_code := p_exact and phrase is not null and not is_tube;
  literal := phrase;

  -- Una lectura para el pedido y, si la familia podría ocultar un nombre,
  -- su forma literal. Ambas comparten las definiciones y la evidencia.
  if is_tube then
    if category_filter ~ '^camaras?$' then category_filter := null; end if;
    phrase := v_text->>'rest';
    if phrase is not null then v_phrases := array['camaras '||phrase]; end if;
  elsif exact_code then
    phrase := null;
  else
    part := assistant_runtime.inventory_part_v10(v_tenant,p_query,p_category,p_request);
    if part is not null then
      templates := array(select jsonb_array_elements_text(part->'templates')::uuid);
      categories := array(select jsonb_array_elements_text(part->'categories')::uuid);
      sizes := part->'sizes';
      if category_filter ~ (part->>'pattern') and not exists (
        select 1 from public.product_categories pc where pc.tenant_id=v_tenant and pc.is_active
          and public.assistant_normalize_query_internal_v1(pc.name)=category_filter
      ) then category_filter := null; end if;

      v_phrases := array[concat_ws(' ',part->>'branch',part->>'rest')];
      include_original := literal is not null and not v_explicit and sizes='[]';
      if include_original then v_phrases := array_append(v_phrases,p_query); end if;
    elsif phrase is not null then
      v_phrases := array[p_query];
    end if;
  end if;
  if (is_tube or part is not null) and v_dropped_predicates>0 then
    raise exception 'Invalid AI tool arguments' using errcode='22023';
  end if;
  if category_filter is not null and not exists (
    select 1
    from public.product_categories category
    where category.tenant_id = v_tenant
      and category.is_active is true
      and (
        public.assistant_normalize_query_internal_v1(category.name) = category_filter
        or public.assistant_normalize_query_internal_v1(category.full_path) = category_filter
      )
  ) then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;


  if cardinality(v_phrases)>0 then
    v_analyses := assistant_runtime.inventory_infer_v10(v_tenant,v_phrases,v_bindings);
    -- Sólo los residuos que nombran una palabra real del taller restringen
    -- la búsqueda. No volver a consultar la tabla por cada palabra.
    if exists (select 1 from jsonb_array_elements(v_analyses) a where a->>'residual'<>'') then
      with residual as (
        select distinct token from jsonb_array_elements(v_analyses) a
        cross join lateral unnest(string_to_array(a->>'residual',' ')) token
      ), real_words as materialized (
        select token from residual where exists (
          select 1 from unnest(v_catalog) p
          -- Sólo tokens alfanuméricos de la frase forman el patrón.
          where position(token in p.raw_text)>0
            and p.raw_text ~ ('(^|[^a-z0-9])'||token||'([^a-z0-9]|$)'))
      )
      select jsonb_agg(a||jsonb_build_object('residual',coalesce((
        select string_agg(token,' ' order by pos)
        from unnest(string_to_array(a->>'residual',' ')) with ordinality words(token,pos)
        join real_words using(token)),'')) order by i)
        into v_analyses from jsonb_array_elements(v_analyses) with ordinality x(a,i);
    end if;
    v_inferred := v_analyses->0;
    inferred_predicates := v_inferred->'predicates';
  end if;

  if is_tube and phrase is not null then
    select filters || coalesce(jsonb_agg(predicate),'[]'::jsonb)
      into filters
      from jsonb_array_elements(v_inferred->'predicates') predicate
     where not (predicate->>'field'=any(v_fields))
       and exists (
         select 1 from public.spec_templates t
         join public.spec_template_fields tf on tf.template_id=t.id
         join public.spec_definitions d on d.id=tf.spec_definition_id
         where t.is_active and t.technical_family='tube' and d.key=predicate->>'field'
           and (t.tenant_id is null or t.tenant_id=v_tenant)
           and (tf.tenant_id is null or tf.tenant_id=v_tenant)
           and (d.tenant_id is null or d.tenant_id=v_tenant)
           and coalesce(t.form_contract->'roles'->>d.key,'primary') <> 'legacy');
    phrase := nullif(v_inferred->>'residual','');
  elsif part is not null then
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
         where tf.template_id=any(templates) and d.is_filterable and o.is_active
           and coalesce(t.form_contract->'roles'->>d.key,'primary')<>'legacy'
           and (tf.tenant_id is null or tf.tenant_id=v_tenant)
           and (d.tenant_id is null or d.tenant_id=v_tenant)
           and (o.tenant_id is null or o.tenant_id=v_tenant)
           and o.label ~ '^[0-9]+ [[:alpha:]]'
           and position(' '||public.catalog_search_query_v2(o.label)||' '
                 in ' '||(part->>'measureText')||' ')>0
         group by o.label having count(distinct d.key)=1
      ) named;
    if v_options<>'[]' then
      select coalesce(jsonb_agg(s),'[]') into sizes from jsonb_array_elements(sizes) s
       where s->>'unit'<>'' or not exists (select 1 from jsonb_array_elements(v_options) o
         where split_part(o#>>'{values,0}',' ',1)=s->>'n');
      select filters||coalesce(jsonb_agg(o),'[]') into filters
        from jsonb_array_elements(v_options) o where not (o->>'field'=any(v_fields));
    end if;
    -- La inferencia general descarta palabras cortas. Un modelo alfanumérico
    -- identifica aunque tenga sólo dos caracteres. Conservarlo entero.
    select string_agg(distinct token,' ') into phrase from (
      select unnest(string_to_array(v_inferred->>'residual',' ')) token
      union all
      select code from unnest(string_to_array(part->>'rest',' ')) code
       where code ~ '^[a-z]+[0-9][a-z0-9]*$'
    ) words
     where token !~ '^[0-9]+(?:\.[0-9]+)?(?:mm|cm|v|t|ml|kg|g|l)?$'
       and token <> '' and token !~ (part->>'pattern');
    select filters || coalesce(jsonb_agg(p),'[]'::jsonb)
      into filters from jsonb_array_elements(inferred_predicates) p
     where not (p->>'field'=any(v_fields))
       and not (jsonb_array_length(sizes)>0 and p->'values'->>0 ~ '^[0-9]')
       and exists (
         select 1 from public.spec_template_fields tf
         join public.spec_definitions d on d.id=tf.spec_definition_id
         where tf.template_id=any(templates) and d.key=p->>'field'
           and (tf.tenant_id is null or tf.tenant_id=v_tenant)
           and (d.tenant_id is null or d.tenant_id=v_tenant));

    if include_original then
      original_filters := v_analyses#>'{1,predicates}';
      select array_agg(id::uuid) into original_categories
      from jsonb_array_elements_text(v_analyses#>'{1,categories}') id;
      original_phrase := case when original_filters<>'[]' or original_categories is not null
          then nullif(v_analyses#>>'{1,residual}','') else literal end;
    end if;
  elsif not is_tube and not exact_code and phrase is not null then
    select array_agg(id::uuid) into inferred_categories
      from jsonb_array_elements_text(v_inferred->'categories') id;
    if inferred_predicates<>'[]' or inferred_categories is not null then
      phrase := nullif(v_inferred->>'residual','');
      select coalesce(jsonb_agg(k order by pos),'[]') || inferred_predicates
        into filters
      from jsonb_array_elements(filters) with ordinality chosen(k,pos)
      where not exists(select 1 from jsonb_array_elements(inferred_predicates) p
                         where p->>'field'=k->>'field');
      max_drop := greatest(0,least(3,jsonb_array_length(inferred_predicates)-1));
    end if;
  end if;

  if not is_tube and not v_explicit and not exact_code and literal is not null then
    select array_agg(distinct word) into name_words
    from unnest(string_to_array(public.catalog_search_query_v2(p_query),' ')) word
    where word not in ('','de','del') and (part is null or sizes='[]'
      or word !~ '^([0-9]+(\.[0-9]+)?(mm|cm|v|t|ml|kg|g|l)?|mm|cm|ml|kg)$')
      -- Conservar el nombre de la pieza, los códigos y los calificativos
      -- reales. Las palabras de la pregunta se distinguen con el catálogo,
      -- sin una lista de formas de preguntar.
      and (part is null or word<>all(string_to_array(part->>'rest',' '))
        or word ~ '[0-9]' or word=any(string_to_array(phrase,' '))
        or exists (select from unnest(v_catalog) p where
            position(' '||word||' ' in ' '||p.plain_name||' ')>0));
    -- Si la consulta llegó reducida al número, recuperar la pieza que
    -- motivó la elección de la familia, en las palabras del operador.
    if name_words is null and sizes<>'[]' then
      name_words := string_to_array(btrim((regexp_match(
        public.catalog_search_text_v2(left(p_request,1024)),
        '\m'||substr(part->>'pattern',2)))[1]),' ');
    end if;
  end if;
end
$plan$;
revoke all on function assistant_runtime.inventory_plan_v10(
  uuid,text,text,text,assistant_runtime.inventory_product_v10[],jsonb,boolean,text[],integer,jsonb
) from public,anon,authenticated,service_role;


-- Única entrada para el asistente. La autoridad y el taller proceden del JWT.
create or replace function public.assistant_search_inventory_v10(
  p_query text, p_category text, p_availability text, p_technical_predicates jsonb,
  p_operational_predicates jsonb, p_sort_field text, p_sort_direction text,
  p_limit integer, p_selection_mode text, p_request text default null
) returns jsonb language plpgsql stable security definer
set search_path = pg_catalog, public, pg_temp
set statement_timeout = '4500ms'
set jit = off
as $search$
declare
  v_catalog assistant_runtime.inventory_product_v10[];
  v_bindings jsonb;
  v_tenant uuid;
  v_exact boolean;
  v_fields text[];
  v_dropped integer;
  intent record;
  v_fit jsonb;
  v_items jsonb;
  v_total integer;
  v_coverage jsonb;
  zeroes constant jsonb := '{"count":0,"inStock":0,"units":0,"untracked":0}';
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.operational') authority;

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

  select translated,fields,dropped into p_technical_predicates,v_fields,v_dropped
    from assistant_runtime.inventory_validate_v10(v_tenant,p_technical_predicates,p_operational_predicates);
  select catalog,bindings,exact_code into v_catalog,v_bindings,v_exact
    from assistant_runtime.inventory_catalog_v10(v_tenant,p_query);
  select * into strict intent from assistant_runtime.inventory_plan_v10(
    v_tenant,p_query,p_category,p_request,v_catalog,v_bindings,v_exact,
    v_fields,v_dropped,p_technical_predicates);

  -- Aplicar los filtros comunes una vez. El resto de la consulta sólo
  -- trabaja con la proyección y las fichas de los candidatos.
    with recursive selected_category as materialized (
      select category.id, category.name, category.full_path
      from public.product_categories category
      where intent.category_filter is not null
        and category.tenant_id = v_tenant
        and category.is_active is true
        and (
          public.assistant_normalize_query_internal_v1(category.name) = intent.category_filter
          or public.assistant_normalize_query_internal_v1(category.full_path) = intent.category_filter
        )
      order by (
        public.assistant_normalize_query_internal_v1(category.full_path) = intent.category_filter
      ) desc, category.level desc
      limit 1
    ), category_scope as (
      select selected.id from selected_category selected
      union
      select child.id
      from public.product_categories child
      join category_scope parent on child.parent_id = parent.id
      where child.tenant_id = v_tenant
        and child.is_active is true
    ), scoped_families as materialized (
      select t.technical_family
      from public.category_tech_mappings m
      join category_scope c on c.id=m.category_id
      join public.spec_templates t on t.id=m.template_id and t.is_active
      where m.tenant_id=v_tenant and m.status='active'
        and (t.tenant_id is null or t.tenant_id=m.tenant_id)
      union
      select p.technical_family from unnest(v_catalog) p
      join category_scope c on c.id=p.category_id
    ), requested_operational_predicates as materialized (
      select predicate.value ->> 'field' field_key,
        predicate.value ->> 'operator' operator,
        predicate.value -> 'values' values
      from jsonb_array_elements(p_operational_predicates) predicate(value)
    ), recent_demand as materialized (
      select sold.product_id, sold.units
      from public.product_units_sold_internal_v1(v_tenant, 90) sold

    ), eligible as (
      select product.*, floor(coalesce(demand.units,0))::int sold_recently
      from unnest(v_catalog) product
      left join recent_demand demand on demand.product_id=product.entity_id
      where (not intent.exact_code or lower(product.sku)=lower(p_query) or product.barcode=p_query)
        and (intent.category_filter is null or product.category_id in (select id from category_scope)
             or product.technical_family in (select technical_family from scoped_families))
        and (not intent.is_tube or (not coalesce(product.is_service,false)
        and (product.technical_family = 'tube' or (
          product.technical_family is null and
          (unaccent(lower(product.name)) ~ '\m(camaras?|inner tubes?)\M'
           or unaccent(lower(coalesce(product.category_name,product.category))) ~ '^(camaras?|inner tubes?)$'
           or product.category_id in (
             select c.id from public.product_categories c
              where c.tenant_id = v_tenant
                and unaccent(lower(c.name)) ~ '^(camaras?|inner tubes?)$'))
        ))
        ))
    ), available as materialized (
      select scoped.*,
        case
          when not tracks_inventory then 'not_tracked'
          when available_stock <= 0 then 'out_of_stock'
          when available_stock <= minimum_stock then 'low_stock'
          else 'in_stock'
        end availability
      from eligible scoped
      where (p_availability='any' or (tracks_inventory and case p_availability
        when 'in_stock' then available_stock>0
        when 'low_stock' then available_stock>0 and available_stock<=minimum_stock
        when 'out_of_stock' then available_stock<=0
      end))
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
            or not assistant_runtime.inventory_number_v10(
                 actual.actual_value,predicate.operator,predicate.values)
        )

    -- Familia y nombre se evalúan por separado. Una categoría equivocada
    -- no basta para eliminar una identidad literal.
    ), classified as materialized (
      select product.*,
          intent.part is null or (not coalesce(product.is_service,false) and (
            product.template_id=any(intent.templates)
            or (product.template_id is null and (
              product.category_id=any(intent.categories)
              or public.catalog_search_text_v2(coalesce(product.category_name,product.category)) ~ (intent.part->>'pattern')
              or public.catalog_search_text_v2(product.name) ~ (intent.part->>'pattern')))
            or (cardinality(intent.templates)=0 and product.category_id=any(intent.categories))
          )) in_family,
          intent.name_words is not null and (
            (intent.sizes='[]' and position(intent.literal in product.plain_name)>0)
            or (product.is_service and intent.sizes='[]'
                and position(' '||product.plain_name||' ' in ' '||intent.literal||' ')>0)
            -- La grafía decimal se normaliza sólo si el nombre contiene al
            -- menos la primera parte de la primera palabra solicitada.
            or (position(split_part(intent.name_words[1],'.',1) in unaccent(lower(product.name)))>0
                and intent.name_words <@ string_to_array(public.catalog_search_text_v2(
                  case when intent.sizes<>'[]' and intent.literal !~ '\mpara\M'
                    then regexp_replace(product.name,'\mpara\M.*$','','i') else product.name end),' '))
          ) by_name
      from available product
    ), candidate_rows as materialized (
      select p.*, case when intent.filters<>'[]' or intent.original_filters<>'[]'
                         or intent.phrase ~ '[0-9]' or intent.original_phrase ~ '[0-9]'
                   then unaccent(lower(concat_ws(' ',p.name,p.brand,p.model,p.manufacturer,
                                        p.category_name,p.category))) end identity_raw
      from classified p
      where p.by_name or p.in_family or intent.include_original
    ), product_surfaces as materialized (
      select p.*, case when identity_raw is not null then btrim(regexp_replace(identity_raw,'[^a-z0-9]+',' ','g')) end identity_surface
      from candidate_rows p

    -- Fichas de cámara. Una fila de compatibilidad debe cubrir la medida completa.
    ), tube_fields as materialized (
      -- La vinculación activa se resuelve una vez por plantilla, como en la
      -- traducción general. Un campo legacy o ambiguo no prueba compatibilidad.
      select t.id template_id, d.key, (array_agg(distinct d.id))[1] definition_id
      from public.spec_templates t
      join public.spec_template_fields tf on tf.template_id = t.id
      join public.spec_definitions d on d.id = tf.spec_definition_id
      where intent.is_tube and t.is_active and (t.tenant_id is null or t.tenant_id = v_tenant)
        and (tf.tenant_id is null or tf.tenant_id = v_tenant)
        and (d.tenant_id is null or d.tenant_id = v_tenant)
        and coalesce(t.form_contract->'roles'->>d.key,'primary') <> 'legacy'
        and d.key in ('tube_fit_rows','valve_standard','valve_length_mm_value')
      group by t.id, d.key having count(distinct d.id)=1
    ), sheets as materialized (
      select p.entity_id, jsonb_object_agg(d.key,case d.key
        when 'tube_fit_rows' then f.value_json
        when 'valve_length_mm_value' then to_jsonb(f.value_number)
        else to_jsonb(coalesce((
          select v.label from public.spec_fact_values fv
          join public.spec_definition_values v on v.id=fv.value_id
            and v.spec_definition_id=d.definition_id and v.is_active
            and (v.tenant_id is null or v.tenant_id = v_tenant)
          where fv.fact_id=f.id order by fv.position limit 1), f.value_text)) end) facts
      from product_surfaces p
      join tube_fields d on d.template_id=p.template_id
      join public.spec_facts f on f.tenant_id=v_tenant and f.subject_type='product'
        and f.subject_id=p.entity_id and f.subject_scope is null and f.spec_definition_id=d.definition_id
      group by p.entity_id

    -- Las demás familias asignan cada medida a una dimensión de su plantilla.
    ), dimensions as materialized (
      -- Dos medidas que apuntan al mismo campo escalar no se pueden
      -- exigir juntas. Hace falta consultar cada alternativa por separado.
      select dim.template_id,dim.ord,dim.definition_id,dim.ambiguous or
        (dim.definition_id is not null and def.data_type<>'multi_select' and
         count(*) over (partition by dim.template_id,dim.definition_id)>1) ambiguous
      from assistant_runtime.inventory_dimensions_v10(
        v_tenant,intent.templates,intent.sizes,intent.inferred_predicates,v_bindings) dim
      left join public.spec_definitions def on def.id=dim.definition_id
      where jsonb_array_length(intent.sizes)>0
    ), evidence as (
      select p.entity_id, wanted.ord, case
        when d.ambiguous then
          case when label.matches then 'identity_fallback' else 'unverified' end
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
      cross join jsonb_array_elements(intent.sizes) with ordinality wanted(size,ord)
      left join dimensions d on d.template_id=p.template_id and d.ord=wanted.ord
      left join public.spec_definitions def on def.id=d.definition_id
      left join public.spec_facts f on f.tenant_id=v_tenant
        and f.subject_type='product' and f.subject_id=p.entity_id and f.subject_scope is null
        and f.spec_definition_id=d.definition_id and f.source<>'name_reading'
      cross join lateral (
        select count(*)>0 as known, bool_or(
          (regexp_match(public.catalog_search_query_v2(o.label),
           '^([0-9]+(?:\.[0-9]+)?)(?: ?(?:mm|cm|kg|ml|v|t|g|l))?$'))[1]::numeric=(wanted.size->>'n')::numeric
        ) matches
        from public.spec_fact_values fv join public.spec_definition_values o on o.id=fv.value_id
        where fv.fact_id=f.id and o.spec_definition_id=d.definition_id and o.is_active
          and (o.tenant_id is null or o.tenant_id=v_tenant)
      ) options
      cross join lateral (
        select bool_or(m[1]::numeric=(wanted.size->>'n')::numeric
                 and (m[2] is null or unit.expected is null or unit.expected=m[2])) matches,
               bool_or(m[2]=unit.expected and m[1]::numeric<>(wanted.size->>'n')::numeric) other_measure
        from regexp_matches(public.catalog_search_query_v2(
             regexp_replace(regexp_replace(lower(p.name),'\m[a-z]+[a-z0-9]*[-/][0-9]+(?:\.[0-9]+)?',' ','g'),
               '([0-9])m{3,}\M','\1mm','g')),
             '\m([0-9]{1,4}(?:\.[0-9]+)?)(?: *(mm|cm|kg|ml|v|t|g|l))?\M','g') m
        cross join lateral (select coalesce(nullif(wanted.size->>'unit',''),nullif(lower(def.unit),'')) expected) unit
      ) label
    ), measurements as (
      select entity_id,case when bool_or(source='conflict') then 'conflict'
        when bool_or(source='unverified') then 'unverified'
        when bool_or(source='identity_fallback') then 'identity_fallback'
        else 'product_spec' end as source from evidence group by entity_id
    ), active_fields as materialized (
      select * from assistant_runtime.inventory_definitions_v10(v_tenant)
    ), assessed as materialized (
      select p.*, m.source measure,
             case when intent.is_tube then public.assistant_tube_match_internal_v1(intent.tube_fit,p.name,s.facts) end fit
      from product_surfaces p
      left join sheets s using(entity_id)
      left join measurements m using(entity_id)
      where m.source is distinct from 'conflict'
        and (p.in_family or m.source is distinct from 'unverified')

    -- Las dos lecturas pueden explicar la misma fila. El texto literal y el
    -- de la familia se contrastan contra esa fila, nunca contra otra búsqueda.
    ), routes as (
      select false original, intent.filters filters, intent.phrase phrase,
             intent.inferred_categories categories, intent.max_drop max_drop
      union all
      select true, intent.original_filters, intent.original_phrase, intent.original_categories,
             greatest(0,least(3,jsonb_array_length(intent.original_filters)-1)) where intent.include_original
    ), possible as materialized (
      select p.entity_id, p.template_id, r.original, r.filters, r.max_drop
      from assessed p cross join routes r
      where (not intent.is_tube or p.fit is not null)
        and (r.original or p.by_name or p.in_family)
        and ((not r.original and p.by_name) or (
          (r.categories is null or p.category_id=any(r.categories))
          and (r.phrase is null or assistant_runtime.inventory_text_v10(
            r.phrase,p.sku,p.barcode,p.raw_text,p.identity_surface,p.identity_raw))))
    ), requested as materialized (
      select r.entity_id, r.original, f.item, f.pos
      from possible r cross join lateral jsonb_array_elements(r.filters) with ordinality f(item,pos)
    ), sources as materialized (
      select k.entity_id, k.item,
             assistant_runtime.inventory_source_v10(v_tenant, k.entity_id,
               d.definition_id, k.item->>'operator',k.item->'values',
               p.identity_surface,p.identity_raw,concat_ws(' ',p.name,p.description)) evidence
      from (select distinct entity_id,item from requested) k
      join assessed p using(entity_id)
      left join active_fields d on d.template_id=p.template_id and d.field_key=k.item->>'field'
    ), checks as (
      select r.entity_id, r.original, i as dropped,
             coalesce(bool_and(s.evidence in ('product_spec','identity_fallback')
               or (not r.original and not intent.is_tube and s.evidence='name_reading')),true) satisfied,
             coalesce(bool_or(s.evidence='conflict'),false) conflict,
             case when count(s.evidence)=0 then 'not_applicable'
                  when bool_and(s.evidence='product_spec') then 'product_spec'
                  else 'identity_fallback' end as source
      from possible r
      cross join lateral generate_series(0,r.max_drop) i
      left join requested q on q.entity_id=r.entity_id and q.original=r.original
                            and q.pos<=jsonb_array_length(r.filters)-i
      left join sources s on s.entity_id=q.entity_id and s.item=q.item
      group by r.entity_id,r.original,i
    ), valid as (
      -- Sólo se puede soltar la cola de predicados deducidos. Elegir el nivel
      -- más estricto que dé resultados en cada lectura, tras aplicar stock y
      -- filtros obligatorios. No recalcular las fichas al soltar un filtro.
      select c.*, min(c.dropped) over(partition by c.original) best
      from checks c join assessed p using(entity_id)
      where c.satisfied or (not c.original and not intent.is_tube and
          (p.by_name or (intent.part is not null and not c.conflict)))
    ), winner as (
      select distinct on(entity_id) entity_id,original,satisfied,source
      from valid where dropped=best
      order by entity_id,original desc
    ), matched as materialized (
      select p.*, case
        when intent.is_tube and p.fit->>'source'='unverified' then 'unverified'
        when intent.is_tube and w.source='identity_fallback' then 'identity_fallback'
        when intent.is_tube then p.fit->>'source'
        when p.measure='unverified' then 'unverified'
        when not w.satisfied and not p.by_name then 'unverified'
        when p.measure='identity_fallback' then 'identity_fallback'
        when p.measure='product_spec' and w.satisfied and w.source<>'identity_fallback' then 'product_spec'
        when p.by_name then 'identity_fallback'
        else w.source end technical_match
      from winner w join assessed p using(entity_id)

    -- Calcular cobertura, valoración y orden sobre la población completa.
    ), populations as (
      select technical_match, jsonb_build_object(
        'count',count(*),
        'inStock',count(*) filter(where tracks_inventory and available_stock > 0),
        'units',coalesce(sum(available_stock) filter(where tracks_inventory and available_stock > 0),0),
        'untracked',count(*) filter(where not tracks_inventory)
      ) totals
      from matched group by technical_match
    ), ranked as (
      select m.*,
             case p_sort_field
               when 'stock' then available_stock
               when 'minimum_stock' then minimum_stock
               when 'sold_recently' then sold_recently
               when 'price' then price
               when 'margin' then case when price>0 and cost>0 then (price-cost)/price end
             end sort_value
      from matched m where technical_match<>'unverified'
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
        -- Sólo el stock con costo conocido aporta a la inversión.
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
          case when p_sort_field='relevance' and intent.sizes='[]'
            then by_name end desc nulls last,
          case when p_sort_field='relevance' and intent.sizes='[]' and by_name
            then in_family end desc nulls last,
          case when (intent.is_tube or intent.part is not null) and p_sort_field='relevance'
            then tracks_inventory and available_stock>0 end desc nulls last,
          case when (intent.is_tube or intent.part is not null) and p_sort_field='relevance'
            then technical_match='product_spec' end desc nulls last,
          case when p_sort_direction='asc' then sort_value end asc nulls last,
          case when p_sort_direction='desc' then sort_value end desc nulls last,
          case when p_sort_field='name' and p_sort_direction='asc' then plain_name end asc nulls last,
          case when p_sort_field='name' and p_sort_direction='desc' then plain_name end desc nulls last,
          case when p_sort_field='relevance' and intent.phrase is not null
               then public.assistant_normalize_query_internal_v1(sku)=intent.phrase end desc nulls last,
          case when p_sort_field='relevance' and intent.phrase is not null
               then position(intent.phrase in plain_name)>0 end desc nulls last,
          case when p_sort_field = 'relevance' then updated_at end desc nulls last,
          plain_name, entity_id
        ) ordinal
      from ranked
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
        'technicalSpecs', case when intent.is_tube then concat_ws(' · ',nullif(fit->>'detail',''),details.specs)
                               else details.specs end,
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
      coalesce(max(matched_count),0),
      jsonb_build_object(
        'mode',case when intent.is_tube then 'tube'
                    when intent.part is null or intent.phrase is not null or
                    (cardinality(intent.templates)=0 and cardinality(intent.categories)=0)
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
                       order by name,entity_id limit 3)),
      case when intent.is_tube then jsonb_build_object(
        'requested',intent.tube_fit,
        'sheet',coalesce((select totals from populations where technical_match='product_spec'),zeroes),
        'nameOnly',coalesce((select totals from populations where technical_match='identity_fallback'),zeroes),
        'unverified',coalesce((select totals from populations where technical_match='unverified'),zeroes))
      end
    into v_items,v_total,v_coverage,v_fit
    from numbered
    left join lateral (
      -- Sólo los productos visibles necesitan la ficha para presentar.
        select nullif(public.assistant_truncate_utf8_internal_v1(
          string_agg(
            spec.label || ': ' || spec.value,
            ' · ' order by spec.sort_order, spec.label
          ), 600
        ), '') specs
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
          where numbered.ordinal<=p_limit and fact.tenant_id = v_tenant
            and fact.subject_type = 'product'
            and fact.subject_id = numbered.entity_id
            and fact.subject_scope is null
            and exists (select from active_fields d
                        where d.template_id=numbered.template_id and d.definition_id=definition.id)
          group by definition.label, fact.value_text, fact.value_number,
            fact.value_boolean
        ) spec

    ) details on true;

  return public.assistant_tool_envelope_internal_v1(
    v_tenant, v_items, p_selection_mode='all_matches' and v_total>p_limit
  ) || jsonb_build_object('inventoryCoverage',v_coverage)
    || case when intent.is_tube then jsonb_build_object('tubeFit',
             v_fit||jsonb_build_object('examples',v_coverage->'examples')) else '{}'::jsonb end;
end
$search$;
revoke all on function public.assistant_search_inventory_v10(text,text,text,jsonb,jsonb,text,text,integer,text,text)
  from public,anon,authenticated,service_role;
grant execute on function public.assistant_search_inventory_v10(text,text,text,jsonb,jsonb,text,text,integer,text,text)
  to authenticated;
commit;
