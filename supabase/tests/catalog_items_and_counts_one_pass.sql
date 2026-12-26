begin;

select no_plan();

-- «Catálogo de la tienda» lee la lista y las categorías de una sola pasada
-- (R-39, 20261209214300). El 2026-12-09 cada una tardaba 2,16 s en
-- producción y el conteo volvía a calcular la lista entera; casi todo era la
-- marca sugerida desde el nombre, corrida hasta cuatro veces por producto y
-- normalizando el nombre otra vez para cada marca.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('c39a0000-0000-4000-8000-000000000001', 'Tienda de una pasada',
   'pasada@example.invalid', 'America/Santiago', true),
  ('c39a0000-0000-4000-8000-000000000002', 'Otra tienda',
   'otra-pasada@example.invalid', 'America/Santiago', true),
  ('c39a0000-0000-4000-8000-000000000003', 'Tienda vacía',
   'vacia-pasada@example.invalid', 'America/Santiago', true);

insert into public.product_brands (id, tenant_id, name, is_active) values
  ('c39a0000-0000-4000-8000-000000000301', null, 'Pasadatech', true),
  ('c39a0000-0000-4000-8000-000000000302', null, 'Unavez Gear', true)
on conflict (name) do nothing;

-- Componentes > Transmisión > Cadenas, y Kits suelto; una categoría en cada
-- una de las otras tiendas.
insert into public.product_categories
  (id, tenant_id, name, full_path, parent_id, level, is_active, show_on_website)
values
  ('c39a0000-0000-4000-8000-000000000201', 'c39a0000-0000-4000-8000-000000000001',
   'Componentes', 'Componentes', null, 0, true, true),
  ('c39a0000-0000-4000-8000-000000000202', 'c39a0000-0000-4000-8000-000000000001',
   'Transmisión', 'Componentes / Transmisión',
   'c39a0000-0000-4000-8000-000000000201', 1, true, true),
  ('c39a0000-0000-4000-8000-000000000203', 'c39a0000-0000-4000-8000-000000000001',
   'Cadenas', 'Componentes / Transmisión / Cadenas',
   'c39a0000-0000-4000-8000-000000000202', 2, true, false),
  ('c39a0000-0000-4000-8000-000000000204', 'c39a0000-0000-4000-8000-000000000001',
   'Kits', 'Kits', null, 0, true, true),
  ('c39a0000-0000-4000-8000-000000000205', 'c39a0000-0000-4000-8000-000000000002',
   'Ajena', 'Ajena', null, 0, true, true),
  ('c39a0000-0000-4000-8000-000000000206', 'c39a0000-0000-4000-8000-000000000003',
   'Vacía', 'Vacía', null, 0, true, true);

