-- Una categoría muestra primero lo suyo (2026-12-14).
--
-- El listado de una categoría mezclaba por nombre sus productos con los de sus
-- subcategorías. «Mazas» abría con 11 ejes de $1.800 a $19.990, porque «Eje»
-- va antes que «Maza» en el abecedario, y las mazas SRAM que el dueño pidió
-- promocionar quedaban en la segunda página: quien entraba por la categoría no
-- las veía. Lo mismo en «Motores» (primero cubetas y ejes) y «Piñones».
--
-- Desde hoy, en el orden de siempre, primero va lo de la categoría que se
-- abrió —lo que hay y después lo que llega con plazo— y después lo de sus
-- subcategorías, en ese mismo orden. Una subcategoría que el menú no muestra
-- («Mazas / Maza») cuenta como la categoría misma: nadie la puede abrir.
-- Una búsqueda sigue por relevancia, y por precio o recientes manda lo que el
-- cliente eligió. Qué se lista y cuántos son no cambia: sólo el orden.
--
-- Medido ese día: 9 categorías de la tienda mezclan lo propio con lo de abajo.
--
-- Mismo cuerpo que 20261120230000 más `category_scope` y `from_below`.

create or replace function public.get_public_products_faceted_v2(
  p_tenant_id uuid,
  p_category_ids uuid[] default null::uuid[],
  p_search_term text default null::text,
  p_product_type text default null::text,
  p_only_in_stock boolean default true,
  p_brand_ids uuid[] default null::uuid[],
  p_min_price numeric default null::numeric,
  p_max_price numeric default null::numeric,
  p_spec_filters jsonb default null::jsonb,
  p_sort_by text default 'name'::text,
  p_limit integer default 20,
  p_offset integer default 0,
  p_include_out_of_stock boolean default false,
  p_group_models boolean default false
)
returns table (
  id uuid, tenant_id uuid, name text, sku text, barcode text, price numeric,
  cost numeric, inventory_qty integer, stock_quantity integer, image_url text,
  image_url_optimized text, image_urls text[], description text,
  website_description text, category text, category_id uuid,
  category_name text, brand_id uuid, brand text, model text,
  manufacturer text, manufacturer_sku text, gtin text, product_type text,
  track_stock boolean, is_active boolean, is_published boolean,
  show_on_website boolean, created_at timestamp with time zone,
  updated_at timestamp with time zone, total_count bigint,
  model_id uuid, model_name text, model_summary jsonb
)
language sql
stable
security definer
set search_path to 'public'
as $function$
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
  order by paged.from_below, paged.out_last, paged.ordinality
$function$;
