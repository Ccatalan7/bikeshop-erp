-- La misma cosa en otra tienda (20261229100000).
begin;
select plan(71);

insert into public.tenants (id, shop_name) values
  ('9f229100-0000-4000-8000-000000000001', 'Tiendas A'),
  ('9f229100-0000-4000-8000-000000000002', 'Tiendas B');
insert into auth.users (id, email, instance_id, aud, role) values
  ('9f229100-0001-4000-8000-000000000001', 'tiendas-a@example.test', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
delete from public.user_profiles where user_id = '9f229100-0001-4000-8000-000000000001';
insert into public.user_profiles (user_id, tenant_id, role, is_active, permissions) values
  ('9f229100-0001-4000-8000-000000000001', '9f229100-0000-4000-8000-000000000001', 'admin', true, '{}'::jsonb);
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  ('9f229100-0002-4000-8000-000000000001', '9f229100-0000-4000-8000-000000000001', 'AliExpress', 'https://www.aliexpress.com/', true),
  ('9f229100-0002-4000-8000-000000000002', '9f229100-0000-4000-8000-000000000001', 'Otro proveedor', 'https://otro.test/', true);
insert into public.products (id, tenant_id, name, sku, price, cost, is_active, image_url) values
  ('9f229100-0003-4000-8000-000000000001', '9f229100-0000-4000-8000-000000000001', 'Pastilla Epsilon Z01', 'P-1', 8000, 1400, true, 'https://ae01.alicdn.com/kf/cat1.jpg'),
  ('9f229100-0003-4000-8000-000000000002', '9f229100-0000-4000-8000-000000000001', 'Disco Epsilon 160', 'P-2', 9000, 4000, true, 'https://ae01.alicdn.com/kf/cat2.jpg'),
  ('9f229100-0003-4000-8000-000000000003', '9f229100-0000-4000-8000-000000000001', 'Cámara de otro proveedor', 'P-3', 5000, 2000, true, 'https://ae01.alicdn.com/kf/cat3.jpg'),
  ('9f229100-0003-4000-8000-000000000004', '9f229100-0000-4000-8000-000000000001', 'Pastilla sin foto', 'P-4', 8000, 1400, true, null),
  ('9f229100-0003-4000-8000-000000000009', '9f229100-0000-4000-8000-000000000002', 'De otro taller', 'P-9', 8000, 1400, true, null);
insert into public.stock_needs (tenant_id, need_key, label, family) values
  ('9f229100-0000-4000-8000-000000000001', 'pastillas:z01', 'Pastillas Z01', 'Frenos'),
  ('9f229100-0000-4000-8000-000000000001', 'disco:160', 'Disco 160', 'Frenos'),
  ('9f229100-0000-4000-8000-000000000001', 'camara:29', 'Cámara 29', 'Cámaras'),
  ('9f229100-0000-4000-8000-000000000001', 'pastillas:z02', 'Pastillas Z02', 'Frenos');
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values
  ('9f229100-0000-4000-8000-000000000001', '9f229100-0003-4000-8000-000000000001', 'pastillas:z01', 60, '2026-09-28', 1400, '9f229100-0002-4000-8000-000000000001'),
  ('9f229100-0000-4000-8000-000000000001', '9f229100-0003-4000-8000-000000000002', 'disco:160', 20, '2026-09-28', 4000, '9f229100-0002-4000-8000-000000000001'),
  ('9f229100-0000-4000-8000-000000000001', '9f229100-0003-4000-8000-000000000003', 'camara:29', 20, '2026-09-28', 2000, '9f229100-0002-4000-8000-000000000002'),
  ('9f229100-0000-4000-8000-000000000001', '9f229100-0003-4000-8000-000000000004', 'pastillas:z02', 20, '2026-09-28', 1400, '9f229100-0002-4000-8000-000000000001');

-- La de siempre de las pastillas, ya identificada: paquetes de cuatro pares.
-- Las campañas de verdad dependen del día en que corre la prueba.
delete from public.aliexpress_sales;
set local session_replication_role = replica;
insert into public.supplier_variant_resolution_revisions (
  id, tenant_id, supplier_id, listing_id, variant_key, revision_number, state, resolution_kind, option_evidence_hash, option_pack_count,
  option_unit_class, pack_evidence_conflict, edge_set_hash, operation_id, request_fingerprint, decision_source, decision_evidence, decision_evidence_hash)
values ('9f229100-0004-4000-8000-000000000001', '9f229100-0000-4000-8000-000000000001', '9f229100-0002-4000-8000-000000000001', '1005000000000001', 'sku:11', 1, 'active',
  'homogeneous', repeat('a', 64), 4, 'pair', false, repeat('b', 64), gen_random_uuid(), repeat('c', 64), 'operator_confirmed', '{}'::jsonb, repeat('d', 64));
insert into public.supplier_variant_resolution_edges (tenant_id, revision_id, edge_ordinal, product_id, catalog_units_per_purchase, allocation_ratio, component_role)
values ('9f229100-0000-4000-8000-000000000001', '9f229100-0004-4000-8000-000000000001', 1, '9f229100-0003-4000-8000-000000000001', 4, 1, 'homogeneous');
-- Lo que alguien puso en el carro: así se sabe qué falta sin depender del cálculo.
insert into public.stock_cart_lines (tenant_id, line_key, revision, kind, supplier_id, need_key, product_id, quantity, actor_id) values
  ('9f229100-0000-4000-8000-000000000001', 'n1', 1, 'need', '9f229100-0002-4000-8000-000000000001', 'pastillas:z01', '9f229100-0003-4000-8000-000000000001', 10, '9f229100-0001-4000-8000-000000000001'),
  ('9f229100-0000-4000-8000-000000000001', 'n2', 1, 'need', '9f229100-0002-4000-8000-000000000001', 'disco:160', '9f229100-0003-4000-8000-000000000002', 4, '9f229100-0001-4000-8000-000000000001'),
  ('9f229100-0000-4000-8000-000000000001', 'n3', 1, 'need', '9f229100-0002-4000-8000-000000000002', 'camara:29', '9f229100-0003-4000-8000-000000000003', 4, '9f229100-0001-4000-8000-000000000001'),
  ('9f229100-0000-4000-8000-000000000001', 'n4', 1, 'need', '9f229100-0002-4000-8000-000000000001', 'pastillas:z02', '9f229100-0003-4000-8000-000000000004', 4, '9f229100-0001-4000-8000-000000000001');
insert into public.aliexpress_quotes (tenant_id, item_id, sku_id, packs, state, title, variant, photo_url, currency, price, price_has_tax, stock, shipping, shipping_has_tax,
  days_min, days_max, rating, sold, store, properties, read_at)
values ('9f229100-0000-4000-8000-000000000001', '1005000000000001', '11', 3, 'ok', 'Epsilon 4 pares', 'EP-01B', 'https://ae01.alicdn.com/kf/usual.jpg', 'CLP', 6000, true, 90, 1000, true,
  10, 20, 4.8, '900', 'La de siempre', '{"Nombre de la marca":"Epsilon"}', clock_timestamp());
set local session_replication_role = origin;

create function pg_temp.lista(p_need text) returns jsonb language sql as $$
  select value from jsonb_array_elements(public.aliexpress_search_list_internal('9f229100-0000-4000-8000-000000000001')) where value ->> 'need' = p_need
$$;
create function pg_temp.oferta(p_need text) returns jsonb language sql as $$
  select offer from public.aliexpress_offers_internal('9f229100-0000-4000-8000-000000000001') where need_key = p_need
$$;

-- Qué se busca.
select is((select array_agg(value ->> 'need' order by value ->> 'need')
             from jsonb_array_elements(public.aliexpress_search_list_internal('9f229100-0000-4000-8000-000000000001'))),
  array['disco:160', 'pastillas:z01', 'pastillas:z02'], 'lo que falta y se compra en AliExpress, tenga foto o no (20261231238000); lo de otro proveedor no');
select is(pg_temp.lista('pastillas:z01') - 'product_id' - 'properties',
  '{"need":"pastillas:z01","label":"Pastillas Z01","name":"Pastilla Epsilon Z01","units":10,"count":"par","item_id":"1005000000000001","title":"Epsilon 4 pares",
    "variant":"EP-01B","pack":4,"price":6000,"buyable":true,"photo":"https://ae01.alicdn.com/kf/usual.jpg","known":[{"item_id":"1005000000000001","sku_id":"11"}]}'::jsonb,
  'con la publicación de siempre, cómo se cuenta y la foto de su variante');
