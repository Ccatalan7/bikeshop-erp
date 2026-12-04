-- 20261204060000: a catalog read without a search no longer runs the search,
-- and the public read no longer walks the products a second time.
--
-- The two bodies that were live in production on 2026-12-04 are kept here as
-- temporary functions (`old_listing`, `old_catalog`), and every case is
-- compared with them row by row and in order: with and without words, every
-- filter, order and page, and every stock rule of the site. A split that
-- answered anything else would be a change of what the store shows.
begin;

select plan(239);

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.old_listing(
  p_tenant_id uuid, p_category_ids uuid[] default null, p_product_ids uuid[] default null,
  p_sku text default null, p_search_term text default null, p_product_type text default null,
  p_only_in_stock boolean default true, p_sort_by text default 'name', p_limit integer default 20,
  p_offset integer default 0
)
returns table (
  id uuid, tenant_id uuid, name text, sku text, barcode text, price numeric, cost numeric,
  inventory_qty integer, stock_quantity integer, image_url text, image_url_optimized text,
  image_urls text[], description text, website_description text, category text, category_id uuid,
  category_name text, brand_id uuid, brand text, model text, manufacturer text, manufacturer_sku text,
  gtin text, product_type text, track_stock boolean, is_active boolean, is_published boolean,
  show_on_website boolean, created_at timestamptz, updated_at timestamptz, total_count bigint
)
language sql stable
set search_path = public
as $old$
  with args as (
    select
      s.term,
      coalesce(t.tokens, array[]::text[]) as tokens,
      coalesce(t.required_tokens, array[]::text[]) as required_tokens,
      greatest(coalesce(p_limit, 20), 0) as page_limit,
      greatest(coalesce(p_offset, 0), 0) as page_offset,
      lower(coalesce(nullif(trim(p_sort_by), ''), 'name')) as sort_by,
      nullif(trim(coalesce(p_sku, '')), '') as wanted_sku,
      nullif(trim(coalesce(p_product_type, '')), '') as wanted_product_type,
      -- The outer reservation-aware wrapper is the sole stock-policy owner.
      'all'::text as stock_policy,
      -- La regla única de venta online (catalog_product_web_block_v1) lee
      -- los ajustes del sitio una vez por consulta.
      public.catalog_web_policy_v1(p_tenant_id) as policy
    from (
      -- Corrected against the store's words (20261028020000).
      select public.catalog_search_correct_v1(
        p_tenant_id, public.catalog_search_query_v2(p_search_term)
      ) as term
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
    -- What may be listed. The texts a search compares are its document
    -- (catalog_search_documents, 20261025040000), checked against the
    -- fingerprint of the product as it is now.
    select
      p.*,
      a.term,
      a.tokens,
      a.required_tokens,
      a.page_limit,
      a.page_offset,
      a.sort_by,
      (
        a.term ~ '(^| )(servicio|servicios|mantencion|mantenciones|reparacion|reparaciones|ajuste|ajustes|instalacion|instalaciones|limpieza|lavado|engrase|sangrado|sangrar|purga|purgado|purgar|centrado|enrayado|diagnostico|revision|taller|arreglo|arreglos|arreglar|reparar|armado|armar|regulacion|centrar|enrayar|lavar|regular|ajustar|instalar)( |$)'
      ) as service_intent,
      public.catalog_search_source_md5_v1(p) as search_source_md5
    from public.products p
    cross join args a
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
        a.wanted_sku is null
        or lower(p.sku) = lower(a.wanted_sku)
      )
      and (
        a.wanted_product_type is null
        or p.product_type = a.wanted_product_type
      )
      -- Consumible, precio, costo, foto, nombre, categoría: lo decide la
      -- regla única, la misma que usan la ficha, el checkout y el ERP.
      and public.catalog_product_web_block_v1(p, a.policy) is null
      and (
        a.stock_policy = 'all'
        or coalesce(p.is_service, false)
        or p.product_type = 'service'
        or (
          a.stock_policy = 'available_only'
          and (
            coalesce(p.track_stock, true) = false
            or coalesce(p.stock_quantity, p.inventory_qty, 0) > 0
          )
        )
        or (
          a.stock_policy = 'out_of_stock_only'
          and coalesce(p.track_stock, true) = true
          and coalesce(p.stock_quantity, p.inventory_qty, 0) <= 0
        )
      )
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
  ),
  counted as (
    select p.*, count(*) over() as row_total
    from ranked p
  )
  select
    p.id,
    p.tenant_id,
    coalesce(nullif(btrim(p.website_name), ''), p.name) as name,
    p.sku,
    p.barcode,
    coalesce(p.website_price, p.price) as price,
    0::numeric as cost,
    p.inventory_qty,
    p.stock_quantity,
    coalesce(nullif(btrim(p.website_image_url), ''), p.image_url) as image_url,
    coalesce(nullif(btrim(p.website_image_url_optimized), ''), p.image_url_optimized) as image_url_optimized,
    case
      when cardinality(coalesce(p.website_image_urls, array[]::text[])) > 0
        then p.website_image_urls
      else p.image_urls
    end as image_urls,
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
    p.row_total as total_count
  from counted p
  order by
    case when p.term <> '' then p.search_score end desc nulls last,
    case when p.term = '' and p.sort_by = 'price_asc'
      then coalesce(p.website_price, p.price) end asc nulls last,
    case when p.term = '' and p.sort_by = 'price_desc'
      then coalesce(p.website_price, p.price) end desc nulls last,
    case when p.term = '' and p.sort_by = 'newest'
      then p.created_at end desc nulls last,
    coalesce(nullif(btrim(p.website_name), ''), p.name) asc,
    p.id asc
  limit (select page_limit from args)
  offset (select page_offset from args);
$old$;