insert into public.products (
  id, tenant_id, category_id, name, website_name, sku, price, cost, tax_rate,
  product_type, is_service, purchase_treatment, track_stock, inventory_qty,
  stock_quantity, is_active, is_published, show_on_website, is_set,
  brand_id, brand, image_url
) values
  -- A la venta, y su nombre dice la marca.
  ('c39a0000-0000-4000-8000-000000000101', 'c39a0000-0000-4000-8000-000000000001',
   'c39a0000-0000-4000-8000-000000000203', 'CADENA 12V', 'Cadena Pasadatech 12v',
   'C39A-101', 15000, 5000, 19, 'product', false, 'inventory', true, 3, 3,
   true, true, true, false, null, null, 'https://example.invalid/101.jpg'),
  -- Agotada; «para» no es la marca.
  ('c39a0000-0000-4000-8000-000000000102', 'c39a0000-0000-4000-8000-000000000001',
   'c39a0000-0000-4000-8000-000000000203', 'CADENA 11V', 'Cadena para Pasadatech 11v',
   'C39A-102', 12000, 4000, 19, 'product', false, 'inventory', true, 0, 0,
   true, true, true, false, null, null, 'https://example.invalid/102.jpg'),
  -- Sin IVA: falta.
  ('c39a0000-0000-4000-8000-000000000103', 'c39a0000-0000-4000-8000-000000000001',
   'c39a0000-0000-4000-8000-000000000202', 'CASSETTE', 'Cassette 11v',
   'C39A-103', 40000, 20000, null, 'product', false, 'inventory', true, 2, 2,
   true, true, true, false, null, null, 'https://example.invalid/103.jpg'),
  -- Fuera de la web.
  ('c39a0000-0000-4000-8000-000000000104', 'c39a0000-0000-4000-8000-000000000001',
   'c39a0000-0000-4000-8000-000000000201', 'BOMBIN', 'Bombín',
   'C39A-104', 9000, 3000, 19, 'product', false, 'inventory', true, 2, 2,
   true, false, false, false, null, null, 'https://example.invalid/104.jpg'),
  -- Del taller.
  ('c39a0000-0000-4000-8000-000000000105', 'c39a0000-0000-4000-8000-000000000001',
   'c39a0000-0000-4000-8000-000000000201', 'GRASA', 'Grasa',
   'C39A-105', 5000, 2000, 19, 'product', false, 'workshop_consumable', true, 4, 4,
   true, false, false, false, null, null, null),
  -- Un kit a la venta, con la marca de dos palabras en el nombre.
  ('c39a0000-0000-4000-8000-000000000106', 'c39a0000-0000-4000-8000-000000000001',
   'c39a0000-0000-4000-8000-000000000204', 'KIT', 'Kit Unavez Gear transmisión',
   'C39A-106', 60000, 20000, 19, 'product', false, 'inventory', true, 0, 0,
   true, true, true, true, null, null, 'https://example.invalid/106.jpg'),
  -- Sus componentes, fuera de la web; usan las dos marcas.
  ('c39a0000-0000-4000-8000-000000000107', 'c39a0000-0000-4000-8000-000000000001',
   'c39a0000-0000-4000-8000-000000000202', 'PINON', 'Piñón Pasadatech',
   'C39A-107', 10000, 4000, 19, 'product', false, 'inventory', true, 2, 2,
   true, false, false, false, 'c39a0000-0000-4000-8000-000000000301', 'Pasadatech',
   'https://example.invalid/107.jpg'),
  ('c39a0000-0000-4000-8000-000000000108', 'c39a0000-0000-4000-8000-000000000001',
   'c39a0000-0000-4000-8000-000000000202', 'PLATO', 'Plato Unavez Gear',
   'C39A-108', 10000, 4000, 19, 'product', false, 'inventory', true, 2, 2,
   true, false, false, false, 'c39a0000-0000-4000-8000-000000000302', 'Unavez Gear',
   'https://example.invalid/108.jpg'),
  -- Un servicio: no cuenta en las categorías.
  ('c39a0000-0000-4000-8000-000000000109', 'c39a0000-0000-4000-8000-000000000001',
   null, 'MANTENCION', 'Mantención', 'C39A-109', 20000, 0, 19, 'service', true,
   'inventory', false, 0, 0, true, true, true, false, null, null, null),
  -- Dos marcas en el nombre: ninguna.
  ('c39a0000-0000-4000-8000-000000000110', 'c39a0000-0000-4000-8000-000000000001',
   'c39a0000-0000-4000-8000-000000000203', 'CADENA DOBLE', 'Cadena Unavez Gear y Pasadatech',
   'C39A-110', 15000, 5000, 19, 'product', false, 'inventory', true, 1, 1,
   true, true, true, false, null, null, 'https://example.invalid/110.jpg'),
  -- Sin categoría: está en la lista y no en las categorías.
  ('c39a0000-0000-4000-8000-000000000112', 'c39a0000-0000-4000-8000-000000000001',
   null, 'LUZ', 'Luz trasera', 'C39A-112', 8000, 3000, 19, 'product', false,
   'inventory', true, 1, 1, true, true, true, false, null, null,
   'https://example.invalid/112.jpg'),
  -- La otra tienda.
  ('c39a0000-0000-4000-8000-000000000121', 'c39a0000-0000-4000-8000-000000000002',
   'c39a0000-0000-4000-8000-000000000205', 'AJENO', 'Producto ajeno',
   'C39A-121', 8000, 3000, 19, 'product', false, 'inventory', true, 1, 1,
   true, true, true, false, null, null, 'https://example.invalid/121.jpg');