select is(pg_temp.lista('disco:160') ->> 'photo', 'https://ae01.alicdn.com/kf/cat2.jpg', 'sin una de siempre, la foto del catálogo');
select ok(not pg_temp.lista('disco:160') ? 'title', 'y sin publicación con que comparar');
select is(public.aliexpress_search_list_internal('9f229100-0000-4000-8000-000000000002'), '[]'::jsonb, 'otro taller no busca nada');

-- Apagado no se busca ni se muestra.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select ok(public.store_aliexpress_connection('9f229100-0000-4000-8000-000000000001', '9f229100-0001-4000-8000-000000000001', null,
  'uso-1', now() + interval '30 days', 'renueva-1', now() + interval '60 days', 'compras@example.test', '1'), 'se conecta');
select is(public.aliexpress_finds_mode_internal('9f229100-0000-4000-8000-000000000001'), 'off', 'parte apagado');
select is(public.ask_aliexpress_search_internal('9f229100-0000-4000-8000-000000000001'), false, 'y apagado no se busca');
insert into public.company_settings (tenant_id, key, value) values ('9f229100-0000-4000-8000-000000000001', 'aliexpress_finds_mode', 'shadow');

-- Se busca al terminar la lectura de precios.
update public.aliexpress_reads set run_id = '9f229100-0008-4000-8000-000000000001' where tenant_id = '9f229100-0000-4000-8000-000000000001';
select ok(public.store_aliexpress_reading('9f229100-0000-4000-8000-000000000001', '9f229100-0008-4000-8000-000000000001', '[]', '[]', false, null), 'una parte de la lectura');
select is((select count(*)::integer from net.http_request_queue where url like '%/aliexpress-search'), 0, 'no busca todavía');
select ok(public.store_aliexpress_reading('9f229100-0000-4000-8000-000000000001', '9f229100-0008-4000-8000-000000000001', '[]', '[]', true, null), 'al terminar');
select is((select count(*)::integer from net.http_request_queue where url like '%/aliexpress-search' and body ->> 'tenant_id' = '9f229100-0000-4000-8000-000000000001'), 1, 'se busca');
select is(public.ask_aliexpress_search_internal('9f229100-0000-4000-8000-000000000001'), false, 'y dos veces seguidas no');

