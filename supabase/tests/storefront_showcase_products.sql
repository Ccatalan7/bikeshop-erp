begin;

select plan(16);

-- The showcase (20261130230000): what can be bought on the site, with a
-- photo, one card per model; «Lo más visto» ranked by Chile's views,
-- interest, sales and newness, with variety across categories, «Recién
-- llegados» newest first; a category keeps its children; another shop's
-- numbers never count. Sold out, only what the cart sells on order now
-- (20261130240000): «Se vende a pedido» that the supplier cannot sell today
-- is quoted, and never shows.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values
  ('c7e20000-0000-4000-8000-000000000001', 'Tienda de la vitrina',
   'vitrina@example.invalid', 'America/Santiago', true),
  ('c7e20000-0000-4000-8000-000000000002', 'Otra tienda',
   'otra@example.invalid', 'America/Santiago', true);

insert into public.product_categories
  (id, tenant_id, name, full_path, parent_id, is_active, show_on_website,
   sort_order)
values
  ('c7e20000-0000-4000-8000-000000000201',
   'c7e20000-0000-4000-8000-000000000001', 'Cascos', 'Cascos', null,
   true, true, 1),
  ('c7e20000-0000-4000-8000-000000000202',
   'c7e20000-0000-4000-8000-000000000001', 'Neumáticos', 'Neumáticos', null,
   true, true, 2),
  ('c7e20000-0000-4000-8000-000000000203',
   'c7e20000-0000-4000-8000-000000000001', 'Guantes', 'Guantes', null,
   true, true, 3),
  ('c7e20000-0000-4000-8000-000000000204',
   'c7e20000-0000-4000-8000-000000000001', 'Bicicletas', 'Bicicletas', null,
   true, true, 4),
  ('c7e20000-0000-4000-8000-000000000205',
   'c7e20000-0000-4000-8000-000000000001', 'Bicicletas para niños',
   'Bicicletas > Bicicletas para niños',
   'c7e20000-0000-4000-8000-000000000204', true, true, 5);