insert into public.product_set_components (
  tenant_id, set_product_id, component_product_id, component_label,
  component_position, quantity_in_set
) values
  ('c39a0000-0000-4000-8000-000000000001', 'c39a0000-0000-4000-8000-000000000106',
   'c39a0000-0000-4000-8000-000000000107', 'Piñón', 1, 1),
  ('c39a0000-0000-4000-8000-000000000001', 'c39a0000-0000-4000-8000-000000000106',
   'c39a0000-0000-4000-8000-000000000108', 'Plato', 2, 1);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('c39a0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'pasada-admin@example.invalid', '', now(), '{}'::jsonb,
   jsonb_build_object('tenant_id', 'c39a0000-0000-4000-8000-000000000001'), now(), now()),
  ('c39a0000-0000-4000-8000-000000000092', 'authenticated', 'authenticated',
   'otra-pasada-admin@example.invalid', '', now(), '{}'::jsonb,
   jsonb_build_object('tenant_id', 'c39a0000-0000-4000-8000-000000000002'), now(), now()),
  ('c39a0000-0000-4000-8000-000000000093', 'authenticated', 'authenticated',
   'vacia-pasada-admin@example.invalid', '', now(), '{}'::jsonb,
   jsonb_build_object('tenant_id', 'c39a0000-0000-4000-8000-000000000003'), now(), now());

insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c39a0000-0000-4000-8000-000000000091', 'c39a0000-0000-4000-8000-000000000001',
   'admin', '{}'::jsonb, true),
  ('c39a0000-0000-4000-8000-000000000092', 'c39a0000-0000-4000-8000-000000000002',
   'admin', '{}'::jsonb, true),
  ('c39a0000-0000-4000-8000-000000000093', 'c39a0000-0000-4000-8000-000000000003',
   'admin', '{}'::jsonb, true);

set local session_replication_role = origin;

-- The brand rule as it was before 20261209214300, word for word, to compare.
create function pg_temp.brand_rule_before(p_text text, p_ids uuid[], p_keys text[])
returns uuid
language sql
immutable
as $before$
  with text_words as (
    select public.catalog_brand_text_v1(p_text) as padded
  ), named as (
    select distinct on (word.name_key) word.id
      from unnest(coalesce(p_ids, '{}'::uuid[]), coalesce(p_keys, '{}'::text[]))
             with ordinality as word(id, name_key, position),
           text_words
     where case
             when position(' ' || word.name_key || ' ' in text_words.padded) > 0
               then text_words.padded !~ (
                 ' (para|compatible con|p|tipo|estilo|replica|igual a) ([[:alnum:]]+ ){0,2}'
                 || word.name_key || ' ')
             else false
           end
     order by word.name_key, word.position
  )
  select case when count(*) = 1 then (array_agg(named.id))[1] end
    from named;
$before$;

create temporary table brand_cases (label text, txt text, ids uuid[], keys text[])
  on commit drop;
insert into brand_cases (label, txt, ids, keys)
select c.label, c.txt,
       coalesce(c.ids, array['c39a0000-0000-4000-8000-000000000301',
                             'c39a0000-0000-4000-8000-000000000302']::uuid[]),
       coalesce(c.keys, array['pasadatech', 'unavez gear'])
  from (values
    ('01 marca sola', 'Cadena Pasadatech 12v', null::uuid[], null::text[]),
    ('02 para', 'Cadena para Pasadatech', null, null),
    ('03 compatible con', 'Cadena compatible con: Pasadatech', null, null),
    ('04 p/', 'Cadena p/ Pasadatech', null, null),
    ('05 tipo y una palabra', 'Cadena tipo XX Pasadatech', null, null),
    ('06 para lejos', 'Para cadena de bici Pasadatech', null, null),
    ('07 mayúsculas', 'CADENA PASADATECH', null, null),
    ('08 acentos', 'Cadena Pásadatéch', null, null),
    ('09 dos palabras', 'Plato Unavez Gear 34t', null, null),
    ('10 dos marcas', 'Unavez Gear y Pasadatech', null, null),
    ('11 palabra pegada', 'Cadena Pasadatechs', null, null),
    ('12 vacío', '', null, null),
    ('13 nada', null, null, null),
    ('14 la misma clave dos veces', 'Cadena Pasadatech',
     array['c39a0000-0000-4000-8000-000000000302',
           'c39a0000-0000-4000-8000-000000000301']::uuid[],
     array['pasadatech', 'pasadatech']),
    ('15 sin marcas', 'Cadena Pasadatech', '{}'::uuid[], '{}'::text[])
  ) as c(label, txt, ids, keys);

select results_eq($$
  select c.label, public.catalog_brand_from_words_v1(c.txt, c.ids, c.keys)
    from brand_cases c order by c.label
$$, $$
  select c.label, pg_temp.brand_rule_before(c.txt, c.ids, c.keys)
    from brand_cases c order by c.label
$$, 'la regla de la marca responde lo mismo que antes, caso por caso');