-- El boleto.
update public.aliexpress_reads set search_ticket_hash = encode(extensions.digest('boleto', 'sha256'), 'hex'), search_ticket_until = now() + interval '5 minutes'
 where tenant_id = '9f229100-0000-4000-8000-000000000001';
select is(public.redeem_aliexpress_search('9f229100-0000-4000-8000-000000000001', 'otro'), null, 'un boleto cualquiera no vale');
create temporary table busqueda on commit drop as select public.redeem_aliexpress_search('9f229100-0000-4000-8000-000000000001', 'boleto') as r;
select is((select jsonb_array_length(r -> 'things') from busqueda), 3, 'el suyo trae qué buscar');
select is(public.redeem_aliexpress_search('9f229100-0000-4000-8000-000000000001', 'boleto'), null, 'una sola vez');

-- Lo encontrado.
create function pg_temp.guarda(p_product uuid, p_finds jsonb, p_quotes jsonb, p_error text default null) returns boolean language sql as $$
  select public.save_aliexpress_search('9f229100-0000-4000-8000-000000000001', (select (r ->> 'run')::uuid from busqueda), p_product, 5, p_finds, p_quotes, 'claude-x', p_error, false)
$$;
select is(public.save_aliexpress_search('9f229100-0000-4000-8000-000000000001', gen_random_uuid(), '9f229100-0003-4000-8000-000000000001', 5, '[]', '[]', null, null, true),
  false, 'una búsqueda vieja no escribe');
