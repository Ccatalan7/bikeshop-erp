-- Lo que se compra desde el ERP vuelve con sus productos y sale del carro (20270101250000). Datos inventados, con rollback.
--   * Al abrir la confirmación queda dicho qué producto es cada opción; lo que ya se conoce no cambia.
--   * La compra entra con esos productos, «Por confirmar».
--   * Lo que cubre sale del carro; lo que se puso después de pagar se queda.
begin;
select no_plan();
create function pg_temp.i(n integer) returns uuid language sql immutable as $$
  select ('9f270250-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function pg_temp.soy(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', case when n is null then '{"role":"service_role"}' else jsonb_build_object('sub', pg_temp.i(n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.i(n)::text, ''), true);
$$;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.i(1), 'Taller Vuelve', 'vuelve@example.invalid', 'America/Santiago', true), (pg_temp.i(2), 'Otro Vuelve', 'otro-vuelve@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.i(n), 'authenticated', 'authenticated', 'vuelve' || n || '@example.invalid', '', now(), '{}', '{}', now(), now() from generate_series(11, 13) n;
delete from public.user_profiles where user_id in (pg_temp.i(11), pg_temp.i(12), pg_temp.i(13));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.i(11), pg_temp.i(1), 'admin', '{}', true), (pg_temp.i(12), pg_temp.i(2), 'admin', '{}', true);
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  (pg_temp.i(21), pg_temp.i(1), 'AliExpress', 'https://www.aliexpress.com/', true), (pg_temp.i(22), pg_temp.i(1), 'Distribuidora Norte', null, true);
insert into public.products (id, tenant_id, name, sku, price, cost, tax_rate, product_type, is_service, track_stock, is_active, supplier_id, inventory_qty, stock_quantity) values
  (pg_temp.i(31), pg_temp.i(1), 'DISCO EPSILON', 'V-1', 10000, 4000, 19, 'product', false, true, true, pg_temp.i(21), 0, 0),
  (pg_temp.i(32), pg_temp.i(1), 'PASTILLA EPSILON', 'V-2', 8000, 1500, 19, 'product', false, true, true, pg_temp.i(21), 0, 0),
  (pg_temp.i(33), pg_temp.i(1), 'TEE EPSILON', 'V-3', 19000, 8000, 19, 'product', false, true, true, pg_temp.i(21), 0, 0),
  (pg_temp.i(34), pg_temp.i(2), 'AJENO', 'V-4', 1000, 500, 19, 'product', false, true, true, null, 0, 0);
insert into public.stock_needs (tenant_id, need_key, label, family) values
  (pg_temp.i(1), 'disco:160', 'Disco 160', 'Frenos'), (pg_temp.i(1), 'pastillas:x', 'Pastillas X', 'Frenos'), (pg_temp.i(1), 'tee:x', 'Tee X', 'Dirección');
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year) values
  (pg_temp.i(1), pg_temp.i(31), 'disco:160', 12), (pg_temp.i(1), pg_temp.i(32), 'pastillas:x', 12), (pg_temp.i(1), pg_temp.i(33), 'tee:x', 5);
insert into public.company_settings (tenant_id, key, value) values (pg_temp.i(1), 'aliexpress_prices_mode', 'on');

-- 1. Lo que se manda a la confirmación --------------------------------------------

create function pg_temp.manda(p_items jsonb) returns integer language sql as $$ select public.note_aliexpress_checkout_v1(p_items) $$;
create function pg_temp.dicho(p_item text, p_sku text) returns text language sql as $$
  select concat_ws(' ', known.name, known.units, known.sure::text, (select count(*) from jsonb_array_elements(known.parts) part where part ->> 'product' = pg_temp.i(31)::text))
    from public.aliexpress_item_names known where known.tenant_id = pg_temp.i(1) and known.item_id = p_item and known.sku_id = p_sku $$;