select results_eq($$
  select c.label, public.catalog_brand_from_words_v1(c.txt, c.ids, c.keys)
    from brand_cases c
   where c.label in ('01 marca sola', '02 para', '06 para lejos', '09 dos palabras',
                     '10 dos marcas', '14 la misma clave dos veces')
   order by c.label
$$, $$ values
  ('01 marca sola'::text, 'c39a0000-0000-4000-8000-000000000301'::uuid),
  ('02 para', null),
  ('06 para lejos', 'c39a0000-0000-4000-8000-000000000301'),
  ('09 dos palabras', 'c39a0000-0000-4000-8000-000000000302'),
  ('10 dos marcas', null),
  ('14 la misma clave dos veces', 'c39a0000-0000-4000-8000-000000000302')
$$, 'y lo que responde es la marca del nombre, o nada cuando duda');

-- The single pass computes the list once. Counting function calls needs
-- track_functions, which the local copy does not let `postgres` set
-- (production does: measured there, R-39). What the list alone reads does
-- not need it: sales, purchases and web orders are read only by the list,
-- so the single pass reads them as often as one list does.
create function pg_temp.list_only_scans()
returns bigint
language sql
as $scans$
  select coalesce(sum(t.seq_scan + coalesce(t.idx_scan, 0)), 0)::bigint
    from pg_stat_xact_all_tables t
   where t.schemaname = 'public'
     and t.relname in ('sales_invoices', 'purchase_invoice_lines', 'online_orders');
$scans$;

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'c39a0000-0000-4000-8000-000000000091', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'c39a0000-0000-4000-8000-000000000091', true);

create temporary table scans (step text primary key, n bigint) on commit drop;
insert into scans values ('0', pg_temp.list_only_scans());

set local role authenticated;
create temporary table list_alone on commit drop as
select count(*) as n from public.catalog_web_items_v1('c39a0000-0000-4000-8000-000000000001');
reset role;
insert into scans values ('1', pg_temp.list_only_scans());

set local role authenticated;
create temporary table one_pass on commit drop as
select public.catalog_web_items_with_counts_v1('c39a0000-0000-4000-8000-000000000001') as v;
reset role;
insert into scans values ('2', pg_temp.list_only_scans());

select ok(
  (select n from scans where step = '1') > (select n from scans where step = '0'),
  'la lista lee las ventas, las compras y los pedidos web');
select is(
  (select n from scans where step = '2') - (select n from scans where step = '1'),
  (select n from scans where step = '1') - (select n from scans where step = '0'),
  'la pasada única los lee lo mismo que una lista: la calcula una vez');

-- The two rules that read no table, by their definitions.
select ok(
  pg_get_functiondef('public.catalog_brand_from_words_v1(text,uuid[],text[])'::regprocedure)
    like '%text_words as materialized%',
  'la regla de la marca normaliza el nombre una vez por llamada');
select ok(
  pg_get_functiondef('public.catalog_web_items_v1(uuid)'::regprocedure)
    like '%suggested as materialized%'
  -- Desde 20261226060000 el estado lo decide su dueña, y la lista se lo pide.
  and pg_get_functiondef('public.catalog_web_items_v1(uuid)'::regprocedure)
    like '%catalog_web_states_internal_v1(p_tenant_id)%'
  and pg_get_functiondef('public.catalog_web_states_internal_v1(uuid,uuid[])'::regprocedure)
    like '%catalog_product_web_block_v1(p, v_policy)%',
  'la lista corre esa regla una vez por producto y le pasa la política como valor');

set local role authenticated;

select is(
  (select (v -> 'items')::text from one_pass),
  (select json_agg(item order by coalesce(nullif(btrim(item.website_name), ''), item.name), item.id)::text
     from public.catalog_web_items_v1('c39a0000-0000-4000-8000-000000000001') item),
  'la lista de la pasada única es la lista, fila por fila y en su orden');

select is(
  (select (v -> 'categories')::text from one_pass),
  (select json_agg(category order by category.full_path nulls last, category.name, category.category_id)::text
     from public.catalog_category_counts_v1('c39a0000-0000-4000-8000-000000000001') category),
  'y sus categorías son las de catalog_category_counts_v1, en su orden');

select is(
  (select json_array_length(v -> 'items') from one_pass), 11,
  'trae todos los productos de la tienda y ninguno de otra');

