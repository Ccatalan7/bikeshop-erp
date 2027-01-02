-- El pedido de AliExpress se decide y se suma con lo que se paga (20270101240000). Datos inventados, con rollback.
--   * Lo encontrado que cuenta decide cuánto deja cada unidad y de a cuántas viene.
--   * Con la campaña abierta se resta el código que ese total alcanza, no un promedio.
begin;
select no_plan();
create function pg_temp.i(n integer) returns uuid language sql immutable as $$
  select ('9f270240-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
-- Las campañas de verdad dependen del día en que corre la prueba.
delete from public.aliexpress_sales;
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values (pg_temp.i(1), 'Taller Decide', 'decide@example.invalid', 'America/Santiago', true);
insert into public.suppliers (id, tenant_id, name, website, is_active) values (pg_temp.i(21), pg_temp.i(1), 'AliExpress', 'https://es.aliexpress.com', true);
insert into public.products (id, tenant_id, name, sku, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id) values
  (pg_temp.i(31), pg_temp.i(1), 'Maza Epsilon', 'D-1', 0, 0, 25000, 11000, true, false, pg_temp.i(21)),
  (pg_temp.i(32), pg_temp.i(1), 'Disco Epsilon 180', 'D-2', 0, 0, 25000, 7900, true, false, pg_temp.i(21)),
  (pg_temp.i(33), pg_temp.i(1), 'Collerín Epsilon', 'D-3', 0, 0, 4500, 2200, true, false, pg_temp.i(21));
insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, rhythm, weekly_mean, weekly_variance, raw_weekly_mean) values
  (pg_temp.i(1), 'maza:32', 'Maza 32', 'Mazas', false, 26, 7, 12, 'always', 0.5, 0.5, 0.5),
  (pg_temp.i(1), 'disco:180', 'Disco 180', 'Frenos', false, 26, 7, 12, 'always', 0.5, 0.5, 0.5),
  (pg_temp.i(1), 'collerin:28.6', 'Collerín 28,6', 'Tijas', false, 26, 7, 12, 'always', 0.5, 0.5, 0.5);
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year) values
  (pg_temp.i(1), pg_temp.i(31), 'maza:32', 26), (pg_temp.i(1), pg_temp.i(32), 'disco:180', 26), (pg_temp.i(1), pg_temp.i(33), 'collerin:28.6', 26);
insert into public.aliexpress_finds (tenant_id, product_id, item_id, sku_id, verdict, units, reviews, sold, seen) values
  (pg_temp.i(1), pg_temp.i(31), '101', '11', 'same', 1, 300, 900, 'a'), (pg_temp.i(1), pg_temp.i(32), '102', '21', 'same', 2, 300, 900, 'a');
insert into public.aliexpress_quotes (tenant_id, item_id, sku_id, packs, state, currency, price, price_has_tax, shipping, shipping_has_tax, stock, rating, sold, days_min, days_max, read_at) values
  (pg_temp.i(1), '101', '11', 1, 'ok', 'CLP', 22000, true, 900, true, 50, 4.8, '900', 12, 20, now()),
  (pg_temp.i(1), '102', '21', 1, 'ok', 'CLP', 16000, true, 0, true, 50, 4.8, '900', 12, 20, now());
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.i(1), 'stock_forecast_mode', 'on'), (pg_temp.i(1), 'aliexpress_prices_mode', 'on'), (pg_temp.i(1), 'aliexpress_finds_mode', 'on');
set local session_replication_role = origin;

create function pg_temp.pide(p_need text) returns integer language sql as $$
  select n.suggest from public.stock_needs_now_internal(pg_temp.i(1)) n where n.need_key = p_need $$;
create function pg_temp.compra(p_need text) returns jsonb language sql as $$
  select n.buy from public.stock_needs_now_internal(pg_temp.i(1)) n where n.need_key = p_need $$;

