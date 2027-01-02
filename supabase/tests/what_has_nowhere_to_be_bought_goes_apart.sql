-- Lo que hoy no tiene dónde comprarse va aparte de la compra de AliExpress (20270101260000). Datos inventados, con rollback.
--   * La de siempre hoy no se puede: cuenta la otra, con su paquete y su precio.
--   * Sin publicación no va ni se suma; si nada se puede comprar ahí, el pedido es como cualquiera.
--   * El repuesto de un trabajo sabe en qué publicación se compra.
begin;
select no_plan();
create function pg_temp.i(n integer) returns uuid language sql immutable as $$
  select ('9f270260-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
delete from public.aliexpress_sales;
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values (pg_temp.i(1), 'Taller Aparte', 'aparte@example.invalid', 'America/Santiago', true);
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  (pg_temp.i(21), pg_temp.i(1), 'AliExpress', 'https://es.aliexpress.com', true), (pg_temp.i(22), pg_temp.i(1), 'Distribuidora Inventada', null, true);
insert into public.products (id, tenant_id, name, sku, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id) values
  (pg_temp.i(31), pg_temp.i(1), 'Maza Zeta', 'Z-1', 0, 0, 60000, 11000, true, false, pg_temp.i(21)),
  (pg_temp.i(32), pg_temp.i(1), 'Disco Zeta 180', 'Z-2', 0, 0, 25000, 7900, true, false, pg_temp.i(21)),
  (pg_temp.i(33), pg_temp.i(1), 'Collerín Zeta', 'Z-3', 0, 0, 4500, 2200, true, false, pg_temp.i(21)),
  (pg_temp.i(34), pg_temp.i(1), 'Cámara Zeta', 'Z-4', 0, 0, 6000, 2500, true, false, pg_temp.i(22));
insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, rhythm, weekly_mean, weekly_variance, raw_weekly_mean) values
  (pg_temp.i(1), 'maza:32', 'Maza 32', 'Mazas', false, 26, 7, 12, 'always', 0.5, 0.5, 0.5),
  (pg_temp.i(1), 'disco:180', 'Disco 180', 'Frenos', false, 26, 7, 12, 'always', 0.5, 0.5, 0.5),
  (pg_temp.i(1), 'collerin:28.6', 'Collerín 28,6', 'Tijas', false, 26, 7, 12, 'always', 0.5, 0.5, 0.5),
  (pg_temp.i(1), 'camara:29', 'Cámara 29', 'Ruedas', false, 26, 7, 12, 'always', 0.5, 0.5, 0.5);
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year) values
  (pg_temp.i(1), pg_temp.i(31), 'maza:32', 26), (pg_temp.i(1), pg_temp.i(32), 'disco:180', 26), (pg_temp.i(1), pg_temp.i(33), 'collerin:28.6', 26), (pg_temp.i(1), pg_temp.i(34), 'camara:29', 26);
insert into public.aliexpress_finds (tenant_id, product_id, item_id, sku_id, verdict, units, reviews, sold, seen) values
  (pg_temp.i(1), pg_temp.i(31), '201', '11', 'same', 1, 300, 900, 'a'), (pg_temp.i(1), pg_temp.i(32), '202', '21', 'same', 2, 300, 900, 'a');
insert into public.aliexpress_quotes (tenant_id, item_id, sku_id, packs, state, currency, price, price_has_tax, shipping, shipping_has_tax, stock, rating, sold, days_min, days_max, read_at) values
  (pg_temp.i(1), '201', '11', 1, 'ok', 'CLP', 22000, true, 900, true, 50, 4.8, '900', 12, 20, now()),
  (pg_temp.i(1), '202', '21', 1, 'ok', 'CLP', 16000, true, 0, true, 50, 4.8, '900', 12, 20, now());
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.i(1), 'stock_forecast_mode', 'on'), (pg_temp.i(1), 'aliexpress_prices_mode', 'on'), (pg_temp.i(1), 'aliexpress_finds_mode', 'on'), (pg_temp.i(1), 'aliexpress_finds_count', 'on');
insert into public.stock_cart_lines (tenant_id, line_key, revision, kind, supplier_id, need_key, product_id, quantity) values
  (pg_temp.i(1), 'need:maza:32', 1, 'need', pg_temp.i(21), 'maza:32', pg_temp.i(31), 1), (pg_temp.i(1), 'need:disco:180', 1, 'need', pg_temp.i(21), 'disco:180', pg_temp.i(32), 3),
  (pg_temp.i(1), 'need:collerin:28.6', 1, 'need', pg_temp.i(21), 'collerin:28.6', pg_temp.i(33), 2), (pg_temp.i(1), 'need:camara:29', 1, 'need', pg_temp.i(22), 'camara:29', pg_temp.i(34), 4);