create function pg_temp.old_catalog(
  p_tenant_id uuid, p_category_ids uuid[] default null, p_product_ids uuid[] default null,
  p_sku text default null, p_search_term text default null, p_product_type text default null,
  p_only_in_stock boolean default true, p_sort_by text default 'name', p_limit integer default 20,
  p_offset integer default 0
)
returns table (
  id uuid, tenant_id uuid, name text, sku text, barcode text, price numeric, cost numeric,
  inventory_qty integer, stock_quantity integer, image_url text, image_url_optimized text,
  image_urls text[], description text, website_description text, category text, category_id uuid,
  category_name text, brand_id uuid, brand text, model text, manufacturer text, manufacturer_sku text,
  gtin text, product_type text, track_stock boolean, is_active boolean, is_published boolean,
  show_on_website boolean, created_at timestamptz, updated_at timestamptz, total_count bigint
)
language sql stable
set search_path = public
as $old$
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
      from pg_temp.old_listing(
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
    -- One join instead of one function call per row. `is_set` and `is_service`
    -- are the only facts the inner catalog query does not already return.
    select r.id,
           r.tenant_id,
           r.stock_quantity,
           r.inventory_qty,
           coalesce(product.is_set, false) as is_set,
           coalesce(product.is_service, false) as is_service
      from raw_rows r
      join public.products product
        on product.id = r.id
       and product.tenant_id = r.tenant_id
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
$old$;

-- Fixtures without triggers: rows as old as the rules that would refuse some
-- of them today.
set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values
  ('c47a0000-0000-4000-8000-000000000001', 'Tienda del catálogo sin búsqueda', 'catalogo@example.invalid', 'America/Santiago', true),
  ('c47a0000-0000-4000-8000-000000000002', 'Otra tienda', 'otra@example.invalid', 'America/Santiago', true);

insert into public.product_categories (id, tenant_id, name, full_path, parent_id, level, is_active, show_on_website, sort_order)
values
  ('c47a3000-0000-4000-8000-000000000001', 'c47a0000-0000-4000-8000-000000000001', 'Cámaras', 'Cámaras', null, 0, true, true, 1),
  ('c47a3000-0000-4000-8000-000000000002', 'c47a0000-0000-4000-8000-000000000001', 'Cadenas', 'Cadenas', null, 0, true, true, 2),
  ('c47a3000-0000-4000-8000-000000000003', 'c47a0000-0000-4000-8000-000000000001', 'Servicios', 'Servicios', null, 0, true, true, 3);

insert into public.products (
  id, tenant_id, name, website_name, sku, price, website_price, cost, tax_rate,
  product_type, is_service, purchase_treatment, track_stock, inventory_qty,
  stock_quantity, is_active, is_published, show_on_website, website_price_mode,
  category_id, category_name, brand, description, website_description,
  image_url, image_urls, website_image_url, website_image_urls, is_set,
  created_at, updated_at
) values
  -- Listable ---------------------------------------------------------------
  ('c47a2000-0000-4000-8000-000000000101', 'c47a0000-0000-4000-8000-000000000001', 'Cámara Kenda 29 x 2.10', null, 'C47-101', 6000, null, 2000, 19,
   'product', false, 'inventory', true, 3, 3, true, true, true, 'exact',
   'c47a3000-0000-4000-8000-000000000001', 'Cámaras', 'Kenda', 'Válvula presta de 48 mm.', null,
   'https://img.example.invalid/101.jpg', array['https://img.example.invalid/101-b.jpg'], null, '{}'::text[], false,
   '2026-01-01 10:00+00', '2026-01-02 10:00+00'),
  -- Its name, price and photos are the site's own; sold out; SKU in lower case.
  ('c47a2000-0000-4000-8000-000000000102', 'c47a0000-0000-4000-8000-000000000001', 'CAMARA MAXXIS WELTER 27.5', 'Cámara Maxxis Welterweight 27.5', 'c47-102', 7000, 7500, 2500, 19,
   'product', false, 'inventory', true, 0, 0, true, true, true, 'exact',
   'c47a3000-0000-4000-8000-000000000001', 'Cámaras', 'Maxxis', null, 'La de siempre para aro 27.5.',
   'https://img.example.invalid/102.jpg', array['https://img.example.invalid/102-b.jpg'],
   'https://img.example.invalid/102-web.jpg', array['https://img.example.invalid/102-web-b.jpg'], false,
   '2026-01-03 10:00+00', '2026-01-03 10:00+00'),
  ('c47a2000-0000-4000-8000-000000000103', 'c47a0000-0000-4000-8000-000000000001', 'Cadena KMC X11 11v', null, 'C47-103', 25000, null, 9000, 19,
   'product', false, 'inventory', true, 5, 5, true, true, true, 'exact',
   'c47a3000-0000-4000-8000-000000000002', 'Cadenas', 'KMC', 'Cadena de 11 velocidades con eslabón rápido.', null,
   null, '{}'::text[], null, '{}'::text[], false,
   '2026-01-05 10:00+00', '2026-01-05 10:00+00'),
  -- Not counted: always available.
  ('c47a2000-0000-4000-8000-000000000104', 'c47a0000-0000-4000-8000-000000000001', 'Cadena Shimano HG40 8v', null, 'C47-104', 12000, null, 5000, 19,
   'product', false, 'inventory', false, 0, 0, true, true, true, 'exact',
   'c47a3000-0000-4000-8000-000000000002', 'Cadenas', 'Shimano', null, null,
   null, '{}'::text[], null, '{}'::text[], false,
   '2026-01-05 10:00+00', '2026-01-06 10:00+00'),
  ('c47a2000-0000-4000-8000-000000000105', 'c47a0000-0000-4000-8000-000000000001', 'Mantención básica', null, 'C47-105', 24990, null, 0, 19,
   'service', true, 'inventory', false, 0, 0, true, true, true, 'exact',
   'c47a3000-0000-4000-8000-000000000003', 'Servicios', null, 'Ajuste de frenos y cambios.', null,
   null, '{}'::text[], null, '{}'::text[], false,
   '2026-01-07 10:00+00', '2026-01-07 10:00+00'),
  ('c47a2000-0000-4000-8000-000000000106', 'c47a0000-0000-4000-8000-000000000001', 'Restauración a cotizar', null, 'C47-106', 0, null, 0, 19,
   'service', true, 'inventory', false, 0, 0, true, true, true, 'quote',
   'c47a3000-0000-4000-8000-000000000003', 'Servicios', null, null, null,
   null, '{}'::text[], null, '{}'::text[], false,
   '2026-01-08 10:00+00', '2026-01-08 10:00+00'),
  -- A pack: as many as its scarcest part allows (two tubes and a chain).
  ('c47a2000-0000-4000-8000-000000000107', 'c47a0000-0000-4000-8000-000000000001', 'Pack cámara y cadena', null, 'C47-107', 30000, null, 11000, 19,
   'product', false, 'inventory', true, 0, 0, true, true, true, 'exact',
   null, null, null, null, null,
   null, '{}'::text[], null, '{}'::text[], true,
   '2026-01-09 10:00+00', '2026-01-09 10:00+00'),
  -- Same name and price as the first: the id decides.
  ('c47a2000-0000-4000-8000-000000000115', 'c47a0000-0000-4000-8000-000000000001', 'Cámara Kenda 29 x 2.10', null, 'C47-115', 6000, null, 2000, 19,
   'product', false, 'inventory', true, 1, 1, true, true, true, 'exact',
   'c47a3000-0000-4000-8000-000000000001', 'Cámaras', 'Kenda', null, null,
   null, '{}'::text[], null, '{}'::text[], false,
   '2026-01-01 10:00+00', '2026-01-10 10:00+00'),
  -- A blank site name and an empty site gallery fall back to the product's.
  ('c47a2000-0000-4000-8000-000000000116', 'c47a0000-0000-4000-8000-000000000001', 'Bombín de piso', '   ', 'C47-116', 9000, null, 3000, 19,
   'product', false, 'inventory', true, 4, 4, true, true, true, 'exact',
   null, null, 'Giyo', null, null,
   'https://img.example.invalid/116.jpg', array['https://img.example.invalid/116-b.jpg'], '  ', '{}'::text[], false,
   '2026-01-11 10:00+00', '2026-01-11 10:00+00'),
  -- Two in the shop, both held by an order that is being paid.
  ('c47a2000-0000-4000-8000-000000000117', 'c47a0000-0000-4000-8000-000000000001', 'Candado OnGuard', null, 'C47-117', 14000, null, 5850, 19,
   'product', false, 'inventory', true, 2, 2, true, true, true, 'exact',
   null, null, 'OnGuard', null, null,
   null, '{}'::text[], null, '{}'::text[], false,
   '2026-01-12 10:00+00', '2026-01-12 10:00+00'),
  -- Not listable --------------------------------------------------------------
  ('c47a2000-0000-4000-8000-000000000108', 'c47a0000-0000-4000-8000-000000000001', 'Cámara sin publicar', null, 'C47-108', 5000, null, 1000, 19,
   'product', false, 'inventory', true, 2, 2, true, false, true, 'exact',
   'c47a3000-0000-4000-8000-000000000001', 'Cámaras', null, null, null, null, '{}'::text[], null, '{}'::text[], false,
   '2026-01-13 10:00+00', '2026-01-13 10:00+00'),
  ('c47a2000-0000-4000-8000-000000000109', 'c47a0000-0000-4000-8000-000000000001', 'Cámara inactiva', null, 'C47-109', 5000, null, 1000, 19,
   'product', false, 'inventory', true, 2, 2, false, true, true, 'exact',
   'c47a3000-0000-4000-8000-000000000001', 'Cámaras', null, null, null, null, '{}'::text[], null, '{}'::text[], false,
   '2026-01-13 10:00+00', '2026-01-13 10:00+00'),
  ('c47a2000-0000-4000-8000-000000000110', 'c47a0000-0000-4000-8000-000000000001', 'Cámara fuera de la web', null, 'C47-110', 5000, null, 1000, 19,
   'product', false, 'inventory', true, 2, 2, true, true, false, 'exact',
   'c47a3000-0000-4000-8000-000000000001', 'Cámaras', null, null, null, null, '{}'::text[], null, '{}'::text[], false,
   '2026-01-13 10:00+00', '2026-01-13 10:00+00'),
  ('c47a2000-0000-4000-8000-000000000111', 'c47a0000-0000-4000-8000-000000000001', 'Cámara sin IVA', null, 'C47-111', 5000, null, 1000, null,
   'product', false, 'inventory', true, 2, 2, true, true, true, 'exact',
   'c47a3000-0000-4000-8000-000000000001', 'Cámaras', null, null, null, null, '{}'::text[], null, '{}'::text[], false,
   '2026-01-13 10:00+00', '2026-01-13 10:00+00'),
  ('c47a2000-0000-4000-8000-000000000112', 'c47a0000-0000-4000-8000-000000000001', 'Cámara sin precio', null, 'C47-112', 0, null, 0, 19,
   'product', false, 'inventory', true, 2, 2, true, true, true, 'exact',
   'c47a3000-0000-4000-8000-000000000001', 'Cámaras', null, null, null, null, '{}'::text[], null, '{}'::text[], false,
   '2026-01-13 10:00+00', '2026-01-13 10:00+00'),
  ('c47a2000-0000-4000-8000-000000000113', 'c47a0000-0000-4000-8000-000000000001', 'Cámara bajo el costo', null, 'C47-113', 5000, null, 6000, 19,
   'product', false, 'inventory', true, 2, 2, true, true, true, 'exact',
   'c47a3000-0000-4000-8000-000000000001', 'Cámaras', null, null, null, null, '{}'::text[], null, '{}'::text[], false,
   '2026-01-13 10:00+00', '2026-01-13 10:00+00'),
  ('c47a2000-0000-4000-8000-000000000114', 'c47a0000-0000-4000-8000-000000000001', 'Cámara parche del taller', null, 'C47-114', 5000, null, 1000, 19,
   'product', false, 'workshop_consumable', false, 0, 0, true, true, true, 'exact',
   'c47a3000-0000-4000-8000-000000000001', 'Cámaras', null, null, null, null, '{}'::text[], null, '{}'::text[], false,
   '2026-01-13 10:00+00', '2026-01-13 10:00+00'),
  -- Another shop's.
  ('c47a2000-0000-4000-8000-000000000201', 'c47a0000-0000-4000-8000-000000000002', 'Cámara de la otra tienda', null, 'C47-201', 4000, null, 1000, 19,
   'product', false, 'inventory', true, 9, 9, true, true, true, 'exact',
   null, null, null, null, null, null, '{}'::text[], null, '{}'::text[], false,
   '2026-01-14 10:00+00', '2026-01-14 10:00+00');

insert into public.product_set_components (
  tenant_id, set_product_id, component_product_id, component_label, component_position, quantity_in_set
) values
  ('c47a0000-0000-4000-8000-000000000001', 'c47a2000-0000-4000-8000-000000000107', 'c47a2000-0000-4000-8000-000000000101', 'Cámaras', 1, 2),
  ('c47a0000-0000-4000-8000-000000000001', 'c47a2000-0000-4000-8000-000000000107', 'c47a2000-0000-4000-8000-000000000103', 'Cadena', 2, 1);

insert into public.online_order_inventory_reservations (
  tenant_id, order_id, order_item_id, product_id, quantity, state, expires_at
) values (
  'c47a0000-0000-4000-8000-000000000001', 'c47a7000-0000-4000-8000-000000000001', 'c47a7100-0000-4000-8000-000000000001',
  'c47a2000-0000-4000-8000-000000000117', 2, 'active', now() + interval '20 minutes');

set local session_replication_role = origin;

-- How many rows differ, in order, between the split and the body it replaces.
create function pg_temp.listing_diff(p_args text)
returns bigint language plpgsql as $$
declare v bigint;
begin
  execute format($q$
    with new_rows as (
      select row_number() over () as rn, to_jsonb(x) - 'is_set' - 'is_service' as doc
        from public.get_public_products_without_inventory_reservations(%1$s) x
    ), old_rows as (
      select row_number() over () as rn, to_jsonb(x) as doc
        from pg_temp.old_listing(%1$s) x
    )
    select count(*) from new_rows full join old_rows using (rn)
     where new_rows.doc is distinct from old_rows.doc
  $q$, p_args) into v;
  return v;
end $$;

create function pg_temp.listing_rows(p_args text)
returns bigint language plpgsql as $$
declare v bigint;
begin
  execute format('select count(*) from pg_temp.old_listing(%s)', p_args) into v;
  return v;
end $$;

create function pg_temp.catalog_diff(p_args text)
returns bigint language plpgsql as $$
declare v bigint;
begin
  execute format($q$
    with new_rows as (
      select row_number() over () as rn, to_jsonb(x) as doc
        from public.get_public_products(%1$s) x
    ), old_rows as (
      select row_number() over () as rn, to_jsonb(x) as doc
        from pg_temp.old_catalog(%1$s) x
    )
    select count(*) from new_rows full join old_rows using (rn)
     where new_rows.doc is distinct from old_rows.doc
  $q$, p_args) into v;
  return v;
end $$;

create function pg_temp.plan_of(p_sql text)
returns text language plpgsql as $$
declare v_line text; v_plan text := '';
begin
  for v_line in execute 'explain (costs off) ' || p_sql loop
    v_plan := v_plan || v_line || E'\n';
  end loop;
  return v_plan;
end $$;

create temporary table cases_listing (n serial, label text, args text, has_words boolean) on commit drop;
insert into cases_listing (label, args, has_words) values
    ('everything by name', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'name', 100, 0$a$, false),
    ('by price, cheapest first', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'price_asc', 100, 0$a$, false),
    ('by price, dearest first', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'price_desc', 100, 0$a$, false),
    ('newest first', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'newest', 100, 0$a$, false),
    ('an order nobody defined is by name', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, '  Popular ', 100, 0$a$, false),
    ('an order written in capitals and spaces', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, ' PRICE_ASC ', 100, 0$a$, false),
    ('no order given', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, null, 100, 0$a$, false),
    ('a page of two, skipping one', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'price_asc', 2, 1$a$, false),
    ('a page past the end', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'name', 5, 500$a$, false),
    ('a limit of zero', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'name', 0, 0$a$, false),
    ('no limit given is twenty', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'name', null, null$a$, false),
    ('negative limit and offset', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'name', -3, -2$a$, false),
    ('one category', $a$'c47a0000-0000-4000-8000-000000000001', array['c47a3000-0000-4000-8000-000000000001']::uuid[], null, null, null, null, false, 'name', 100, 0$a$, false),
    ('two categories, dearest first', $a$'c47a0000-0000-4000-8000-000000000001', array['c47a3000-0000-4000-8000-000000000001', 'c47a3000-0000-4000-8000-000000000002']::uuid[], null, null, null, null, false, 'price_desc', 100, 0$a$, false),
    ('an empty category list is every category', $a$'c47a0000-0000-4000-8000-000000000001', '{}'::uuid[], null, null, null, null, false, 'name', 100, 0$a$, false),
    ('a category of another shop', $a$'c47a0000-0000-4000-8000-000000000001', array['c47a3000-0000-4000-8000-0000000000ff']::uuid[], null, null, null, null, false, 'name', 100, 0$a$, false),
    ('one product by id', $a$'c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000101']::uuid[], null, null, null, false, 'name', 100, 0$a$, false),
    ('several ids, some not listable', $a$'c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000101', 'c47a2000-0000-4000-8000-000000000103', 'c47a2000-0000-4000-8000-000000000108', 'c47a2000-0000-4000-8000-000000000109', 'c47a2000-0000-4000-8000-000000000110', 'c47a2000-0000-4000-8000-000000000111', 'c47a2000-0000-4000-8000-000000000112', 'c47a2000-0000-4000-8000-000000000113', 'c47a2000-0000-4000-8000-000000000114', 'c47a2000-0000-4000-8000-000000000107']::uuid[], null, null, null, false, 'name', 100, 0$a$, false),
    ('an empty id list is every product', $a$'c47a0000-0000-4000-8000-000000000001', null, '{}'::uuid[], null, null, null, false, 'name', 100, 0$a$, false),
    ('an id that does not exist', $a$'c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000999']::uuid[], null, null, null, false, 'name', 100, 0$a$, false),
    ('an id of another shop', $a$'c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000201']::uuid[], null, null, null, false, 'name', 100, 0$a$, false),
    ('ids and a category together', $a$'c47a0000-0000-4000-8000-000000000001', array['c47a3000-0000-4000-8000-000000000002']::uuid[], array['c47a2000-0000-4000-8000-000000000101', 'c47a2000-0000-4000-8000-000000000103', 'c47a2000-0000-4000-8000-000000000104']::uuid[], null, null, null, false, 'name', 100, 0$a$, false),
    ('a SKU as written', $a$'c47a0000-0000-4000-8000-000000000001', null, null, 'C47-103', null, null, false, 'name', 100, 0$a$, false),
    ('a SKU in another case and with spaces', $a$'c47a0000-0000-4000-8000-000000000001', null, null, '  c47-103 ', null, null, false, 'name', 100, 0$a$, false),
    ('a SKU stored in lower case, asked in capitals', $a$'c47a0000-0000-4000-8000-000000000001', null, null, 'C47-102', null, null, false, 'name', 100, 0$a$, false),
    ('a blank SKU is no filter', $a$'c47a0000-0000-4000-8000-000000000001', null, null, '   ', null, null, false, 'name', 100, 0$a$, false),
    ('a SKU nobody has', $a$'c47a0000-0000-4000-8000-000000000001', null, null, 'NO-EXISTE', null, null, false, 'name', 100, 0$a$, false),
    ('a SKU of a product that is not listable', $a$'c47a0000-0000-4000-8000-000000000001', null, null, 'C47-108', null, null, false, 'name', 100, 0$a$, false),
    ('only products', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, 'product', false, 'name', 100, 0$a$, false),
    ('only services, with spaces', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, ' service ', false, 'name', 100, 0$a$, false),
    ('a blank type is no filter', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, '', false, 'name', 100, 0$a$, false),
    ('a type nobody has', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, 'bundle', false, 'name', 100, 0$a$, false),
    ('a type is matched as written', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, 'SERVICE', false, 'name', 100, 0$a$, false),
    ('category, type, order and page together', $a$'c47a0000-0000-4000-8000-000000000001', array['c47a3000-0000-4000-8000-000000000001', 'c47a3000-0000-4000-8000-000000000002']::uuid[], null, null, null, 'product', false, 'newest', 3, 1$a$, false),
    ('an empty search is no search', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, '', null, false, 'name', 100, 0$a$, false),
    ('a search of only spaces is no search', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, '    ', null, false, 'price_desc', 100, 0$a$, false),
    ('a search of only a tab ends up as no search', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, E'\t', null, false, 'newest', 100, 0$a$, false),
    ('another shop', $a$'c47a0000-0000-4000-8000-000000000002', null, null, null, null, null, false, 'name', 100, 0$a$, false),
    ('a shop that does not exist', $a$'c47a0000-0000-4000-8000-0000000000ee', null, null, null, null, null, false, 'name', 100, 0$a$, false),
    ('no shop at all', $a$null, null, null, null, null, null, false, 'name', 100, 0$a$, false),
    ('the flag of stock is not read here', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, true, 'name', 100, 0$a$, false),
    ('a word', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'camara', null, false, 'name', 100, 0$a$, true),
    ('a word with its accent and capitals', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, '  CÁMARA ', null, false, 'name', 100, 0$a$, true),
    ('a word and a wheel size', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'camara 29', null, false, 'name', 100, 0$a$, true),
    ('a tyre size typed whole', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, '29x2.10', null, false, 'name', 100, 0$a$, true),
    ('a word and speeds', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'cadena 11v', null, false, 'name', 100, 0$a$, true),
    ('speeds written long', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'cadena 8 velocidades', null, false, 'name', 100, 0$a$, true),
    ('a brand', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'kmc', null, false, 'name', 100, 0$a$, true),
    ('a brand and a part', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'cadena shimano', null, false, 'name', 100, 0$a$, true),
    ('a service word', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'mantencion', null, false, 'name', 100, 0$a$, true),
    ('a service to quote', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'restauracion', null, false, 'name', 100, 0$a$, true),
    ('a pack', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'pack', null, false, 'name', 100, 0$a$, true),
    ('a SKU as words', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'C47-103', null, false, 'name', 100, 0$a$, true),
    ('words nobody sells', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'zzzzqqq', null, false, 'name', 100, 0$a$, true),
    ('one letter', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'c', null, false, 'name', 100, 0$a$, true),
    ('only signs', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, '!!!', null, false, 'name', 100, 0$a$, true),
    ('a dash', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, '-', null, false, 'name', 100, 0$a$, true),
    ('a search inside a category', $a$'c47a0000-0000-4000-8000-000000000001', array['c47a3000-0000-4000-8000-000000000001']::uuid[], null, null, 'camara', null, false, 'name', 100, 0$a$, true),
    ('a search inside the wrong category', $a$'c47a0000-0000-4000-8000-000000000001', array['c47a3000-0000-4000-8000-000000000002']::uuid[], null, null, 'camara', null, false, 'name', 100, 0$a$, true),
    ('a search among some ids', $a$'c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000103', 'c47a2000-0000-4000-8000-000000000101']::uuid[], null, 'cadena', null, false, 'name', 100, 0$a$, true),
    ('a search of one type', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'cadena', 'product', false, 'name', 100, 0$a$, true),
    ('a search with a SKU filter', $a$'c47a0000-0000-4000-8000-000000000001', null, null, 'c47-104', 'cadena', null, false, 'name', 100, 0$a$, true),
    ('a search ignores the order asked', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'camara', null, false, 'price_desc', 100, 0$a$, true),
    ('a page of a search', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'camara', null, false, 'name', 1, 1$a$, true),
    ('a search with a limit of zero', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'camara', null, false, 'name', 0, 0$a$, true),
    ('a search in another shop', $a$'c47a0000-0000-4000-8000-000000000002', null, null, null, 'camara', null, false, 'name', 100, 0$a$, true),
    ('a part and what goes with it', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'candado bombin', null, false, 'name', 100, 0$a$, true),
    ('stop words around a word', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'la cadena para la bici', null, false, 'name', 100, 0$a$, true);