select results_eq($$
  select c.name, c.subcategories, c.selling, c.out_of_stock, c.needs_attention, c.selling_direct
    from one_pass,
         json_to_recordset(one_pass.v -> 'categories') as c(
           name text, subcategories integer, selling integer, out_of_stock integer,
           needs_attention integer, selling_direct integer)
$$, $$ values
  ('Componentes'::text, 2, 2, 1, 1, 0),
  ('Transmisión', 1, 2, 1, 1, 0),
  ('Cadenas', 0, 2, 1, 0, 2),
  ('Kits', 0, 1, 0, 0, 1)
$$, 'cada categoría suma su subárbol: a la venta, agotado y por resolver');

select results_eq($$
  select i.sku, i.kind, i.state, coalesce(i.suggested_brand, '')
    from one_pass,
         json_to_recordset(one_pass.v -> 'items') as i(
           sku text, kind text, state text, suggested_brand text)
   order by i.sku
$$, $$ values
  ('C39A-101'::text, 'product'::text, 'venta'::text, 'Pasadatech'::text),
  ('C39A-102', 'product', 'agotado', ''),
  ('C39A-103', 'product', 'falta', ''),
  ('C39A-104', 'product', 'oculto', ''),
  ('C39A-105', 'consumable', 'taller', ''),
  ('C39A-106', 'kit', 'venta', 'Unavez Gear'),
  ('C39A-107', 'product', 'oculto', ''),
  ('C39A-108', 'product', 'oculto', ''),
  ('C39A-109', 'service', 'venta', ''),
  ('C39A-110', 'product', 'venta', ''),
  ('C39A-112', 'product', 'venta', '')
$$, 'cada producto con su estado web y la marca de su nombre');

reset role;

-- Otra tienda lee lo suyo.
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'c39a0000-0000-4000-8000-000000000092', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'c39a0000-0000-4000-8000-000000000092', true);
set local role authenticated;

select results_eq($$
  select json_array_length(v -> 'items'),
         (v -> 'items' -> 0 ->> 'sku'),
         (v -> 'categories' -> 0 ->> 'name'),
         (v -> 'categories' -> 0 ->> 'selling')::integer
    from (select public.catalog_web_items_with_counts_v1('c39a0000-0000-4000-8000-000000000002') as v) pass
$$, $$ values (1, 'C39A-121'::text, 'Ajena'::text, 1) $$,
  'otra tienda lee sólo lo suyo');

select throws_ok($$
  select public.catalog_web_items_with_counts_v1('c39a0000-0000-4000-8000-000000000001')
$$, '42501', 'catalog_tenant_forbidden', 'y no lee la de al lado');

reset role;

-- Una tienda sin productos: lista vacía y sus categorías en cero.
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'c39a0000-0000-4000-8000-000000000093', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'c39a0000-0000-4000-8000-000000000093', true);
set local role authenticated;

select is(
  (select public.catalog_web_items_with_counts_v1('c39a0000-0000-4000-8000-000000000003')::jsonb),
  jsonb_build_object('items', '[]'::jsonb, 'categories', jsonb_build_array(jsonb_build_object(
    'category_id', 'c39a0000-0000-4000-8000-000000000206', 'name', 'Vacía',
    'parent_id', null, 'full_path', 'Vacía', 'level', 0, 'sort_order', 0,
    'show_on_website', true, 'subcategories', 0, 'selling', 0, 'out_of_stock', 0,
    'needs_attention', 0, 'selling_direct', 0))),
  'sin productos: la lista vacía y las categorías en cero');

select throws_ok($$
  select * from public.catalog_category_counts_internal_v1(
    'c39a0000-0000-4000-8000-000000000003', null, null)
$$, '42501', null, 'el conteo interno no se llama desde la app');

reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claims', '{}', true);

select throws_ok($$
  select public.catalog_web_items_with_counts_v1('c39a0000-0000-4000-8000-000000000001')
$$, '42501', 'catalog_tenant_forbidden', 'sin sesión de la tienda no se lee');

select ok(
  has_function_privilege('authenticated', 'public.catalog_web_items_with_counts_v1(uuid)', 'execute')
  and not has_function_privilege('anon', 'public.catalog_web_items_with_counts_v1(uuid)', 'execute'),
  'la pasada única es del ERP: anon no la llama');

select ok(
  not has_function_privilege('anon', 'public.catalog_category_counts_internal_v1(uuid,uuid[],text[])', 'execute')
  and not has_function_privilege('authenticated', 'public.catalog_category_counts_internal_v1(uuid,uuid[],text[])', 'execute')
  and not has_function_privilege('service_role', 'public.catalog_category_counts_internal_v1(uuid,uuid[],text[])', 'execute'),
  'el conteo interno no es de nadie más');

select * from finish();

rollback;
