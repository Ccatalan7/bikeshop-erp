-- The showcase sells on order what the cart sells on order, and nothing else.
--
-- 20261130230000 took a sold-out product as buyable when its «Se vende a
-- pedido» terms were active. The cart is stricter: it sells one that way only
-- while the supplier has it in a fresh read, above what is left to it
-- (`product_on_order_offer_internal_v1`, through
-- `get_public_sold_out_offers_v1`); otherwise the product is quoted. On
-- 2026-11-30, 17 of the 165 sold-out products with active terms were only
-- quoted (a Royal Baby Freestyle 7, RockShox forks, SRAM chains, Leatt
-- gloves), and the home would have promoted them with a price the cart does
-- not take. The offers of the sold-out ones cost ~10 ms (`explain analyze`,
-- production, the same day). The page cache already watches the tables the
-- rule reads (`product_on_order_terms`, `supplier_catalog_feeds`, its items
-- and the online orders).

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
$$;

comment on function public.get_public_showcase_products_v1(uuid, text, uuid[], integer) is
  'The storefront showcase: what can be bought on the site today (in stock, without stock control, or sold on order as the cart sells it now), with a photo, one card per model. p_order trending («Lo más visto») ranks by Chile''s views (90 days, recent first), card taps, adds to cart, shop sales and newness, with variety across categories; newest («Recién llegados») by when it was published, with the same variety. The single web rule is asked of the best candidates only (twice p_limit). p_category_ids keeps those categories and their children. At most 48.';

revoke all on function public.get_public_showcase_products_v1(uuid, text, uuid[], integer)
  from public;
grant execute on function public.get_public_showcase_products_v1(uuid, text, uuid[], integer)
  to anon, authenticated, service_role;