select pg_temp.soy(11);
select is(pg_temp.manda(jsonb_build_array(jsonb_build_object('item_id', '1005000000000011', 'sku_id', '12000000000000011', 'product_id', pg_temp.i(31), 'units', 2))), 1, 'queda dicho qué es');
select is(pg_temp.dicho('1005000000000011', '12000000000000011'), 'DISCO EPSILON 2 true 1', 'con su producto y cuántas trae');
select is(pg_temp.manda(jsonb_build_array(
    jsonb_build_object('item_id', '1005000000000012', 'sku_id', '12000000000000012', 'product_id', pg_temp.i(32), 'units', 1),
    jsonb_build_object('item_id', '1005000000000012', 'sku_id', '12000000000000012', 'product_id', pg_temp.i(33), 'units', 1),
    jsonb_build_object('item_id', '1005000000000013', 'sku_id', '12000000000000013', 'product_id', pg_temp.i(34), 'units', 1),
    jsonb_build_object('item_id', 'algo', 'sku_id', '12000000000000013', 'product_id', pg_temp.i(31), 'units', 1),
    jsonb_build_object('item_id', '1005000000000014', 'sku_id', '12000000000000014', 'units', 1))), 0,
  'la misma opción para dos productos, el de otro taller, un número malo o sin producto no dicen nada');
select throws_ok($$select public.note_aliexpress_checkout_v1('{}')$$, '22023', 'aliexpress_checkout_invalid', 'tiene que ser una lista');
select throws_ok($$select public.note_aliexpress_checkout_v1('[]')$$, '22023', 'aliexpress_checkout_invalid', 'con algo');
select pg_temp.soy(13);
select throws_ok($$select public.note_aliexpress_checkout_v1('[{"item_id":"1005000000000011"}]')$$, '42501', null, 'una cuenta que no es del equipo no anota');
select ok(not has_function_privilege('anon', 'public.note_aliexpress_checkout_v1(jsonb)', 'execute'), 'ni nadie de afuera');

-- 2. La compra vuelve -------------------------------------------------------------

select pg_temp.soy(null);
select ok(public.store_aliexpress_connection(pg_temp.i(1), pg_temp.i(11), null, 'uso', now() + interval '30 days', 'renueva', now() + interval '60 days', 'compras@example.test', '7000005678'), 'se conecta la cuenta');
set local session_replication_role = replica;
insert into public.stock_cart_lines (tenant_id, line_key, revision, kind, supplier_id, need_key, product_id, quantity, actor_id, listing, created_at, updated_at) values
  (pg_temp.i(1), 'need:disco:160', 1, 'need', pg_temp.i(21), 'disco:160', pg_temp.i(31), 4, pg_temp.i(11), null, now() - interval '12 days', now() - interval '12 days'),
  (pg_temp.i(1), 'need:pastillas:x', 1, 'need', pg_temp.i(21), 'pastillas:x', pg_temp.i(32), 8, pg_temp.i(11), null, now() - interval '12 days', now() - interval '1 day'),
  (pg_temp.i(1), 'product:tee', 1, 'product', pg_temp.i(21), null, pg_temp.i(33), 1, pg_temp.i(11), null, now() - interval '12 days', now() - interval '12 days'),
  (pg_temp.i(1), 'listing:otra', 1, 'listing', pg_temp.i(21), null, null, 1, pg_temp.i(11),
   '{"item_id":"1005000000000015","variant_key":"sku:12000000000000015","title":"Otra","url":"https://es.aliexpress.com/item/1005000000000015.html","pack_size":1,"price":100,"shipping":0,"currency":"CLP","verdict":"unknown"}', now() - interval '12 days', now() - interval '12 days');
set local session_replication_role = origin;
create function pg_temp.carro() returns text language sql as $$
  select string_agg(c.line_key, ', ' order by c.line_key) from public.stock_cart_open_internal(pg_temp.i(1)) c $$;
select is(pg_temp.carro(), 'listing:otra, need:disco:160, need:pastillas:x, product:tee', 'cuatro cosas en el carro');

