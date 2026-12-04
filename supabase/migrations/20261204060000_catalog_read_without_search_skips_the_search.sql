-- Leer un producto de la tienda ya no pasa por el buscador.
--
-- Toda lectura pública del catálogo —la ficha, sus relacionados, «va con»,
-- las tallas de un modelo, el carrito, los destacados, los listados— pasaba
-- por `get_public_products_without_inventory_reservations`: una sola
-- sentencia de 37 kB hecha para buscar, que además decidía qué se puede
-- mostrar, cómo se ve cada producto, el orden y la página. Postgres 17
-- planifica una función SQL en cada llamada y no guarda el plan, así que
-- traer UN producto por su id costaba ~25 ms de planificar el buscador y
-- ~8 ms de preparar una búsqueda que no ocurría; leer el producto, menos de
-- 1 ms. Encima, `get_public_products` volvía a recorrer la tabla entera de
-- productos (364 páginas) en cada llamada sólo para saber si cada fila era un
-- pack o un servicio, y se planificaba de nuevo cada vez (2,6 ms).
--
-- La ficha de un producto llama a esa lectura nueve veces. Medido en
-- producción el 2026-12-04: 220 ms de promedio por ficha y 19.000 bloques
-- leídos, 932 fichas desde el reinicio de la noche anterior: el 14 % de todo
-- el tiempo de la base, lo más caro de la tienda.
--
-- No es un problema de tamaño ni se arregla guardando copias: la lectura del
-- catálogo y la búsqueda estaban fundidas en una sola sentencia. Ahora cada
-- cosa tiene una dueña:
--
-- * `catalog_public_eligible_products_internal_v1`: qué se puede mostrar
--   (la regla única de venta online y los filtros del pedido). La leen la
--   lectura sin búsqueda y el buscador; antes estaba escrita dentro del
--   buscador.
-- * `catalog_public_product_rows_internal_v1`: cómo se ve cada producto (su
--   nombre, precio y fotos de la tienda), más los dos datos que la
--   disponibilidad necesita (`is_set`, `is_service`).
-- * `catalog_public_search_hits_internal_v1`: el buscador, el mismo texto de
--   antes, que ahora sólo responde qué productos calzan con las palabras y
--   con qué puntaje.
-- * `get_public_products_without_inventory_reservations` conserva su nombre
--   y sus argumentos: decide si hay búsqueda, ordena y pagina. Sin palabras
--   no llama al buscador.
-- * `get_public_products` conserva su sentencia; deja de leer productos por
--   segunda vez y pasa a plpgsql, que guarda el plan en la conexión.
--
-- Las dos dueñas son funciones SQL sin SECURITY DEFINER ni SET: Postgres las
-- integra en la consulta que las llama (como una vista con parámetros) y
-- puede usar la llave del producto o el índice del SKU. Con SET, STRICT o
-- SECURITY DEFINER dejarían de integrarse y cada llamada recorrería la tabla.
--
-- Lo que responde cada lectura no cambia: mismos productos, mismo orden,
-- mismas columnas (el listado interno suma `is_set` e `is_service`; la
-- función pública, ninguna).

begin;

-- El índice necesita que nadie esté escribiendo productos en ese instante.
-- Si una carga de proveedor los tiene tomados, la migración se rinde a los
-- cinco segundos sin haber cambiado nada, en vez de dejar en fila a todo el
-- que quiera escribir un producto.
set local lock_timeout = '5s';

-- La ficha se pide por SKU: sin este índice, encontrarlo era recorrer los
-- productos de la tienda comparando `lower(sku)`.
create index if not exists idx_products_tenant_lower_sku
  on public.products (tenant_id, lower(sku));

-- Qué se puede mostrar ---------------------------------------------------

create or replace function public.catalog_public_eligible_products_internal_v1(
  p_tenant_id uuid,
  p_policy jsonb,
  p_category_ids uuid[] default null,
  p_product_ids uuid[] default null,
  p_sku text default null,
  p_product_type text default null
)
returns setof public.products
language sql
stable
as $eligible$
  select p.*
    from public.products p
   where p.tenant_id = p_tenant_id
     and p.is_active = true
     and coalesce(p.is_published, false) = true
     and coalesce(p.show_on_website, false) = true
     and (
       p_product_ids is null
       or cardinality(p_product_ids) = 0
       or p.id = any(p_product_ids)
     )
     and (
       p_category_ids is null
       or cardinality(p_category_ids) = 0
       or p.category_id = any(p_category_ids)
     )
     and (
       nullif(trim(coalesce(p_sku, '')), '') is null
       or lower(p.sku) = lower(nullif(trim(coalesce(p_sku, '')), ''))
     )
     and (
       nullif(trim(coalesce(p_product_type, '')), '') is null
       or p.product_type = nullif(trim(coalesce(p_product_type, '')), '')
     )
     -- Consumible, precio, costo, foto, nombre, categoría: lo decide la
     -- regla única, la misma que usan la ficha, el checkout y el ERP. Los
     -- ajustes del sitio (p_policy) los lee una vez quien llama.
     and public.catalog_product_web_block_v1(p, p_policy) is null
$eligible$;

comment on function public.catalog_public_eligible_products_internal_v1(uuid, jsonb, uuid[], uuid[], text, text) is
  'Los productos que la tienda puede mostrar, con los filtros del pedido (categorías, ids, SKU, tipo). Dueña única: la leen la lectura del catálogo sin búsqueda y el buscador. p_policy es catalog_web_policy_v1 del tenant, leída una vez por quien llama. SQL sin SECURITY DEFINER, SET ni STRICT a propósito: Postgres la integra en la consulta que la llama y usa la llave o el índice del SKU.';

revoke all on function public.catalog_public_eligible_products_internal_v1(uuid, jsonb, uuid[], uuid[], text, text)
  from public, anon, authenticated, service_role;

-- Cómo se ve cada producto -------------------------------------------------

