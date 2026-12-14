begin;

select plan(9);

-- Una categoría muestra primero lo suyo y después lo de sus subcategorías
-- (20261214110000). «Mazas» abría con los ejes porque «Eje» va antes que
-- «Maza», y las mazas que llegan con plazo quedaban en la segunda página.
-- Todo es sintético y se deshace al final.
--
-- Corre contra la forma de producción (scripts/db/test_production_shape.sh).

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('a6140000-0000-4000-8000-000000000001', 'Tienda de mazas',
   'mazas@example.invalid', 'America/Santiago', true);
insert into public.suppliers (id, tenant_id, name, rut) values
  ('a6140000-0000-4000-8000-000000000301', 'a6140000-0000-4000-8000-000000000001',
   'Distribuidor a pedido', '76.614.301-6');
insert into public.website_settings (tenant_id, key, value) values
  ('a6140000-0000-4000-8000-000000000001', 'product_visibility_stock_policy', 'available_only');

insert into public.product_categories
  (id, tenant_id, name, full_path, parent_id, level, is_active, show_on_website)
values
  ('a6140000-0000-4000-8000-000000000200', 'a6140000-0000-4000-8000-000000000001',
   'Ruedas', 'Ruedas', null, 0, true, true),
  ('a6140000-0000-4000-8000-000000000201', 'a6140000-0000-4000-8000-000000000001',
   'Mazas', 'Ruedas / Mazas', 'a6140000-0000-4000-8000-000000000200', 1, true, true),
  -- El menú no la muestra: sus productos se ven en «Mazas».
  ('a6140000-0000-4000-8000-000000000202', 'a6140000-0000-4000-8000-000000000001',
   'Maza', 'Ruedas / Mazas / Maza', 'a6140000-0000-4000-8000-000000000201', 2, true, false),
  ('a6140000-0000-4000-8000-000000000203', 'a6140000-0000-4000-8000-000000000001',
   'Ejes', 'Ruedas / Mazas / Ejes', 'a6140000-0000-4000-8000-000000000201', 2, true, true),
  -- Tampoco la muestra, pero está bajo «Ejes»: es de «Ejes», no de «Mazas».
  ('a6140000-0000-4000-8000-000000000204', 'a6140000-0000-4000-8000-000000000001',
   'Conos', 'Ruedas / Mazas / Ejes / Conos', 'a6140000-0000-4000-8000-000000000203', 3, true, false);

insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  purchase_treatment, track_stock, inventory_qty, stock_quantity, is_active,
  is_published, show_on_website, website_price_mode, category_id, category_name
)
select ('a6140000-0000-4000-8000-0000000001' || lpad(x.n::text, 2, '0'))::uuid,
       'a6140000-0000-4000-8000-000000000001', x.name, 'A614-' || x.n, x.price, 1000, 19, 'product',
       false, 'inventory', true, x.stock, x.stock, true, true, true, 'exact',
       ('a6140000-0000-4000-8000-000000000' || x.category)::uuid, x.category_name
  from (values
    (1, 'Cono suelto', 3000, 5, '204', 'Conos'),
    (2, 'Eje trasero', 2000, 5, '203', 'Ejes'),
    (3, 'Eje con plazo', 4000, 0, '203', 'Ejes'),
    (4, 'Maza trasera', 30000, 2, '202', 'Maza'),
    (5, 'Maza delantera', 20000, 2, '201', 'Mazas'),
    (6, 'Maza Boost con plazo', 80000, 0, '201', 'Mazas'),
    (7, 'Aro armado', 50000, 1, '200', 'Ruedas')
  ) as x(n, name, price, stock, category, category_name);

insert into public.product_on_order_terms (product_id, tenant_id, supplier_id, lead_days_min, lead_days_max, is_active)
values
  ('a6140000-0000-4000-8000-000000000103', 'a6140000-0000-4000-8000-000000000001',
   'a6140000-0000-4000-8000-000000000301', 3, 5, true),
  ('a6140000-0000-4000-8000-000000000106', 'a6140000-0000-4000-8000-000000000001',
   'a6140000-0000-4000-8000-000000000301', 3, 5, true);

