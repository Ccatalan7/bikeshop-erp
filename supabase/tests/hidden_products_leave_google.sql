-- 20261211201500 (y 20261211214500, 20261211223000): un producto oculto a
-- propósito guarda cuándo y por qué se ocultó; la tienda lee de él sólo si
-- está oculto, la categoría más cercana con algo a la venta y parecidos que
-- se compran hoy (primero con stock, después a pedido); el build lee las
-- fichas ocultas que Google todavía muestra.
--
-- Las afirmaciones van en una función de la sesión que se llama una vez: en
-- el ensayo contra producción la migración va en el marcador de abajo, y
-- desde su `alter table` hasta el rollback `products` queda tomada. Una
-- llamada en vez de treinta son ~6 s menos de tienda y caja esperando
-- (~200 ms por sentencia desde el Mac). Por lo mismo, todo lo que no es
-- `products` se prepara antes del marcador.
begin;

select no_plan();

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('a2110000-0000-4000-8000-000000000001', 'Retired tenant',
   'owner-retired@example.invalid', 'America/Santiago'),
  ('a2110000-0000-4000-8000-000000000002', 'Other tenant',
   'owner-other-retired@example.invalid', 'America/Santiago');

-- Componentes (publicada) con Horquillas (publicada, con lo que se vende),
-- Suspensiones viejas (publicada, sin nada a la venta) e Interna (sin
-- publicar); Vacía es otra raíz publicada sin nada a la venta.
insert into public.product_categories (id, tenant_id, name, full_path, parent_id, show_on_website) values
  ('a2110000-0000-4000-8000-000000000010', 'a2110000-0000-4000-8000-000000000001',
   'Componentes', 'Componentes', null, true),
  ('a2110000-0000-4000-8000-000000000011', 'a2110000-0000-4000-8000-000000000001',
   'Horquillas', 'Componentes > Horquillas', 'a2110000-0000-4000-8000-000000000010', true),
  ('a2110000-0000-4000-8000-000000000012', 'a2110000-0000-4000-8000-000000000001',
   'Suspensiones viejas', 'Componentes > Suspensiones viejas', 'a2110000-0000-4000-8000-000000000010', true),
  ('a2110000-0000-4000-8000-000000000013', 'a2110000-0000-4000-8000-000000000001',
   'Interna', 'Componentes > Interna', 'a2110000-0000-4000-8000-000000000010', false),
  ('a2110000-0000-4000-8000-000000000014', 'a2110000-0000-4000-8000-000000000001',
   'Vacía', 'Vacía', null, true);

insert into public.product_brands (id, tenant_id, name) values
  ('a2110000-0000-4000-8000-000000000021', 'a2110000-0000-4000-8000-000000000001', 'Pgtap Suntour');

-- Lo que Google mostró de cada uno (Search Console, kind page).
insert into public.web_presence_search_terms (tenant_id, day, kind, term, clicks, impressions, position) values
  ('a2110000-0000-4000-8000-000000000001', current_date - 2, 'page',
   'https://vinabike.test/productos/horquilla-pgtap-suntour-xct30-29/PGT-HID%201', 1, 5, 4.2),
  ('a2110000-0000-4000-8000-000000000001', current_date - 3, 'page',
   'https://vinabike.test/productos/horquilla-pgtap-suntour-xct30-29/PGT-HID%201', 0, 3, 5.0),
  ('a2110000-0000-4000-8000-000000000001', current_date - 2, 'page',
   'https://vinabike.test/productos/nombre-anterior/PGT-OLD-6', 0, 2, 8.0),
  ('a2110000-0000-4000-8000-000000000001', current_date - 2, 'page',
   'https://vinabike.test/productos/horquilla-pgtap-suntour-xcr32-29/PGT-REL-2', 2, 9, 3.1),
  ('a2110000-0000-4000-8000-000000000001', current_date - 2, 'page',
   'https://vinabike.test/productos/categoria/horquillas', 0, 4, 9.0),
  ('a2110000-0000-4000-8000-000000000001', current_date - 2, 'page',
   'https://vinabike.test/productos/horquilla-pgtap-suntour-epixon-29/PGT-GATE-5', 0, 3, 7.5),
  ('a2110000-0000-4000-8000-000000000001', current_date - 30, 'page',
   'https://vinabike.test/productos/hace-un-mes/PGT-HID%201', 0, 7, 6.0),
  ('a2110000-0000-4000-8000-000000000001', current_date - 2, 'page',
   'https://vinabike.test/productos/sin-vistas/PGT-HID%201', 0, 0, null),
  ('a2110000-0000-4000-8000-000000000001', current_date - 2, 'page',
   'https://vinabike.test/productos/con-consulta/PGT-HID%201?utm_source=x', 0, 2, 6.0),
  ('a2110000-0000-4000-8000-000000000001', current_date - 2, 'page',
   'https://vinabike.test/productos/mantencion-pgtap-de-horquilla/PGT-SRV-8', 0, 2, 6.0),
  ('a2110000-0000-4000-8000-000000000001', current_date - 2, 'query',
   'horquilla pgtap', 0, 6, 4.0),
  ('a2110000-0000-4000-8000-000000000002', current_date - 2, 'page',
   'https://vinabike.test/productos/horquilla-pgtap-de-otro-taller/PGT-OTHER-1', 0, 3, 5.0);