create temporary table cases_catalog (n serial, label text, args text) on commit drop;
insert into cases_catalog (label, args) values
    ('everything', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'name', 100, 0$a$),
    ('everything in stock', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, true, 'name', 100, 0$a$),
    ('stock flag unset', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, null, 'name', 100, 0$a$),
    ('one id, sold out, as its page asks', $a$'c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000102']::uuid[], null, null, null, false, 'name', 100, 0$a$),
    ('one id, sold out, as a listing asks', $a$'c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000102']::uuid[], null, null, null, true, 'name', 100, 0$a$),
    ('the reserved one by id', $a$'c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000117']::uuid[], null, null, null, false, 'name', 100, 0$a$),
    ('the reserved one in a listing', $a$'c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000117']::uuid[], null, null, null, true, 'name', 100, 0$a$),
    ('the pack by id', $a$'c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000107']::uuid[], null, null, null, false, 'name', 100, 0$a$),
    ('the pack in a listing', $a$'c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000107']::uuid[], null, null, null, true, 'name', 100, 0$a$),
    ('a SKU, sold out', $a$'c47a0000-0000-4000-8000-000000000001', null, null, 'c47-102', null, null, false, 'name', 100, 0$a$),
    ('a SKU in a listing', $a$'c47a0000-0000-4000-8000-000000000001', null, null, 'c47-102', null, null, true, 'name', 100, 0$a$),
    ('a category in stock, cheapest first, second page', $a$'c47a0000-0000-4000-8000-000000000001', array['c47a3000-0000-4000-8000-000000000001']::uuid[], null, null, null, null, true, 'price_asc', 2, 1$a$),
    ('services', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, 'service', true, 'name', 100, 0$a$),
    ('a search in stock', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'camara', null, true, 'name', 100, 0$a$),
    ('a search widened to the sold out', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'camara', null, false, 'name', 100, 0$a$),
    ('a search of a brand, paged', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, 'cadena', null, true, 'name', 1, 1$a$),
    ('no limit given', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, true, 'name', null, null$a$),
    ('a limit of zero', $a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'name', 0, 0$a$),
    ('another shop', $a$'c47a0000-0000-4000-8000-000000000002', null, null, null, null, null, true, 'name', 100, 0$a$),
    ('no shop at all', $a$null, null, null, null, null, null, true, 'name', 100, 0$a$);