select ok(pg_temp.guarda('9f229100-0003-4000-8000-000000000001',
  '[{"item_id":"1005000000000002","sku_id":"21","verdict":"same","units":4,"reviews":300,"sold":900,"seen":"a"},
    {"item_id":"1005000000000003","sku_id":"31","verdict":"unsure","units":4,"differs":"cantidad","reviews":300,"sold":900,"seen":"b"},
    {"item_id":"1005000000000004","sku_id":"","verdict":"other","units":1,"differs":"marca","reviews":300,"sold":900,"seen":"c"}]',
  '[{"item_id":"1005000000000002","sku_id":"21","packs":3,"state":"ok","title":"Epsilon 4 pares","variant":"EP-01B","currency":"CLP","price":4000,"price_has_tax":true,"stock":90,
     "shipping":1500,"shipping_has_tax":true,"days_min":10,"days_max":20,"rating":4.9,"sold":"900","store":"Otra tienda","others":[]}]'), 'se guarda lo encontrado con su precio');
select ok(pg_temp.guarda('9f229100-0003-4000-8000-000000000009', '[{"item_id":"5","sku_id":"1","verdict":"same","units":1,"seen":"z"}]', '[]'), 'lo de otro taller');
select is((select count(*)::integer from public.aliexpress_finds where item_id = '5'), 0, 'no se guarda');
select is((select array_agg(value ->> 'need') from jsonb_array_elements(public.aliexpress_search_list_internal('9f229100-0000-4000-8000-000000000001'))),
  array['disco:160', 'pastillas:z02'], 'lo ya buscado espera una semana');

-- En sombra se cotiza y no se muestra.
update public.stock_needs set rhythm = 'always', used_year = 120, used_quarter = 30, last_used_on = current_date - 3
 where tenant_id = '9f229100-0000-4000-8000-000000000001' and need_key = 'pastillas:z01';
create function pg_temp.lee() returns text[] language sql as $$
  select array_agg((value ->> 'item_id') || ' ' || (value ->> 'sku_id') order by value ->> 'item_id')
    from jsonb_array_elements(public.aliexpress_reading_list_internal('9f229100-0000-4000-8000-000000000001') -> 'variants')
$$;
select is(pg_temp.lee(), array['1005000000000001 11', '1005000000000002 21'], 'cada madrugada se cotiza la de siempre y la misma de otra tienda; la dudosa no');
select is((select count(distinct value ->> 'packs')::integer from jsonb_array_elements(public.aliexpress_reading_list_internal('9f229100-0000-4000-8000-000000000001') -> 'variants')),
  1, 'por la misma cantidad');
select ok(not pg_temp.oferta('pastillas:z01') ? 'other', 'en sombra no se muestra');
select is((select other ->> 'item_id' from public.aliexpress_better_internal('9f229100-0000-4000-8000-000000000001') where product_id = '9f229100-0003-4000-8000-000000000001'),
  '1005000000000002', 'pero se sabe cuál sería: ni la dudosa ni la de otra marca');

insert into public.aliexpress_finds (tenant_id, product_id, item_id, sku_id, verdict, units, reviews, sold, seen)
values ('9f229100-0000-4000-8000-000000000001', '9f229100-0003-4000-8000-000000000001', '1005000000000001', '11', 'same', 4, 300, 900, 'k');
select is(pg_temp.lee(), array['1005000000000001 11', '1005000000000002 21'], 'la que después se compró se lee una sola vez');
delete from public.aliexpress_finds where seen = 'k';

-- Lo puesto a mano se cotiza aunque no se sugiera; y tres que ya no se venden no le quitan el lugar a la que se propone (20261229110000).
set local session_replication_role = replica;
insert into public.supplier_variant_resolution_revisions (
  id, tenant_id, supplier_id, listing_id, variant_key, revision_number, state, resolution_kind, option_evidence_hash, option_pack_count,
  option_unit_class, pack_evidence_conflict, edge_set_hash, operation_id, request_fingerprint, decision_source, decision_evidence, decision_evidence_hash)
select ('9f229100-0004-4000-8000-00000000001' || n)::uuid, '9f229100-0000-4000-8000-000000000001', '9f229100-0002-4000-8000-000000000001', '100500000000000' || n, 'sku:9' || n, 1, 'active',
       'homogeneous', repeat('a', 64), 4, 'pair', false, repeat('b', 64), gen_random_uuid(), repeat('c', 64), 'operator_confirmed', '{}'::jsonb, repeat('d', 64)
  from generate_series(7, 9) n;
