-- Vuelve atrás 20261209203700_public_facets_kept_with_search_documents:
-- las seis lecturas como estaban (calculan las facetas en cada llamada),
-- sin las dos funciones nuevas ni la columna facet_values.

begin;

CREATE OR REPLACE FUNCTION public.spec_public_facet_values_internal_v1(p_tenant_id uuid)
 RETURNS TABLE(product_id uuid, spec_key text, spec_label text, data_type text, unit text, value_text text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select c.product_id, c.spec_key, c.spec_label, c.data_type, c.unit, c.value_text
    from public.spec_public_facet_values_compute_internal_v1(p_tenant_id, null) c
$function$;

CREATE OR REPLACE FUNCTION public.get_public_related_fit_v1(p_tenant_id uuid, p_product_id uuid, p_candidate_ids uuid[])
 RETURNS TABLE(product_id uuid, shared integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with published as (
    -- Only what the store lists, and at most 60 candidates.
    select listed.id
      from public.get_public_products(
             p_tenant_id := p_tenant_id,
             p_product_ids := (
               select array_agg(candidate)
                 from (
                   select distinct candidate
                     from unnest(p_candidate_ids) candidate
                    where candidate is not null
                    limit 60
                 ) bounded
             ) || array[p_product_id],
             p_only_in_stock := false,
             p_limit := 61
           ) listed
  ),
  facts as (
    select value.product_id, value.spec_key, value.value_text
      from public.spec_public_facet_values_compute_internal_v1(
             p_tenant_id,
             (select array_agg(published.id) from published)
           ) value
  ),
  own as (
    select facts.spec_key, facts.value_text
      from facts
     where facts.product_id = p_product_id
  )
  select published.id,
         count(own.spec_key)::integer
    from published
    left join facts on facts.product_id = published.id
    left join own
      on own.spec_key = facts.spec_key
     and own.value_text = facts.value_text
   where published.id <> p_product_id
     and exists (select 1 from published p where p.id = p_product_id)
   group by published.id
$function$;

CREATE OR REPLACE FUNCTION public.get_public_product_facets_v2(p_tenant_id uuid, p_category_ids uuid[] DEFAULT NULL::uuid[], p_search_term text DEFAULT NULL::text, p_product_type text DEFAULT NULL::text, p_only_in_stock boolean DEFAULT true, p_brand_ids uuid[] DEFAULT NULL::uuid[], p_min_price numeric DEFAULT NULL::numeric, p_max_price numeric DEFAULT NULL::numeric, p_spec_filters jsonb DEFAULT NULL::jsonb, p_include_out_of_stock boolean DEFAULT false, p_group_models boolean DEFAULT false)
 RETURNS TABLE(facet_key text, value_id text, value_label text, item_count bigint, range_min numeric, range_max numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with args as (
    select
      case
        when p_min_price is null then null
        when p_min_price >= 0 then p_min_price
        else null
      end as min_price,
      case
        when p_max_price is null then null
        when p_max_price >= 0 then p_max_price
        else null
      end as max_price,
      (
        (p_min_price is null or p_min_price >= 0)
        and (p_max_price is null or p_max_price >= 0)
        and (
          p_min_price is null
          or p_max_price is null
          or p_min_price <= p_max_price
        )
      ) as is_valid
  ), spec_filters as materialized (
    select e.key
    from jsonb_each(coalesce(p_spec_filters, '{}'::jsonb)) e
    where jsonb_typeof(e.value) = 'array' and jsonb_array_length(e.value) > 0
  ), spec_scope as materialized (
    -- Products satisfying every spec filter; null when there is none.
    select case when exists (select 1 from spec_filters)
      then coalesce((select array_agg(m.product_id) from public.spec_public_facet_matches_internal_v1(p_tenant_id, p_spec_filters) m), '{}'::uuid[])
      else null::uuid[] end as ids
  ), listed_universe as materialized (
    -- Load the canonical search/type/publication/site-stock universe exactly
    -- once. Every facet projection below is derived from this same
    -- reservation-aware snapshot, preventing duplicate full catalog scans.
    select product.*
    from public.get_public_products(
      p_tenant_id := p_tenant_id,
      p_category_ids := null,
      p_search_term := p_search_term,
      p_product_type := p_product_type,
      -- A search the store lets the visitor widen to what is out of stock.
      p_only_in_stock := not coalesce(p_include_out_of_stock, false),
      p_sort_by := 'name',
      p_limit := 2147483647,
      p_offset := 0
    ) product
  ), on_order as materialized (
    -- Lo que se vende a pedido (Inventario › ficha › «Se vende a pedido»,
    -- product_on_order_terms activo) entra al listado aunque esté en cero,
    -- después de lo que hay (20261120140000). Sin productos a pedido no hay
    -- fila acá y la lectura de abajo no corre.
    select found.ids
    from (
      select public.catalog_on_order_product_ids_internal_v1(p_tenant_id) as ids
    ) found
    where cardinality(found.ids) > 0
  ), on_order_universe as materialized (
    -- Los filtros cuentan lo mismo que lista el catálogo, a pedido incluido.
    select product.*
    from on_order
    cross join lateral public.get_public_products(
      p_tenant_id := p_tenant_id,
      p_category_ids := null,
      p_product_ids := on_order.ids,
      p_search_term := p_search_term,
      p_product_type := p_product_type,
      p_only_in_stock := false,
      p_sort_by := 'name',
      p_limit := 2147483647,
      p_offset := 0
    ) product
    where not exists (
      select 1 from listed_universe listed where listed.id = product.id
    )
  ), canonical_universe as materialized (
    -- group_key: el modelo con p_group_models (20261120230000); si no, el
    -- producto, y cada cifra queda como antes.
    select united.*,
      case
        when coalesce(p_group_models, false)
          then coalesce(member.model_id, united.id)
        else united.id
      end as group_key
    from (
      select listed.* from listed_universe listed
      union all
      select on_order_row.* from on_order_universe on_order_row
    ) united
    left join public.product_model_members member
      on member.product_id = united.id
     and member.tenant_id = p_tenant_id
  ), available_universe as materialized (
    select base.*
    from canonical_universe base
    where not coalesce(p_only_in_stock, true)
      or base.product_type = 'service'
      or not coalesce(base.track_stock, true)
      or coalesce(base.stock_quantity, base.inventory_qty, 0) > 0
  ), selected_category_rows as materialized (
    -- Brand and price metadata respect the active category selection. This is
    -- the exact direct-ID predicate owned by the canonical product RPC, now
    -- applied after its single unselected-universe call.
    select base.*
    from available_universe base
    where p_category_ids is null
      or cardinality(p_category_ids) = 0
      or base.category_id = any(p_category_ids)
  ), spec_values as materialized (
    -- The technical values of the products these facets describe, not of
    -- the whole store: a category page computes its own few.
    select *
    from public.spec_public_facet_values_compute_internal_v1(
      p_tenant_id,
      (select coalesce(array_agg(s.id), '{}'::uuid[]) from selected_category_rows s)
    )
  ), category_filtered_rows as materialized (
    -- Category options and the summary deliberately exclude the current
    -- category selection while respecting every other active facet.
    select base.*
    from available_universe base
    cross join args
    cross join spec_scope
    where args.is_valid
      and (spec_scope.ids is null or base.id = any(spec_scope.ids))
      and (
        p_brand_ids is null
        or cardinality(p_brand_ids) = 0
        or base.brand_id = any(p_brand_ids)
      )
      and (args.min_price is null or base.price >= args.min_price)
      and (args.max_price is null or base.price <= args.max_price)
  ), category_rows as (
    -- Keep direct counts for every active canonical category. The category
    -- publication owner decides which IDs become visible filter options, so a
    -- hidden descendant can still roll up into its visible published ancestor.
    select
      'category'::text as facet_key,
      base.category_id::text as value_id,
      nullif(btrim(canonical_category.name), '') as value_label,
      count(distinct base.group_key)::bigint as item_count,
      null::numeric as range_min,
      null::numeric as range_max
    from category_filtered_rows base
    join public.product_categories canonical_category
      on canonical_category.id = base.category_id
     and canonical_category.tenant_id = p_tenant_id
     and canonical_category.is_active = true
    group by base.category_id, canonical_category.name
  ), summary_rows as (
    -- This is the exact total for the category-option universe. It includes
    -- uncategorized products, so consumers must not derive "Todas" by summing
    -- only the category rows.
    select
      'summary'::text as facet_key,
      null::text as value_id,
      null::text as value_label,
      count(distinct category_filtered_rows.group_key)::bigint as item_count,
      null::numeric as range_min,
      null::numeric as range_max
    from category_filtered_rows
  ), brand_rows as (
    -- Brand counts exclude the current brand selection, but respect every
    -- other active facet so alternatives remain useful and truthful.
    select
      'brand'::text as facet_key,
      base.brand_id::text as value_id,
      coalesce(nullif(btrim(canonical_brand.name), ''), nullif(btrim(base.brand), ''))
        as value_label,
      count(distinct base.group_key)::bigint as item_count,
      null::numeric as range_min,
      null::numeric as range_max
    from selected_category_rows base
    cross join args
    cross join spec_scope
    left join public.product_brands canonical_brand
      on canonical_brand.id = base.brand_id
     and (
       canonical_brand.tenant_id is null
       or canonical_brand.tenant_id = p_tenant_id
     )
    where args.is_valid
      and (spec_scope.ids is null or base.id = any(spec_scope.ids))
      and base.brand_id is not null
      and (args.min_price is null or base.price >= args.min_price)
      and (args.max_price is null or base.price <= args.max_price)
    group by
      base.brand_id,
      coalesce(nullif(btrim(canonical_brand.name), ''), nullif(btrim(base.brand), ''))
  ), price_rows as (
    -- Price bounds exclude the current price range, but respect the selected
    -- brands and every route/publication/availability filter.
    select
      'price'::text as facet_key,
      null::text as value_id,
      null::text as value_label,
      count(distinct base.group_key)::bigint as item_count,
      min(base.price)::numeric as range_min,
      max(base.price)::numeric as range_max
    from selected_category_rows base
    cross join args
    cross join spec_scope
    where args.is_valid
      and (spec_scope.ids is null or base.id = any(spec_scope.ids))
      and (
        p_brand_ids is null
        or cardinality(p_brand_ids) = 0
        or base.brand_id = any(p_brand_ids)
      )
  ), spec_matches_by_key as materialized (
    -- For a key the visitor already filters on, its alternatives are counted
    -- against the other keys only (as brands do with the brand selection).
    select k.key as excluded_key, m.product_id
    from spec_filters k
    cross join lateral public.spec_public_facet_matches_internal_v1(p_tenant_id, p_spec_filters, k.key) m
  ), spec_scope_rows as materialized (
    -- The products the visitor is looking at once every non-spec facet and
    -- the spec filters apply: the denominator that says whether a spec facet
    -- describes this collection or only a corner of it.
    select base.id, base.group_key
    from selected_category_rows base
    cross join args
    cross join spec_scope
    where args.is_valid
      and (
        p_brand_ids is null
        or cardinality(p_brand_ids) = 0
        or base.brand_id = any(p_brand_ids)
      )
      and (args.min_price is null or base.price >= args.min_price)
      and (args.max_price is null or base.price <= args.max_price)
      and (spec_scope.ids is null or base.id = any(spec_scope.ids))
  ), spec_coverage as materialized (
    select v.spec_key, count(distinct s.group_key)::numeric as covered
    from spec_scope_rows s
    join spec_values v on v.product_id = s.id
    group by v.spec_key
  ), spec_rows as (
    -- One row per value. range_min carries how many products of the scope
    -- have this key at all, range_max how many products the scope holds, so
    -- the client can hide a facet that describes a small corner only.
    select
      ('spec:' || v.spec_key || ':' || v.data_type || ':' || coalesce(v.unit, ''))::text as facet_key,
      v.value_text as value_id,
      v.spec_label as value_label,
      count(distinct base.group_key)::bigint as item_count,
      (select c.covered from spec_coverage c where c.spec_key = v.spec_key) as range_min,
      (select count(distinct s.group_key)::numeric from spec_scope_rows s) as range_max
    from selected_category_rows base
    cross join args
    cross join spec_scope
    join spec_values v on v.product_id = base.id
    where args.is_valid
      and (
        p_brand_ids is null
        or cardinality(p_brand_ids) = 0
        or base.brand_id = any(p_brand_ids)
      )
      and (args.min_price is null or base.price >= args.min_price)
      and (args.max_price is null or base.price <= args.max_price)
      and (
        case when exists (select 1 from spec_filters k where k.key = v.spec_key)
          then exists (select 1 from spec_matches_by_key m where m.excluded_key = v.spec_key and m.product_id = base.id)
          else spec_scope.ids is null or base.id = any(spec_scope.ids)
        end
      )
    group by v.spec_key, v.data_type, v.unit, v.value_text, v.spec_label
  )
  select * from category_rows
  where value_label is not null
  union all
  select * from brand_rows
  where value_label is not null
  union all
  select * from price_rows
  union all
  select * from summary_rows
  union all
  select * from spec_rows
  order by facet_key, value_label nulls first, value_id nulls first;
$function$;

CREATE OR REPLACE FUNCTION public.get_public_related_v2(p_tenant_id uuid, p_product_id uuid, p_limit integer DEFAULT 9)
 RETURNS TABLE(product_id uuid, place integer, kind text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
#variable_conflict use_column
begin
  return query
  with products as not materialized (
      -- Each product of the store as the ranking reads it. Not kept in memory
      -- (20261204070000): what is read of a name is worked out where it is
      -- used, for the page's product and the candidates, not for every
      -- product offered.
      select p.id,
             p.category_id,
             -- «Genérico», a marketplace or a country says nothing of the
             -- product: only a real brand counts as the same brand.
             case
               when lower(coalesce(brand.name, '')) in (
                 '', 'genérico', 'generico', 'genérica', 'generica', 'aliexpress',
                 'taiwan', 'china', 'sin marca', 'compatible', 'varios', 'otros')
                 then null
               else p.brand_id
             end as brand_key,
             coalesce(nullif(p.website_price, 0), p.price) as price,
             coalesce(document.own_parts, '{}'::text[]) as parts,
             coalesce(nullif(document.name_n, ''), lower(p.name)) as name_n,
             -- A 1/8 chain is single speed: it says «speeds 1» to whatever
             -- names its speeds.
             coalesce(document.measures, '{}'::text[])
               || case
                    when public.catalog_related_chain_width_internal_v1(p.name) = '1/8'
                     and not exists (
                           select 1
                             from unnest(coalesce(document.measures, '{}'::text[])) measure
                            where measure like 'speeds:%')
                      then array['speeds:1']
                    else '{}'::text[]
                  end as measures,
             public.catalog_related_size_label_internal_v1(p.name) as size_label,
             public.catalog_related_chain_width_internal_v1(p.name) as chain_width,
             public.catalog_related_is_kids_internal_v1(
               coalesce(nullif(document.name_n, ''), lower(p.name))) as kids,
             member.model_id,
             p.is_active
               and p.is_published
               and p.show_on_website
               and not coalesce(p.is_service, false)
               and coalesce(p.product_type, 'product') <> 'service'
               and coalesce(nullif(p.website_price, 0), p.price) > 0
               -- Buyable today: on the shelf, not counted, or bought to order.
               and (coalesce(p.stock_quantity, 0) > 0
                    or not coalesce(p.track_stock, true)
                    or coalesce(terms.is_active, false)) as offered,
             (coalesce(p.stock_quantity, 0) > 0 or not coalesce(p.track_stock, true)) as in_stock,
             coalesce(popularity.tickets, 0) as tickets
        from public.products p
        left join public.product_brands brand
          on brand.id = p.brand_id
        left join public.catalog_search_documents document
          on document.tenant_id = p.tenant_id
         and document.product_id = p.id
        left join public.product_model_members member
          on member.tenant_id = p.tenant_id
         and member.product_id = p.id
        left join public.product_on_order_terms terms
          on terms.tenant_id = p.tenant_id
         and terms.product_id = p.id
        left join public.catalog_product_popularity popularity
          on popularity.tenant_id = p.tenant_id
         and popularity.product_id = p.id
       where p.tenant_id = p_tenant_id
         -- Only the page's product and what could be shown: the names of
         -- everything else are never read (20261121030000: 165 ms → ~100).
         and (p.id = p_product_id
              or (p.is_active
                  and p.is_published
                  and p.show_on_website
                  and not coalesce(p.is_service, false)
                  and coalesce(p.product_type, 'product') <> 'service'
                  and coalesce(nullif(p.website_price, 0), p.price) > 0
                  and (coalesce(p.stock_quantity, 0) > 0
                       or not coalesce(p.track_stock, true)
                       or coalesce(terms.is_active, false))))
    ),
    base as (
      select products.* from products where products.id = p_product_id
    ),
    links as (
      -- What the shop sells with this kind of part: a workshop pair, or a sale
      -- pattern seen at least eight times, in at least 8 of each 100 tickets,
      -- and three times more than chance (a full service sells grips with a
      -- chain; that is not a reason to suggest them).
      select link.other_part, max(link.strength) as strength
        from base
        join public.catalog_part_affinity link
          on link.tenant_id = p_tenant_id
         and link.part = any (base.parts)
         and not (link.other_part = any (base.parts))
       where link.workshop
          or (link.together >= 8 and link.strength >= 0.08 and coalesce(link.lift, 0) >= 3)
       group by link.other_part
    ),
    pool as (
      select products.*
        from products
        cross join base
       where products.id <> base.id
         and products.offered
         -- The page's own sizes and colors are in its selector.
         and (base.model_id is null or products.model_id is distinct from base.model_id)
    ),
    first_pass as (
      select pool.*,
             case
               when cardinality(base.parts) > 0 and pool.parts && base.parts then 'alternativa'
               when link.strength is not null then 'complemento'
               when pool.category_id = base.category_id then 'categoria'
             end as kind,
             link.other_part as via_part,
             coalesce(link.strength, 0) as strength,
             -- A broad word (a «protector» may be a frame sticker or a
             -- backpack cover) needs a resemblance to count as the same thing.
             (pool.parts && base.parts
               and array(select unnest(pool.parts) intersect select unnest(base.parts))
                   <@ array['protector', 'herramienta', 'adaptador']) as broad_type,
             similarity(pool.name_n, base.name_n) as likeness,
             coalesce(base.brand_key is not null and pool.brand_key = base.brand_key, false) as same_brand,
             case
               when base.price > 0 and pool.price > 0
                 then greatest(-1, 1 - abs(ln(pool.price / base.price)) / ln(4))
               else 0
             end as price_close,
             (pool.kids is distinct from base.kids) as kids_clash,
             (pool.size_label is not null and base.size_label is not null
               and pool.size_label <> base.size_label) as size_clash,
             (pool.chain_width is not null and base.chain_width is not null
               and pool.chain_width <> base.chain_width) as chain_clash,
             -- A tube, tyre, rim or wheel that does not say its size, for a
             -- product that does.
             (base.size_label is not null and pool.size_label is null
               and pool.parts && array['camara', 'neumatico', 'llanta', 'rueda', 'cinta_llanta']
             ) as size_unknown,
             -- A measure both name (bead seat, speeds) with no value in common.
             exists (
               select 1
                 from unnest(pool.measures) own(measure)
                where split_part(own.measure, ':', 1) in (
                        select split_part(other.measure, ':', 1)
                          from unnest(base.measures) other(measure))
                group by split_part(own.measure, ':', 1)
               having not bool_or(own.measure = any (base.measures))
             ) as measure_clash
        from pool
        cross join base
        left join lateral (
          select candidate_link.other_part, candidate_link.strength
            from links candidate_link
           where candidate_link.other_part = any (pool.parts)
           order by candidate_link.strength desc, candidate_link.other_part
           limit 1
        ) link on true
    ),
    pre as (
      select first_pass.*,
             case first_pass.kind
               -- A much cheaper or dearer one (four times or more) is another
               -- class of product: a $6.000 kids' set is no alternative to a
               -- $65.990 Leatt knee pad.
               when 'alternativa' then 1000 + 250 * first_pass.likeness
                 + case when first_pass.price_close >= 0 then 120 else 300 end
                   * first_pass.price_close
               when 'complemento' then 600 + 400 * least(first_pass.strength, 1)
               else 200 + 300 * first_pass.likeness
             end
             + 60 * first_pass.same_brand::int
             + 20 * first_pass.in_stock::int
             + least(30, 6 * ln(1 + first_pass.tickets))
             - case
                 when first_pass.kids_clash or first_pass.size_clash
                   or first_pass.chain_clash or first_pass.measure_clash then 2000
                 else 0
               end
             - case when first_pass.size_unknown then 600 else 0 end as pre_score
        from first_pass
       where first_pass.kind is not null
    ),
    top as (
      select pre.*
        from pre
       where pre.pre_score > 0
       order by pre.pre_score desc, pre.id
       limit 60
    ),
    facets as (
      select value.product_id, value.spec_key, value.value_text
        from public.spec_public_facet_values_compute_internal_v1(
               p_tenant_id,
               array(select top.id from top) || array[p_product_id]
             ) value
    ),
    base_facets as (
      select facets.spec_key, facets.value_text
        from facets
       where facets.product_id = p_product_id
    ),
    critical as (
      -- Keys where a different value means it does not fit or is not the same
      -- thing: rim, valve, speeds, brake, mounts, threads, who it is for.
      select key
        from unnest(array[
          'bead_seat_diameter_mm', 'valve_standard', 'sprocket_count', 'chain_width_family',
          'braking_surface', 'rotor_mount_type', 'handlebar_clamp_mm',
          'grip_bar_nominal_diameter_mm', 'pedal_thread_standard', 'pedal_thread',
          'cassette_spline_standard', 'hub_old_mm', 'intended_audience', 'intended_rider',
          'tire_use', 'spoke_hole_count', 'drivetrain_mode', 'rear_derailleur_mount_type',
          'freewheel_thread_standard', 'spindle_interface', 'hub_axle_mount_kind', 'tool_kind'
        ]) key
       where key in (select base_facets.spec_key from base_facets)
    ),
    fit as (
      select top.id,
             (select count(distinct candidate.spec_key)
                from facets candidate
                join base_facets own
                  on own.spec_key = candidate.spec_key
                 and own.value_text = candidate.value_text
               where candidate.product_id = top.id) as shared,
             (select count(*)
                from critical
               where exists (
                       select 1 from facets candidate
                        where candidate.product_id = top.id
                          and candidate.spec_key = critical.key)
                 and not exists (
                       select 1
                         from facets candidate
                         join base_facets own
                           on own.spec_key = candidate.spec_key
                          and own.value_text = candidate.value_text
                        where candidate.product_id = top.id
                          and candidate.spec_key = critical.key)) as clash,
             (select count(*)
                from critical
               where exists (
                       select 1 from facets candidate
                        where candidate.product_id = top.id
                          and candidate.spec_key = critical.key)) as known
        from top
    ),
    scored as (
      select top.*,
             top.pre_score
               + 80 * least(fit.shared, 4)
               - case when fit.clash > 0 then 2000 else 0 end
               -- Nothing in its sheet says it is the same size or use.
               - case
                   when top.kind = 'alternativa'
                    and fit.known = 0
                    and exists (select 1 from critical) then 150
                   else 0
                 end
               -- A broad word with nothing else in common is not the same thing.
               - case
                   when top.kind = 'alternativa'
                    and top.broad_type
                    and top.likeness < 0.25
                    and fit.shared = 0
                    and not top.same_brand then 600
                   else 0
                 end as score
        from top
        join fit on fit.id = top.id
    ),
    listed as (
      -- What the store publishes today, with the page's own id so the list is
      -- never empty (an empty list would read the whole catalog).
      select listed.id
        from public.get_public_products(
               p_tenant_id := p_tenant_id,
               p_product_ids := array(select scored.id from scored where scored.score > 0)
                                || array[p_product_id],
               p_only_in_stock := false,
               p_limit := 61
             ) listed
    ),
    kept as (
      select scored.*,
             row_number() over (
               partition by coalesce(scored.model_id, scored.id)
               order by scored.score desc, scored.in_stock desc, scored.id
             ) as model_rank
        from scored
        join listed on listed.id = scored.id
       where scored.score >= case scored.kind
               when 'alternativa' then 900
               when 'complemento' then 550
               else 250
             end
    ),
    grouped as (
      select kept.*,
             row_number() over (
               partition by kept.kind,
                            case when kept.kind = 'complemento' then kept.via_part end
               order by kept.score desc, kept.id
             ) as in_group
        from kept
       where kept.model_rank = 1
    ),
    ordered as (
      -- Up to five that replace it, then two of each thing that goes with it,
      -- then the rest by score: a third of a kind that goes with it at most,
      -- and the category's last.
      select grouped.id,
             grouped.kind,
             row_number() over (
               order by
                 case
                   when grouped.kind = 'alternativa' and grouped.in_group <= 5 then 0
                   when grouped.kind = 'complemento' and grouped.in_group <= 2 then 1
                   when grouped.kind <> 'categoria' then 2
                   else 3
                 end,
                 grouped.score desc,
                 grouped.id
             )::integer as place
        from grouped
       where grouped.kind <> 'complemento' or grouped.in_group <= 3
    )
    select ordered.id, ordered.place, ordered.kind
      from ordered
     where ordered.place <= greatest(1, least(coalesce(p_limit, 9), 24))
     order by ordered.place;
end;
$function$;

CREATE OR REPLACE FUNCTION public.catalog_search_documents_refresh_v1(p_limit integer DEFAULT 2000)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_limit integer := greatest(coalesce(p_limit, 2000), 1);
  v_tenant uuid;
  v_noted uuid[];
  v_ids uuid[];
  v_total integer := 0;
begin
  if not exists (select 1 from public.catalog_search_documents_pending) then
    return 0;
  end if;

  for v_tenant, v_noted in
    with taken as (
      delete from public.catalog_search_documents_pending pending
      returning pending.tenant_id, pending.product_id
    )
    select taken.tenant_id, array_agg(distinct taken.product_id)
      from taken
     group by taken.tenant_id
  loop
    select coalesce(array_agg(p.id order by p.id), '{}'::uuid[])
      into v_ids
      from public.products p
     where p.tenant_id = v_tenant
       and p.id = any (v_noted)
       and public.catalog_search_document_wanted_internal_v1(p);
    continue when cardinality(v_ids) = 0;
    if cardinality(v_ids) > v_limit then
      insert into public.catalog_search_documents_pending (tenant_id, product_id)
      select v_tenant, later.product_id
        from unnest(v_ids[v_limit + 1:]) as later(product_id);
      v_ids := v_ids[1:v_limit];
    end if;
    v_total := v_total + public.catalog_search_documents_build_internal_v1(v_tenant, v_ids);
    perform public.catalog_search_words_rebuild_v1(v_tenant);
  end loop;
  return v_total;
end;
$function$;

CREATE OR REPLACE FUNCTION public.catalog_search_documents_reconcile_v1(p_limit integer DEFAULT 2000, p_max_age interval DEFAULT '1 day'::interval)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_tenant uuid;
  v_ids uuid[];
  v_total integer := 0;
begin
  for v_tenant, v_ids in
    select p.tenant_id,
      (array_agg(p.id order by p.id))[1:greatest(coalesce(p_limit, 2000), 1)]
    from public.products p
    left join public.catalog_search_documents d
      on d.tenant_id = p.tenant_id
     and d.product_id = p.id
    where public.catalog_search_document_wanted_internal_v1(p)
      and (
        d.product_id is null
        or d.version <> 1
        or d.source_md5 <> public.catalog_search_source_md5_v1(p)
        or d.built_at < now() - coalesce(p_max_age, interval '1 day')
      )
    group by p.tenant_id
  loop
    v_total := v_total + public.catalog_search_documents_build_internal_v1(v_tenant, v_ids);
    perform public.catalog_search_words_rebuild_v1(v_tenant);
  end loop;
  for v_tenant in
    select distinct d.tenant_id
    from public.catalog_search_documents d
    where not exists (
      select 1 from public.catalog_search_words w where w.tenant_id = d.tenant_id
    )
  loop
    perform public.catalog_search_words_rebuild_v1(v_tenant);
  end loop;
  return v_total;
end;
$function$;

drop function if exists public.spec_public_facet_values_stored_internal_v1(uuid, uuid[]);
drop function if exists public.catalog_public_facets_store_internal_v1(uuid, uuid[]);
alter table public.catalog_search_documents drop column if exists facet_values;

commit;