create function pg_temp.pedido(p_id text, p_total numeric, p_lines jsonb) returns jsonb language sql as $$
  select jsonb_build_object('order_id', p_id, 'status', 'WAIT_SELLER_SEND_GOODS', 'created_text', to_char((now() - interval '10 days') at time zone 'Asia/Shanghai', 'YYYY-MM-DD HH24:MI:SS'),
    'paid_text', to_char((now() - interval '10 days') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS".5Z"'), 'currency', 'CLP', 'total', p_total, 'store', 'Tienda', 'lines', p_lines, 'packages', '[]'::jsonb, 'family', true) $$;
insert into public.aliexpress_orders (tenant_id, order_id, noted_by) values (pg_temp.i(1), '8300000000015678', 'browser'), (pg_temp.i(1), '8300000000035678', 'browser'), (pg_temp.i(1), '8300000000055678', 'browser');
create temporary table corrida on commit drop as select gen_random_uuid() as r;
update public.aliexpress_reads set run_id = (select r from corrida), asked_at = now() - interval '5 minutes' where tenant_id = pg_temp.i(1);
select ok(public.store_aliexpress_reading(pg_temp.i(1), (select r from corrida), '[]', jsonb_build_array(
  pg_temp.pedido('8300000000015678', 16000, '[{"item_id":"1005000000000011","sku_id":"12000000000000011","name":"Rotor","packs":2,"paid":16000,"title":"Rotor 2 uds"}]'),
  pg_temp.pedido('8300000000035678', 6000, '[{"item_id":"1005000000000012","sku_id":"12000000000000012","name":"Pads","packs":1,"paid":6000,"title":"Pads"}]'),
  pg_temp.pedido('8300000000055678', 100, '[{"item_id":"1005000000000015","sku_id":"12000000000000015","name":"Otra","packs":1,"paid":100,"title":"Otra"}]')), true, null), 'llega lo que se pagó');
create temporary table compra on commit drop as select id from public.supplier_orders where tenant_id = pg_temp.i(1);
select is((select count(*)::integer from compra), 1, 'una compra');
select is((select array_agg(coalesce((select p.sku from public.products p where p.id = l.product_id), '?') || ' ' || l.quantity::integer || ' ' || coalesce(l.source ->> 'guess', 'no') order by l.line_no)
             from public.supplier_order_lines l where l.order_id = (select id from compra)),
  array['V-1 4 true', '? 1 no', '? 1 no'], 'lo del carro llega con su producto, por confirmar; lo demás espera que le digan qué es');
select is(pg_temp.carro(), 'need:pastillas:x, product:tee', 'lo que se compró sale del carro: por su necesidad o por su publicación');
select is(public.stock_cart_bought_internal(pg_temp.i(1), (select id from compra)), 0, 'otra lectura no saca nada más');
select is(public.stock_cart_bought_internal(pg_temp.i(2), (select id from compra)), 0, 'ni la compra de otro taller');

-- Las pastillas se decidieron después de pagar: aunque la compra las traiga, siguen.
update public.supplier_order_lines set product_id = pg_temp.i(32) where order_id = (select id from compra) and source ->> 'sku_id' = '12000000000000012';
select is(public.stock_cart_bought_internal(pg_temp.i(1), (select id from compra)), 0, 'lo que se puso después de pagar es del pedido siguiente');
update public.supplier_orders set ordered_at = now() where id = (select id from compra);
select is(public.stock_cart_bought_internal(pg_temp.i(1), (select id from compra)), 1, 'si se había puesto antes, sale');
select is(pg_temp.carro(), 'product:tee', 'queda lo que no se compró');

-- Lo que una persona ya dijo que es no lo cambia un carro.
update public.supplier_order_lines set source = source - 'guess' where order_id = (select id from compra);
select pg_temp.soy(11);
select is(pg_temp.manda(jsonb_build_array(jsonb_build_object('item_id', '1005000000000011', 'sku_id', '12000000000000011', 'product_id', pg_temp.i(33), 'units', 1))), 0, 'lo que ya se conoce no cambia');
select is(pg_temp.dicho('1005000000000011', '12000000000000011'), 'DISCO EPSILON 2 true 1', 'sigue siendo el mismo');

select * from finish();
rollback;