insert into public.supplier_variant_resolution_edges (tenant_id, revision_id, edge_ordinal, product_id, catalog_units_per_purchase, allocation_ratio, component_role)
select '9f229100-0000-4000-8000-000000000001', ('9f229100-0004-4000-8000-00000000001' || n)::uuid, 1, '9f229100-0003-4000-8000-000000000001', 4, 1, 'homogeneous' from generate_series(7, 9) n;
insert into public.aliexpress_quotes (tenant_id, item_id, sku_id, packs, state, read_at)
select '9f229100-0000-4000-8000-000000000001', '100500000000000' || n, '9' || n, 3, 'item_gone', clock_timestamp() from generate_series(7, 9) n;
set local session_replication_role = origin;
select is(pg_temp.lee(), array['1005000000000001 11', '1005000000000002 21', '1005000000000007 97', '1005000000000008 98'], 'la que se vende va primero');
update public.stock_needs set rhythm = 'order', used_year = 0, used_quarter = 0 where tenant_id = '9f229100-0000-4000-8000-000000000001' and need_key = 'pastillas:z01';
select is((select value ->> 'packs' from jsonb_array_elements(public.aliexpress_reading_list_internal('9f229100-0000-4000-8000-000000000001') -> 'variants') where value ->> 'sku_id' = '11'),
  '3', 'y lo que está en el carro se cotiza por su cantidad: diez pares, tres paquetes');

-- Encendido.
update public.company_settings set value = 'on' where tenant_id = '9f229100-0000-4000-8000-000000000001' and key = 'aliexpress_finds_mode';
select is((pg_temp.oferta('pastillas:z01') -> 'other') - 'read_at' - 'arrives_from' - 'arrives_to',
  '{"item_id":"1005000000000002","sku_id":"21","units":4,"packs":3,"title":"Epsilon 4 pares","variant":"EP-01B","store":"Otra tienda","rating":4.9,"reviews":300,"sold":900,
    "stock":90,"pack_cost":4000,"shipping_cost":1500,"saves":5500}'::jsonb, 'tres paquetes a $4.000 con $1.500 de envío: $5.500 menos que $19.000');
select is((pg_temp.oferta('pastillas:z01') ->> 'pack_cost')::integer, 6000, 'y la de siempre queda igual');

-- El asistente lee la misma lista.
insert into public.company_settings (tenant_id, key, value) values ('9f229100-0000-4000-8000-000000000001', 'aliexpress_prices_mode', 'on') on conflict (tenant_id, key) do update set value = excluded.value;
update public.stock_needs set rhythm = 'always', used_year = 120, used_quarter = 30 where tenant_id = '9f229100-0000-4000-8000-000000000001' and need_key = 'pastillas:z01';
set local role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"9f229100-0001-4000-8000-000000000001"}', true);
select matches((select i ->> 'detail' from jsonb_array_elements(public.assistant_list_stock_needs_v1('Z01', 'all', 20) -> 'items') i limit 1),
  'Lo mismo está en otra publicación de AliExpress de Otra tienda \(nota 4,9, 300 reseñas, 900 vendidos\): 3 de 4 por 13500 en total con envío, 5500 menos',
  'y el asistente lo cuenta igual');
reset role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
update public.stock_needs set rhythm = 'order', used_year = 0, used_quarter = 0 where tenant_id = '9f229100-0000-4000-8000-000000000001' and need_key = 'pastillas:z01';

-- Al abrirla, el ERP la reconoce; al agregarla, el carro trae su precio de hoy (20261229130000).
set local role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"9f229100-0001-4000-8000-000000000001"}', true);
create temporary table vista on commit drop as select public.stock_cart_identify_v1('1005000000000002', 'sku:21', 'Epsilon 4 pares', 'EP-01B') as r;
select is((select r - 'suppliers' - 'group' - 'official' from vista),
  '{"supplier_id":"9f229100-0002-4000-8000-000000000001","product_id":"9f229100-0003-4000-8000-000000000001","need_key":"pastillas:z01","match":"find","pack_size":4,"sku_id":"21"}'::jsonb,
  'la misma pieza en otra tienda se reconoce, con lo que trae');