create function pg_temp.hidden_products_leave_google_tap()
returns setof text
language plpgsql
as $$
declare
  c_tenant constant uuid := 'a2110000-0000-4000-8000-000000000001';
  c_other constant uuid := 'a2110000-0000-4000-8000-000000000002';
  c_p1 constant uuid := 'a2110000-0000-4000-8000-000000000101';
  v_hidden_at timestamptz;
  v_read jsonb;
  v_anon jsonb;
  v_related uuid[];
  v_urls text[];
begin
  -- 1. Cuándo y por qué dejó de mostrarse.
  return next is(
    (select web_hidden_at from public.products where id = c_p1), null,
    'a product on the web carries no hiding date');

  update public.products
     set is_published = false, show_on_website = false, web_hidden_reason = 'not_for_web'
   where id = c_p1;
  select web_hidden_at into v_hidden_at from public.products where id = c_p1;
  return next isnt(v_hidden_at, null, 'turning the web off writes when it was hidden');
  return next is(
    (select web_hidden_reason from public.products where id = c_p1), 'not_for_web',
    'the reason written with it stays');

  update public.products set is_active = false where id = c_p1;
  return next is(
    (select web_hidden_at from public.products where id = c_p1), v_hidden_at,
    'switching another light off keeps the first hiding date');
  update public.products set price = 125000 where id = c_p1;
  return next is(
    (select web_hidden_reason || '|' || (web_hidden_at = v_hidden_at)::text
       from public.products where id = c_p1), 'not_for_web|true',
    'an update of other columns leaves date and reason alone');

  update public.products
     set is_active = true, is_published = true, show_on_website = true
   where id = c_p1;
  return next is(
    (select coalesce(web_hidden_at::text, 'null') || '|' || coalesce(web_hidden_reason, 'null')
       from public.products where id = c_p1), 'null|null',
    'shown again, it carries neither date nor reason');

  update public.products set web_hidden_reason = 'stock_wrong' where id = c_p1;
  return next is(
    (select web_hidden_reason from public.products where id = c_p1), null,
    'a visible product never keeps a reason');

  return next throws_ok(
    $q$update public.products set web_hidden_reason = 'cualquiera'
        where id = 'a2110000-0000-4000-8000-000000000106'$q$,
    '23514', null, 'the reason is stock_wrong or not_for_web');
  return next is(
    (select web_hidden_at from public.products where id = 'a2110000-0000-4000-8000-000000000106'),
    null, 'a product hidden before the migration keeps no date');

  update public.products
     set purchase_treatment = 'workshop_consumable'
   where id = 'a2110000-0000-4000-8000-000000000107';
  return next ok(
    (select not is_published and web_hidden_at is not null
       from public.products where id = 'a2110000-0000-4000-8000-000000000107'),
    'a product the consumable guard takes off the web gets its date too');

  update public.products
     set show_on_website = false, web_hidden_reason = 'stock_wrong'
   where id = c_p1;
  return next is(
    (select web_hidden_reason || '|' || (web_hidden_at is not null)::text
       from public.products where id = c_p1), 'stock_wrong|true',
    'hidden again with the stock marked for review');

  -- 2. La ficha de un producto que ya no se vende en la web.
  v_read := public.get_public_retired_product_v1(c_tenant, 'PGT-HID 1');
  return next is(v_read ->> 'hidden', 'true', 'a product hidden on purpose says so');
  return next is(v_read ->> 'categoryId', 'a2110000-0000-4000-8000-000000000011',
    'with its category, which has something for sale');
  return next is(
    public.get_public_retired_product_v1(c_tenant, 'PGT-EMPTY-10') ->> 'categoryId',
    'a2110000-0000-4000-8000-000000000010',
    'a category with nothing for sale gives way to the one above (20261211223000)');
  return next is(
    public.get_public_retired_product_v1(c_tenant, 'PGT-INNER-11') ->> 'categoryId',
    'a2110000-0000-4000-8000-000000000010',
    'so does one that is not published');
  return next ok(
    (select read ? 'categoryId' and read ->> 'categoryId' is null
       from (select public.get_public_retired_product_v1(c_tenant, 'PGT-ALONE-12') as read) one),
    'with nothing for sale up the whole way, no category: the page links to the store');
  return next is(
    public.get_public_retired_product_v1(c_tenant, 'PGT-CONS-7') ->> 'categoryId', null,
    'nor for a product without a category');
  return next is(
    (select array_agg(key order by key) from jsonb_object_keys(v_read) key),
    array['brand_rows', 'categoryId', 'hidden', 'related'],
    'and nothing of its own: no name, price or stock');
  select array_agg((card.item ->> 'id')::uuid order by card.place)
    into v_related
    from jsonb_array_elements(v_read -> 'related') with ordinality as card(item, place);
  return next ok(
    v_related @> array['a2110000-0000-4000-8000-000000000102',
                       'a2110000-0000-4000-8000-000000000103']::uuid[],
    'the like products in stock are offered');
  return next ok(
    array_position(v_related, 'a2110000-0000-4000-8000-000000000109') >
      greatest(array_position(v_related, 'a2110000-0000-4000-8000-000000000102'),
               array_position(v_related, 'a2110000-0000-4000-8000-000000000103')),
    'then the one bought to order (20261211214500)');
  return next ok(
    not (coalesce(v_related, '{}') && array[c_p1,
         'a2110000-0000-4000-8000-000000000104',
         'a2110000-0000-4000-8000-000000000105',
         'a2110000-0000-4000-8000-000000000106']::uuid[]),
    'never itself, one without stock or one that is not on the web');
  return next ok(cardinality(v_related) <= 12, 'twelve at most: the page keeps eight');
  return next ok(
    not exists (select 1 from jsonb_array_elements(v_read -> 'related') card(item)
                 where card.item ? 'cost')
    and exists (select 1 from jsonb_array_elements(v_read -> 'related') card(item)
                 where card.item ? 'website_name'),
    'each one as the product page reads it: site fields, never the cost');
  return next ok(
    exists (select 1 from jsonb_array_elements(v_read -> 'brand_rows') brand(item)
             where brand.item ->> 'id' = 'a2110000-0000-4000-8000-000000000021'),
    'with the brands their cards are named from');

  return next is(
    public.get_public_retired_product_v1(c_tenant, '  pgt-hid 1 ') ->> 'hidden', 'true',
    'the code is compared as the public read compares it');
  return next is(
    public.get_public_retired_product_v1(c_tenant, 'PGT-GATE-5') ->> 'hidden', 'false',
    'a product on the web that fails another step is not hidden on purpose');
  return next is(public.get_public_retired_product_v1(c_tenant, 'PGT-NO-EXISTE'), null,
    'an unknown code is nothing');
  return next is(public.get_public_retired_product_v1(c_tenant, 'PGT-OTHER-1'), null,
    'another store''s product is nothing');
  return next is(public.get_public_retired_product_v1(c_tenant, 'PGT-SRV-8'), null,
    'a service is nothing');
  return next is(public.get_public_retired_product_v1(null, 'PGT-HID 1'), null,
    'without a store, nothing');
  return next is(public.get_public_retired_product_v1(c_tenant, repeat('X', 81)), null,
    'a code longer than any SKU is nothing');
  return next is(public.get_public_retired_product_v1(c_tenant, '   '), null,
    'an empty code is nothing');

  execute 'set local role anon';
  v_anon := public.get_public_retired_product_v1(c_tenant, 'PGT-HID 1');
  execute 'reset role';
  return next is(v_anon ->> 'hidden', 'true', 'the public key reads it');
  return next ok(
    has_function_privilege('anon', 'public.get_public_retired_product_v1(uuid,text)', 'execute')
    and has_function_privilege('service_role', 'public.get_public_retired_product_v1(uuid,text)', 'execute'),
    'anon and the store build may call it');

  -- 3. Lo que Google todavía muestra de esas fichas.
  return next is(private.url_path_segment_decode_v1('RDM37%20SD'), 'RDM37 SD',
    'a space in a SKU is decoded');
  return next is(private.url_path_segment_decode_v1('ca%C3%B1o%2Fx'), 'caño/x',
    'UTF-8 escapes are decoded');
  return next is(private.url_path_segment_decode_v1('100%'), '100%',
    'a lone percent sign stays');
  return next is(private.url_path_segment_decode_v1('%FF'), null,
    'bytes that are not UTF-8 are nothing');
  return next is(private.url_path_segment_decode_v1('H616'), 'H616',
    'a plain SKU is itself');

  select array_agg(retired.url || ' ' || retired.lastmod::text order by retired.url)
    into v_urls
    from public.get_retired_product_urls_v1(c_tenant) retired;
  return next is(
    v_urls,
    array[
      'https://vinabike.test/productos/horquilla-pgtap-suntour-xct30-29/PGT-HID%201 '
        || (select web_hidden_at::date::text from public.products where id = c_p1),
      'https://vinabike.test/productos/nombre-anterior/PGT-OLD-6 2026-11-21'
    ],
    'only the pages Google showed in 21 days of products hidden on purpose, '
      || 'as Google has them, with the hiding date or the last change');
  return next is(
    (select count(*)::integer from public.get_retired_product_urls_v1(c_other)), 1,
    'each store reads its own');
  return next ok(
    has_function_privilege('service_role', 'public.get_retired_product_urls_v1(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.get_retired_product_urls_v1(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.get_retired_product_urls_v1(uuid)', 'execute'),
    'only the store build reads what Google shows');
  return next ok(
    not has_function_privilege('anon', 'private.url_path_segment_decode_v1(text)', 'execute')
    and not has_function_privilege('authenticated', 'private.product_web_hidden_track()', 'execute'),
    'the helpers are private');