create or replace function public.catalog_public_product_rows_internal_v1(
  p_tenant_id uuid,
  p_policy jsonb,
  p_category_ids uuid[] default null,
  p_product_ids uuid[] default null,
  p_sku text default null,
  p_product_type text default null
)
returns table (
  id uuid,
  tenant_id uuid,
  name text,
  sku text,
  barcode text,
  price numeric,
  cost numeric,
  inventory_qty integer,
  stock_quantity integer,
  image_url text,
  image_url_optimized text,
  image_urls text[],
  description text,
  website_description text,
  category text,
  category_id uuid,
  category_name text,
  brand_id uuid,
  brand text,
  model text,
  manufacturer text,
  manufacturer_sku text,
  gtin text,
  product_type text,
  track_stock boolean,
  is_active boolean,
  is_published boolean,
  show_on_website boolean,
  created_at timestamp with time zone,
  updated_at timestamp with time zone,
  is_set boolean,
  is_service boolean
)
language sql
stable
as $rows$
  select
    p.id,
    p.tenant_id,
    coalesce(nullif(btrim(p.website_name), ''), p.name),
    p.sku,
    p.barcode,
    coalesce(p.website_price, p.price),
    -- El costo nunca sale a la tienda.
    0::numeric,
    p.inventory_qty,
    p.stock_quantity,
    coalesce(nullif(btrim(p.website_image_url), ''), p.image_url),
    coalesce(nullif(btrim(p.website_image_url_optimized), ''), p.image_url_optimized),
    case
      when cardinality(coalesce(p.website_image_urls, array[]::text[])) > 0
        then p.website_image_urls
      else p.image_urls
    end,
    p.description,
    p.website_description,
    p.category,
    p.category_id,
    p.category_name,
    p.brand_id,
    p.brand,
    p.model,
    p.manufacturer,
    p.manufacturer_sku,
    p.gtin,
    p.product_type,
    p.track_stock,
    p.is_active,
    p.is_published,
    p.show_on_website,
    p.created_at,
    p.updated_at,
    -- Lo que la disponibilidad necesita saber de cada fila.
    coalesce(p.is_set, false),
    coalesce(p.is_service, false)
  from public.catalog_public_eligible_products_internal_v1(
    p_tenant_id, p_policy, p_category_ids, p_product_ids, p_sku,
    p_product_type
  ) p
$rows$;

comment on function public.catalog_public_product_rows_internal_v1(uuid, jsonb, uuid[], uuid[], text, text) is
  'Cada producto que la tienda puede mostrar, como la tienda lo muestra: nombre, precio y fotos del sitio cuando los tiene, costo en cero, y is_set/is_service para la disponibilidad. Dueña única de la fila pública del catálogo. Sin orden ni página: eso lo pone quien llama. SQL sin SECURITY DEFINER, SET ni STRICT a propósito (se integra en la consulta que la llama).';

revoke all on function public.catalog_public_product_rows_internal_v1(uuid, jsonb, uuid[], uuid[], text, text)
  from public, anon, authenticated, service_role;

-- El buscador: qué productos calzan con las palabras -----------------------
--
-- El texto es el de `get_public_products_without_inventory_reservations` tal
-- como estaba en producción, con tres cambios: las palabras llegan ya
-- normalizadas y corregidas (p_term), lo que se puede mostrar lo lee de su
-- dueña, y responde sólo el id y el puntaje.

