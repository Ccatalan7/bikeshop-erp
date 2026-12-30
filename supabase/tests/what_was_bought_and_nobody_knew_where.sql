-- Dónde está lo que se compró sin que quedara en qué publicación (20261231238000).
begin;
select plan(59);

insert into public.tenants (id, shop_name) values
  ('9f238000-0000-4000-8000-000000000001', 'Encontradas A'),
  ('9f238000-0000-4000-8000-000000000002', 'Encontradas B');
insert into auth.users (id, email, instance_id, aud, role) values
  ('9f238000-0001-4000-8000-000000000001', 'encontradas-a@example.test', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated'),
  ('9f238000-0001-4000-8000-000000000002', 'encontradas-b@example.test', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated'),
  ('9f238000-0001-4000-8000-000000000003', 'cliente@example.test', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
delete from public.user_profiles where user_id::text like '9f238000-0001-%';
insert into public.user_profiles (user_id, tenant_id, role, is_active, permissions) values
  ('9f238000-0001-4000-8000-000000000001', '9f238000-0000-4000-8000-000000000001', 'admin', true, '{}'::jsonb),
  ('9f238000-0001-4000-8000-000000000002', '9f238000-0000-4000-8000-000000000002', 'admin', true, '{}'::jsonb);
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  ('9f238000-0002-4000-8000-000000000001', '9f238000-0000-4000-8000-000000000001', 'AliExpress', 'https://www.aliexpress.com/', true);
create function pg_temp.t() returns uuid language sql immutable as $$ select '9f238000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.p(n integer) returns uuid language sql immutable as $$ select ('9f238000-0003-4000-8000-00000000000' || n)::uuid $$;
insert into public.products (id, tenant_id, name, sku, price, cost, is_active, image_url, supplier_id) values
  (pg_temp.p(1), pg_temp.t(), 'Maza Epsilon 32H', 'P-1', 25000, 11000, true, 'https://ae01.alicdn.com/kf/cat1.jpg', '9f238000-0002-4000-8000-000000000001'),
  (pg_temp.p(2), pg_temp.t(), 'Collerín 28.6', 'P-2', 4500, 2000, true, 'https://ae01.alicdn.com/kf/cat2.jpg', '9f238000-0002-4000-8000-000000000001'),
  (pg_temp.p(3), pg_temp.t(), 'Disco Epsilon 160 x 2.3', 'P-3', 11000, 5000, true, null, '9f238000-0002-4000-8000-000000000001'),
  (pg_temp.p(4), pg_temp.t(), 'Cierre Epsilon 12 V Par', 'P-4', 3500, 600, true, 'https://ae01.alicdn.com/kf/cat4.jpg', '9f238000-0002-4000-8000-000000000001');
insert into public.stock_needs (tenant_id, need_key, label, family) values
  (pg_temp.t(), 'maza:32', 'Maza 32', 'Mazas'), (pg_temp.t(), 'collerin:28.6', 'Collerín 28,6', 'Tijas'),
  (pg_temp.t(), 'disco:160:2.3', 'Disco 160 de 2,3', 'Frenos'), (pg_temp.t(), 'missinglink:12', 'Cierre de 12 v', 'Cadenas');
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values
  (pg_temp.t(), pg_temp.p(1), 'maza:32', 12, null, null, null),
  (pg_temp.t(), pg_temp.p(2), 'collerin:28.6', 12, null, null, null),
  (pg_temp.t(), pg_temp.p(3), 'disco:160:2.3', 12, null, null, null),
  (pg_temp.t(), pg_temp.p(4), 'missinglink:12', 12, current_date - 90, 500, '9f238000-0002-4000-8000-000000000001');
-- Las campañas de verdad dependen del día en que corre la prueba.
delete from public.aliexpress_sales;
-- Lo que alguien puso en el carro: así se sabe qué falta sin depender del cálculo.
insert into public.stock_cart_lines (tenant_id, line_key, revision, kind, supplier_id, need_key, product_id, quantity, actor_id)
select pg_temp.t(), 'n' || n.n, 1, 'need', '9f238000-0002-4000-8000-000000000001', n.need_key, pg_temp.p(n.n), n.units, '9f238000-0001-4000-8000-000000000001'
  from (values (1, 'maza:32', 2), (2, 'collerin:28.6', 2), (3, 'disco:160:2.3', 3), (4, 'missinglink:12', 6)) n(n, need_key, units);
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.t(), 'aliexpress_finds_mode', 'on'), (pg_temp.t(), 'aliexpress_prices_mode', 'on');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select ok(public.store_aliexpress_connection(pg_temp.t(), '9f238000-0001-4000-8000-000000000001', null,
  'uso-1', now() + interval '30 days', 'renueva-1', now() + interval '60 days', 'compras@example.test', '1'), 'se conecta');

create function pg_temp.fila() returns text[] language sql as $$
  select coalesce(array_agg(value ->> 'need' order by ordinality), '{}') from jsonb_array_elements(public.aliexpress_search_list_internal(pg_temp.t())) with ordinality
$$;
create function pg_temp.busca(p_need text) returns jsonb language sql as $$
  select value from jsonb_array_elements(public.aliexpress_search_list_internal(pg_temp.t())) where value ->> 'need' = p_need
$$;
create function pg_temp.oferta(p_need text) returns jsonb language sql as $$
  select offer from public.aliexpress_offers_internal(pg_temp.t()) where need_key = p_need
$$;
create function pg_temp.pide() returns integer language sql as $$
  select count(*)::integer from net.http_request_queue where url like '%/aliexpress-search' and body ->> 'tenant_id' = pg_temp.t()::text
$$;

-- 1. Qué se busca y en qué orden.
select is(pg_temp.fila(), array['maza:32', 'disco:160:2.3', 'collerin:28.6', 'missinglink:12'], 'lo que falta, también lo que no tiene foto, primero lo que más pesa');
select is(pg_temp.busca('disco:160:2.3') - 'product_id' - 'label',
  '{"need":"disco:160:2.3","name":"Disco Epsilon 160 x 2.3","units":3,"count":"unidad","query":"Disco Epsilon 160 x 2.3"}'::jsonb, 'sin foto se busca por su nombre');
select ok(not pg_temp.busca('maza:32') ? 'query', 'con foto y sin saber cómo se llamaba, basta la foto');
select is(pg_temp.busca('missinglink:12') ->> 'count', 'par', 'un cierre se cuenta por par');

create temporary table corrida (r uuid) on commit drop;
create function pg_temp.parte() returns void language plpgsql as $$
begin
  update public.aliexpress_reads set search_ticket_hash = encode(extensions.digest('boleto', 'sha256'), 'hex'), search_ticket_until = clock_timestamp() + interval '5 minutes'
   where tenant_id = pg_temp.t();
  delete from corrida;
  insert into corrida select (public.redeem_aliexpress_search(pg_temp.t(), 'boleto') ->> 'run')::uuid;
end $$;
create function pg_temp.guarda(p_product uuid, p_finds jsonb, p_quotes jsonb default '[]', p_error text default null, p_finished boolean default false) returns boolean language sql as $$
  select public.save_aliexpress_search(pg_temp.t(), (select r from corrida), p_product, 5, p_finds, p_quotes, 'claude-x', p_error, p_finished)
$$;
create function pg_temp.precio(p_item text, p_sku text, p_packs integer, p_price numeric, p_shipping numeric, p_stock integer default 90) returns jsonb language sql as $$
  select jsonb_build_object('item_id', p_item, 'sku_id', p_sku, 'packs', p_packs, 'state', 'ok', 'title', 'Epsilon ' || p_item, 'variant', 'Negro', 'currency', 'CLP', 'price', p_price,
    'price_has_tax', true, 'stock', p_stock, 'shipping', p_shipping, 'shipping_has_tax', true, 'days_min', 10, 'days_max', 20, 'rating', 4.8, 'sold', '900', 'store', 'Tienda ' || p_item)
$$;
create function pg_temp.hallazgo(p_item text, p_sku text, p_verdict text, p_units integer default 1, p_differs text default null, p_alike numeric default null, p_seen text default 'a') returns jsonb language sql as $$
  select jsonb_build_object('item_id', p_item, 'sku_id', p_sku, 'verdict', p_verdict, 'units', p_units, 'differs', p_differs, 'reviews', 300, 'sold', 900, 'alike', p_alike, 'seen', p_seen)
$$;

-- 2. Sigue hasta terminar la lista.
select ok(public.ask_aliexpress_search_internal(pg_temp.t()), 'se pide una búsqueda');
select is(pg_temp.pide(), 1, 'una');
select pg_temp.parte();
select ok(pg_temp.guarda(pg_temp.p(1), jsonb_build_array(
  pg_temp.hallazgo('101', '11', 'same', 1, null, 0.9), pg_temp.hallazgo('102', '21', 'same', 1, null, 0.8), pg_temp.hallazgo('103', '31', 'unsure', 1, 'color', 0.95),
  pg_temp.hallazgo('104', '', 'other', 1, 'marca')),
  jsonb_build_array(pg_temp.precio('101', '11', 2, 16000, 1000), pg_temp.precio('102', '21', 2, 18000, 0), pg_temp.precio('103', '31', 2, 9000, 0))), 'de la maza, dos seguras y una dudosa');
select is(pg_temp.fila(), array['disco:160:2.3', 'collerin:28.6', 'missinglink:12'], 'lo encontrado sale de la fila');
select ok(pg_temp.guarda(null, '[]', '[]', null, true), 'termina');
select is(pg_temp.pide(), 2, 'y pide la que sigue, sin esperar a mañana');
select pg_temp.parte();
select ok(pg_temp.guarda(pg_temp.p(3), '[]', '[]', 'timeout'), 'una que falla entera');
select ok(pg_temp.guarda(null, '[]', '[]', 'timeout', true), 'termina con error');
select is(pg_temp.pide(), 2, 'no sigue insistiendo');
update public.aliexpress_reads set search_asked_at = clock_timestamp() - interval '10 minutes', search_finished_at = clock_timestamp() - interval '9 minutes' where tenant_id = pg_temp.t();
update public.aliexpress_searches set searched_at = clock_timestamp() - interval '21 hours' where tenant_id = pg_temp.t();
select is(pg_temp.fila(), array['collerin:28.6', 'missinglink:12', 'disco:160:2.3'], 'al otro día, primero lo que nunca se buscó; la maza ya tiene una y espera la semana');
update public.aliexpress_quotes set state = 'out_of_stock' where tenant_id = pg_temp.t() and item_id in ('101', '102');
select ok('maza:32' = any (pg_temp.fila()), 'si las que hay ya no se pueden comprar, se busca otra');
update public.aliexpress_quotes set state = 'ok' where tenant_id = pg_temp.t();
update public.aliexpress_searches set searched_at = clock_timestamp() - interval '8 days' where tenant_id = pg_temp.t() and product_id = pg_temp.p(1);
select ok('maza:32' = any (pg_temp.fila()), 'y a la semana, de nuevo');
update public.aliexpress_searches set searched_at = clock_timestamp() where tenant_id = pg_temp.t();

-- 3. Apagado, como siempre.
select is(pg_temp.oferta('maza:32') #>> '{other,item_id}', '101', 'se dice la que sale menos con su envío');
select ok(not (pg_temp.oferta('maza:32') -> 'other') ? 'counts' and not pg_temp.oferta('maza:32') ? 'maybe', 'sin contarla como precio de hoy ni mostrar dudas');
create function pg_temp.compra(p_need text) returns jsonb language sql as $$
  select jsonb_build_object('ali', pg_temp.oferta(p_need), 'cost', p.cost) from public.stock_need_products m join public.products p on p.id = m.product_id where m.tenant_id = pg_temp.t() and m.need_key = p_need
$$;
select is(public.stock_need_order_cost_internal(pg_temp.compra('maza:32'), 2), 22000::numeric, 'el pedido suma el costo de la ficha');

-- 4. Encendido: la segura es lo que se pagaría, y no cambia qué se compra.
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'aliexpress_finds_count', 'on');
select is(pg_temp.oferta('maza:32') #> '{other,counts}', 'true'::jsonb, 'cuenta como precio de hoy');
select is(public.stock_need_order_cost_internal(pg_temp.compra('maza:32'), 2), 33000::numeric, 'dos a $16.000 y $1.000 de envío');
select is(public.stock_need_order_cost_internal(pg_temp.compra('maza:32') #- '{ali,other,counts}', 2), 22000::numeric, 'sólo si cuenta');
select is(public.stock_need_order_cost_internal(jsonb_set(pg_temp.compra('maza:32'), '{ali,other,stock}', '1'), 2), 22000::numeric, 'y si le alcanza el stock');
select is(public.stock_need_order_cost_internal(jsonb_set(pg_temp.compra('maza:32'), '{ali,other,units}', '4'), 2), 17000::numeric, 'de a paquetes enteros');
select is((select unit_cost from public.aliexpress_offers_internal(pg_temp.t()) where need_key = 'maza:32'), null, 'el costo con que se decide cuánto pedir no se mueve solo');
select ok(not pg_temp.oferta('maza:32') ? 'maybe', 'habiendo una segura, la dudosa no se muestra');

-- 5. Lo dudoso va aparte.
select pg_temp.parte();
select ok(pg_temp.guarda(pg_temp.p(2), jsonb_build_array(
  pg_temp.hallazgo('201', '11', 'unsure', 1, 'medida', 0.70), pg_temp.hallazgo('202', '21', 'unsure', 1, 'color', 0.93), pg_temp.hallazgo('203', '31', 'unsure', 1, null, 0.99)),
  jsonb_build_array(pg_temp.precio('201', '11', 2, 900, 0), pg_temp.precio('202', '21', 2, 1500, 500))), 'del collerín, tres dudas; una sin precio');
select is((pg_temp.oferta('collerin:28.6') -> 'maybe') - 'read_at' - 'arrives_from' - 'arrives_to' - 'title',
  '{"item_id":"202","sku_id":"21","units":1,"packs":2,"variant":"Negro","store":"Tienda 202","rating":4.8,"reviews":300,"sold":900,"stock":90,"pack_cost":1500,"shipping_cost":500,"doubt":"color"}'::jsonb,
  'la que más se parece, con su precio, quién la vende y qué falta saber');
select ok(not pg_temp.oferta('collerin:28.6') ? 'other', 'y nunca como si fuera la misma');
select is(public.stock_need_order_cost_internal(pg_temp.compra('collerin:28.6'), 2), 4000::numeric, 'no cambia lo que suma el pedido');
create function pg_temp.lee() returns text[] language sql as $$
  select array_agg((value ->> 'item_id') order by value ->> 'item_id') from jsonb_array_elements(public.aliexpress_reading_list_internal(pg_temp.t()) -> 'variants')
$$;
select is(pg_temp.lee(), array['101', '102', '201', '202'], 'cada madrugada se cotizan las seguras y las dudas que tienen precio, si no hay una segura');

-- 6. Lo dice una persona.
create function pg_temp.dice(p_product uuid, p_item text, p_sku text, p_same boolean) returns boolean language sql as $$
  select (public.aliexpress_find_decide_v1(p_product, p_item, p_sku, p_same) ->> 'ok')::boolean
$$;
set local role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"9f238000-0001-4000-8000-000000000002"}', true);
select is(pg_temp.dice(pg_temp.p(2), '202', '21', true), false, 'otro taller no la encuentra');
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"9f238000-0001-4000-8000-000000000003"}', true);
select throws_ok($$select public.aliexpress_find_decide_v1(pg_temp.p(2), '202', '21', true)$$, '42501', null, 'ni alguien que no es del equipo');
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"9f238000-0001-4000-8000-000000000001"}', true);
select is(pg_temp.dice(pg_temp.p(1), '104', '', true), false, 'una de otra marca no se confirma');
select is(pg_temp.dice(pg_temp.p(2), '202', '21', false), true, 'no es');
reset role;
select is(pg_temp.oferta('collerin:28.6') #>> '{maybe,item_id}', '201', 'sale la que sigue');
set local role authenticated;
select is(pg_temp.dice(pg_temp.p(2), '202', '21', null), true, 'se arrepiente');
reset role;
select is(pg_temp.oferta('collerin:28.6') #>> '{maybe,item_id}', '202', 'y vuelve');
select is((select confirmed_by from public.aliexpress_finds where item_id = '202'), null, 'sin dejar quién');
set local role authenticated;
select is(pg_temp.dice(pg_temp.p(2), '202', '21', true), true, 'es la misma');
reset role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is((select array[confirmed_by::text, stands::text, verdict] from public.aliexpress_finds where item_id = '202'),
  array['9f238000-0001-4000-8000-000000000001', 'true', 'unsure'], 'queda quién lo dijo, y lo que se había leído');
select is((pg_temp.oferta('collerin:28.6')) - 'read_at' - 'arrives_from' - 'arrives_to',
  '{"state":"ok","item_id":"202","sku_id":"21","units":1,"pack_cost":1500,"shipping_cost":500,"stock":90,"variant":"Negro","store":"Tienda 202","rating":4.8,"sold":"900","unit_cost":1750.00}'::jsonb,
  'y es una conocida: su precio de hoy es el costo');
select is((select unit_cost from public.aliexpress_offers_internal(pg_temp.t()) where need_key = 'collerin:28.6'), 1750::numeric, 'con eso se decide cuánto pedir');
select is(pg_temp.lee(), array['101', '102', '202'], 'se cotiza con las conocidas, y la otra duda se deja');
select is(pg_temp.busca('collerin:28.6'), null, 'y no se busca otra hasta la semana');

-- Lo que dijo una persona no lo borra una búsqueda nueva.
select pg_temp.parte();
select ok(pg_temp.guarda(pg_temp.p(2), jsonb_build_array(pg_temp.hallazgo('202', '21', 'other', 1, 'medida', 0.93, 'b'), pg_temp.hallazgo('201', '', 'other', 1, 'medida', 0.7, 'b'))), 'la publicación cambió y se miró otra vez');
select is((select array_agg(item_id || ' ' || verdict || ' ' || stands order by item_id) from public.aliexpress_finds where product_id = pg_temp.p(2) and item_id in ('201', '202')),
  array['201 other false', '202 unsure true'], 'manda lo que dijo la persona');

-- «Antes», de lo que sí se compró alguna vez.
select pg_temp.parte();
select ok(pg_temp.guarda(pg_temp.p(4), jsonb_build_array(pg_temp.hallazgo('401', '11', 'same', 2, null, 0.9)), jsonb_build_array(pg_temp.precio('401', '11', 3, 1000, 300))), 'del cierre, de a dos pares');
update public.aliexpress_finds set confirmed = true, confirmed_at = clock_timestamp() where item_id = '401';
select is((pg_temp.oferta('missinglink:12') ->> 'paid')::numeric || ' ' || (pg_temp.oferta('missinglink:12') ->> 'bought_on'), '500.00 ' || (current_date - 90), 'dice lo que se pagó y cuándo');
select is((pg_temp.oferta('missinglink:12') ->> 'unit_cost')::numeric, 550::numeric, 'y lo de hoy: tres paquetes de dos y su envío');

-- 7. Al comprarla, entra con su producto.
select is(public.aliexpress_line_parts_internal(pg_temp.t(), '401', '11'), jsonb_build_array(jsonb_build_object('product', pg_temp.p(4), 'units', 2, 'share', 1)), 'qué es y cuántas trae');
select is(public.aliexpress_line_parts_internal(pg_temp.t(), '101', '11'), null, 'la que nadie confirmó se sigue preguntando');

-- La franja del navegador.
set local role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"9f238000-0001-4000-8000-000000000001"}', true);
select is((select r ->> 'match' || ' ' || (r ->> 'need_key') from (select public.stock_cart_identify_v1('202', 'sku:21', 'Epsilon 202', 'Negro') as r) x), 'find collerin:28.6', 'reconoce la confirmada aunque se había leído con duda');
select is(pg_temp.dice(pg_temp.p(1), '101', '11', false), true, 'y si alguien dice que no es');
select ok((select not r ? 'match' from (select public.stock_cart_identify_v1('101', 'sku:11', 'Epsilon 101', 'Negro') as r) x), 'deja de reconocerla');

-- 8. El asistente lo cuenta igual.
reset role;
update public.stock_needs set rhythm = 'always', used_year = 24, used_quarter = 6 where tenant_id = pg_temp.t() and need_key = 'maza:32';
set local role authenticated;
select matches((select i ->> 'detail' from jsonb_array_elements(public.assistant_list_stock_needs_v1('maza', 'all', 20) -> 'items') i limit 1),
  'No quedó en qué publicación se compró antes. La búsqueda encontró la misma y falta confirmarla en el carro: la publicación de Tienda 102 \(nota 4,8, 300 reseñas, 900 vendidos\)', 'la encontrada');
reset role;
update public.aliexpress_finds set verdict = 'unsure', differs = 'material' where item_id = '102';
set local role authenticated;
select matches((select i ->> 'detail' from jsonb_array_elements(public.assistant_list_stock_needs_v1('maza', 'all', 20) -> 'items') i limit 1),
  'Hay una publicación de AliExpress que puede ser la misma, sin confirmar \(falta saber: (color|material)\)', 'y la dudosa, como duda');
select throws_ok($$select * from public.aliexpress_finds$$, '42501', null, 'nadie mira la tabla');
reset role;

select * from finish();
rollback;
