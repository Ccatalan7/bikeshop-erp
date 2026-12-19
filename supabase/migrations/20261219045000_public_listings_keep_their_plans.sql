-- R-132 · Los listados y los filtros de la tienda calculan una vez lo que va a pedido (2026-12-19).
--
-- Cada página de categoría pide un listado (`get_public_products_faceted_v2`) y sus filtros
-- (`get_public_product_facets_v2`). Los dos, y los conteos del buscador, arman primero la lista de
-- lo que se vende a pedido, 5 ms cada vez, y la armaban dos veces: el planificador copiaba la
-- función en los dos lugares donde se usa su resultado. En el listado eran 10 de sus 14 ms. Ahora
-- va con `offset 0`, que la deja en un solo lugar.
--
-- Además guardan su plan, como la ficha (`20261219042000`): eran `language sql` con `SET` y
-- `security definer`, que PostgreSQL 17 planifica enteras en cada llamada. Van también la vitrina y
-- los destacados del inicio, los nombres de las opciones y dos ayudantes.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261219045000_public_listings_keep_their_plans.sql

begin;

set local lock_timeout = '5s';

-- La versión de hoy, o la que deja este archivo: así se puede completar un despliegue a medias.
do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.fn, ', ') into v_changed
    from (values
      ('public.catalog_on_order_product_ids_internal_v1(uuid)', '33b1a98709e0e83f1f6875b7649f5fc4', '1b76db7748ed867c1d646592a3aa6871'),
      ('public.spec_public_facet_matches_internal_v1(uuid,jsonb,text)', 'e3c24be99f87967fbd86bf8da6fb9ee8', '51ad1069d499120485cffdd0024f9b63'),
      ('public.get_public_spec_option_labels_v1(uuid)', '1cff153c5d6722c31f6d1b60b9ed0df7', 'b4bd13674f47ce38d51745784e85e09e'),
      ('public.get_public_featured_products(uuid,integer)', '192d6692549e8842aa4cbf606e7e7477', '7a4bf088bf67aa97e4384d74c5efab39'),
      ('public.get_public_showcase_products_v1(uuid,text,uuid[],integer)', 'd96f5a1e6a0501d0ee263b3d6b99f156', 'a41b92ccd68e340756f84c88dcdd0eb8'),
      ('public.get_public_product_facets_v2(uuid,uuid[],text,text,boolean,uuid[],numeric,numeric,jsonb,boolean,boolean)', 'a66fcb718c595e381907ab5905e265f1', '507b2c669df09491eb22ccddc1c98a79'),
      ('public.get_public_products_faceted_v2(uuid,uuid[],text,text,boolean,uuid[],numeric,numeric,jsonb,text,integer,integer,boolean,boolean)', '1903bd4153ff601a0dc3f39144e86587', '5afe9e64c55b62fb5b76aba07f911fb9'),
      ('public.get_public_search_facet_counts_v1(uuid,text,boolean,boolean)', 'db509a22f22645c87d2c9892fddbea5f', 'bd4e4ddf386255211d056a0b10bdae6b')
    ) expected(fn, body, left_by_this)
   where not exists (
     select 1 from pg_proc p
      where p.oid = expected.fn::regprocedure
        and md5(p.prosrc) in (expected.body, expected.left_by_this));
  if v_changed is not null then
    raise exception 'Changed since 2026-12-19, review before patching: %', v_changed;
  end if;
end;
$guard$;

-- Cada categoría, la portada y una búsqueda responden lo mismo, fila por fila.
create temp table listing_before on commit drop as
  with asked as (
    (select c.tenant_id, array[c.id] as categories, null::text as term from public.product_categories c where c.is_active order by c.id limit 40)
    union all select t.id, null::uuid[], null from public.tenants t
    union all select t.id, null::uuid[], 'cadena' from public.tenants t
  )
  select asked.*,
         (select md5(coalesce(string_agg(r::text, '|' order by r.ordinality), '')) from public.get_public_products_faceted_v2(p_tenant_id := asked.tenant_id, p_category_ids := asked.categories, p_search_term := asked.term, p_limit := 24, p_group_models := true) with ordinality r) as listing,
         (select md5(coalesce(string_agg(r::text, '|' order by r::text), '')) from public.get_public_product_facets_v2(p_tenant_id := asked.tenant_id, p_category_ids := asked.categories, p_search_term := asked.term, p_group_models := true) r) as facets
    from asked;