create or replace function public.catalog_public_search_hits_internal_v1(
  p_tenant_id uuid,
  p_term text,
  p_policy jsonb,
  p_category_ids uuid[] default null,
  p_product_ids uuid[] default null,
  p_sku text default null,
  p_product_type text default null
)
returns table (id uuid, search_score bigint)
language sql
stable
security definer
set search_path = public
as $search$
  with args as (
    select
      s.term,
      coalesce(t.tokens, array[]::text[]) as tokens,
      coalesce(t.required_tokens, array[]::text[]) as required_tokens
    from (
      -- The words arrive as the store's already: the catalog read
      -- normalizes and corrects them once (catalog_search_query_v2,
      -- catalog_search_correct_v1, 20261028020000) to know whether there
      -- is a search at all (20261204060000).
      select coalesce(p_term, '') as term
    ) s
    cross join lateral (
      -- A word that only joins others («de», «para») asks nothing; one that
      -- names the bicycle, the wheel or a unit («bicicleta», «aro», «mm»,
      -- «hoyos») counts when the product has it but is not required:
      -- «cámara para bicicleta aro 29» is a 29 tube, whose name says neither
      -- (2026-10-24).
      select
        coalesce(
          array_agg(w.token order by w.n) filter (where not w.stop),
          array_agg(w.token order by w.n)
        ) as tokens,
        coalesce(
          array_agg(w.token order by w.n) filter (where not w.stop and not w.soft),
          array_agg(w.token order by w.n) filter (where not w.stop),
          array_agg(w.token order by w.n)
        ) as required_tokens
      from (
        select
          token_parts.token,
          token_parts.n,
          token_parts.token = any (array[
            'de', 'del', 'la', 'las', 'el', 'los', 'lo', 'para', 'con', 'y',
            'e', 'o', 'u', 'en', 'un', 'una', 'unos', 'unas', 'por', 'al', 'a',
            'mi', 'su', 'que'
          ]) as stop,
          token_parts.token = any (array[
            'bici', 'bicis', 'bicicleta', 'bicicletas', 'bike', 'bikes', 'aro',
            'aros', 'rin', 'rines', 'rodado', 'medida', 'tipo', 'mm', 'cm',
            'pulgada', 'pulgadas', 'hoyos', 'agujeros', 'perforaciones',
            'dientes'
          ])
          -- A tyre's width next to its wheel («27.5 2.1»): the wheel decides,
          -- the width orders. A 27.5 x 2.25 is what the workshop offers when
          -- there is no 2.1.
          or (
            token_parts.token ~ '^[1-3]\.[0-9]{1,3}$'
            and exists (
              select 1
              from regexp_split_to_table(s.term, '\s+') as wheel(token)
              where public.catalog_search_bead_of_v1(wheel.token) is not null
                 or wheel.token = '27'
            )
          ) as soft
        from regexp_split_to_table(s.term, '\s+') with ordinality as token_parts(token, n)
        where token_parts.token <> ''
      ) w
    ) t
  ),
  query_measures as materialized (
    -- The measures the visitor asks for: «7v» speeds, a wheel size («20»,
    -- «27.5», «700») as its bead seat, «32 hoyos» or «36h» spoke holes, a
    -- clamp («31.8», «27.2») and a rotor («180»). A number that is no
    -- measure of a product asks nothing of it (below).
    select distinct m.dim, m.value
    from args a
    cross join lateral (
      select w.token, lead(w.token) over (order by w.n) as next_token
      from unnest(a.tokens) with ordinality as w(token, n)
    ) t
    cross join lateral (
      -- A bike's speeds are its cassette's: «21 velocidades» is a 3 x 7, so
      -- «cadena 21 velocidades» asks for a 7-speed chain, and «18» is a 3 x 6
      -- or a 2 x 9 (20261116234500).
      select 'speeds'::text as dim, cog.value
      from (select (regexp_match(t.token, '^([0-9]{1,2})v$'))[1]::numeric as asked) s
      cross join lateral unnest(case
        when s.asked in (14, 21) then '{7}'::numeric[]
        when s.asked in (16, 24) then '{8}'::numeric[]
        when s.asked = 18 then '{6,9}'::numeric[]
        when s.asked in (20, 30) then '{10}'::numeric[]
        when s.asked in (22, 33) then '{11}'::numeric[]
        when s.asked = 27 then '{9}'::numeric[]
        else array[s.asked]
      end) as cog(value)
      union all
      -- A number followed by «mm» or «cm» is no wheel («cinta 27 mm»).
      select 'bead',
        case when coalesce(t.next_token, '') not in ('mm', 'cm')
          then public.catalog_search_bead_of_v1(t.token) end
      union all
      -- «27» alone: the 27.5 being typed, or the old 27" (630); either
      -- (20261028010000).
      select 'bead', b.value
      from unnest(
        case when t.token = '27' and coalesce(t.next_token, '') not in ('mm', 'cm')
          then array[584, 630]::numeric[] end
      ) as b(value)
      union all
      select 'holes',
        case when t.token ~ '^[0-9]{2}h$'
               or (t.token ~ '^[0-9]{2}$'
                   and t.next_token in ('hoyos', 'agujeros', 'perforaciones', 'rayos', 'h'))
          then (regexp_match(t.token, '^([0-9]{2})'))[1]::numeric end
      union all
      select 'clamp',
        case when t.token in ('22.2', '25.4', '26', '27.2', '28.6', '30.9', '31.6', '31.8', '34.9', '35')
          then t.token::numeric end
      union all
      select 'rotor',
        case when t.token in ('140', '160', '180', '200', '203', '220')
          then t.token::numeric end
      union all
      -- What a hub takes: a cassette (1) or a threaded freewheel (2). Only a
      -- hub or wheel states it (hub_drive_receiver_kind).
      select 'drive',
        case
          when t.token in ('cassette', 'cassettes', 'casete', 'cassete', 'casette', 'nucleo') then 1
          when t.token in ('rosca', 'hilo', 'freewheel') then 2
        end::numeric
    ) m
    where a.term <> ''
      and m.value is not null
      and m.value > 0
      and (m.dim <> 'speeds' or m.value between 1 and 13)
  ),
  eligible as (
    -- What may be listed has one owner, the one the listing without a
    -- search reads too (catalog_public_eligible_products_internal_v1,
    -- 20261204060000). The texts a search compares are its document
    -- (catalog_search_documents, 20261025040000), checked against the
    -- fingerprint of the product as it is now.
    select
      p.*,
      a.term,
      a.tokens,
      a.required_tokens,
      (
        a.term ~ '(^| )(servicio|servicios|mantencion|mantenciones|reparacion|reparaciones|ajuste|ajustes|instalacion|instalaciones|limpieza|lavado|engrase|sangrado|sangrar|purga|purgado|purgar|centrado|enrayado|diagnostico|revision|taller|arreglo|arreglos|arreglar|reparar|armado|armar|regulacion|centrar|enrayar|lavar|regular|ajustar|instalar)( |$)'
      ) as service_intent,
      public.catalog_search_source_md5_v1(p) as search_source_md5
    from public.catalog_public_eligible_products_internal_v1(
      p_tenant_id, p_policy, p_category_ids, p_product_ids, p_sku,
      p_product_type
    ) p
    cross join args a
  ),
  lookup as materialized (
    -- Each product's document, by its key, when it was built from the
    -- product as it is now.
    select e.id, d.product_id as built,
      d.name_n, d.sku_n, d.barcode_n, d.gtin_n, d.category_n, d.brand_n,
      d.model_n, d.manufacturer_n, d.manufacturer_sku_n, d.description_n,
      d.spec_n, d.alias_head_n, d.alias_type_n, d.head_names, d.type_names,
      d.own_parts, d.alias_n, d.measures
    from eligible e
    left join public.catalog_search_documents d
      on d.tenant_id = p_tenant_id
     and d.product_id = e.id
     and d.version = 1
     and d.source_md5 = e.search_source_md5
    where e.term <> ''
  ),
  missing as materialized (
    -- The ones not built yet, or built before the product changed. (An anti
    -- join of two CTEs here ran as a nested loop: 700 thousand comparisons,
    -- 148 ms.)
    select coalesce(array_agg(l.id), '{}'::uuid[]) as ids
    from lookup l
    where l.built is null
  ),
  computed as materialized (
    -- Computed here, as before 20261025040000, the same way the refresh
    -- builds them. Only when one is missing: calling the function at all
    -- costs ~150 ms (a SQL function is planned on every call), which was
    -- most of a search with every document built.
    select c.*
    from missing m
    cross join lateral public.catalog_search_documents_compute_internal_v1(
      p_tenant_id, m.ids
    ) c
    where cardinality(m.ids) > 0
  ),
  docs as materialized (
    select id as product_id, name_n, sku_n, barcode_n, gtin_n, category_n,
      brand_n, model_n, manufacturer_n, manufacturer_sku_n, description_n,
      spec_n, alias_head_n, alias_type_n, head_names, type_names, own_parts,
      alias_n, measures
    from lookup
    where built is not null
    union all
    select product_id, name_n, sku_n, barcode_n, gtin_n, category_n, brand_n,
      model_n, manufacturer_n, manufacturer_sku_n, description_n, spec_n,
      alias_head_n, alias_type_n, head_names, type_names, own_parts, alias_n,
      measures
    from computed
  ),
  normalized as (
    -- Without a term every product passes with empty texts, and the order
    -- reads the raw name, price and date (nor are they scored, below).
    select
      e.*,
      coalesce(d.name_n, '') as name_n,
      coalesce(d.sku_n, '') as sku_n,
      coalesce(d.barcode_n, '') as barcode_n,
      coalesce(d.gtin_n, '') as gtin_n,
      coalesce(d.category_n, '') as category_n,
      coalesce(d.brand_n, '') as brand_n,
      coalesce(d.model_n, '') as model_n,
      coalesce(d.manufacturer_n, '') as manufacturer_n,
      coalesce(d.manufacturer_sku_n, '') as manufacturer_sku_n,
      coalesce(d.description_n, '') as description_n,
      coalesce(d.spec_n, '') as spec_n,
      coalesce(d.alias_head_n, '') as alias_head_n,
      coalesce(d.alias_type_n, '') as alias_type_n,
      coalesce(d.head_names, '') as head_names,
      coalesce(d.type_names, '') as type_names,
      d.own_parts,
      coalesce(d.alias_n, '') as alias_n,
      coalesce(d.measures, '{}'::text[]) as measures
    from eligible e
    left join docs d on d.product_id = e.id
  ),
  product_measures as materialized (
    -- What each product states of the measures asked, from its document.
    select n.id as product_id,
      split_part(m.measure, ':', 1) as dim,
      split_part(m.measure, ':', 2)::numeric as value
    from normalized n
    cross join lateral unnest(n.measures) as m(measure)
    where exists (select 1 from query_measures)
  ),
  measure_checks as materialized (
    -- Per product and measure asked: does it state the value asked?
    select pm.product_id,
      array_agg(distinct qm.dim) filter (where pm.value = qm.value) as confirms,
      array_agg(distinct qm.dim) as states
    from product_measures pm
    join query_measures qm on qm.dim = pm.dim
    where pm.value is not null
    group by pm.product_id
  ),
  vocabulary as materialized (
    -- The workshop's words (catalog_search_terms): the shared ones and the
    -- store's own, by concept. A concept brings its terms, its broader
    -- words and the words of its phrases.
    select v.concept, v.kind, v.terms, v.broader, v.phrases
    from public.catalog_search_terms v
    where (v.tenant_id is null or v.tenant_id = p_tenant_id)
      and (select a.term from args a) <> ''
  ),
  vocabulary_terms as materialized (
    select distinct v.concept, v.kind, term_parts.term
    from vocabulary v
    cross join lateral unnest(v.terms) as term_parts(term)
  ),
  vocabulary_phrases as materialized (
    select distinct v.concept, v.kind, phrase_parts.phrase
    from vocabulary v
    cross join lateral unnest(v.phrases) as phrase_parts(phrase)
  ),
  query_phrases as materialized (
    -- The vocabulary's phrases the visitor wrote, from their first word to
    -- their last, with what their concept is a kind of and its terms
    -- (20261116234500).
    select vp.concept, vp.kind, vp.phrase, fp.first_pos,
      fp.first_pos + cardinality(string_to_array(vp.phrase, ' ')) - 1 as last_pos,
      coalesce((
        select array_agg(distinct broader_parts.word)
        from vocabulary va
        cross join lateral unnest(va.broader) as broader_parts(word)
        where va.concept = vp.concept
      ), '{}'::text[]) as broader,
      coalesce((
        select array_agg(distinct vt.term)
        from vocabulary_terms vt
        where vt.concept = vp.concept
      ), '{}'::text[]) as concept_terms
    from args a
    join vocabulary_phrases vp
      on strpos(' ' || a.term || ' ', ' ' || vp.phrase || ' ') > 0
    cross join lateral (
      select case
        when btrim(split_part(' ' || a.term || ' ', ' ' || vp.phrase || ' ', 1)) = '' then 1
        else cardinality(string_to_array(
          btrim(split_part(' ' || a.term || ' ', ' ' || vp.phrase || ' ', 1)), ' '
        )) + 1
      end as first_pos
    ) fp
    where a.term <> ''
  ),
  query_phrase_words as materialized (
    -- The words a phrase answers for, but a side: «cambio trasero» still
    -- needs a product that says «trasero» (20261028040000).
    select distinct qp.concept, word_parts.word
    from query_phrases qp
    cross join lateral unnest(string_to_array(qp.phrase, ' ')) as word_parts(word)
    where word_parts.word <> all (array[
      'trasero', 'trasera', 'traseros', 'traseras', 'delantero', 'delantera',
      'delanteros', 'delanteras', 'izquierdo', 'izquierda', 'derecho', 'derecha'
    ])
  ),
  query_parts as materialized (
    -- The parts the visitor names, by the position of their first word:
    -- «maza trasera cassette» asks for a hub, «cable de freno» for a cable.
    -- A word inside the phrase of another concept is the phrase's: «gomas de
    -- freno» asks for pads, not tyres, «extractor de cadena» for a chain
    -- tool and «sin camara» for no tube; unless the phrase is a kind of that
    -- part: «v brake» is a brake and «eje pasante» an axle (20261116234500).
    select vt.concept, w.n as pos, false as is_phrase
    from args a
    cross join lateral regexp_split_to_table(a.term, ' ') with ordinality as w(token, n)
    join vocabulary_terms vt on vt.kind = 'part' and vt.term = w.token
    where a.term <> ''
      and not exists (
        select 1
        from query_phrases qp
        where qp.concept <> vt.concept
          and w.n between qp.first_pos and qp.last_pos
          and not (
            qp.kind = 'attribute'
            and exists (
              select 1
              from vocabulary_terms qualified
              where qualified.concept = vt.concept
                and qualified.term = any (qp.broader)
            )
          )
      )
    union all
    select qp.concept, qp.first_pos, true
    from query_phrases qp
    where qp.kind = 'part'
  ),
  primary_part as materialized (
    -- The first part named; its terms are the shared ones and the store's.
    select qp.concept,
      array(
        select distinct term_parts.term
        from vocabulary v
        cross join lateral unnest(v.terms) as term_parts(term)
        where v.concept = qp.concept
      ) as terms
    from query_parts qp
    order by qp.pos, qp.is_phrase desc, qp.concept
    limit 1
  ),
  enriched as (
    select
      -- n carries the document: what the product is (the part its name
      -- starts with, and next the part its category names), its aliases
      -- and its spec text.
      n.*,
      coalesce(mc.confirms, '{}'::text[]) as measures_confirmed,
      coalesce(mc.states, '{}'::text[]) as measures_stated,
      prim.concept as asked_part,
      coalesce(prim.concept = any (n.own_parts), false) as is_asked_part,
      (
        prim.concept is not null
        and (
          -- It belongs to the part asked: pads to a brake, a quick link to
          -- a chain.
          exists (
            select 1 from vocabulary v
            where v.concept = any (n.own_parts)
              and v.broader && prim.terms
          )
          -- It is a tool, a consumable or a small part for the part asked:
          -- «Llave para motor sellado», «Lubricante de cadena», «Espaciador
          -- de cassette», «Perno de biela», «Tapa de válvula». A hub «para
          -- piñón con hilo» or a fork «para disco» is a hub and a fork.
          or (
            n.own_parts && array[
              'herramienta', 'llave', 'desmontador', 'lubricante', 'grasa',
              'desengrasante', 'liquido_freno', 'adaptador', 'espaciador',
              'parche', 'cubrecadena', 'rodamiento', 'eje', 'cono', 'niple',
              'abrazadera', 'funda', 'cinta_llanta', 'perno', 'tapa',
              'cepillo', 'cubeta', 'oliva', 'arana'
            ]
            and n.name_n ~ (
              '(^| )(para|de|del) (la |el |los |las )?(' || array_to_string(prim.terms, '|') || ')( |$)'
            )
          )
          -- A cover or guard is for the part its name starts with: «Cubre
          -- cámara», «Cubre sillín», «Protector de cuadro». Only at the
          -- start, which is the shop's own name: the supplier's title
          -- «Protector de anillo de rueda de cadena» made a chainring guard
          -- «for» the wheel, and a word between them, «Cubre cámara de
          -- goma», a rim strip for the tyre (2026-11-01).
          or (
            'protector' = any (n.own_parts)
            and n.name_n ~ (
              '^(cubre|protector|protectores) (para |de |del )?(la |el |los |las )?('
                || array_to_string(prim.terms, '|') || ')( |$)'
            )
          )
        )
      ) as is_for_asked_part,
      -- The phrases the visitor wrote that this product says: it is that
      -- part and its own texts say a word of the phrase that is not just the
      -- part's name (pads say «freno» for «gomas de freno»; a shift lever is
      -- a «manilla» but says no «freno», a seat cover no «cambio»), or it
      -- carries that attribute (a tubeless tyre for «sin camara»)
      -- (20261116234500).
      array(
        select qp.concept
        from query_phrases qp
        where (
            qp.kind = 'part'
            and qp.concept = any (n.own_parts)
            and exists (
              select 1
              from unnest(string_to_array(qp.phrase, ' ')) as word_parts(word)
              where word_parts.word <> all (array[
                'de', 'del', 'la', 'el', 'los', 'las', 'para', 'sin', 'con', 'y',
                'trasero', 'trasera', 'traseros', 'traseras', 'delantero',
                'delantera', 'delanteros', 'delanteras', 'izquierdo', 'izquierda',
                'derecho', 'derecha'
              ])
                and not (word_parts.word = any (qp.concept_terms))
                and public.catalog_search_has_word_v1(
                  concat_ws(' ', n.name_n, n.category_n, n.spec_n, n.description_n),
                  word_parts.word
                )
            )
          )
          or (
            qp.kind = 'attribute'
            and string_to_array(n.alias_n, ' ') && qp.concept_terms
          )
      ) as phrase_concepts
    from normalized n
    left join measure_checks mc on mc.product_id = n.id
    left join primary_part prim on true
  ),
  matched as (
    select
      e.*,
      (
        case when e.term <> '' and e.sku_n = e.term then 1000 else 0 end +
        case when e.term <> '' and e.barcode_n = e.term then 980 else 0 end +
        case when e.term <> '' and e.gtin_n = e.term then 980 else 0 end +
        case when e.term <> '' and e.name_n = e.term then 850 else 0 end +
        case when e.term <> '' and e.name_n like e.term || '%' then 760 else 0 end +
        case when e.term <> '' and public.catalog_search_has_word_v1(e.name_n, e.term) then 650 else 0 end +
        case when e.term <> '' and e.head_names like '%|' || e.term || '|%' then 700 else 0 end +
        case when e.term <> '' and e.type_names like '%|' || e.term || '|%' then 600 else 0 end +
        case when e.term <> '' and e.category_n = e.term then 620 else 0 end +
        case when e.term <> '' and public.catalog_search_has_word_v1(e.category_n, e.term) then 560 else 0 end +
        case when e.term <> '' and public.catalog_search_has_word_v1(e.alias_n, e.term) then 500 else 0 end +
        case when e.term <> '' and e.sku_n like '%' || e.term || '%' then 460 else 0 end +
        case when e.term <> '' and e.manufacturer_sku_n like '%' || e.term || '%' then 420 else 0 end +
        case when e.term <> '' and public.catalog_search_has_word_v1(e.brand_n, e.term) then 360 else 0 end +
        case when e.term <> '' and public.catalog_search_has_word_v1(e.model_n, e.term) then 320 else 0 end +
        case when e.term <> '' and public.catalog_search_has_word_v1(e.manufacturer_n, e.term) then 300 else 0 end +
        case when e.term <> '' and public.catalog_search_has_word_v1(e.spec_n, e.term) then 280 else 0 end
      ) as phrase_strong_score,
      case when e.term = '' then 0 else coalesce((
        select sum(
          case
            -- A speed is the product's when its sheet or name says it; never
            -- from free text (an option note, a description).
            -- The name saying it first: a rear 7-speed shifter before a front
            -- one whose sheet says it is for 7-speed drivetrains.
            when tp.is_speed and (' ' || e.alias_n || ' ') like '% ' || tp.token || ' %' then 100
            when tp.is_speed and 'speeds' = any (e.measures_confirmed) then 60
            when tp.is_speed then 0
            when tp.is_number and e.sku_n = tp.token then 120
            when tp.is_number and e.barcode_n = tp.token then 120
            when tp.is_number and e.gtin_n = tp.token then 120
            when tp.is_number and e.name_n ~ tp.number then 70
            when tp.is_number and e.category_n ~ tp.number then 58
            when tp.is_number and e.alias_n ~ tp.number then 52
            when tp.is_number and e.spec_n ~ tp.number then 40
            when tp.is_number then 0
            when e.name_n like tp.token || '%' then 95
            when public.catalog_search_has_word_v1(e.alias_head_n, tp.token) then 92
            when public.catalog_search_has_word_v1(e.alias_type_n, tp.token) then 80
            when public.catalog_search_has_word_v1(e.name_n, tp.token) then 76
            when public.catalog_search_has_word_v1(e.category_n, tp.token) then 66
            when public.catalog_search_has_word_v1(e.alias_n, tp.token) then 56
            when (' ' || e.sku_n) like tp.pat then 54
            when (' ' || e.manufacturer_sku_n) like tp.pat then 48
            when public.catalog_search_has_word_v1(e.spec_n, tp.token) then 44
            when public.catalog_search_has_word_v1(e.brand_n, tp.token) then 42
            when public.catalog_search_has_word_v1(e.model_n, tp.token) then 38
            when public.catalog_search_has_word_v1(e.manufacturer_n, tp.token) then 34
            -- A word the phrase answers for, in the product that says the
            -- phrase (20261116234500).
            when exists (
              select 1
              from query_phrase_words qw
              where qw.word = tp.token
                and qw.concept = any (e.phrase_concepts)
            ) then 80
            when length(tp.token) >= 4 and greatest(
              word_similarity(tp.token, e.name_n),
              word_similarity(tp.token, e.category_n),
              word_similarity(tp.token, e.brand_n),
              word_similarity(tp.token, e.model_n),
              word_similarity(tp.token, e.manufacturer_n),
              word_similarity(tp.token, e.alias_n)
            ) >= case when length(tp.token) >= 5 then 0.56 else 0.72 end then 28
            else 0
          end
        )
        from unnest(e.tokens) as token_parts(token)
        cross join lateral (
          select
            token_parts.token,
            token_parts.token ~ '^[0-9]{1,2}v$' as is_speed,
            token_parts.token ~ '^[0-9]+(\.[0-9]+)?$' as is_number,
            '(^|[^0-9.])' || replace(token_parts.token, '.', '\.') || case
              -- The last word may still be being typed: a beginning
              -- («27» of 27.5, «2.2» of 2.25, «3» of 11-34).
              when token_parts.token = e.tokens[cardinality(e.tokens)] then ''
              else '([^0-9.]|$)'
            end as number,
            -- One or two letters start a word («fv», «av», «ca» while
            -- typing); a longer word may sit inside one («caramagiola» in
            -- «portacaramagiola»).
            case when length(token_parts.token) <= 2
              then '% ' || token_parts.token || '%'
              else '%' || token_parts.token || '%'
            end as pat
        ) tp
        where token_parts.token <> ''
      ), 0) end as token_strong_score,
      case when e.term = '' then 0 else coalesce((
        select sum(
          case
            when tp.is_speed then 0
            when tp.is_number and e.description_n ~ tp.number then 8
            when not tp.is_number and public.catalog_search_has_word_v1(e.description_n, tp.token) then 8
            when not tp.is_number and length(tp.token) >= 5 and word_similarity(tp.token, e.description_n) >= 0.86 then 5
            else 0
          end
        )
        from unnest(e.tokens) as token_parts(token)
        cross join lateral (
          select
            token_parts.token,
            token_parts.token ~ '^[0-9]{1,2}v$' as is_speed,
            token_parts.token ~ '^[0-9]+(\.[0-9]+)?$' as is_number,
            '(^|[^0-9.])' || replace(token_parts.token, '.', '\.') || case
              -- The last word may still be being typed: a beginning
              -- («27» of 27.5, «2.2» of 2.25, «3» of 11-34).
              when token_parts.token = e.tokens[cardinality(e.tokens)] then ''
              else '([^0-9.]|$)'
            end as number,
            case when length(token_parts.token) <= 2
              then '% ' || token_parts.token || '%'
              else '%' || token_parts.token || '%'
            end as pat
        ) tp
        where token_parts.token <> ''
      ), 0) end as weak_description_score
    from enriched e
    where e.term = ''
      or (
        -- A measure the product states with another value: out
        -- («cassette 7v» and an 8-speed cassette, «camara 20» and a 26
        -- tube).
        not (e.measures_stated && array(
          select unnest(e.measures_stated)
          except
          select unnest(e.measures_confirmed)
        ))
        -- A wheel size asked is said by the part itself, or confirmed: a
        -- patch kit «20 unidades» is not for a 20 tube, a truing stand is
        -- not a 29 wheel.
        and (
          not exists (select 1 from query_measures qm where qm.dim = 'bead')
          or 'bead' = any (e.measures_confirmed)
          or e.is_asked_part
        )
        -- A product that is another part than the one asked: out, unless
        -- it belongs to it or is for it. Services keep their own rule
        -- (below).
        and (
          e.asked_part is null
          or e.own_parts is null
          or e.is_asked_part
          or e.is_for_asked_part
          or e.product_type = 'service'
          or coalesce(e.is_service, false)
        )
        and not exists (
          select 1
          from unnest(e.required_tokens) as token_parts(token)
          cross join lateral (
            select
              token_parts.token,
              token_parts.token ~ '^[0-9]{1,2}v$' as is_speed,
              token_parts.token ~ '^[0-9]+(\.[0-9]+)?$' as is_number,
              '(^|[^0-9.])' || replace(token_parts.token, '.', '\.') || case
              -- The last word may still be being typed: a beginning
              -- («27» of 27.5, «2.2» of 2.25, «3» of 11-34).
              when token_parts.token = e.tokens[cardinality(e.tokens)] then ''
              else '([^0-9.]|$)'
            end as number,
              case when length(token_parts.token) <= 2
                then '% ' || token_parts.token || '%'
                else '%' || token_parts.token || '%'
              end as pat,
              public.catalog_search_alt_v1(token_parts.token) as alt
          ) tp
          where token_parts.token <> ''
            and not (
              (
                tp.is_speed
                and (
                  'speeds' = any (e.measures_confirmed)
                  or (' ' || e.alias_n || ' ') like '% ' || tp.token || ' %'
                  or (' ' || e.name_n || ' ') like '% ' || tp.token || ' %'
                  or (' ' || e.sku_n || ' ') like '% ' || tp.token || ' %'
                  or (' ' || e.model_n || ' ') like '% ' || tp.token || ' %'
                )
              )
              or (
                tp.is_number
                and (
                  e.sku_n = tp.token
                  or e.barcode_n = tp.token
                  or e.gtin_n = tp.token
                  or e.name_n ~ tp.number
                  or e.category_n ~ tp.number
                  or e.alias_n ~ tp.number
                  or e.spec_n ~ tp.number
                  or e.description_n ~ tp.number
                )
              )
              or (
                not tp.is_number
                and not tp.is_speed
                and (
                  public.catalog_search_has_word_v1(e.name_n, tp.token)
                  or public.catalog_search_has_word_v1(e.category_n, tp.token)
                  or public.catalog_search_has_word_v1(e.alias_n, tp.token)
                  or (' ' || e.sku_n) like tp.pat
                  or (' ' || e.barcode_n) like tp.pat
                  or (' ' || e.gtin_n) like tp.pat
                  or public.catalog_search_has_word_v1(e.brand_n, tp.token)
                  or public.catalog_search_has_word_v1(e.model_n, tp.token)
                  or public.catalog_search_has_word_v1(e.manufacturer_n, tp.token)
                  or (' ' || e.manufacturer_sku_n) like tp.pat
                  or public.catalog_search_has_word_v1(e.spec_n, tp.token)
                  -- What only the description says is no product for a
                  -- service («mantencion» listed ball bearings, «taller»
                  -- gloves), nor for a part asked unless the product is it
                  -- or is for it («rueda» listed skewers, a wall hook and a
                  -- sealant whose texts mention wheels, 2026-11-01). No
                  -- trigram fallback: a misspelt word was corrected first
                  -- (catalog_search_correct_v1), and the fallback found
                  -- «dientes» for «lentes» (2026-10-28).
                  or (
                    (not e.service_intent or e.product_type = 'service' or coalesce(e.is_service, false))
                    and (
                      e.asked_part is null
                      or e.is_asked_part
                      or e.is_for_asked_part
                      or e.product_type = 'service'
                      or coalesce(e.is_service, false)
                    )
                    -- Nor a beginning of one or two letters: every
                    -- description has a word that starts with «v», and «v
                    -- brake» listed disc calipers (20261116234500).
                    and length(tp.token) >= 3
                    and public.catalog_search_has_word_v1(e.description_n, tp.token)
                  )
                  -- A plural finds its singular and an adjective its other
                  -- gender: «guantes largos» a «Guante … Largo», «eje
                  -- cuadrado» a «punta cuadrada» (20261028040000).
                  or (
                    tp.alt is not null
                    and concat_ws(' ', e.name_n, e.category_n, e.alias_n, e.brand_n, e.model_n, e.spec_n)
                      ~ ('(^| )(' || tp.alt || ')')
                  )
                  -- A word of a phrase the visitor wrote is said by the
                  -- product that says the phrase: pads say «gomas», a
                  -- tubeless tyre «sin» and «camara» (20261116234500).
                  or exists (
                    select 1
                    from query_phrase_words qw
                    where qw.word = tp.token
                      and qw.concept = any (e.phrase_concepts)
                  )
                )
              )
            )
        )
      )
  ),
  scored as (
    select
      m.*,
      (m.phrase_strong_score + m.token_strong_score) as strong_score,
      (
        m.phrase_strong_score +
        m.token_strong_score +
        m.weak_description_score +
        -- The part asked before what belongs to it or is for it.
        case when m.is_asked_part then 240 else 0 end +
        -- What states the measure asked before what does not say it.
        case when cardinality(m.measures_confirmed) > 0 then 120 else 0 end +
        -- The brand written: «desviador shimano» lists Shimano's first, then
        -- what only says it fits Shimano.
        case when m.brand_n <> ''
              and (' ' || m.term || ' ') like '% ' || m.brand_n || ' %'
          then 150 else 0 end +
        -- «shifter 7v», «desviador 8v» ask for the rear one: a front shifter
        -- or derailleur «3x7» comes after it, unless the visitor asks for
        -- the front.
        case when m.name_n ~ '(^| )(delanter[oa]s?|izquierd[oa]s?)( |$)'
              and m.term !~ '(delanter|izquierd)'
              and exists (
                select 1 from query_measures qm
                where qm.dim = 'speeds' and qm.value >= 4
              )
          then -150 else 0 end +
        case when m.product_type = 'service' and not m.service_intent
          then -260 else 0 end
      ) as search_score
    from matched m
  ),
  ranked as (
    select s.*
    from scored s
    where s.term = ''
      or s.product_type <> 'service'
      or s.service_intent
      or s.strong_score > 0
      or not exists (
        select 1
        from scored product_match
        where product_match.product_type <> 'service'
          and product_match.strong_score > 0
      )
  )
  -- Which products answer the words, and how well. The catalog read orders
  -- them, pages them and shows each as the store shows it (20261204060000).
  select p.id, p.search_score::bigint as search_score
  from ranked p;