-- The fixture says something ---------------------------------------------------

select is(
  pg_temp.listing_rows($a$'c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'name', 100, 0$a$), 10::bigint,
  'the old body lists the ten that may be shown, of eighteen'
);
select ok(
  (select count(*) filter (where pg_temp.listing_rows(c.args) > 0) >= 14 from cases_listing c where c.has_words),
  'most searches of the fixture find something'
);
select ok(
  (select count(*) filter (where pg_temp.listing_rows(c.args) > 0) >= 25 from cases_listing c where not c.has_words),
  'most listings of the fixture list something'
);

-- The listing: the split against the body it replaces ---------------------------

select is(pg_temp.listing_diff(c.args), 0::bigint,
          case when c.has_words then 'search: ' else 'listing: ' end || c.label)
  from cases_listing c
 order by c.n;

-- Twice: the second call of a session reuses what the first one planned.
select is(pg_temp.listing_diff(c.args), 0::bigint,
          case when c.has_words then 'search again: ' else 'listing again: ' end || c.label)
  from cases_listing c
 order by c.n;

-- What only the split's rows say.
select is(
  (select string_agg(x.sku || ':' || x.is_set || ':' || x.is_service, ' ' order by x.sku collate "C")
     from public.get_public_products_without_inventory_reservations('c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000103', 'c47a2000-0000-4000-8000-000000000105', 'c47a2000-0000-4000-8000-000000000107']::uuid[], null, null, null, false, 'name', 100, 0) x),
  'C47-103:false:false C47-105:false:true C47-107:true:false',
  'each row says whether it is a pack or a service, for the availability'
);
select is(
  (select count(*)::integer from public.get_public_products_without_inventory_reservations('c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'name', 100, 0) x
    where x.cost <> 0),
  0,
  'the cost never leaves'
);

-- The public read: the listing with its availability ----------------------------

select is(pg_temp.catalog_diff(c.args), 0::bigint, 'catalog: ' || c.label)
  from cases_catalog c
 order by c.n;

select is(
  (select string_agg(x.sku || '=' || x.stock_quantity, ' ' order by x.sku collate "C")
     from public.get_public_products('c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000101', 'c47a2000-0000-4000-8000-000000000107', 'c47a2000-0000-4000-8000-000000000117']::uuid[], null, null, null, false, 'name', 100, 0) x),
  'C47-101=3 C47-107=1 C47-117=0',
  'a pack has what its scarcest part allows and a held one has none (the fixture exercises both)'
);