CREATE OR REPLACE FUNCTION public.catalog_on_order_product_ids_internal_v1(p_tenant_id uuid)
 RETURNS uuid[]
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  return (
  -- Lo que hoy se vende con plazo, no toda ficha con «Se vende a pedido»
  -- (20261120210000): lo que el proveedor ya no tiene sale de los listados.
  select coalesce(array_agg(o.product_id order by o.product_id), array[]::uuid[])
    from public.product_on_order_offer_internal_v1(p_tenant_id, null) o
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.spec_public_facet_matches_internal_v1(p_tenant_id uuid, p_filters jsonb, p_exclude_key text DEFAULT NULL::text)
 RETURNS TABLE(product_id uuid)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
#variable_conflict use_column
begin
  return query
  with keys as (
    select e.key, e.value as wanted
    from jsonb_each(coalesce(p_filters, '{}'::jsonb)) e
    where e.key is distinct from p_exclude_key
      and jsonb_typeof(e.value) = 'array' and jsonb_array_length(e.value) > 0
  ), matched as (
    select v.product_id
    from public.spec_public_facet_values_internal_v1(p_tenant_id) v
    join keys k on k.key = v.spec_key and k.wanted ? v.value_text
    group by v.product_id
    having count(distinct v.spec_key) = (select count(*) from keys)
  )
  select p.id from public.products p
  where p.tenant_id = p_tenant_id
    and (not exists (select 1 from keys) or p.id in (select product_id from matched));
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_public_spec_option_labels_v1(p_tenant_id uuid)
 RETURNS TABLE(spec_key text, value_label text, display_label text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
#variable_conflict use_column
begin
  return query
  select d.key, v.label, btrim(v.display_label)
  from public.spec_definition_values v
  join public.spec_definitions d on d.id = v.spec_definition_id
  where d.is_customer_visible and v.is_active
    and nullif(btrim(v.display_label), '') is not null
    and (d.tenant_id is null or d.tenant_id = p_tenant_id)
    and (v.tenant_id is null or v.tenant_id = p_tenant_id)
  order by d.key, v.label;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_public_featured_products(p_tenant_id uuid, p_limit integer DEFAULT 10)
 RETURNS TABLE(id uuid, tenant_id uuid, name text, sku text, barcode text, price numeric, cost numeric, inventory_qty integer, stock_quantity integer, image_url text, image_url_optimized text, image_urls text[], description text, website_description text, category text, category_id uuid, category_name text, brand_id uuid, brand text, model text, manufacturer text, manufacturer_sku text, gtin text, product_type text, track_stock boolean, is_active boolean, is_published boolean, show_on_website boolean, created_at timestamp with time zone, updated_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  return query
  with featured as (
    select
      fp.product_id,
      fp.order_index
    from public.featured_products fp
    where fp.tenant_id = p_tenant_id
      and fp.active = true
  )
  select
    gp.id,
    gp.tenant_id,
    gp.name,
    gp.sku,
    gp.barcode,
    gp.price,
    gp.cost,
    gp.inventory_qty,
    gp.stock_quantity,
    gp.image_url,
    gp.image_url_optimized,
    gp.image_urls,
    gp.description,
    gp.website_description,
    gp.category,
    gp.category_id,
    gp.category_name,
    gp.brand_id,
    gp.brand,
    gp.model,
    gp.manufacturer,
    gp.manufacturer_sku,
    gp.gtin,
    gp.product_type,
    gp.track_stock,
    gp.is_active,
    gp.is_published,
    gp.show_on_website,
    gp.created_at,
    gp.updated_at
  from public.get_public_products(
    p_tenant_id := p_tenant_id,
    p_product_ids := (select array_agg(product_id order by order_index) from featured),
    p_only_in_stock := true,
    p_sort_by := 'name',
    p_limit := 1000,
    p_offset := 0
  ) gp
  join featured f on f.product_id = gp.id
  order by f.order_index asc, gp.name asc
  limit greatest(coalesce(p_limit, 10), 0);
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_public_showcase_products_v1(p_tenant_id uuid, p_order text DEFAULT 'trending'::text, p_category_ids uuid[] DEFAULT NULL::uuid[], p_limit integer DEFAULT 16)
 RETURNS TABLE(id uuid, tenant_id uuid, name text, sku text, barcode text, price numeric, cost numeric, inventory_qty integer, stock_quantity integer, image_url text, image_url_optimized text, image_urls text[], description text, website_description text, category text, category_id uuid, category_name text, brand_id uuid, brand text, model text, manufacturer text, manufacturer_sku text, gtin text, product_type text, track_stock boolean, is_active boolean, is_published boolean, show_on_website boolean, created_at timestamp with time zone, updated_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  return query
  with recursive scope_categories(id) as (
    select category.id
      from public.product_categories category
     where category.tenant_id = p_tenant_id
       and category.id = any(coalesce(p_category_ids, '{}'::uuid[]))
    union
    select child.id
      from public.product_categories child
      join scope_categories parent on child.parent_id = parent.id
     where child.tenant_id = p_tenant_id
  ),
  on_order_now as (
    -- Sold out, but sold today with a dispatch time, as the cart sells it:
    -- the supplier has it in a fresh read, above what is left to it.
    -- «Se vende a pedido» alone is quoted, and a quoted product never shows.
    select offer.product_id
      from public.product_on_order_offer_internal_v1(
             p_tenant_id,
             array(
               select terms.product_id
                 from public.product_on_order_terms terms
                 join public.products sold_out
                   on sold_out.tenant_id = terms.tenant_id
                  and sold_out.id = terms.product_id
                where terms.tenant_id = p_tenant_id
                  and terms.is_active
                  and coalesce(sold_out.track_stock, true)
                  and coalesce(sold_out.stock_quantity, 0) <= 0
             )
           ) offer
  ),
  offered as (
    select p.id,
           nullif(btrim(coalesce(p.sku, '')), '') as sku,
           p.category_id,
           p.created_at,
           coalesce(member.model_id, p.id) as model_key
      from public.products p
      left join public.product_model_members member
        on member.tenant_id = p.tenant_id
       and member.product_id = p.id
     where p.tenant_id = p_tenant_id
       and p.is_active
       and p.is_published
       and p.show_on_website
       and not coalesce(p.is_service, false)
       and coalesce(p.product_type, 'product') <> 'service'
       and coalesce(nullif(p.website_price, 0), p.price) > 0
       and (nullif(btrim(coalesce(p.image_url, '')), '') is not null
            or coalesce(cardinality(p.image_urls), 0) > 0)
       and (coalesce(p.stock_quantity, 0) > 0
            or not coalesce(p.track_stock, true)
            or p.id in (select sold.product_id from on_order_now sold))
       and (coalesce(cardinality(p_category_ids), 0) = 0
            or p.category_id in (select scoped.id from scope_categories scoped))
  ),
  seen as (
    -- What Chile did with each item in 90 days, the last month weighing most.
    select item.item_id,
           sum(item.items_viewed * exp((item.day - current_date) / 30.0)) as views,
           sum(item.items_clicked_in_list * exp((item.day - current_date) / 30.0)) as clicks,
           sum(item.items_added_to_cart * exp((item.day - current_date) / 30.0)) as adds
      from public.web_presence_items_daily item
     where item.tenant_id = p_tenant_id
       and item.scope = 'chile'
       and item.day >= current_date - 90
     group by item.item_id
  ),
  per_product as (
    select offered.*,
           coalesce(by_sku.views, 0) + coalesce(by_id.views, 0) as views,
           coalesce(by_sku.clicks, 0) + coalesce(by_id.clicks, 0) as clicks,
           coalesce(by_sku.adds, 0) + coalesce(by_id.adds, 0) as adds,
           coalesce(popularity.tickets, 0) as tickets
      from offered
      left join seen by_sku on by_sku.item_id = offered.sku
      left join seen by_id on by_id.item_id = offered.id::text
      left join public.catalog_product_popularity popularity
        on popularity.tenant_id = p_tenant_id
       and popularity.product_id = offered.id
  ),
  model as (
    -- One card per model: its sizes and colors add up, and the card is the
    -- variant people look at most.
    select (array_agg(pp.id order by pp.views desc, pp.tickets desc,
                      pp.created_at desc, pp.id))[1] as id,
           (array_agg(pp.category_id order by pp.views desc, pp.tickets desc,
                      pp.created_at desc, pp.id))[1] as category_id,
           sum(pp.views) as views,
           sum(pp.clicks) as clicks,
           sum(pp.adds) as adds,
           sum(pp.tickets) as tickets,
           max(pp.created_at) as created_at
      from per_product pp
     group by pp.model_key
  ),
  scored as (
    select m.id,
           m.category_id,
           m.created_at,
           ln(1 + m.views) * 1.0
             + ln(1 + m.clicks) * 0.5
             + ln(1 + m.adds) * 1.4
             + ln(1 + m.tickets) * 0.4
             + exp(-greatest(extract(epoch from (now() - m.created_at)), 0)
                   / 86400.0 / 21.0) as score,
           exp(-greatest(extract(epoch from (now() - m.created_at)), 0)
               / 86400.0 / 21.0) as fresh
      from model m
  ),
  ranked as (
    -- Variety: each further card of one category is worth 0.6 of the last,
    -- by the weight of the order asked (an import of six forks on one day
    -- does not fill «Recién llegados»).
    select s.id,
           s.created_at,
           case
             when p_order = 'newest' then
               s.fresh * power(0.6, (row_number() over (
                 partition by s.category_id
                 order by s.fresh desc, s.id)) - 1)
             else
               s.score * power(0.6, (row_number() over (
                 partition by s.category_id
                 order by s.score desc, s.created_at desc, s.id)) - 1)
           end as weight
      from scored s
  ),
  candidates as (
    -- The single web rule (catalog_product_web_block_v1: tax, cost, a
    -- visible category…) costs ~0.2 ms a product: it is asked of the best
    -- ones only, twice what is shown, never of the whole catalog (180 ms, 2026-11-30).
    select r.id, r.weight, r.created_at
      from ranked r
     order by r.weight desc, r.created_at desc, r.id
     limit least(greatest(coalesce(p_limit, 16), 1), 48) * 2
  ),
  top as (
    select c.id,
           row_number() over (order by c.weight desc, c.created_at desc, c.id) as place
      from candidates c
      join public.products p
        on p.tenant_id = p_tenant_id
       and p.id = c.id
     cross join (select public.catalog_web_policy_v1(p_tenant_id) as policy) web
     where public.catalog_product_web_block_v1(p, web.policy) is null
     order by c.weight desc, c.created_at desc, c.id
     limit least(greatest(coalesce(p_limit, 16), 1), 48)
  )
  select gp.id,
         gp.tenant_id,
         gp.name,
         gp.sku,
         gp.barcode,
         gp.price,
         gp.cost,
         gp.inventory_qty,
         gp.stock_quantity,
         gp.image_url,
         gp.image_url_optimized,
         gp.image_urls,
         gp.description,
         gp.website_description,
         gp.category,
         gp.category_id,
         gp.category_name,
         gp.brand_id,
         gp.brand,
         gp.model,
         gp.manufacturer,
         gp.manufacturer_sku,
         gp.gtin,
         gp.product_type,
         gp.track_stock,
         gp.is_active,
         gp.is_published,
         gp.show_on_website,
         gp.created_at,
         gp.updated_at
    from public.get_public_products(
      p_tenant_id := p_tenant_id,
      p_product_ids := (select array_agg(top.id order by top.place) from top),
      p_only_in_stock := false,
      p_sort_by := 'name',
      p_limit := 48,
      p_offset := 0
    ) gp
    join top on top.id = gp.id
   order by top.place;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_public_product_facets_v2(p_tenant_id uuid, p_category_ids uuid[] DEFAULT NULL::uuid[], p_search_term text DEFAULT NULL::text, p_product_type text DEFAULT NULL::text, p_only_in_stock boolean DEFAULT true, p_brand_ids uuid[] DEFAULT NULL::uuid[], p_min_price numeric DEFAULT NULL::numeric, p_max_price numeric DEFAULT NULL::numeric, p_spec_filters jsonb DEFAULT NULL::jsonb, p_include_out_of_stock boolean DEFAULT false, p_group_models boolean DEFAULT false)
 RETURNS TABLE(facet_key text, value_id text, value_label text, item_count bigint, range_min numeric, range_max numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  return query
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
      -- Worked out once: without it the planner copies the call into the
      -- filter below and it ran twice a page (R-132, 20261219045000).
      offset 0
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
    -- Kept with each product's search document (20261209203700).
    select *
    from public.spec_public_facet_values_stored_internal_v1(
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
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_public_products_faceted_v2(p_tenant_id uuid, p_category_ids uuid[] DEFAULT NULL::uuid[], p_search_term text DEFAULT NULL::text, p_product_type text DEFAULT NULL::text, p_only_in_stock boolean DEFAULT true, p_brand_ids uuid[] DEFAULT NULL::uuid[], p_min_price numeric DEFAULT NULL::numeric, p_max_price numeric DEFAULT NULL::numeric, p_spec_filters jsonb DEFAULT NULL::jsonb, p_sort_by text DEFAULT 'name'::text, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0, p_include_out_of_stock boolean DEFAULT false, p_group_models boolean DEFAULT false)
 RETURNS TABLE(id uuid, tenant_id uuid, name text, sku text, barcode text, price numeric, cost numeric, inventory_qty integer, stock_quantity integer, image_url text, image_url_optimized text, image_urls text[], description text, website_description text, category text, category_id uuid, category_name text, brand_id uuid, brand text, model text, manufacturer text, manufacturer_sku text, gtin text, product_type text, track_stock boolean, is_active boolean, is_published boolean, show_on_website boolean, created_at timestamp with time zone, updated_at timestamp with time zone, total_count bigint, model_id uuid, model_name text, model_summary jsonb)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  return query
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
  ), spec_scope as (
    -- Technical-spec filters narrow the universe to the products that carry
    -- every requested value. Null means «no spec filter».
    select case
      when p_spec_filters is null or jsonb_typeof(p_spec_filters) <> 'object'
        or not exists (select 1 from jsonb_each(p_spec_filters) e where jsonb_typeof(e.value) = 'array' and jsonb_array_length(e.value) > 0)
      then null::uuid[]
      else coalesce((select array_agg(m.product_id) from public.spec_public_facet_matches_internal_v1(p_tenant_id, p_spec_filters) m), '{}'::uuid[])
    end as ids
  ), category_scope as (
    -- Una categoría muestra primero lo suyo y después lo de sus
    -- subcategorías (20261214110000). Lo suyo es lo de la categoría pedida y
    -- lo de las subcategorías que el menú no muestra, que nadie puede abrir.
    -- Nulo cuando no aplica: sin categoría, con varias a la vez, en una
    -- búsqueda (va por relevancia) o con otro orden (precio, recientes).
    select array_agg(own.id) as own_ids
    from (
      with recursive asked as (
        select c.id, c.parent_id, c.show_on_website is false as hidden
        from public.product_categories c
        where c.tenant_id = p_tenant_id
          and c.id = any(coalesce(p_category_ids, '{}'::uuid[]))
      ), top as (
        select asked.id
        from asked
        where not exists (
          select 1 from asked parent where parent.id = asked.parent_id
        )
      ), own_tree as (
        select top.id from top where (select count(*) from top) = 1
        union
        select asked.id
        from own_tree
        join asked on asked.parent_id = own_tree.id and asked.hidden
      )
      select own_tree.id from own_tree
    ) own
    where coalesce(p_sort_by, 'name') = 'name'
      and nullif(btrim(coalesce(p_search_term, '')), '') is null
  ), listed_rows as materialized (
    select product.*
    from public.get_public_products(
      p_tenant_id := p_tenant_id,
      p_category_ids := p_category_ids,
      p_search_term := p_search_term,
      p_product_type := p_product_type,
      -- The canonical RPC applies the site's publication stock policy first.
      -- Request its rule-allowed universe here, then apply the visitor's
      -- optional availability facet to the reservation-aware quantities it
      -- returns. A visitor can narrow a rule, never widen it, except a search
      -- the store lets them widen to what is out of stock
      -- (p_include_out_of_stock; the rule decides in get_public_products).
      p_only_in_stock := not coalesce(p_include_out_of_stock, false),
      p_sort_by := p_sort_by,
      p_limit := 2147483647,
      p_offset := 0
    ) with ordinality as product
  ), on_order as materialized (
    -- Lo que se vende a pedido (Inventario › ficha › «Se vende a pedido»,
    -- product_on_order_terms activo) entra al listado aunque esté en cero,
    -- después de lo que hay (20261120140000). Sin productos a pedido no hay
    -- fila acá y la lectura de abajo no corre.
    select found.ids
    from (
      select public.catalog_on_order_product_ids_internal_v1(p_tenant_id) as ids
      -- Worked out once: without it the planner copies the call into the
      -- filter below and it ran twice a page (R-132, 20261219045000).
      offset 0
    ) found
    where cardinality(found.ids) > 0
  ), on_order_rows as (
    -- La misma lectura canónica, pedida por id: la ficha puntual no filtra
    -- por stock, y la regla única de venta online sigue decidiendo.
    select product.*
    from on_order
    cross join lateral public.get_public_products(
      p_tenant_id := p_tenant_id,
      p_category_ids := p_category_ids,
      p_product_ids := on_order.ids,
      p_search_term := p_search_term,
      p_product_type := p_product_type,
      p_only_in_stock := false,
      p_sort_by := p_sort_by,
      p_limit := 2147483647,
      p_offset := 0
    ) with ordinality as product
    where not exists (
      select 1 from listed_rows listed where listed.id = product.id
    )
  ), base_rows as (
    select listed.* from listed_rows listed
    union all
    select on_order_row.* from on_order_rows on_order_row
  ), available_rows as (
    select base.*
    from base_rows base
    where not coalesce(p_only_in_stock, true)
      or base.product_type = 'service'
      or not coalesce(base.track_stock, true)
      or coalesce(base.stock_quantity, base.inventory_qty, 0) > 0
  ), filtered as (
    select base.*
    from available_rows base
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
  ), ranked as (
    -- A search widened to what is out of stock lists what can be bought now
    -- first and what is out of stock after it, each by relevance, as the big
    -- stores do: «Incluir agotados» must not push the three tubes in stock
    -- below the 38 at zero (2026-10-24).
    select filtered.*,
      case
        when scope.own_ids is null
          or filtered.category_id = any(scope.own_ids)
          then 0
        else 1
      end as from_below,
      -- Lo que se compra ahora, después lo que llega a pedido y al final lo
      -- agotado de una búsqueda ampliada (20261120140000).
      case
        when filtered.product_type = 'service'
          or not coalesce(filtered.track_stock, true)
          or coalesce(filtered.stock_quantity, filtered.inventory_qty, 0) > 0
          then 0
        when exists (
          select 1 from on_order where filtered.id = any(on_order.ids)
        )
          then 1
        when coalesce(p_include_out_of_stock, false)
          then 2
        else 0
      end as out_last
    from filtered
    cross join category_scope scope
  ), grouped as (
    -- Con p_group_models, un modelo es una tarjeta: la representa la variante
    -- que mejor se vende en esta búsqueda (lo que hay antes que lo que llega,
    -- y después el orden de la búsqueda). Sin el parámetro, cada producto es
    -- su propio grupo y nada cambia (20261120230000).
    select ranked.*,
      member.model_id as variant_model_id,
      row_number() over (
        partition by case
          when coalesce(p_group_models, false) and member.model_id is not null
            then member.model_id
          else ranked.id
        end
        order by ranked.out_last, ranked.ordinality
      ) as model_rank
    from ranked
    left join public.product_model_members member
      on member.product_id = ranked.id
     and member.tenant_id = p_tenant_id
  ), kept as (
    select grouped.* from grouped where grouped.model_rank = 1
  ), page_contract as (
    select
      least(greatest(coalesce(p_limit, 20), 1), 100)::bigint as page_limit,
      greatest(coalesce(p_offset, 0), 0)::bigint as requested_offset,
      count(*)::bigint as total_count
    from kept
  ), page_window as (
    -- The row contract carries total_count, so a non-empty result can never
    -- disappear solely because limit is zero or the requested offset is stale.
    -- Clamp to at least one row and to the start of the final valid page.
    select
      contract.page_limit,
      contract.total_count,
      case
        when contract.total_count = 0 then 0::bigint
        else least(
          contract.requested_offset,
          (
            (contract.total_count - 1) / contract.page_limit
          ) * contract.page_limit
        )
      end as page_offset
    from page_contract contract
  ), paged as (
    select kept.*, page.total_count as filtered_total
    from kept
    cross join page_window page
    order by kept.from_below, kept.out_last, kept.ordinality
    limit (select page_limit from page_window)
    offset (select page_offset from page_window)
  ), summaries as (
    -- El resumen de cada modelo de la página, si de él se ven dos o más.
    -- Sin p_group_models no se lee nada y las tres columnas van en null.
    select s.*
    from public.product_model_summaries_internal_v1(
      p_tenant_id,
      case when coalesce(p_group_models, false) then (
        select coalesce(array_agg(distinct paged.variant_model_id), '{}'::uuid[])
          from paged
         where paged.variant_model_id is not null)
      else '{}'::uuid[] end
    ) s
    where s.variant_count > 1
  )
  select
    paged.id,
    paged.tenant_id,
    paged.name,
    paged.sku,
    paged.barcode,
    paged.price,
    paged.cost,
    paged.inventory_qty,
    paged.stock_quantity,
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
    paged.filtered_total,
    summary.model_id,
    summary.name,
    case when summary.model_id is not null then jsonb_build_object(
      'variants', summary.variant_count,
      'axes', summary.axes,
      'priceMin', summary.price_min,
      'priceMax', summary.price_max)
    end
  from paged
  left join summaries summary on summary.model_id = paged.variant_model_id
  order by paged.from_below, paged.out_last, paged.ordinality;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_public_search_facet_counts_v1(p_tenant_id uuid, p_search_term text, p_include_out_of_stock boolean DEFAULT false, p_group_models boolean DEFAULT false)
 RETURNS TABLE(facet_key text, value_id uuid, value_label text, value_image text, item_count bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  return query
  with listed as materialized (
    select found.id, found.category_id, found.brand_id
    from public.get_public_products(
      p_tenant_id := p_tenant_id,
      p_category_ids := null,
      p_search_term := p_search_term,
      p_product_type := 'product',
      p_only_in_stock := not coalesce(p_include_out_of_stock, false),
      p_sort_by := 'name',
      p_limit := 2147483647,
      p_offset := 0
    ) found
  ), on_order as materialized (
    -- What sells on order enters the listing at zero, after what there is
    -- (20261120140000). Without products on order there is no row here and
    -- the read below does not run.
    select found.ids
    from (
      select public.catalog_on_order_product_ids_internal_v1(p_tenant_id) as ids
      -- Worked out once: without it the planner copies the call into the
      -- filter below and it ran twice a page (R-132, 20261219045000).
      offset 0
    ) found
    where cardinality(found.ids) > 0
  ), universe as (
    select listed.id, listed.category_id, listed.brand_id from listed
    union all
    select found.id, found.category_id, found.brand_id
    from on_order
    cross join lateral public.get_public_products(
      p_tenant_id := p_tenant_id,
      p_category_ids := null,
      p_product_ids := on_order.ids,
      p_search_term := p_search_term,
      p_product_type := 'product',
      p_only_in_stock := false,
      p_sort_by := 'name',
      p_limit := 2147483647,
      p_offset := 0
    ) found
    where not exists (select 1 from listed where listed.id = found.id)
  ), counted as materialized (
    -- With p_group_models a model counts once (20261120230000).
    select found.category_id, found.brand_id,
      case
        when coalesce(p_group_models, false) then coalesce(member.model_id, found.id)
        else found.id
      end as group_key
    from universe found
    left join public.product_model_members member
      on member.product_id = found.id
     and member.tenant_id = p_tenant_id
  )
  select 'category'::text, found.category_id, null::text, null::text,
    count(distinct found.group_key)::bigint
  from counted found
  join public.product_categories category
    on category.id = found.category_id
   and category.tenant_id = p_tenant_id
   and category.is_active = true
  group by found.category_id
  union all
  select 'brand'::text, brand.id, btrim(brand.name), nullif(btrim(brand.logo_url), ''),
    count(distinct found.group_key)::bigint
  from counted found
  join public.product_brands brand
    on brand.id = found.brand_id
   and (brand.tenant_id is null or brand.tenant_id = p_tenant_id)
   and brand.is_active = true
  where nullif(btrim(brand.name), '') is not null
  group by brand.id, brand.name, brand.logo_url;
end;
$function$;

do $check$
declare
  v_different integer;
begin
  select count(*) into v_different
    from listing_before b
   where b.listing is distinct from (select md5(coalesce(string_agg(r::text, '|' order by r.ordinality), '')) from public.get_public_products_faceted_v2(p_tenant_id := b.tenant_id, p_category_ids := b.categories, p_search_term := b.term, p_limit := 24, p_group_models := true) with ordinality r)
      or b.facets is distinct from (select md5(coalesce(string_agg(r::text, '|' order by r::text), '')) from public.get_public_product_facets_v2(p_tenant_id := b.tenant_id, p_category_ids := b.categories, p_search_term := b.term, p_group_models := true) r);
  if v_different > 0 then
    raise exception 'R-132: % listings changed', v_different;
  end if;
end;
$check$;

commit;