-- A: the most viewed. A2: as viewed as a third, but the second helmet.
-- B: sold, not viewed. C: new today. F: a kids' bike sold to order.
-- M1/M2: one glove in two sizes. D, E, G, H: viewed but not offered.
-- Q: a kids' bike «Se vende a pedido» whose supplier has too few today.
insert into public.products (
  id, tenant_id, name, sku, price, cost, product_type, is_service,
  purchase_treatment, track_stock, inventory_qty, stock_quantity, is_active,
  is_published, show_on_website, category_id, image_url, created_at, tax_rate
) values
  ('c7e20000-0000-4000-8000-000000000112',
   'c7e20000-0000-4000-8000-000000000001', 'Bici Q', 'BIC-Q', 179990, 110000,
   'product', false, 'inventory', true, 0, 0, true, true, true,
   'c7e20000-0000-4000-8000-000000000205', 'https://example.invalid/q.jpg',
   now() - interval '10 days', 0.19),
  ('c7e20000-0000-4000-8000-000000000101',
   'c7e20000-0000-4000-8000-000000000001', 'Casco A', 'CAS-1', 59990, 30000,
   'product', false, 'inventory', true, 3, 3, true, true, true,
   'c7e20000-0000-4000-8000-000000000201', 'https://example.invalid/a.jpg',
   now() - interval '200 days', 0.19),
  ('c7e20000-0000-4000-8000-000000000102',
   'c7e20000-0000-4000-8000-000000000001', 'Casco A2', 'CAS-2', 49990, 25000,
   'product', false, 'inventory', true, 2, 2, true, true, true,
   'c7e20000-0000-4000-8000-000000000201', 'https://example.invalid/a2.jpg',
   now() - interval '200 days', 0.19),
  ('c7e20000-0000-4000-8000-000000000103',
   'c7e20000-0000-4000-8000-000000000001', 'Neumático B', 'NEU-1', 29990,
   15000, 'product', false, 'inventory', true, 5, 5, true, true, true,
   'c7e20000-0000-4000-8000-000000000202', 'https://example.invalid/b.jpg',
   now() - interval '300 days', 0.19),
  ('c7e20000-0000-4000-8000-000000000104',
   'c7e20000-0000-4000-8000-000000000001', 'Neumático C', 'NEU-2', 31990,
   16000, 'product', false, 'inventory', true, 2, 2, true, true, true,
   'c7e20000-0000-4000-8000-000000000202', 'https://example.invalid/c.jpg',
   now(), 0.19),
  ('c7e20000-0000-4000-8000-000000000105',
   'c7e20000-0000-4000-8000-000000000001', 'Bici F', 'BIC-1', 189990, 120000,
   'product', false, 'inventory', true, 0, 0, true, true, true,
   'c7e20000-0000-4000-8000-000000000205', 'https://example.invalid/f.jpg',
   now() - interval '10 days', 0.19),
  ('c7e20000-0000-4000-8000-000000000106',
   'c7e20000-0000-4000-8000-000000000001', 'Guante M talla S', 'GUA-S', 19990,
   9000, 'product', false, 'inventory', true, 4, 4, true, true, true,
   'c7e20000-0000-4000-8000-000000000203', 'https://example.invalid/m1.jpg',
   now() - interval '120 days', 0.19),
  ('c7e20000-0000-4000-8000-000000000107',
   'c7e20000-0000-4000-8000-000000000001', 'Guante M talla M', 'GUA-M', 19990,
   9000, 'product', false, 'inventory', true, 4, 4, true, true, true,
   'c7e20000-0000-4000-8000-000000000203', 'https://example.invalid/m2.jpg',
   now() - interval '120 days', 0.19),
  ('c7e20000-0000-4000-8000-000000000108',
   'c7e20000-0000-4000-8000-000000000001', 'Sin foto D', 'SIN-1', 9990, 5000,
   'product', false, 'inventory', true, 9, 9, true, true, true,
   'c7e20000-0000-4000-8000-000000000201', null, now() - interval '50 days',
   0.19),
  ('c7e20000-0000-4000-8000-000000000109',
   'c7e20000-0000-4000-8000-000000000001', 'Agotado E', 'AGO-1', 9990, 5000,
   'product', false, 'inventory', true, 0, 0, true, true, true,
   'c7e20000-0000-4000-8000-000000000202', 'https://example.invalid/e.jpg',
   now() - interval '50 days', 0.19),
  ('c7e20000-0000-4000-8000-000000000110',
   'c7e20000-0000-4000-8000-000000000001', 'Oculto G', 'OCU-1', 9990, 5000,
   'product', false, 'inventory', true, 9, 9, true, true, false,
   'c7e20000-0000-4000-8000-000000000203', 'https://example.invalid/g.jpg',
   now() - interval '50 days', 0.19),
  ('c7e20000-0000-4000-8000-000000000111',
   'c7e20000-0000-4000-8000-000000000001', 'Servicio H', 'SER-1', 9990, 0,
   'service', true, 'expense', false, 0, 0, true, true, true,
   'c7e20000-0000-4000-8000-000000000203', 'https://example.invalid/h.jpg',
   now() - interval '50 days', 0.19),
  -- The other shop (a SKU is unique across shops; its numbers below name
  -- B's SKU, very viewed there).
  ('c7e20000-0000-4000-8000-000000000191',
   'c7e20000-0000-4000-8000-000000000002', 'Neumático vecino', 'NEU-9', 29990,
   15000, 'product', false, 'inventory', true, 5, 5, true, true, true, null,
   'https://example.invalid/v.jpg', now() - interval '300 days', 0.19);

insert into public.product_models (id, tenant_id, name, axes)
values ('c7e20000-0000-4000-8000-000000000301',
        'c7e20000-0000-4000-8000-000000000001', 'Guante M', '["Talla"]'::jsonb);

insert into public.product_model_members (product_id, tenant_id, model_id, options)
values
  ('c7e20000-0000-4000-8000-000000000106',
   'c7e20000-0000-4000-8000-000000000001',
   'c7e20000-0000-4000-8000-000000000301', '{"Talla": "S"}'::jsonb),
  ('c7e20000-0000-4000-8000-000000000107',
   'c7e20000-0000-4000-8000-000000000001',
   'c7e20000-0000-4000-8000-000000000301', '{"Talla": "M"}'::jsonb);

-- F's supplier has no catalog feed: sold on order up to a few per purchase.
-- Q's supplier has a fresh feed with 4, under the 5 left to it at this price.
update public.products
   set supplier_code = 'Q-1'
 where id = 'c7e20000-0000-4000-8000-000000000112';

insert into public.supplier_catalog_feeds
  (id, tenant_id, supplier_id, format, endpoint_template, enabled, last_ok_at)
values ('c7e20000-0000-4000-8000-000000000501',
        'c7e20000-0000-4000-8000-000000000001',
        'c7e20000-0000-4000-8000-000000000402', 'mkr_csv_v1',
        'https://example.invalid/feed/{token}', true, now());

insert into public.supplier_catalog_feed_items
  (tenant_id, feed_id, supplier_id, supplier_sku, stock, is_listed)
values ('c7e20000-0000-4000-8000-000000000001',
        'c7e20000-0000-4000-8000-000000000501',
        'c7e20000-0000-4000-8000-000000000402', 'Q-1', 4, true);

insert into public.product_on_order_terms
  (product_id, tenant_id, supplier_id, lead_days_min, lead_days_max, is_active)
values
  ('c7e20000-0000-4000-8000-000000000105',
   'c7e20000-0000-4000-8000-000000000001',
   'c7e20000-0000-4000-8000-000000000401', 3, 5, true),
  ('c7e20000-0000-4000-8000-000000000112',
   'c7e20000-0000-4000-8000-000000000001',
   'c7e20000-0000-4000-8000-000000000402', 3, 5, true);

insert into public.catalog_product_popularity (tenant_id, product_id, tickets)
values ('c7e20000-0000-4000-8000-000000000001',
        'c7e20000-0000-4000-8000-000000000103', 5);

-- Views today in Chile (the product page's item_id is its SKU, or its id).
-- A 20 → 3.04; F 8 by id → 2.20 + new 0.62; M 4 + 6 → 2.40; A2 12 → 2.56
-- × 0.6; C new → 1.00; B 5 tickets → 0.72.
insert into public.web_presence_items_daily
  (tenant_id, day, scope, item_id, items_viewed)
values
  ('c7e20000-0000-4000-8000-000000000001', current_date, 'chile', 'CAS-1', 20),
  ('c7e20000-0000-4000-8000-000000000001', current_date, 'chile', 'CAS-2', 12),
  ('c7e20000-0000-4000-8000-000000000001', current_date, 'chile',
   'c7e20000-0000-4000-8000-000000000105', 8),
  ('c7e20000-0000-4000-8000-000000000001', current_date, 'chile', 'GUA-S', 4),
  ('c7e20000-0000-4000-8000-000000000001', current_date, 'chile', 'GUA-M', 6),
  ('c7e20000-0000-4000-8000-000000000001', current_date, 'chile', 'SIN-1', 50),
  ('c7e20000-0000-4000-8000-000000000001', current_date, 'chile', 'AGO-1', 40),
  ('c7e20000-0000-4000-8000-000000000001', current_date, 'chile', 'OCU-1', 30),
  ('c7e20000-0000-4000-8000-000000000001', current_date, 'chile', 'SER-1', 30),
  ('c7e20000-0000-4000-8000-000000000001', current_date, 'chile', 'BIC-Q', 60),
  -- Outside Chile (bots, the owner abroad) and older than 90 days: nothing.
  ('c7e20000-0000-4000-8000-000000000001', current_date, 'sitio', 'NEU-2', 900),
  ('c7e20000-0000-4000-8000-000000000001', current_date - 120, 'chile',
   'NEU-1', 900),
  ('c7e20000-0000-4000-8000-000000000002', current_date, 'chile', 'NEU-1', 1000);

set local session_replication_role = origin;
set local role anon;

select results_eq(
  $$select name from public.get_public_showcase_products_v1(
      'c7e20000-0000-4000-8000-000000000001'::uuid, 'trending', null, 16)$$,
  $$values ('Casco A'::text), ('Bici F'), ('Guante M talla M'), ('Casco A2'),
           ('Neumático C'), ('Neumático B')$$,
  'ranks views, the new bike sold to order, the model, the second helmet after the others, the new and the sold'
);

select is(
  (select count(*)::integer from public.get_public_showcase_products_v1(
     'c7e20000-0000-4000-8000-000000000001'::uuid, 'trending', null, 16)
   where name in ('Sin foto D', 'Agotado E', 'Oculto G', 'Servicio H')),
  0,
  'a product without photo, sold out, hidden or a service never shows, however viewed'
);

select is(
  (select count(*)::integer from public.get_public_showcase_products_v1(
     'c7e20000-0000-4000-8000-000000000001'::uuid, 'trending', null, 16)
   where name like 'Guante M%'),
  1,
  'one card per model, the size people look at most'
);

select ok(
  exists (select 1 from public.get_public_showcase_products_v1(
            'c7e20000-0000-4000-8000-000000000001'::uuid, 'trending', null, 16)
          where name = 'Bici F' and stock_quantity = 0),
  'a bike sold to order shows without stock'
);

select results_eq(
  $$select name from public.get_public_showcase_products_v1(
      'c7e20000-0000-4000-8000-000000000001'::uuid,
      'trending', array['c7e20000-0000-4000-8000-000000000204'::uuid], 16)$$,
  $$values ('Bici F'::text)$$,
  'a category brings its children: «Bicicletas» shows the kids'' bike'
);

select is(
  (select count(*)::integer from public.get_public_showcase_products_v1(
     'c7e20000-0000-4000-8000-000000000001'::uuid, 'trending', null, 16)
   where name = 'Bici Q'),
  0,
  'a bike «Se vende a pedido» the supplier cannot sell today is only quoted: it never shows, however viewed'
);

select results_eq(
  $$select name from public.get_public_showcase_products_v1(
      'c7e20000-0000-4000-8000-000000000001'::uuid,
      'trending', array['c7e20000-0000-4000-8000-000000000202'::uuid], 16)$$,
  $$values ('Neumático C'::text), ('Neumático B')$$,
  'within one category, the new tire before the one sold long ago'
);

select is(
  (select count(*)::integer from public.get_public_showcase_products_v1(
     'c7e20000-0000-4000-8000-000000000001'::uuid, 'trending', null, 2)),
  2,
  'the limit is kept'
);

select is(
  (select count(*)::integer from public.get_public_showcase_products_v1(
     'c7e20000-0000-4000-8000-000000000001'::uuid, 'trending', null, 500)),
  6,
  'a large limit returns what there is (at most 48)'
);

select is(
  (select count(*)::integer from public.get_public_showcase_products_v1(
     'c7e20000-0000-4000-8000-000000000002'::uuid, 'trending', null, 16)
   where tenant_id <> 'c7e20000-0000-4000-8000-000000000002'::uuid),
  0,
  'the other shop only gets its own products'
);

select is(
  (select count(*)::integer from public.get_public_showcase_products_v1(
     'c7e20000-0000-4000-8000-000000000001'::uuid, 'trending', null, 16)
   where tenant_id <> 'c7e20000-0000-4000-8000-000000000001'::uuid),
  0,
  'this shop never gets another shop''s products'
);

select results_eq(
  $$select name from public.get_public_showcase_products_v1(
      'c7e20000-0000-4000-8000-000000000001'::uuid, 'newest', null, 3)$$,
  $$values ('Neumático C'::text), ('Bici F'), ('Guante M talla M')$$,
  '«Recién llegados» puts the newest first, one card per model'
);

reset role;

select ok(
  has_function_privilege('anon',
    'public.get_public_showcase_products_v1(uuid, text, uuid[], integer)', 'EXECUTE'),
  'the store''s public key can read the showcase'
);

select ok(
  not has_table_privilege('anon', 'public.web_presence_items_daily', 'SELECT'),
  'the public key cannot read the per-product numbers'
);

select ok(
  (select p.prosecdef and p.provolatile = 's'
     from pg_proc p
    where p.oid = 'public.get_public_showcase_products_v1(uuid, text, uuid[], integer)'::regprocedure),
  'the showcase is a stable definer read'
);

select ok(
  'web_presence_items_daily' = any(private.public_storefront_watched_tables_v1()),
  'the store server''s stamp watches the per-product numbers'
);

select * from finish();
rollback;