$search$;

comment on function public.catalog_public_search_hits_internal_v1(uuid, text, jsonb, uuid[], uuid[], text, text) is
  'El buscador de la tienda: qué productos que se pueden mostrar calzan con las palabras (p_term ya normalizado y corregido) y con qué puntaje. No ordena, no pagina ni arma la fila: eso es de get_public_products_without_inventory_reservations. Se llama sólo cuando hay palabras.';

revoke all on function public.catalog_public_search_hits_internal_v1(uuid, text, jsonb, uuid[], uuid[], text, text)
  from public, anon, authenticated, service_role;

-- El listado: con o sin búsqueda, ordenado y paginado -----------------------
--
-- Cambia lo que devuelve (suma is_set e is_service), así que se reemplaza
-- entera en la misma transacción; nadie la ve faltar.

drop function if exists public.get_public_products_without_inventory_reservations(
  uuid, uuid[], uuid[], text, text, text, boolean, text, integer, integer);

create function public.get_public_products_without_inventory_reservations(
  p_tenant_id uuid,
  p_category_ids uuid[] default null,
  p_product_ids uuid[] default null,
  p_sku text default null,
  p_search_term text default null,
  p_product_type text default null,
  p_only_in_stock boolean default true,
  p_sort_by text default 'name',
  p_limit integer default 20,
  p_offset integer default 0
)
returns table (
  id uuid,
  tenant_id uuid,
  name text,
  sku text,
  barcode text,
  price numeric,
  cost numeric,
  inventory_qty integer,
  stock_quantity integer,
  image_url text,
  image_url_optimized text,
  image_urls text[],
  description text,
  website_description text,
  category text,
  category_id uuid,
  category_name text,
  brand_id uuid,
  brand text,
  model text,
  manufacturer text,
  manufacturer_sku text,
  gtin text,
  product_type text,
  track_stock boolean,
  is_active boolean,
  is_published boolean,
  show_on_website boolean,
  created_at timestamp with time zone,
  updated_at timestamp with time zone,
  is_set boolean,
  is_service boolean,
  total_count bigint
)
language plpgsql
stable
security definer
set search_path = public
as $listing$
#variable_conflict use_column
declare
  v_term text := '';
  v_policy jsonb;
  v_sort text := lower(coalesce(nullif(trim(p_sort_by), ''), 'name'));
  v_limit integer := greatest(coalesce(p_limit, 20), 0);
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
begin
  -- Las palabras, como las entiende la tienda: normalizadas y corregidas
  -- contra su vocabulario. Sin palabras no se calcula nada de eso.
  if nullif(btrim(coalesce(p_search_term, '')), '') is not null then
    v_term := coalesce(public.catalog_search_correct_v1(
      p_tenant_id, public.catalog_search_query_v2(p_search_term)), '');
  end if;

  -- Los ajustes del sitio se leen una vez por llamada.
  v_policy := public.catalog_web_policy_v1(p_tenant_id);

  if v_term = '' then
    -- Sin búsqueda: lo que se puede mostrar, en el orden pedido. No toca
    -- nada del buscador. (p_only_in_stock no se mira aquí: el stock lo
    -- decide get_public_products, que es quien sabe de reservas.)
    return query
    select r.*, count(*) over() as total_count
      from public.catalog_public_product_rows_internal_v1(
             p_tenant_id, v_policy, p_category_ids, p_product_ids, p_sku,
             p_product_type) r
     order by
       case when v_sort = 'price_asc' then r.price end asc nulls last,
       case when v_sort = 'price_desc' then r.price end desc nulls last,
       case when v_sort = 'newest' then r.created_at end desc nulls last,
       r.name asc,
       r.id asc
     limit v_limit
    offset v_offset;
  else
    -- Con búsqueda: el buscador dice cuáles y con qué puntaje; la fila de
    -- cada uno sale de la misma dueña que sin búsqueda.
    return query
    select r.*, count(*) over() as total_count
      from public.catalog_public_search_hits_internal_v1(
             p_tenant_id, v_term, v_policy, p_category_ids, p_product_ids,
             p_sku, p_product_type) hit
      join public.catalog_public_product_rows_internal_v1(
             p_tenant_id, v_policy, null, null, null, null) r
        on r.id = hit.id
     order by
       hit.search_score desc nulls last,
       r.name asc,
       r.id asc
     limit v_limit
    offset v_offset;
  end if;