select ok(not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r,
    unnest(array['public.aliexpress_found_cost_internal(jsonb)', 'public.stock_need_pack_internal(jsonb)', 'public.stock_need_whole_packs_internal(jsonb,integer)',
                 'public.stock_need_order_list_internal(jsonb,numeric)', 'public.stock_orders_internal(uuid,jsonb,timestamptz)']) f
  where has_function_privilege(r, f, 'execute')), 'nadie las llama directo');

-- 1. Con qué se decide ------------------------------------------------------------

create temporary table antes on commit drop as select n.need_key, n.suggest from public.stock_needs_now_internal(pg_temp.i(1)) n;
select cmp_ok(pg_temp.pide('maza:32'), '>', 0, 'apagado, la maza conviene con el costo de la ficha');

insert into public.company_settings (tenant_id, key, value) values (pg_temp.i(1), 'aliexpress_finds_count', 'on');
select is(pg_temp.pide('maza:32'), 0, 'a $22.900 deja menos de lo que cuesta: no se propone');
select is((pg_temp.compra('maza:32') ->> 'cost')::numeric::integer, 11000, 'el costo de antes se sigue mostrando como «antes»');
select is(public.aliexpress_found_cost_internal(pg_temp.compra('maza:32') -> 'ali'), 22900::numeric, 'y el de hoy, con su envío');
select ok(pg_temp.pide('disco:180') > 0 and pg_temp.pide('disco:180') % 2 = 0, 'lo que viene de a dos se pide de a dos');
select is(pg_temp.pide('collerin:28.6'), (select suggest from antes where need_key = 'collerin:28.6'), 'lo que no se ha encontrado sigue con su costo');
update public.products set price = 60000 where id = pg_temp.i(31);
select cmp_ok(pg_temp.pide('maza:32'), '>', 0, 'si al precio de hoy deja, vuelve');

select is(public.aliexpress_found_cost_internal('{"other":{"counts":true,"pack_cost":16000,"shipping_cost":1000,"packs":2,"units":4}}'), 4125::numeric, 'por unidad, con los paquetes que se cotizaron');
select is(public.aliexpress_found_cost_internal('{"maybe":{"pack_cost":1,"shipping_cost":1,"packs":1,"units":1}}'), null, 'lo dudoso no decide');
select is(array[public.stock_need_whole_packs_internal('{"ali":{"state":"ok","units":4}}', 9), public.stock_need_whole_packs_internal('{"ali":{"state":"out_of_stock","units":4}}', 9),
                public.stock_need_whole_packs_internal('{"ali":{"other":{"counts":true,"units":2}}}', 3), public.stock_need_whole_packs_internal('{"ali":{"other":{"units":2}}}', 3),
                public.stock_need_whole_packs_internal(null, 3), public.stock_need_whole_packs_internal('{"ali":{"other":{"counts":true,"units":2}}}', 0)],
  array[12, 9, 4, 3, 3, 0], 'de un paquete no se compra una parte');

-- 2. Cada cosa a su precio y el cupón aparte ---------------------------------------

select is(array[public.stock_need_order_list_internal('{"ali":{"state":"ok","units":2,"pack_cost":900,"list_cost":1000,"shipping_cost":50}}', 3),
                public.stock_need_order_list_internal('{"ali":{"state":"ok","units":2,"pack_cost":900,"shipping_cost":50}}', 3),
                public.stock_need_order_list_internal('{"ali":{"other":{"counts":true,"units":1,"pack_cost":900,"list_cost":1000,"shipping_cost":50}}}', 2),
                public.stock_need_order_list_internal('{"cost":700}', 2)], array[2050, 1850, 2050, 1400]::numeric[], 'el precio de la página, con sus paquetes y su envío');