-- AliExpress no cobra IVA aparte: su precio ya es el final.
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, subtotal, net_amount, total, paid_amount, tax_treatment, items) values
  (pg_temp.i(51), pg_temp.i(1), 'AE-1', pg_temp.i(21), 'AliExpress', now() - interval '60 days', 'paid', 1000, 1000, 1000, 1000, 'no_tax', '[]');
set local session_replication_role = origin;

create function pg_temp.pedido(p_supplier integer) returns text language sql as $$
  select concat_ws(' ', o.things, o.units, o.payable::integer, 'aparte ' || (select string_agg((n ->> 'label') || ' ' || (n ->> 'suggest'), ', ') from jsonb_array_elements(o.apart) n))
    from public.stock_orders_internal(pg_temp.i(1)) o where o.supplier_id = pg_temp.i(p_supplier) $$;

-- 1. Dónde se compra --------------------------------------------------------------

select is(array[public.aliexpress_instead_internal('{"state":"item_gone","other":{"item_id":"9","units":2,"stock":3}}', 6) ->> 'item_id',
                public.aliexpress_instead_internal('{"state":"item_gone","other":{"item_id":"9","units":2,"stock":3}}', 7) ->> 'item_id',
                public.aliexpress_instead_internal('{"state":"item_gone","other":{"item_id":"9","units":2,"stock":3}}') ->> 'item_id',
                public.aliexpress_instead_internal('{"state":"ok","other":{"item_id":"9","units":2,"stock":30}}', 2) ->> 'item_id',
                public.aliexpress_instead_internal('{"state":"unread","other":{"item_id":"9","units":2,"stock":30}}', 2) ->> 'item_id',
                public.aliexpress_instead_internal('{"other":{"item_id":"9","units":2,"stock":30}}', 2) ->> 'item_id',
                public.aliexpress_instead_internal('{"other":{"item_id":"9","counts":true,"units":2,"stock":30}}', 2) ->> 'item_id',
                public.aliexpress_instead_internal('{"maybe":{"item_id":"9","units":2,"stock":30}}', 2) ->> 'item_id', public.aliexpress_instead_internal(null, 2) ->> 'item_id'],
  array['9', null, '9', null, null, null, '9', null, null], 'la otra, sólo si en la de siempre no se puede o si cuenta, y si le quedan');
select is(array[public.stock_need_order_cost_internal('{"cost":700,"ali":{"state":"out_of_stock","units":1,"other":{"units":2,"stock":9,"pack_cost":1500,"list_cost":1800,"shipping_cost":100}}}', 3),
                public.stock_need_order_list_internal('{"cost":700,"ali":{"state":"out_of_stock","units":1,"other":{"units":2,"stock":9,"pack_cost":1500,"list_cost":1800,"shipping_cost":100}}}', 3),
                public.stock_need_order_cost_internal('{"cost":700,"ali":{"state":"out_of_stock","units":1,"other":{"units":2,"stock":1,"pack_cost":1500,"shipping_cost":100}}}', 3)],
  array[3100, 3700, 2100]::numeric[], 'se suma lo de la otra, con sus paquetes; si no alcanza, el costo de la ficha');
select is(array[public.stock_need_pack_internal('{"ali":{"state":"out_of_stock","units":1,"other":{"units":4}}}'), public.stock_need_pack_internal('{"ali":{"state":"ok","units":1,"other":{"units":4}}}'),
                public.stock_need_pack_internal('{"ali":{"state":"out_of_stock","units":6}}'), public.stock_need_pack_internal('{"cost":1}')], array[4, 1, 1, 1], 'y viene de a las que trae ésa');
select is(public.aliexpress_found_cost_internal('{"state":"sku_gone","other":{"units":2,"packs":1,"pack_cost":1500,"shipping_cost":100}}'), 800::numeric, 'decide con lo que cuesta ahí');

-- 2. Lo que no va -----------------------------------------------------------------

select is(pg_temp.pedido(21), '2 4 54900 aparte Collerín 28,6 2', 'el collerín sin publicación no va ni se suma');
select is(pg_temp.pedido(22), '1 4 11900', 'a otro proveedor se le pide todo');
select is((select jsonb_path_query_array(o.needs, '$[*].label') from public.stock_orders_internal(pg_temp.i(1)) o where o.supplier_id = pg_temp.i(21)), '["Maza 32", "Disco 180"]'::jsonb, 'las cosas que se nombran son las que van');
set local session_replication_role = replica;
update public.aliexpress_quotes set state = 'out_of_stock' where tenant_id = pg_temp.i(1);
set local session_replication_role = origin;
select is(pg_temp.pedido(21), '3 6 39100', 'si nada se puede comprar ahí, es un pedido como cualquiera');
set local session_replication_role = replica;
update public.aliexpress_quotes set state = 'ok' where tenant_id = pg_temp.i(1) and item_id = '202';
set local session_replication_role = origin;
select is(pg_temp.pedido(21), '1 3 32000 aparte Maza 32 1, Collerín 28,6 2', 'lo agotado queda aparte con lo que no tiene');