select is((select (r #>> '{official,pack_cost}')::integer from vista), 4000, 'y cuánto sale, por la vía oficial');
select ok((select not r ? 'match' and not r ? 'official' from (select public.stock_cart_identify_v1('1005000000000003', 'sku:31', 'Epsilon 4 pares', 'x') as r) duda), 'la que quedó en duda, no');
-- La página casi nunca da el número de la opción, sino el código de sus propiedades (20261229140000).
reset role;
select is(public.aliexpress_props_key_internal('234928316:201980864#4 pairs;14:29#MS01B'), 'props:14:29|234928316:201980864', 'el código, como lo escribe la franja');
select is(public.aliexpress_props_key_internal(null), null, 'sin código no hay nada que comparar');
update public.aliexpress_quotes set sku_attr = '14:29#EP-01B' where item_id = '1005000000000002';
set local role authenticated;
select is((select r ->> 'match' || ' ' || (r ->> 'sku_id') from (select public.stock_cart_identify_v1('1005000000000002', 'props:14:29', 'Epsilon 4 pares', 'EP-01B') as r) pagina),
  'find 21', 'se reconoce igual');
select ok((select not r ? 'match' and not r ? 'sku_id' from (select public.stock_cart_identify_v1('1005000000000002', 'props:14:30', 'Epsilon 4 pares', 'EP-02B') as r) pagina),
  'y la opción de al lado no');
select ok((select not r ? 'match' and not r ? 'sku_id' from (select public.stock_cart_identify_v1('1005000000000002', 'default', 'Epsilon 4 pares', '') as r) pagina),
  'ni la página que dice no tener opciones');
reset role;
update public.aliexpress_quotes set sku_attr = null where item_id = '1005000000000002';
set local role authenticated;
select is((select r ->> 'sku_id' from (select public.stock_cart_identify_v1('1005000000000002', 'default', 'Epsilon 4 pares', '') as r) pagina), '21',
  'una publicación sin opciones es la única que hay');
reset role;
update public.aliexpress_quotes set sku_attr = '14:29#EP-01B' where item_id = '1005000000000002';
set local role authenticated;
create function pg_temp.agrega(p_item text, p_sku text, p_quantity integer) returns jsonb language sql as $$
  select public.stock_cart_save_v1(jsonb_build_object('kind', 'listing', 'supplier_id', '9f229100-0002-4000-8000-000000000001', 'quantity', p_quantity, 'need_key', 'pastillas:z01',
    'listing', jsonb_build_object('item_id', p_item, 'variant_key', 'sku:' || p_sku, 'title', 'Epsilon', 'url', 'https://www.aliexpress.com/item/' || p_item || '.html',
                                  'pack_size', 4, 'price', 4.12, 'currency', 'USD', 'verdict', 'match', 'read_at', now())), 0) -> 'line'
$$;
reset role;
update public.aliexpress_reads set asked_at = now() - interval '1 hour' where tenant_id = '9f229100-0000-4000-8000-000000000001';
set local role authenticated;
create temporary table agregadas on commit drop as select pg_temp.agrega('1005000000000002', '21', 12) as cotizada;
select is((select (cotizada -> 'official') - 'read_at' - 'arrives_from' - 'arrives_to' - 'photo_url' from agregadas),
  '{"state":"ok","item_id":"1005000000000002","sku_id":"21","units":4,"pack_cost":4000,"shipping_cost":1500,"stock":90,"variant":"EP-01B","store":"Otra tienda","rating":4.9}'::jsonb,
  'aunque la página estaba en dólares y sin envío');
reset role;
select ok((select asked_at = now() - interval '1 hour' from public.aliexpress_reads where tenant_id = '9f229100-0000-4000-8000-000000000001'), 'con precio no se pide otra lectura');
set local role authenticated;
select ok(not pg_temp.agrega('1005000000000077', '771', 4) ? 'official', 'una que nadie ha mirado entra sin precio oficial');
reset role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select ok((select asked_at > now() - interval '1 minute' from public.aliexpress_reads where tenant_id = '9f229100-0000-4000-8000-000000000001'), 'y se cotiza al tiro');
select ok(pg_temp.lee() @> array['1005000000000077 771'], 'y todos los días mientras esté en el carro');
update public.stock_cart_lines set listing = jsonb_set(listing, '{variant_key}', '"props:14:29"') where listing ->> 'item_id' = '1005000000000077';
select is(public.aliexpress_reading_list_internal('9f229100-0000-4000-8000-000000000001') -> 'chosen', '[{"item_id":"1005000000000077","props":"14:29","packs":1}]'::jsonb,
  'una sin número viaja con su código, y al leerla se encuentra');
update public.stock_cart_lines set listing = jsonb_set(listing, '{variant_key}', '"default"') where listing ->> 'item_id' = '1005000000000077';
select is(public.aliexpress_reading_list_internal('9f229100-0000-4000-8000-000000000001') #>> '{chosen,0,props}', '', 'y la que no tiene opciones también');
update public.stock_cart_lines set listing = jsonb_set(listing, '{variant_key}', '"props:14:29"') where listing ->> 'item_id' = '1005000000000002';
select is((select data #>> '{official,pack_cost}' from public.stock_cart_rows_internal('9f229100-0000-4000-8000-000000000001') where data #>> '{listing,item_id}' = '1005000000000002'), '4000',
  'y la que ya está cotizada trae su precio');
update public.stock_cart_lines set quantity = case line_key when 'n1' then 10 else 0 end
 where (kind = 'listing' or line_key = 'n1') and tenant_id = '9f229100-0000-4000-8000-000000000001';

-- Cuándo se calla.
update public.aliexpress_quotes set shipping = 6000 where item_id = '1005000000000002';
select ok(not pg_temp.oferta('pastillas:z01') ? 'other', 'menos de $1.500 de diferencia no vale la pena');
update public.aliexpress_quotes set shipping = null where item_id = '1005000000000002';
select ok(not pg_temp.oferta('pastillas:z01') ? 'other', 'sin su envío no se sabe');
update public.aliexpress_quotes set shipping = 1500, rating = 4.5 where item_id = '1005000000000002';
select ok(not pg_temp.oferta('pastillas:z01') ? 'other', 'con mala nota, tampoco');
update public.aliexpress_quotes set rating = 4.9, stock = 2 where item_id = '1005000000000002';
select ok(not pg_temp.oferta('pastillas:z01') ? 'other', 'ni si no le alcanza el stock');
update public.aliexpress_quotes set stock = 90, packs = 1 where item_id = '1005000000000002';
select is((pg_temp.oferta('pastillas:z01') #>> '{other,saves}')::integer, 1500, 'leída por menos unidades se compara igual: un paquete de cada una');
update public.aliexpress_quotes set packs = 3 where item_id = '1005000000000002';
update public.aliexpress_finds set reviews = 19 where item_id = '1005000000000002';
select ok(not pg_temp.oferta('pastillas:z01') ? 'other', 'ni con pocas reseñas');
update public.aliexpress_finds set reviews = 300 where item_id = '1005000000000002';

-- El descuento habitual no toca el envío: si sin él sale más cara, no se dice nada.
create or replace function public.aliexpress_discount_internal(p_tenant_id uuid) returns numeric language sql stable as $$ select 0.5 $$;
update public.aliexpress_quotes set price = 3000, shipping = 0 where item_id = '1005000000000002';
select is((pg_temp.oferta('pastillas:z01') #>> '{other,saves}')::integer, 5500, 'con el descuento, y también sin él');
update public.aliexpress_quotes set price = 6300, shipping = 0 where item_id = '1005000000000001';
update public.aliexpress_quotes set price = 3000, shipping = 3000 where item_id = '1005000000000002';
select is((pg_temp.oferta('pastillas:z01') #>> '{other,saves}')::integer, 1950, 'mientras sean de verdad más baratos los dos');
update public.aliexpress_quotes set price = 9000, shipping = 4000 where item_id = '1005000000000001';
update public.aliexpress_quotes set price = 10500, shipping = 0 where item_id = '1005000000000002';
select ok(not pg_temp.oferta('pastillas:z01') ? 'other', 'si sin el descuento ya no conviene, se calla');
update public.aliexpress_quotes set price = 8000, shipping = 9000 where item_id = '1005000000000002';

-- La de siempre no se puede comprar.
update public.aliexpress_quotes set state = 'out_of_stock' where item_id = '1005000000000001';
select ok(pg_temp.oferta('pastillas:z01') ? 'other' and not (pg_temp.oferta('pastillas:z01') -> 'other') ? 'saves', 'sin stock de la de siempre se propone la otra, aunque cueste más');
select ok(pg_temp.lista('pastillas:z01') is null, 'recién buscada no se busca de nuevo');
update public.aliexpress_searches set searched_at = now() - interval '21 hours';
select ok(pg_temp.lista('pastillas:z01') is null, 'ni al día siguiente, si la otra se puede comprar (20261231238000)');
update public.aliexpress_quotes set state = 'out_of_stock' where item_id = '1005000000000002';
select is(pg_temp.lista('pastillas:z01') -> 'buyable', 'false'::jsonb, 'pero sí cuando no se puede ninguna');
select is(jsonb_array_length(pg_temp.lista('pastillas:z01') -> 'judged'), 3, 'con lo que ya se miró');

-- Lo que nunca se compró con su variante anotada.
select ok(pg_temp.guarda('9f229100-0003-4000-8000-000000000002',
  '[{"item_id":"1005000000000006","sku_id":"61","verdict":"same","units":2,"reviews":80,"sold":600,"seen":"d"}]',
  '[{"item_id":"1005000000000006","sku_id":"61","packs":2,"state":"ok","currency":"CLP","price":7000,"price_has_tax":true,"stock":9,"shipping":0,"rating":4.8}]'), 'del disco se encontró una');
select ok(pg_temp.oferta('disco:160') ? 'other' and not pg_temp.oferta('disco:160') ? 'state', 'se dice dónde está, sin inventar un precio de siempre');
select is((select unit_cost from public.aliexpress_offers_internal('9f229100-0000-4000-8000-000000000001') where need_key = 'disco:160'), null, 'y no cambia su costo');

-- El envío que no se pudo leer.
select public.keep_aliexpress_quotes_internal('9f229100-0000-4000-8000-000000000001',
  '[{"item_id":"1005000000000006","sku_id":"61","packs":2,"state":"ok","currency":"CLP","price":7100,"price_has_tax":true,"stock":9,"rating":4.8,"error":"freight_508"}]');
select is((select shipping from public.aliexpress_quotes where item_id = '1005000000000006'), 0.00, 'el anterior sirve para los mismos paquetes');
select public.keep_aliexpress_quotes_internal('9f229100-0000-4000-8000-000000000001',
  '[{"item_id":"1005000000000006","sku_id":"61","packs":5,"state":"ok","currency":"CLP","price":7100,"price_has_tax":true,"stock":9,"rating":4.8,"error":"freight_508"}]');
select is((select jsonb_build_array(packs, shipping) from public.aliexpress_quotes where item_id = '1005000000000006'), '[2,0.00]'::jsonb,
  'si para otra cantidad no se pudo leer, se queda la completa de hoy con su cantidad');

-- Una publicación que cambió: vale sólo lo que se acaba de ver.
select ok(pg_temp.guarda('9f229100-0003-4000-8000-000000000001', '[{"item_id":"1005000000000002","sku_id":"","verdict":"other","units":1,"differs":"modelo","seen":"a2"}]', '[]'), 'cambió');
select is((select array_agg(verdict || ' ' || seen) from public.aliexpress_finds where item_id = '1005000000000002'), array['other a2'], 'y lo anterior ya no cuenta');

set local role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"9f229100-0001-4000-8000-000000000001"}', true);
select throws_ok($$select * from public.aliexpress_finds$$, '42501', null, 'nadie mira la tabla');
select throws_ok($$select public.redeem_aliexpress_search('9f229100-0000-4000-8000-000000000001', 'x')$$, '42501', null, 'ni canjea un boleto');
reset role;

select * from finish();
rollback;