-- Dos necesidades sin hacer cuentas: lo que alguien puso en el carro.
set local session_replication_role = replica;
insert into public.stock_cart_lines (tenant_id, line_key, revision, kind, supplier_id, need_key, product_id, quantity) values
  (pg_temp.i(1), 'need:maza:32', 1, 'need', pg_temp.i(21), 'maza:32', pg_temp.i(31), 2), (pg_temp.i(1), 'need:disco:180', 1, 'need', pg_temp.i(21), 'disco:180', pg_temp.i(32), 4),
  (pg_temp.i(1), 'need:collerin:28.6', 1, 'need', pg_temp.i(21), 'collerin:28.6', pg_temp.i(33), 1);
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, subtotal, net_amount, total, paid_amount, tax_treatment, items) values
  (pg_temp.i(51), pg_temp.i(1), 'AE-1', pg_temp.i(21), 'AliExpress', now() - interval '60 days', 'paid', 1000, 1000, 1000, 1000, 'no_tax', '[]');
set local session_replication_role = origin;
create function pg_temp.campana(p_from integer, p_to integer, p_coupons jsonb) returns void language sql as $$
  delete from public.aliexpress_sales;
  insert into public.aliexpress_sales (starts_on, ends_on, name, state, off, coupons)
  select shop.day + p_from, shop.day + p_to, 'Inventada', 'seen', 0.10, p_coupons from (select (now() at time zone 'America/Santiago')::date as day) shop $$;
create function pg_temp.pedido() returns text language sql as $$
  select concat_ws(' ', o.things, o.payable::integer, o.listed::integer, o.coupon ->> 'code') from public.stock_orders_internal(pg_temp.i(1)) o where o.supplier_id = pg_temp.i(21) $$;
-- Dos mazas a $22.000 y un envío, y dos paquetes de discos a $16.000: $76.900. El collerín no tiene publicación y no va en la compra (20270101260000).
select is(pg_temp.pedido(), '2 76900 76900', 'sin campaña, a su precio');
select pg_temp.campana(5, 9, '[{"code":"A","off":5000,"over":40000}]');
select is(pg_temp.pedido(), '2 69300 76900', 'con una que viene, el promedio que se espera');
select pg_temp.campana(-1, 3, '[]');
select is(pg_temp.pedido(), '2 69300 76900', 'abierta y sin sus códigos a la vista, también');
select pg_temp.campana(-1, 3, '[{"code":"A","off":5000,"over":40000},{"code":"B","off":9000,"over":64621},{"code":"C","off":20000,"over":90000}]');
-- $76.900 son $64.621 sin IVA: alcanza justo el segundo, que baja $10.710 con su IVA.
select is(pg_temp.pedido(), '2 66190 76900 B', 'abierta, el código que alcanza y no un promedio');
update public.stock_cart_lines set quantity = 2 where tenant_id = pg_temp.i(1) and need_key = 'disco:180';
select is(pg_temp.pedido(), '2 54950 60900 A', 'con menos, el anterior');
select pg_temp.campana(-1, 3, '[{"code":"C","off":20000,"over":90000}]');
select is(pg_temp.pedido(), '2 60900 60900', 'sin llegar a ninguno, no baja nada');

-- 3. El pedido que se presenta ----------------------------------------------------

select pg_temp.campana(-1, 3, '[{"code":"A","off":5000,"over":40000}]');
select is((select concat_ws(' ', t.payable::integer, t.sale #>> '{coupon,code}', t.sale ->> 'saves') from public.stock_supplier_turns_internal(pg_temp.i(1)) t where t.supplier_id = pg_temp.i(21)),
  '54950 A 5950', 'dice lo mismo, con su código y cuánto baja');
select is((select o.coupon from public.stock_orders_internal(pg_temp.i(1), null, now() + interval '20 days') o where o.supplier_id = pg_temp.i(21)), null, 'mirado un día sin campaña no hay código');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.i(1), 'aliexpress_prices_mode', 'off') on conflict (tenant_id, key) do update set value = 'off';
select ok(pg_temp.pedido() not like '% A', 'sin los precios de hoy no se resta un cupón');

select * from finish();
rollback;