set local session_replication_role = origin;

-- Los nombres en el orden en que salen, como los pide la tienda.
create function pg_temp.listed(
  p_categories text[], p_sort text default 'name', p_search text default null,
  p_limit integer default 20, p_offset integer default 0
) returns text
language sql stable as $$
  select string_agg(listing.name, ' · ' order by listing.position)
    from public.get_public_products_faceted_v2(
           p_tenant_id := 'a6140000-0000-4000-8000-000000000001',
           p_category_ids := (
             select array_agg(('a6140000-0000-4000-8000-000000000' || c.code)::uuid)
               from unnest(p_categories) as c(code)
           ),
           p_search_term := p_search,
           p_product_type := 'product',
           p_only_in_stock := false,
           p_sort_by := p_sort,
           p_limit := p_limit,
           p_offset := p_offset,
           p_group_models := true
         ) with ordinality as listing(
           id, tenant_id, name, sku, barcode, price, cost, inventory_qty, stock_quantity,
           image_url, image_url_optimized, image_urls, description, website_description,
           category, category_id, category_name, brand_id, brand, model, manufacturer,
           manufacturer_sku, gtin, product_type, track_stock, is_active, is_published,
           show_on_website, created_at, updated_at, total_count, model_id, model_name,
           model_summary, position)
$$;

select is(
  pg_temp.listed(array['201', '202', '203', '204']),
  'Maza delantera · Maza trasera · Maza Boost con plazo · Cono suelto · Eje trasero · Eje con plazo',
  'la categoría muestra primero sus mazas, también las que llegan con plazo, y después los ejes'
);
select is(
  pg_temp.listed(array['204', '203', '202', '201']),
  'Maza delantera · Maza trasera · Maza Boost con plazo · Cono suelto · Eje trasero · Eje con plazo',
  'el orden en que la tienda manda las categorías no importa'
);
select is(
  pg_temp.listed(array['201', '202', '203', '204'], p_limit := 2, p_offset := 2),
  'Maza Boost con plazo · Cono suelto',
  'la segunda página sigue donde terminó la primera'
);
select is(
  pg_temp.listed(array['203', '204']),
  'Cono suelto · Eje trasero · Eje con plazo',
  'en «Ejes», los conos que el menú no muestra cuentan como suyos'
);
select is(
  pg_temp.listed(array['200', '201', '202', '203', '204']),
  'Aro armado · Cono suelto · Eje trasero · Maza delantera · Maza trasera · Eje con plazo · Maza Boost con plazo',
  'en «Ruedas», lo suyo y después todo lo de abajo por nombre, con lo que hay primero'
);
select is(
  pg_temp.listed(array['201', '202', '203', '204'], 'price_asc'),
  'Eje trasero · Cono suelto · Maza delantera · Maza trasera · Eje con plazo · Maza Boost con plazo',
  'por precio manda el precio'
);
select is(
  pg_temp.listed(array['202', '203']),
  'Eje trasero · Maza trasera · Eje con plazo',
  'con dos categorías a la vez no hay una dueña: por nombre'
);
select is(
  pg_temp.listed(null),
  'Aro armado · Cono suelto · Eje trasero · Maza delantera · Maza trasera · Eje con plazo · Maza Boost con plazo',
  'todo el catálogo sigue por nombre'
);
select is(
  (select max(total_count) from public.get_public_products_faceted_v2(
     p_tenant_id := 'a6140000-0000-4000-8000-000000000001',
     p_category_ids := array['a6140000-0000-4000-8000-000000000201', 'a6140000-0000-4000-8000-000000000202',
                             'a6140000-0000-4000-8000-000000000203', 'a6140000-0000-4000-8000-000000000204']::uuid[],
     p_only_in_stock := false)),
  6::bigint, 'y son los mismos seis productos'
);

select * from finish();
rollback;