-- De una publicación no se compra más de lo que le queda (20270101270000).
select is(array[public.aliexpress_sells_internal('{"state":"ok","units":2,"stock":4}', 8), public.aliexpress_sells_internal('{"state":"ok","units":2,"stock":4}', 9),
                public.aliexpress_sells_internal('{"state":"ok","units":2}', 900), public.aliexpress_sells_internal('{"state":"out_of_stock","units":2}', 1), public.aliexpress_sells_internal(null, 1)],
  array[true, false, true, false, false], 'hasta lo que queda, y sin saberlo no se descarta');
select is(array[public.stock_need_order_cost_internal('{"ali":{"state":"ok","units":2,"stock":1,"pack_cost":900,"shipping_cost":0,"other":{"units":2,"stock":90,"pack_cost":1000,"list_cost":1200,"shipping_cost":50}}}', 4),
                public.stock_need_order_list_internal('{"ali":{"state":"ok","units":2,"stock":1,"pack_cost":900,"shipping_cost":0,"other":{"units":2,"stock":90,"pack_cost":1000,"list_cost":1200,"shipping_cost":50}}}', 4),
                public.stock_need_order_cost_internal('{"ali":{"state":"ok","units":2,"stock":2,"pack_cost":900,"shipping_cost":0,"other":{"units":2,"stock":90,"pack_cost":1000,"shipping_cost":50}}}', 4)],
  array[2050, 2450, 1800]::numeric[], 'si en la de siempre no quedan tantos, se compra y se suma la otra');
set local session_replication_role = replica;
update public.aliexpress_quotes set state = 'ok', stock = 1 where tenant_id = pg_temp.i(1);
set local session_replication_role = origin;
select is(pg_temp.pedido(21), '1 1 22900 aparte Disco 180 3, Collerín 28,6 2', 'con un solo paquete no alcanza para tres discos');
-- Alguien eligió otra publicación para los discos, y se agotó: vuelven a faltar.
set local session_replication_role = replica;
update public.aliexpress_quotes set stock = 50 where tenant_id = pg_temp.i(1);
delete from public.stock_cart_lines where tenant_id = pg_temp.i(1) and need_key = 'disco:180';
insert into public.stock_cart_lines (tenant_id, line_key, revision, kind, supplier_id, need_key, quantity, listing) values
  (pg_temp.i(1), 'listing:disco', 1, 'listing', pg_temp.i(21), 'disco:180', 90,
   '{"item_id":"1005000000000303","variant_key":"sku:12000000303","title":"Disco elegido","url":"https://www.aliexpress.com/item/1005000000000303.html","pack_size":1,"price":9000,"shipping":0,"currency":"CLP","verdict":"match"}');
insert into public.aliexpress_quotes (tenant_id, item_id, sku_id, packs, state, currency, price, price_has_tax, shipping, shipping_has_tax, stock, rating, sold, days_min, days_max, read_at) values
  (pg_temp.i(1), '1005000000000303', '12000000303', 1, 'ok', 'CLP', 9000, true, 0, true, 500, 4.8, '900', 12, 20, now());
set local session_replication_role = origin;
create function pg_temp.discos() returns integer language sql as $$
  select (n ->> 'suggest')::integer from public.stock_orders_internal(pg_temp.i(1)) o cross join lateral jsonb_array_elements(o.needs) n
   where o.supplier_id = pg_temp.i(21) and n ->> 'key' = 'disco:180' and n ->> 'suggest' <> '90' $$;
select is(pg_temp.discos(), null, 'la publicación elegida cubre lo que falta');
set local session_replication_role = replica;
update public.aliexpress_quotes set state = 'out_of_stock' where tenant_id = pg_temp.i(1) and item_id = '1005000000000303';
set local session_replication_role = origin;
select cmp_ok(pg_temp.discos(), '>', 0, 'agotada, se vuelve a proponer la de siempre');
set local session_replication_role = replica;
update public.aliexpress_quotes set state = 'ok', price = null where tenant_id = pg_temp.i(1) and item_id = '1005000000000303';
set local session_replication_role = origin;
select is(pg_temp.discos(), null, 'de la que no se alcanzó a leer no se sabe: no se pide dos veces');

-- 3. Lo que se dice ---------------------------------------------------------------

select ok(public.assistant_supplier_carts_internal(pg_temp.i(1))::text like '%Aparte, sin publicación donde comprarlo y fuera de ese total: %Collerín 28,6 × 2%', 'el asistente dice qué falta encontrar');
select ok(public.assistant_supplier_carts_internal(pg_temp.i(1))::text not like '%Cámara%Aparte%', 'y de los demás no dice nada');

select * from finish();
rollback;