-- The site shows only what is in stock.
insert into public.website_settings (tenant_id, key, value)
values ('c47a0000-0000-4000-8000-000000000001', 'product_visibility_stock_policy', 'available_only');
select is(pg_temp.catalog_diff(c.args), 0::bigint, 'catalog, only in stock: ' || c.label)
  from cases_catalog c
 order by c.n;

-- The site shows only the sold out, and does not offer them to a search.
update public.website_settings set value = 'out_of_stock_only'
 where tenant_id = 'c47a0000-0000-4000-8000-000000000001' and key = 'product_visibility_stock_policy';
insert into public.website_settings (tenant_id, key, value)
values ('c47a0000-0000-4000-8000-000000000001', 'product_visibility_search_out_of_stock', 'hide');
select is(pg_temp.catalog_diff(c.args), 0::bigint, 'catalog, only sold out: ' || c.label)
  from cases_catalog c
 order by c.n;

-- The site asks for a photo and a visible category: the rule of what may be
-- shown reads the site's settings in both.
update public.website_settings set value = 'all'
 where tenant_id = 'c47a0000-0000-4000-8000-000000000001' and key = 'product_visibility_stock_policy';
insert into public.website_settings (tenant_id, key, value)
values
  ('c47a0000-0000-4000-8000-000000000001', 'product_visibility_require_image', 'true'),
  ('c47a0000-0000-4000-8000-000000000001', 'product_visibility_require_visible_category', 'true'),
  ('c47a0000-0000-4000-8000-000000000001', 'product_visibility_include_uncategorized', 'false');