end;
$$;

-- @migration: en el ensayo contra producción, la migración va aquí, después
-- de crear la función. Los productos se insertan después de ella: una
-- inserción en `products` deja eventos de disparador pendientes y Postgres
-- no deja hacer `alter table` encima («pending trigger events»).

-- Visibles con stock (P1 se oculta en la prueba), uno sin stock, uno con la
-- web encendida pero sin precio, uno oculto antes de la migración, uno que
-- pasa a consumible, un servicio oculto, uno agotado que se compra a pedido
-- y uno oculto de otro taller.
insert into public.products (
  id, tenant_id, name, sku, price, tax_rate, stock_quantity, inventory_qty,
  image_urls, category_id, brand_id, product_type, is_active, is_published,
  show_on_website, updated_at
) values
  ('a2110000-0000-4000-8000-000000000101', 'a2110000-0000-4000-8000-000000000001',
   'Horquilla Pgtap Suntour XCT30 29', 'PGT-HID 1', 120000, 0.19, 3, 3,
   array['https://example.invalid/p1.jpg'], 'a2110000-0000-4000-8000-000000000011',
   'a2110000-0000-4000-8000-000000000021', 'product', true, true, true, now()),
  ('a2110000-0000-4000-8000-000000000102', 'a2110000-0000-4000-8000-000000000001',
   'Horquilla Pgtap Suntour XCR32 29', 'PGT-REL-2', 150000, 0.19, 2, 2,
   array['https://example.invalid/p2.jpg'], 'a2110000-0000-4000-8000-000000000011',
   'a2110000-0000-4000-8000-000000000021', 'product', true, true, true, now()),
  ('a2110000-0000-4000-8000-000000000103', 'a2110000-0000-4000-8000-000000000001',
   'Horquilla Pgtap Suntour XCM32 29', 'PGT-REL-3', 135000, 0.19, 1, 1,
   array['https://example.invalid/p3.jpg'], 'a2110000-0000-4000-8000-000000000011',
   null, 'product', true, true, true, now()),
  ('a2110000-0000-4000-8000-000000000104', 'a2110000-0000-4000-8000-000000000001',
   'Horquilla Pgtap Suntour XCT32 29', 'PGT-OUT-4', 125000, 0.19, 0, 0,
   array['https://example.invalid/p4.jpg'], 'a2110000-0000-4000-8000-000000000011',
   null, 'product', true, true, true, now()),
  ('a2110000-0000-4000-8000-000000000105', 'a2110000-0000-4000-8000-000000000001',
   'Horquilla Pgtap Suntour Epixon 29', 'PGT-GATE-5', 0, 0.19, 4, 4,
   array['https://example.invalid/p5.jpg'], 'a2110000-0000-4000-8000-000000000011',
   null, 'product', true, true, true, now()),
  ('a2110000-0000-4000-8000-000000000106', 'a2110000-0000-4000-8000-000000000001',
   'Horquilla Pgtap Suntour Raidon 29', 'PGT-OLD-6', 190000, 0.19, 5, 5,
   array['https://example.invalid/p6.jpg'], 'a2110000-0000-4000-8000-000000000011',
   null, 'product', true, false, false, '2026-11-21 15:00:00+00'),
  ('a2110000-0000-4000-8000-000000000107', 'a2110000-0000-4000-8000-000000000001',
   'Grasa Pgtap de taller', 'PGT-CONS-7', 9000, 0.19, 0, 0,
   array['https://example.invalid/p7.jpg'], null,
   null, 'product', true, true, true, now()),
  ('a2110000-0000-4000-8000-000000000108', 'a2110000-0000-4000-8000-000000000001',
   'Mantención Pgtap de horquilla', 'PGT-SRV-8', 30000, 0.19, 0, 0,
   array[]::text[], null, null, 'service', true, false, false, now()),
  ('a2110000-0000-4000-8000-000000000109', 'a2110000-0000-4000-8000-000000000001',
   'Horquilla Pgtap Suntour XCR34 29', 'PGT-ORD-9', 160000, 0.19, 0, 0,
   array['https://example.invalid/p9.jpg'], 'a2110000-0000-4000-8000-000000000011',
   'a2110000-0000-4000-8000-000000000021', 'product', true, true, true, now()),
  ('a2110000-0000-4000-8000-000000000110', 'a2110000-0000-4000-8000-000000000001',
   'Amortiguador Pgtap viejo', 'PGT-EMPTY-10', 80000, 0.19, 1, 1,
   array['https://example.invalid/p10.jpg'], 'a2110000-0000-4000-8000-000000000012',
   null, 'product', true, false, false, now()),
  ('a2110000-0000-4000-8000-000000000111', 'a2110000-0000-4000-8000-000000000001',
   'Repuesto Pgtap interno', 'PGT-INNER-11', 5000, 0.19, 1, 1,
   array['https://example.invalid/p11.jpg'], 'a2110000-0000-4000-8000-000000000013',
   null, 'product', true, false, false, now()),
  ('a2110000-0000-4000-8000-000000000112', 'a2110000-0000-4000-8000-000000000001',
   'Recuerdo Pgtap', 'PGT-ALONE-12', 7000, 0.19, 1, 1,
   array['https://example.invalid/p12.jpg'], 'a2110000-0000-4000-8000-000000000014',
   null, 'product', true, false, false, now()),
  ('a2110000-0000-4000-8000-000000000201', 'a2110000-0000-4000-8000-000000000002',
   'Horquilla Pgtap de otro taller', 'PGT-OTHER-1', 99000, 0.19, 2, 2,
   array['https://example.invalid/b1.jpg'], null,
   null, 'product', true, false, false, now());

-- P9 se vende a pedido con su plazo (20261120210000).
insert into public.product_on_order_terms (product_id, tenant_id) values
  ('a2110000-0000-4000-8000-000000000109', 'a2110000-0000-4000-8000-000000000001');

select * from pg_temp.hidden_products_leave_google_tap();

select * from finish();
rollback;
