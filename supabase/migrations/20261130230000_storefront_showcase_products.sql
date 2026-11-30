-- La vitrina «Lo más visto» del inicio de vinabike.cl (dueño, 2026-11-30).
--
-- «Está súper estático, siempre tiene exactamente los mismos productos y no se
-- mueve nada… que promocionen los productos que más ve la gente, los más
-- nuevos, un ponderado de eso». El bloque de productos del inicio mostraba la
-- lista fija de `featured_products`: los mismos seis desde que alguien los
-- eligió.
--
-- Dos piezas:
--
--   * `web_presence_items_daily`: cada producto por día según Google
--     Analytics: cuántas veces se vio su página, se tocó su tarjeta en una
--     lista, se agregó al carrito y se compró. La llena `web-presence-collect`
--     una vez al día, como el tráfico. El producto es el `item_id` que manda la
--     tienda: su SKU, o su id cuando no tiene.
--
--   * `get_public_showcase_products_v1`: la vitrina. Los productos que hoy se
--     pueden comprar en el sitio, con foto, una tarjeta por modelo, en uno de
--     dos órdenes. «Lo más visto» (`trending`) es un ponderado:
--       - lo visto en Chile en 90 días, lo reciente pesa más (vida media de un
--         mes): ln(1 + vistas);
--       - el interés: tocar la tarjeta en una lista (×0,5) y agregar al
--         carrito (×1,4);
--       - lo que se vende en el local (boletas pagadas de 12 meses,
--         `catalog_product_popularity`) pesa poco (×0,4): son repuestos que se
--         compran por necesidad, no lo que se quiere mirar;
--       - lo nuevo: 1 al crearse, la mitad a las dos semanas;
--     con variedad: el segundo de una misma categoría vale 0,6 de lo suyo, el
--     tercero 0,36… «Recién llegados» (`newest`) es lo último publicado, con
--     la misma variedad: seis horquillas que llegaron el mismo día no llenan
--     la fila. La lectura de siempre por fecha (`get_public_products`) traía
--     servicios sin foto («Mantención Full») y un candado por cada color.
--     Las tallas y colores de un modelo suman juntos y salen en una tarjeta.
--     Con `p_category_ids` se queda en esas categorías y sus hijas
--     («Bicicletas» trae las de niño).
--
-- Se puede comprar = como en `get_public_related_v2`: activo, publicado,
-- visible en el sitio, no servicio, con precio, y en stock, sin control de
-- stock o con venta a pedido; y la regla única del sitio
-- (`catalog_product_web_block_v1`: IVA, costo, categoría visible…), aplicada
-- al elegir y no después, para que la fila no quede corta. Por eso las filas
-- se leen con `p_only_in_stock := false`: lo agotado sin pedido nunca llega
-- a la lista.
--
-- La tienda pide más de los que muestra y los baraja en el navegador en cada
-- visita, con más chance para los primeros: la página que guarda el servidor
-- es la misma para todos y aun así cada visita ve otros productos adelante.
--
-- La huella de la tienda (`20261128083000`) vigila ahora también
-- `web_presence_items_daily`: el orden cambia una vez al día.

create table if not exists public.web_presence_items_daily (
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  day date not null,
  scope text not null check (scope in ('sitio', 'chile')),
  item_id text not null check (char_length(item_id) between 1 and 200),
  items_viewed integer not null default 0,
  items_clicked_in_list integer not null default 0,
  items_added_to_cart integer not null default 0,
  items_purchased integer not null default 0,
  primary key (tenant_id, scope, day, item_id)
);

comment on table public.web_presence_items_daily is
  'Google Analytics per product and day (item_id = the SKU the store sends, or the product id without one): views of its page, taps on its card in a list, adds to cart and purchases. Filled daily by web-presence-collect; read by get_public_showcase_products_v1.';

alter table public.web_presence_items_daily enable row level security;
revoke all on public.web_presence_items_daily from public, anon, authenticated;
grant select on public.web_presence_items_daily to authenticated;
drop policy if exists web_presence_items_daily_tenant_read
  on public.web_presence_items_daily;
create policy web_presence_items_daily_tenant_read
  on public.web_presence_items_daily
  for select to authenticated
  using (tenant_id = (select public.user_tenant_id()));

create or replace function public.get_public_showcase_products_v1(
  p_tenant_id uuid,
  p_order text default 'trending',
  p_category_ids uuid[] default null,
  p_limit integer default 16
)
returns table(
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
  updated_at timestamp with time zone
)
language sql
stable
security definer
set search_path to 'public'
as $$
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
      left join public.product_on_order_terms terms
        on terms.tenant_id = p.tenant_id
       and terms.product_id = p.id
     cross join (select public.catalog_web_policy_v1(p_tenant_id) as policy) web
     where p.tenant_id = p_tenant_id
       and public.catalog_product_web_block_v1(p, web.policy) is null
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
            or coalesce(terms.is_active, false))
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
  top as (
    select r.id,
           row_number() over (order by r.weight desc, r.created_at desc, r.id) as place
      from ranked r
     order by r.weight desc, r.created_at desc, r.id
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
$$;

comment on function public.get_public_showcase_products_v1(uuid, text, uuid[], integer) is
  'The storefront showcase: what can be bought on the site today, with a photo, one card per model. p_order trending («Lo más visto») ranks by Chile''s views (90 days, recent first), card taps, adds to cart, shop sales and newness, with variety across categories; newest («Recién llegados») by when it was published. p_category_ids keeps those categories and their children. At most 48.';

revoke all on function public.get_public_showcase_products_v1(uuid, text, uuid[], integer)
  from public;
grant execute on function public.get_public_showcase_products_v1(uuid, text, uuid[], integer)
  to anon, authenticated, service_role;

-- The store server's stamp watches the new table: the order moves once a day.
create or replace function private.public_storefront_watched_tables_v1()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array[
    -- Catalog: products, their groups, prices and stock.
    'products',
    'product_brands',
    'product_categories',
    'categories',
    'product_models',
    'product_model_members',
    'product_set_components',
    'product_url_aliases',
    'featured_products',
    'public_image_thumbnails',
    -- Technical sheets and the filters built from them.
    'spec_facts',
    'spec_fact_values',
    'spec_definitions',
    'spec_definition_values',
    'spec_templates',
    'spec_template_fields',
    'product_spec_references',
    'category_tech_mappings',
    -- What goes with a product and how the catalog is searched.
    'catalog_part_affinity',
    'catalog_product_popularity',
    'catalog_search_documents',
    'catalog_search_terms',
    'catalog_search_words',
    -- What people look at: the order of «Lo más visto».
    'web_presence_items_daily',
    -- Sold out: on order, with the supplier's own availability.
    'product_on_order_terms',
    'supplier_catalog_feeds',
    'supplier_catalog_feed_items',
    'customer_quote_sold_out_brands',
    'customer_quote_purchase_orders',
    'purchase_invoices',
    -- Stock an online order holds.
    'online_orders',
    'online_order_items',
    'online_order_inventory_reservations',
    'orders',
    'bikes',
    -- Shipping tiers named on every page.
    'online_shipping_zones',
    'online_shipping_rate_tiers',
    'online_shipping_bike_categories',
    -- The shop and its site.
    'tenants',
    'website_blocks',
    'website_pages',
    'website_settings',
    'website_navigation'
  ]::text[];
$$;

revoke all on function private.public_storefront_watched_tables_v1()
  from public, anon, authenticated, service_role;