select is(pg_temp.catalog_diff(c.args), 0::bigint, 'catalog, photo and category required: ' || c.label)
  from cases_catalog c
 order by c.n;
select is(
  (select string_agg(x.sku, ' ' order by x.sku collate "C") from public.get_public_products('c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'name', 100, 0) x),
  'C47-101 C47-105 C47-106 c47-102',
  'with those settings only what has a photo (or is a service) in a visible category is left'
);
delete from public.website_settings
 where tenant_id = 'c47a0000-0000-4000-8000-000000000001' and key like 'product_visibility_%';

-- One owner each ----------------------------------------------------------------

select ok(
  (select count(*) = 2
      and bool_and(l.lanname = 'sql')
      and bool_and(not p.prosecdef)
      and bool_and(p.proconfig is null)
      and bool_and(not p.proisstrict)
      and bool_and(p.provolatile = 's')
      and bool_and(p.proretset)
     from pg_proc p
     join pg_language l on l.oid = p.prolang
    where p.oid in (
      'public.catalog_public_eligible_products_internal_v1(uuid,jsonb,uuid[],uuid[],text,text)'::regprocedure,
      'public.catalog_public_product_rows_internal_v1(uuid,jsonb,uuid[],uuid[],text,text)'::regprocedure)),
  'the two owners are plain SQL the planner can merge into the query that calls them'
);
select ok(
  (select bool_and(not has_function_privilege(r.role, f.fn, 'EXECUTE'))
     from (values ('anon'), ('authenticated'), ('service_role')) r(role)
    cross join (values
      ('public.catalog_public_eligible_products_internal_v1(uuid,jsonb,uuid[],uuid[],text,text)'),
      ('public.catalog_public_product_rows_internal_v1(uuid,jsonb,uuid[],uuid[],text,text)'),
      ('public.catalog_public_search_hits_internal_v1(uuid,text,jsonb,uuid[],uuid[],text,text)'),
      ('public.get_public_products_without_inventory_reservations(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)')
    ) f(fn)),
  'none of the four inner reads can be called from outside'
);
select ok(
  has_function_privilege('anon', 'public.get_public_products(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.get_public_products(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)', 'EXECUTE'),
  'the public read is still the store''s to call'
);
select ok(
  position('catalog_search_documents' in listing.body) = 0
  and position('from public.products' in listing.body) = 0
  and position('public.catalog_public_product_rows_internal_v1(' in listing.body) > 0
  and position('public.catalog_public_search_hits_internal_v1(' in listing.body) > 0,
  'the listing holds no search and reads no product on its own'
)
  from (select pg_get_functiondef(
    'public.get_public_products_without_inventory_reservations(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)'::regprocedure) as body) listing;
select ok(
  position('public.catalog_public_eligible_products_internal_v1(' in hits.body) > 0
  and position('from public.products p' in hits.body) = 0
  and position('catalog_product_web_block_v1' in hits.body) = 0
  and position('website_name' in hits.body) = 0,
  'the search asks the owner what may be shown and shows nothing itself'
)
  from (select pg_get_functiondef(
    'public.catalog_public_search_hits_internal_v1(uuid,text,jsonb,uuid[],uuid[],text,text)'::regprocedure) as body) hits;
select ok(
  position('public.products product' in catalog.body) = 0
  and position('r.is_set' in catalog.body) > 0
  and position('online_order_inventory_reservations' in catalog.body) > 0,
  'the public read takes pack and service from the listing instead of reading the products again'
)
  from (select pg_get_functiondef(
    'public.get_public_products(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)'::regprocedure) as body) catalog;

-- The planner really merges them -------------------------------------------------
--
-- With the eighteen rows of the fixture the whole table is one page and any
-- plan costs the same, so the table gets the size of a real catalog first:
-- two thousand products of a third shop, none of them listable.

set local session_replication_role = replica;
insert into public.products (id, tenant_id, name, sku, price, is_active, is_published, show_on_website)
select gen_random_uuid(), 'c47a0000-0000-4000-8000-000000000003', 'Relleno ' || g, 'C47-RELLENO-' || g, 1000, true, false, false
  from generate_series(1, 2000) g;
set local session_replication_role = origin;
analyze public.products;

select ok(
  plan.text !~ 'Function Scan'
  and plan.text !~ 'Seq Scan'
  and plan.text !~ 'catalog_product_web_block_v1'
  and plan.text ~ 'Index Scan using (products_pkey|uq_products_tenant_id_id) on products',
  'one product by id is a look by its key, with the sale rule merged in'
)
  from (select pg_temp.plan_of(format(
    'select r.* from public.catalog_public_product_rows_internal_v1(%L, %L::jsonb, null, %L::uuid[], null, null) r',
    'c47a0000-0000-4000-8000-000000000001', public.catalog_web_policy_v1('c47a0000-0000-4000-8000-000000000001'), array['c47a2000-0000-4000-8000-000000000101']::uuid[])) as text) plan;
select ok(
  plan.text !~ 'Function Scan'
  and plan.text !~ 'Seq Scan'
  and plan.text ~ 'Index Scan using idx_products_tenant_lower_sku on products'
  and position($x$lower(sku) = 'c47-103'$x$ in plan.text) > 0,
  'one product by SKU is a look by the SKU''s index, whatever its case and spaces'
)
  from (select pg_temp.plan_of(format(
    'select r.* from public.catalog_public_product_rows_internal_v1(%L, %L::jsonb, null, null, %L, null) r',
    'c47a0000-0000-4000-8000-000000000001', public.catalog_web_policy_v1('c47a0000-0000-4000-8000-000000000001'), ' C47-103 ')) as text) plan;
select ok(
  plan.text !~ 'Function Scan on catalog_public_product_rows_internal_v1'
  and plan.text !~ 'Function Scan on catalog_public_eligible_products_internal_v1'
  and plan.text ~ 'Function Scan on catalog_public_search_hits_internal_v1',
  'a search joins its hits to the products directly'
)
  from (select pg_temp.plan_of(format(
    'select r.* from public.catalog_public_search_hits_internal_v1(%L, %L, %L::jsonb, null, null, null, null) hit join public.catalog_public_product_rows_internal_v1(%L, %L::jsonb, null, null, null, null) r on r.id = hit.id',
    'c47a0000-0000-4000-8000-000000000001', 'camara', public.catalog_web_policy_v1('c47a0000-0000-4000-8000-000000000001'), 'c47a0000-0000-4000-8000-000000000001', public.catalog_web_policy_v1('c47a0000-0000-4000-8000-000000000001'))) as text) plan;

-- And the public read, called as the store calls it, walks the products table
-- zero times to bring one product: the transaction's own counter of walks,
-- taken right before and right after each read.
select is(
  (select after_read.n - before_read.n
     from (select coalesce(sum(t.seq_scan), 0) as n
             from pg_stat_xact_all_tables t
            where t.schemaname = 'public' and t.relname = 'products'
           offset 0) before_read
    cross join lateral (
      select count(*) as n
        from public.get_public_products('c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000103']::uuid[], null, null, null, false, 'name', 20, 0)
       where before_read.n is not null
      offset 0
    ) found
    cross join lateral (
      select coalesce(sum(t.seq_scan), 0) as n
        from pg_stat_xact_all_tables t
       where t.schemaname = 'public' and t.relname = 'products' and found.n = 1
    ) after_read),
  0::numeric,
  'one product by id through the public read: found, without walking the products'
);
select is(
  (select after_read.n - before_read.n
     from (select coalesce(sum(t.seq_scan), 0) as n
             from pg_stat_xact_all_tables t
            where t.schemaname = 'public' and t.relname = 'products'
           offset 0) before_read
    cross join lateral (
      select count(*) as n
        from public.get_public_products('c47a0000-0000-4000-8000-000000000001', null, null, 'c47-103', null, null, false, 'name', 100, 0)
       where before_read.n is not null
      offset 0
    ) found
    cross join lateral (
      select coalesce(sum(t.seq_scan), 0) as n
        from pg_stat_xact_all_tables t
       where t.schemaname = 'public' and t.relname = 'products' and found.n = 1
    ) after_read),
  0::numeric,
  'and by its SKU: found, without walking the products'
);

-- Without words the search is not called at all: here it is replaced, inside
-- this transaction, by one that refuses to run.
create or replace function public.catalog_public_search_hits_internal_v1(
  p_tenant_id uuid, p_term text, p_policy jsonb,
  p_category_ids uuid[] default null, p_product_ids uuid[] default null,
  p_sku text default null, p_product_type text default null
)
returns table (id uuid, search_score bigint)
language plpgsql stable
as $refuse$
begin
  raise exception 'the search was called';
end;
$refuse$;

select lives_ok(
  $t$select count(*) from public.get_public_products('c47a0000-0000-4000-8000-000000000001', null, null, null, null, null, false, 'name', 100, 0)$t$,
  'listing everything never calls the search'
);
select lives_ok(
  $t$select count(*) from public.get_public_products('c47a0000-0000-4000-8000-000000000001', null, null, 'c47-103', null, null, false, 'name', 100, 0)$t$,
  'nor does reading a product by its SKU'
);
select lives_ok(
  $t$select count(*) from public.get_public_products('c47a0000-0000-4000-8000-000000000001', null, array['c47a2000-0000-4000-8000-000000000103', 'c47a2000-0000-4000-8000-000000000105', 'c47a2000-0000-4000-8000-000000000107']::uuid[], null, null, null, false, 'name', 100, 0)$t$,
  'nor by its id'
);
select lives_ok(
  $t$select count(*) from public.get_public_products('c47a0000-0000-4000-8000-000000000001', array['c47a3000-0000-4000-8000-000000000001']::uuid[], null, null, '   ', null, false, 'name', 100, 0)$t$,
  'nor a search box left with spaces'
);
select throws_ok(
  $t$select count(*) from public.get_public_products('c47a0000-0000-4000-8000-000000000001', null, null, null, 'camara', null, false, 'name', 100, 0)$t$,
  'P0001', 'the search was called',
  'with words, it does'
);

select * from finish();
rollback;