end;
$listing$;

comment on function public.get_public_products_without_inventory_reservations(uuid, uuid[], uuid[], text, text, text, boolean, text, integer, integer) is
  'El listado del catálogo público sin mirar reservas: lo que se puede mostrar, filtrado, ordenado y paginado, con o sin búsqueda. Sin palabras lee los productos directo (por llave, SKU o categoría) y no llama al buscador; con palabras, el buscador da cuáles y el puntaje. Sólo la llama get_public_products.';

revoke all on function public.get_public_products_without_inventory_reservations(
  uuid, uuid[], uuid[], text, text, text, boolean, text, integer, integer)
  from public, anon, authenticated, service_role;

-- La lectura pública: el listado con su disponibilidad ----------------------
--
-- La sentencia es la que estaba en producción; `candidate` ya no vuelve a
-- leer productos. En plpgsql el plan queda guardado en la conexión.

create or replace function public.get_public_products(
  p_tenant_id uuid,
  p_category_ids uuid[] default null,
  p_product_ids uuid[] default null,
  p_sku text default null,
  p_search_term text default null,
  p_product_type text default null,
  p_only_in_stock boolean default true,
  p_sort_by text default 'name',
  p_limit integer default 20,
  p_offset integer default 0
)
returns table (
  id uuid,
  tenant_id uuid,
  name text,
  sku text,
  barcode text,
  price numeric,
  cost numeric,
  inventory_qty integer,
  stock_quantity integer,
  image_url text,
  image_url_optimized text,
  image_urls text[],
  description text,
  website_description text,
  category text,
  category_id uuid,
  category_name text,
  brand_id uuid,
  brand text,
  model text,
  manufacturer text,
  manufacturer_sku text,
  gtin text,
  product_type text,
  track_stock boolean,
  is_active boolean,
  is_published boolean,
  show_on_website boolean,
  created_at timestamp with time zone,
  updated_at timestamp with time zone,
  total_count bigint
)
language plpgsql
stable
security definer
set search_path = public
as $catalog$
#variable_conflict use_column
begin
  return query
    with policy as (
      select case
        -- Una ficha pide productos puntuales sin filtrar por stock: un agotado
        -- conserva su ficha (con «Agotado» y sin compra) aunque el sitio oculte
        -- los agotados de los listados. Destacados, carrito y listados piden
        -- con p_only_in_stock y siguen el ajuste del sitio.
        when not coalesce(p_only_in_stock, true)
          and (
            coalesce(cardinality(p_product_ids), 0) > 0
            or nullif(btrim(coalesce(p_sku, '')), '') is not null
          )
          then 'all'
        -- Una búsqueda que el visitante amplía a los agotados («Incluir
        -- agotados»), si la tienda lo ofrece (Reglas de la tienda:
        -- product_visibility_search_out_of_stock, 'offer' sin ajuste): quien
        -- busca encuentra lo que existe aunque hoy no haya stock, con su
        -- «Agotado» (2026-10-24).
        when not coalesce(p_only_in_stock, true)
          and nullif(btrim(coalesce(p_search_term, '')), '') is not null
          and lower(coalesce(nullif(btrim(coalesce((
            select setting.value
              from public.website_settings setting
             where setting.tenant_id = p_tenant_id
               and setting.key = 'product_visibility_search_out_of_stock'
             limit 1
          ), '')), ''), 'offer')) = 'offer'
          then 'all'
        else case lower(coalesce(
          nullif(btrim(coalesce((
            select setting.value
              from public.website_settings setting
             where setting.tenant_id = p_tenant_id
               and setting.key = 'product_visibility_stock_policy'
             limit 1
          ), '')), ''),
          case when p_only_in_stock then 'available_only' else 'all' end
        ))
          when 'all' then 'all'
          when 'both' then 'all'
          when 'out_of_stock_only' then 'out_of_stock_only'
          when 'out_of_stock' then 'out_of_stock_only'
          when 'sin_stock' then 'out_of_stock_only'
          else 'available_only'
        end
      end as stock_policy
    ), raw_rows as (
      select raw.*
        from public.get_public_products_without_inventory_reservations(
          p_tenant_id,
          p_category_ids,
          p_product_ids,
          p_sku,
          p_search_term,
          p_product_type,
          false,
          p_sort_by,
          2147483647,
          0
        ) with ordinality as raw
    ), candidate as (
      -- `is_set` and `is_service` come with each row of the listing
      -- (20261204060000). Reading them here again was a pass over every
      -- product of the store on each call, even to list one.
      select r.id,
             r.tenant_id,
             r.stock_quantity,
             r.inventory_qty,
             r.is_set,
             r.is_service
        from raw_rows r
       where r.product_type is distinct from 'service'
         and coalesce(r.track_stock, true)
    ), reserved as (
      -- Aggregated once for the whole tenant, then joined. Covers both the
      -- products themselves and the components of any set among them.
      select reservation.product_id,
             sum(reservation.quantity)::integer as quantity
        from public.online_order_inventory_reservations reservation
       where reservation.tenant_id = p_tenant_id
         and reservation.state = 'active'
         and reservation.expires_at > clock_timestamp()
       group by reservation.product_id
    ), simple_availability as (
      select candidate.id,
             greatest(
               coalesce(candidate.stock_quantity, candidate.inventory_qty, 0)
                 - coalesce(reserved.quantity, 0),
               0
             ) as available_quantity
        from candidate
        left join reserved on reserved.product_id = candidate.id
       where not candidate.is_set
         and not candidate.is_service
    ), set_availability as (
      -- A set is limited by its scarcest component. An inner join means a set
      -- with no components produces no row here and resolves to zero below,
      -- which is what the per-row function returned for that case.
      select candidate.id,
             min(greatest(floor(
               (
                 coalesce(component.stock_quantity, component.inventory_qty, 0)
                 - coalesce(component_reserved.quantity, 0)
               )::numeric / set_component.quantity_in_set
             ), 0))::integer as available_quantity
        from candidate
        join public.product_set_components set_component
          on set_component.tenant_id = candidate.tenant_id
         and set_component.set_product_id = candidate.id
        join public.products component
          on component.id = set_component.component_product_id
         and component.tenant_id = set_component.tenant_id
        left join reserved component_reserved
          on component_reserved.product_id = component.id
       where candidate.is_set
         and not candidate.is_service
       group by candidate.id
    ), availability as (
      select id, available_quantity from simple_availability
      union all
      select id, available_quantity from set_availability
    ), base_rows as (
      select r.*,
             case
               when r.product_type = 'service'
                 or not coalesce(r.track_stock, true)
                 or coalesce(service_like.is_service, false)
                 then greatest(coalesce(r.stock_quantity, r.inventory_qty, 0), 0)
               else coalesce(availability.available_quantity, 0)
             end as available_quantity
        from raw_rows r
        left join availability on availability.id = r.id
        left join candidate service_like on service_like.id = r.id
    ), filtered as (
      select base.*
        from base_rows base
        cross join policy
       where policy.stock_policy = 'all'
          or base.product_type = 'service'
          -- Un producto de venta que no controla stock pasa como antes; un
          -- consumible del taller (que tampoco lleva) ya no llega hasta aquí:
          -- lo saca la regla única en la lectura interna.
          or not coalesce(base.track_stock, true)
          or (
            policy.stock_policy = 'available_only'
            and base.available_quantity > 0
          )
          or (
            policy.stock_policy = 'out_of_stock_only'
            and base.available_quantity <= 0
          )
    ), paged as (
      select filtered.*,
             count(*) over() as filtered_total
        from filtered
       order by filtered.ordinality
       limit greatest(coalesce(p_limit, 20), 0)
       offset greatest(coalesce(p_offset, 0), 0)
    )
    select
      paged.id,
      paged.tenant_id,
      paged.name,
      paged.sku,
      paged.barcode,
      paged.price,
      paged.cost,
      case
        when paged.product_type = 'service'
          or not coalesce(paged.track_stock, true)
          then paged.inventory_qty
        else paged.available_quantity
      end as inventory_qty,
      case
        when paged.product_type = 'service'
          or not coalesce(paged.track_stock, true)
          then paged.stock_quantity
        else paged.available_quantity
      end as stock_quantity,
      paged.image_url,
      paged.image_url_optimized,
      paged.image_urls,
      paged.description,
      paged.website_description,
      paged.category,
      paged.category_id,
      paged.category_name,
      paged.brand_id,
      paged.brand,
      paged.model,
      paged.manufacturer,
      paged.manufacturer_sku,
      paged.gtin,
      paged.product_type,
      paged.track_stock,
      paged.is_active,
      paged.is_published,
      paged.show_on_website,
      paged.created_at,
      paged.updated_at,
      paged.filtered_total as total_count
    from paged
    order by paged.ordinality;
end;
$catalog$;

commit;
