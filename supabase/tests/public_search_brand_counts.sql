begin;

select no_plan();

-- Las marcas de una búsqueda (20261204234000). El dueño, con «weinmann» en
-- el buscador de vinabike.cl: que encuentre la marca en sí y lleve a todos
-- sus productos. La caja ya contaba las categorías de lo encontrado; ahora
-- cuenta también de qué marca es, con su nombre y su logo.
--
-- Corre contra la forma de producción (scripts/db/test_production_shape.sh).

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Loaded with triggers off, as catalog_search_typing.sql: the documents are
-- built below by comparing everything.
set local session_replication_role = replica;

insert into public.tenants (id, shop_name, currency, timezone, is_active) values
  ('b4a00000-0000-4000-8000-000000000001', 'Taller marcas', 'CLP', 'America/Santiago', true),
  ('b4a00000-0000-4000-8000-000000000002', 'Otro taller marcas', 'CLP', 'America/Santiago', true);

insert into public.website_settings (tenant_id, key, value) values
  ('b4a00000-0000-4000-8000-000000000001', 'product_visibility_stock_policy', 'available_only')
on conflict (tenant_id, key) do update set value = excluded.value;

insert into public.product_categories
  (id, tenant_id, name, full_path, parent_id, level, is_active, show_on_website)
values
  ('b4a00000-0000-4000-8000-000000000201', 'b4a00000-0000-4000-8000-000000000001',
   'Llantas', 'Llantas', null, 0, true, true);

insert into public.product_brands (id, tenant_id, name, is_active, logo_url) values
  -- A global brand, as the store's are.
  ('b4a00000-0000-4000-8000-000000000301', null, 'Weinmann', true,
   'https://example.invalid/brands/weinmann.png'),
  -- This store's own, with no logo.
  ('b4a00000-0000-4000-8000-000000000302', 'b4a00000-0000-4000-8000-000000000001', 'Xcool', true, null),
  -- Another store's brand never shows here.
  ('b4a00000-0000-4000-8000-000000000303', 'b4a00000-0000-4000-8000-000000000002', 'Ajena', true, null),
  -- Nor one that is not active.
  ('b4a00000-0000-4000-8000-000000000304', null, 'Retirada', false, null);

insert into public.products (
  id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service,
  track_stock, inventory_qty, stock_quantity, is_active, is_published,
  show_on_website, website_price_mode, category_id, category_name, brand_id, brand
) values
  ('b4a00000-0000-4000-8000-000000000101', 'b4a00000-0000-4000-8000-000000000001',
   'Llanta Weinmann DP3000 700c 32 rayos', 'BR-101', 21990, 9000, 19, 'product',
   false, true, 2, 2, true, true, true, 'exact',
   'b4a00000-0000-4000-8000-000000000201', 'Llantas', 'b4a00000-0000-4000-8000-000000000301', 'Weinmann'),
  ('b4a00000-0000-4000-8000-000000000102', 'b4a00000-0000-4000-8000-000000000001',
   'Llanta Weinmann ZAC19 aro 26 32 rayos', 'BR-102', 25000, 10000, 19, 'product',
   false, true, 1, 1, true, true, true, 'exact',
   'b4a00000-0000-4000-8000-000000000201', 'Llantas', 'b4a00000-0000-4000-8000-000000000301', 'Weinmann'),
  -- Out of stock: counted only with «Incluir agotados».
  ('b4a00000-0000-4000-8000-000000000103', 'b4a00000-0000-4000-8000-000000000001',
   'Llanta Weinmann U28 aro 27.5 32 rayos', 'BR-103', 32000, 12000, 19, 'product',
   false, true, 0, 0, true, true, true, 'exact',
   'b4a00000-0000-4000-8000-000000000201', 'Llantas', 'b4a00000-0000-4000-8000-000000000301', 'Weinmann'),
  ('b4a00000-0000-4000-8000-000000000104', 'b4a00000-0000-4000-8000-000000000001',
   'Llanta Xcool aro 29 32 rayos', 'BR-104', 19990, 8000, 19, 'product',
   false, true, 3, 3, true, true, true, 'exact',
   'b4a00000-0000-4000-8000-000000000201', 'Llantas', 'b4a00000-0000-4000-8000-000000000302', 'Xcool'),
  ('b4a00000-0000-4000-8000-000000000105', 'b4a00000-0000-4000-8000-000000000001',
   'Llanta Ajena aro 29 36 rayos', 'BR-105', 19990, 8000, 19, 'product',
   false, true, 3, 3, true, true, true, 'exact',
   'b4a00000-0000-4000-8000-000000000201', 'Llantas', 'b4a00000-0000-4000-8000-000000000303', 'Ajena'),
  ('b4a00000-0000-4000-8000-000000000106', 'b4a00000-0000-4000-8000-000000000001',
   'Llanta Retirada aro 29 28 rayos', 'BR-106', 19990, 8000, 19, 'product',
   false, true, 3, 3, true, true, true, 'exact',
   'b4a00000-0000-4000-8000-000000000201', 'Llantas', 'b4a00000-0000-4000-8000-000000000304', 'Retirada');
set local session_replication_role = origin;

select ok(public.catalog_search_documents_reconcile_v1() > 0, 'the documents are built');

create function pg_temp.counts(p_term text, p_out boolean default false)
returns table (facet_key text, label text, image text, n bigint)
language sql
as $$
  select f.facet_key, f.value_label, f.value_image, f.item_count
  from public.get_public_search_facet_counts_v1(
    'b4a00000-0000-4000-8000-000000000001', p_term, p_out, true) f
$$;

select is(
  (select n from pg_temp.counts('weinmann') where facet_key = 'brand' and label = 'Weinmann'),
  2::bigint, '«weinmann» names its brand, with what there is in stock');
select is(
  (select image from pg_temp.counts('weinmann') where facet_key = 'brand' and label = 'Weinmann'),
  'https://example.invalid/brands/weinmann.png', 'and its logo from «Inventario › Marcas»');
select is(
  (select n from pg_temp.counts('weinmann', true) where facet_key = 'brand' and label = 'Weinmann'),
  3::bigint, 'with «Incluir agotados», the one out of stock too');
select is(
  (select array_agg(label || ' ' || n order by label) from pg_temp.counts('llanta') where facet_key = 'brand'),
  array['Weinmann 2', 'Xcool 1'],
  '«llanta» lists the brands of what it finds: neither another store''s nor an inactive one');
select is(
  (select n from pg_temp.counts('llanta') where facet_key = 'category'),
  5::bigint, 'the category counts every product the search lists');
select is(
  (select item_count from public.get_public_search_category_counts_v1(
     'b4a00000-0000-4000-8000-000000000001', 'llanta', false, true)
    where category_id = 'b4a00000-0000-4000-8000-000000000201'),
  5::bigint, 'and the old read answers the same, from the one owner');
select ok(
  has_function_privilege('anon', 'public.get_public_search_facet_counts_v1(uuid,text,boolean,boolean)', 'execute'),
  'the store reads it');

select * from finish();

rollback;
