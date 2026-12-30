-- Una compra de AliExpress entra sola (20261228220000). Datos sintéticos, con rollback.
--   * Un número basta: los pedidos pagados en el mismo segundo son una compra.
--   * Cada variante trae sus productos si alguien ya lo dijo; la que no, dice
--     cuántas trae el paquete y espera que le digan cuál es.
--   * En camino, llegó y la caja: con su número, su fecha y su pago.
--   * La que alguien registró a mano no se repite, y lo que le faltó queda aparte.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select 'a11e0000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.p(n text) returns uuid language sql immutable as $$ select ('a11e0000-0000-4000-8000-0000000001' || n)::uuid $$;
create function pg_temp.s(n text) returns uuid language sql immutable as $$ select ('a11e0000-0000-4000-8000-0000000003' || n)::uuid $$;
create function pg_temp.entra(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{"role":"service_role"}' else jsonb_build_object('sub', p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true);
$$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.t(), 'Taller Compra', 'compra-ali@example.invalid', 'America/Santiago', true),
  ('a11e0000-0000-4000-8000-000000000002', 'Otro Taller', 'otro-ali@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('a11e0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'admin-ali@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('a11e0000-0000-4000-8000-000000000093', 'authenticated', 'authenticated', 'ajeno-ali@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id::text like 'a11e0000-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('a11e0000-0000-4000-8000-000000000091', pg_temp.t(), 'admin', '{}', true),
  ('a11e0000-0000-4000-8000-000000000093', 'a11e0000-0000-4000-8000-000000000002', 'admin', '{}', true);
insert into public.purchase_receipt_control_settings (tenant_id, control_mode, activated_at, activated_by) values
  (pg_temp.t(), 'enforce', now(), 'a11e0000-0000-4000-8000-000000000091') on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  (pg_temp.s('01'), pg_temp.t(), 'AliExpress', 'https://www.aliexpress.com/', true),
  (pg_temp.s('02'), pg_temp.t(), 'Otro proveedor', 'https://otro.test/', true);
insert into public.products (id, tenant_id, name, sku, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock, is_set, is_active, supplier_id, inventory_qty, stock_quantity) values
  (pg_temp.p('11'), pg_temp.t(), 'PASTILLA B01', 'AL-11', 8000, 1400, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('01'), 2, 2),
  (pg_temp.p('12'), pg_temp.t(), 'CALIPER DELANTERO', 'AL-12', 12000, 4500, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('01'), 0, 0),
  (pg_temp.p('13'), pg_temp.t(), 'CALIPER TRASERO', 'AL-13', 12000, 4500, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('01'), 0, 0),
  (pg_temp.p('14'), pg_temp.t(), 'TEE ROJA', 'AL-14', 19000, 8000, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('01'), 0, 0),
  (pg_temp.p('15'), pg_temp.t(), 'JUEGO DE DIRECCION', 'AL-15', 25000, 7000, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('01'), 0, 0);
insert into public.stock_needs (tenant_id, need_key, label, family) values (pg_temp.t(), 'pastillas:b01', 'Pastillas B01', 'Frenos'), (pg_temp.t(), 'tee:roja', 'Tee roja', 'Dirección');
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values
  (pg_temp.t(), pg_temp.p('11'), 'pastillas:b01', 60, '2026-09-28', 1400, pg_temp.s('01')), (pg_temp.t(), pg_temp.p('14'), 'tee:roja', 5, null, 8000, pg_temp.s('01'));

-- Dos variantes que ya se identificaron al registrar una compra: un paquete de
-- cuatro y un juego delantero y trasero.
set local session_replication_role = replica;
insert into public.supplier_variant_resolution_revisions (id, tenant_id, supplier_id, listing_id, variant_key, revision_number, state, resolution_kind, option_evidence_hash, option_pack_count,
  option_unit_class, pack_evidence_conflict, edge_set_hash, operation_id, request_fingerprint, decision_source, decision_evidence, decision_evidence_hash)
select v.id::uuid, pg_temp.t(), pg_temp.s('01'), v.listing, v.variant, 1, 'active', v.kind, repeat('a', 64), v.pack, v.unit, false, repeat('b', 64), gen_random_uuid(), repeat('c', 64), 'operator_confirmed', '{}', repeat('d', 64)
  from (values ('a11e0000-0000-4000-8000-000000000401', '1005000000000011', 'sku:111', 'single', 4, 'pair'),
               ('a11e0000-0000-4000-8000-000000000402', '1005000000000012', 'sku:222', 'composite', null, 'unknown')) v(id, listing, variant, kind, pack, unit);
insert into public.supplier_variant_resolution_edges (tenant_id, revision_id, edge_ordinal, product_id, catalog_units_per_purchase, allocation_ratio, component_role) values
  (pg_temp.t(), 'a11e0000-0000-4000-8000-000000000401', 1, pg_temp.p('11'), 1, 1, 'catalog_product'),
  (pg_temp.t(), 'a11e0000-0000-4000-8000-000000000402', 1, pg_temp.p('12'), 1, 0.5, 'front'),
  (pg_temp.t(), 'a11e0000-0000-4000-8000-000000000402', 2, pg_temp.p('13'), 1, 0.5, 'rear');
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, subtotal, net_amount, total, paid_amount, tax_treatment, items) values
  ('a11e0000-0000-4000-8000-0000000005f1', pg_temp.t(), 'AE010126', pg_temp.s('01'), 'AliExpress', now() - interval '60 days', 'paid', 10000, 10000, 10000, 10000, 'no_tax',
   '[{"product_name":"x","source_order_numbers":["8300000000905678"]},{"product_name":"y"}]');
set local session_replication_role = origin;

-- 1. Leer lo que dice un pedido ---------------------------------------------------

select is(public.aliexpress_moment_internal('2026-11-14 08:00:21'), '2026-11-14 00:00:21+00'::timestamptz, 'la hora de un pedido es la de China');
select is(public.aliexpress_moment_internal('2026-11-13T16:00:32.098-08:00[America/Los_Angeles]'), '2026-11-14 00:00:32.098+00'::timestamptz, 'la del pago trae su zona');
select is(public.aliexpress_moment_internal('ayer'), null, 'otra cosa no es una hora');
select is((select array_agg(coalesce(public.supplier_pack_internal(t), 0) order by n) from unnest(array[
    'Color:Resin 4Pairs', 'Color:for BH59-10pcs', '4/10/50pcs Bicycle Brake Olive', '2pcs 163110 2RS Bearing 16x31x10', 'Luz para bicicleta A 1 unidad',
    'Color: Front-Rear Calipers', 'Semi-metal de 8 pares', '2 Piston 3 Finger', null]) with ordinality x(t, n)),
  array[4, 10, 0, 2, 1, 0, 8, 0, 0], 'cuántas trae el paquete, sólo si lo dice una vez');

-- 2. El primer número -------------------------------------------------------------

select pg_temp.entra('a11e0000-0000-4000-8000-000000000091');
select throws_ok($$select public.follow_aliexpress_order_v1('8300000000015678')$$, '55000', 'aliexpress_not_connected', 'sin la cuenta conectada no se puede leer');
select pg_temp.entra(null);
select ok(public.store_aliexpress_connection(pg_temp.t(), 'a11e0000-0000-4000-8000-000000000091', null, 'uso', now() + interval '30 days', 'renueva', now() + interval '60 days', 'compras@example.test', '7000005678'), 'se conecta la cuenta');
update public.aliexpress_reads set asked_at = now() - interval '1 day';
delete from net.http_request_queue;
create function pg_temp.pedidas() returns integer language sql stable as $$ select count(*)::integer from net.http_request_queue where url like '%/aliexpress-catalog' $$;

select pg_temp.entra('a11e0000-0000-4000-8000-000000000091');
select throws_ok($$select public.follow_aliexpress_order_v1('hola')$$, '22023', 'aliexpress_order_number_missing', 'sin número no hay qué leer');
select throws_ok($$select public.follow_aliexpress_order_v1('https://es.aliexpress.com/item/1005000000000011.html')$$, '22023', 'aliexpress_order_not_ours', 'una publicación no es un pedido');
select is(public.follow_aliexpress_order_v1('Pedido nº 8300000000035678 · https://www.aliexpress.com/p/order/detail.html?orderId=8300000000035678'),
  '{"number": "8300000000035678", "state": "reading"}'::jsonb, 'pegado con su enlace, se empieza a leer');
select is(pg_temp.pedidas(), 1, 'y se pide la lectura');
select pg_temp.entra('a11e0000-0000-4000-8000-000000000093');
select throws_ok($$select public.aliexpress_purchase_v1('8300000000035678')$$, 'P0002', null, 'otro taller no lo ve');

select pg_temp.entra(null);
select is(public.note_aliexpress_notice('7000009999', '8300000000015678', 'OrderCreated'), false, 'el aviso de otra cuenta no es nuestro');
select is(public.note_aliexpress_notice('7000005678', '1005000000000011', 'OrderCreated'), false, 'ni un número que no es de la cuenta');
select is(public.note_aliexpress_notice('7000005678', '8300000000015678', 'PaymentAuthorized'), true, 'el nuestro se anota');
select is((select noted_by || ' ' || notice from public.aliexpress_orders where order_id = '8300000000015678'), 'notice PaymentAuthorized', 'con lo que dijo');
select is(pg_temp.pedidas(), 1, 'los avisos juntos esperan la misma lectura');

-- Un correo.
insert into public.mail_mailboxes (id, tenant_id, address, provider, is_active) values ('a11e0000-0000-4000-8000-0000000006a1', pg_temp.t(), 'taller@example.invalid', 'zoho', true);
insert into public.mail_messages (tenant_id, mailbox_id, provider_message_id, direction, subject, body_text, received_at, from_address)
select pg_temp.t(), 'a11e0000-0000-4000-8000-0000000006a1', v.id, 'in', v.subject, v.body, now(), v.who
  from (values ('m1', 'Su cupón', 'Pedido 8300000000955678 atrasado', 'aviso@notice.aliexpress.com'), ('m2', 'Factura', '8300000000975678', 'aviso@otra-tienda.example')) v(id, subject, body, who);

-- 3. La compra --------------------------------------------------------------------

create temporary table boleto on commit drop as select 'x'::text as r;
create function pg_temp.guarda(p_orders jsonb) returns boolean language plpgsql as $$
declare v_run uuid := gen_random_uuid();
begin
  update public.aliexpress_reads set run_id = v_run, asked_at = now() - interval '5 minutes' where tenant_id = pg_temp.t();
  return public.store_aliexpress_reading(pg_temp.t(), v_run, '[]', p_orders, true, null);
end $$;
create function pg_temp.pedido(p_id text, p_total numeric, p_lines jsonb, p_more jsonb default '{}') returns jsonb language sql immutable as $$
  select jsonb_build_object('order_id', p_id, 'status', 'WAIT_BUYER_ACCEPT_GOODS', 'logistics_status', 'SELLER_SEND_GOODS', 'created_text', to_char((now() - interval '10 days') at time zone 'Asia/Shanghai', 'YYYY-MM-DD HH24:MI:SS'),
    'paid_text', to_char((now() - interval '10 days') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS".5Z"'), 'currency', 'CLP', 'total', p_total, 'store', 'Tienda', 'lines', p_lines, 'packages', '[]'::jsonb) || p_more $$;
-- El camino de un paquete, contado desde hoy: el pedido es de hace diez días, y con fechas escritas la prueba fallaba al pasar la semana.
create function pg_temp.hace(p_days integer) returns text language sql stable as $$
  select to_char((date_trunc('hour', now()) - make_interval(days => p_days)) at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') $$;
create function pg_temp.ref() returns text language sql stable as $$
  select 'AE' || to_char((date_trunc('second', now() - interval '10 days')) at time zone 'America/Santiago', 'DDMMYY') $$;

select is((public.aliexpress_reading_list_internal(pg_temp.t(), true) - 'orders'),
  '{"variants": [], "chosen": [], "fresh": ["8300000000905678", "8300000000035678", "8300000000015678"], "around": ["8300000000905678", "8300000000035678", "8300000000015678"]}'::jsonb,
  'la lectura de pedidos no pide precios y dice cuáles son nuevos');

-- Dos de tres: falta buscar los demás.
select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.pedido('8300000000035678', 12000, '[{"item_id":"1005000000000011","sku_id":"111","name":"Pads","packs":2,"paid":12000}]'))), 'llega el primero');
select is((select count(*)::integer from public.supplier_orders where tenant_id = pg_temp.t()), 0, 'solo todavía no es la compra');
select is((select count(*)::integer from public.aliexpress_orders where order_id = '8300000000955678'), 1, 'el número de un correo de AliExpress queda anotado');
select is((select count(*)::integer from public.aliexpress_orders where order_id = '8300000000975678'), 0, 'el de otro remitente no');

select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.pedido('8300000000015678', 9111, '[{"item_id":"1005000000000012","sku_id":"222","name":"Calipers","packs":1,"paid":9111}]', '{"family":true}'),
  pg_temp.pedido('8300000000035678', 12000, '[{"item_id":"1005000000000011","sku_id":"111","name":"Pads","packs":2,"paid":12000,"title":"Pastillas de freno","variant":"4 pares","photo_url":"https://ae01.alicdn.com/kf/a.jpg"}]', '{"family":true}'),
  pg_temp.pedido('8300000000055678', 20500, '[{"item_id":"1005000000000013","sku_id":"331","name":"Stem","packs":1,"paid":8000,"title":"Tee de aluminio","variant":"Rojo","photo_url":"https://ae01.alicdn.com/kf/b.jpg"},{"item_id":"1005000000000013","sku_id":"332","name":"Stem","packs":1,"paid":12000,"title":"Tee de aluminio","variant":"Azul 2pcs"}]',
    ('{"family":true,"neighbour":true,"packages":[{"number":"B1","eta":"2099-01-05T12:00:00Z","first":{"at":"'||pg_temp.hace(8)||'"},"last":{"at":"'||pg_temp.hace(7)||'","text":"Departed"}}]}')::jsonb))), 'llegan todos');

create temporary table compra on commit drop as select * from public.supplier_orders where tenant_id = pg_temp.t();
select is((select count(*)::integer from compra), 1, 'los tres son una compra');
select is((select order_ref from compra), pg_temp.ref(), 'con el nombre que le pone el taller');
select is((select total_amount from compra), 41611::numeric, 'por todo lo pagado');
select is((select other_refs from compra), array['8300000000015678', '8300000000035678', '8300000000055678'], 'y sus números');
select is((select array_agg(line_no || ' ' || coalesce((select sku from public.products p where p.id = l.product_id), '?') || ' ' || quantity::integer || ' x ' || round(unit_net)::integer || ' = ' || line_net::integer order by line_no)
             from public.supplier_order_lines l where order_id = (select id from compra)),
  array['1 AL-12 1 x 4556 = 4556', '2 AL-13 1 x 4555 = 4555', '3 AL-11 8 x 1500 = 12000', '4 ? 1 x 8200 = 8200', '5 ? 2 x 6150 = 12300'],
  'cada cosa con su producto, sus unidades y su parte del total: el envío va adentro');
select is((select string_agg(kind, ' ' order by occurred_at, kind) from public.supplier_order_events where order_id = (select id from compra)), 'ordered shipped', 'pedida y en camino');
select is((public.supplier_order_arrival_internal((select o from public.supplier_orders o where o.id = (select id from compra)))) ->> 'on',
  public.workshop_next_open_day_internal(pg_temp.t(), '2099-01-05')::text, 'llega cuando dice el transporte');
select is((select sum(quantity)::integer from public.supplier_incoming_lines_internal(pg_temp.t()) where product_id = pg_temp.p('11') and not delivered), 8, 'y ya cuenta como en camino');
select ok(pg_temp.guarda('[]'), 'otra lectura');
select is((select count(*)::integer from public.supplier_order_lines where order_id = (select id from compra)), 5, 'no la repite');

select public.supplier_orders_settle_internal(pg_temp.t());
select is((select count(*)::integer from public.supplier_order_lines where order_id = (select id from compra) and product_id is null), 2, 'el código es de la publicación: no dice cuál variante es');

-- 4. Qué trae un paquete ----------------------------------------------------------

select pg_temp.entra('a11e0000-0000-4000-8000-000000000091');
create temporary table caja on commit drop as select public.supplier_order_box_v1((select id from compra)) as r;
select is((select (r -> 'document' ->> 'number') || ' ' || (r -> 'paid' ->> 'amount')::numeric::integer || ' ' || (r ->> 'no_tax') from caja), pg_temp.ref() || ' 41611 true', 'la caja trae su número y su pago, sin IVA aparte');
select is((select r #>> '{document,on}' from caja), (select (ordered_at at time zone 'America/Santiago')::date::text from compra), 'con la fecha de la compra');
select is((select (r #> '{lines,2}') - 'id'::text - 'product'::text from caja),
  '{"description":"Pastillas de freno · 4 pares","quantity":8,"unit":1500,"photo":"https://ae01.alicdn.com/kf/a.jpg","variant":"4 pares","packs":2,"units":4,"pack":"8300000000035678:1005000000000011:111","link":"https://es.aliexpress.com/item/1005000000000011.html","coming":true}'::jsonb,
  'y cada línea su foto, su variante y su paquete');
select throws_ok(format($$select public.supplier_order_pack_v1(%L, '[{"product":"%s","units":0}]')$$, (select r #>> '{lines,3,id}' from caja), pg_temp.p('14')), '22023', null, 'un paquete trae al menos una');
select lives_ok(format($$select public.supplier_order_pack_v1(%L, '[{"product":"%s","units":1}]')$$, (select r #>> '{lines,3,id}' from caja), pg_temp.p('14')), 'se dice qué producto es');
select lives_ok(format($$select public.supplier_order_pack_v1(%L, '[{"product":"%s","units":1},{"product":"%s","units":3}]')$$, (select r #>> '{lines,4,id}' from caja), pg_temp.p('12'), pg_temp.p('13')), 'o que trae dos distintos');
select is((select array_agg((select sku from public.products p where p.id = l.product_id) || ' ' || quantity::integer || ' = ' || line_net::integer order by line_no)
             from public.supplier_order_lines l where order_id = (select id from compra) and source ->> 'order_id' = '8300000000055678'),
  array['AL-14 1 = 8200', 'AL-12 1 = 6150', 'AL-13 3 = 6150'], 'el precio se reparte y suma lo mismo');
select is((select sum(line_net) from public.supplier_order_lines where order_id = (select id from compra)), 41611::numeric, 'la compra no cambia');
select pg_temp.entra('a11e0000-0000-4000-8000-000000000093');
select throws_ok(format($$select public.supplier_order_pack_v1(%L, '[{"units":1}]')$$, (select r #>> '{lines,0,id}' from caja)), 'P0002', null, 'otro taller no la toca');
select pg_temp.entra(null);
select is(public.aliexpress_line_parts_internal(pg_temp.t(), '1005000000000013', '331'), jsonb_build_array(jsonb_build_object('product', pg_temp.p('14'), 'units', 1, 'share', 1.000000)), 'la próxima vez esa variante ya lo trae');
select is(public.aliexpress_line_parts_internal(pg_temp.t(), '1005000000000013', '999'), null, 'otra variante de la misma publicación, no');
select is((select need_key || ' ' || units || ' ' || paid_unit from public.aliexpress_variants_internal(pg_temp.t()) where item_id = '1005000000000013'), 'tee:roja 1 8200.00', 'y su precio se empieza a mirar');

-- 5. Uno que se anula y los demás que llegan ---------------------------------------

select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.pedido('8300000000035678', 12000, '[{"item_id":"1005000000000011","sku_id":"111","packs":2,"paid":12000}]', '{"status":"FINISH","logistics_status":"WAIT_SELLER_SEND_GOODS"}'),
  pg_temp.pedido('8300000000015678', 9111, '[{"item_id":"1005000000000012","sku_id":"222","packs":1,"paid":9111}]', ('{"packages":[{"number":"B2","first":{"at":"'||pg_temp.hace(9)||'"},"last":{"at":"'||pg_temp.hace(4)||'","text":"Delivered"}}]}')::jsonb))), 'un vendedor anula y otro entrega');
select is((select total_amount from public.supplier_orders where id = (select id from compra)), 29611::numeric, 'lo anulado sale de la compra');
select is((select lines #>> '{0,photo_url}' from public.aliexpress_orders where order_id = '8300000000035678'), 'https://ae01.alicdn.com/kf/a.jpg', 'la foto leída una vez no se pierde');
select is((select details - 'eta'::text from public.supplier_order_events where order_id = (select id from compra) and kind = 'shipped'), '{"arrived":1,"orders":2,"parcels":2}'::jsonb, 'llegó uno de dos');
select is((select count(*)::integer from public.supplier_order_events where order_id = (select id from compra) and kind = 'delivered'), 0, 'todavía no está completa');
select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.pedido('8300000000055678', 20500, '[{"item_id":"1005000000000013","sku_id":"331","packs":1,"paid":8000},{"item_id":"1005000000000013","sku_id":"332","packs":1,"paid":12000}]',
    ('{"packages":[{"number":"B1","first":{"at":"'||pg_temp.hace(8)||'"},"last":{"at":"'||pg_temp.hace(2)||'","text":"Delivered"}}]}')::jsonb))), 'llega el último');
select is((select occurred_at from public.supplier_order_events where order_id = (select id from compra) and kind = 'delivered'), pg_temp.hace(2)::timestamptz, 'la compra llegó con él');
select is((select occurred_at from public.supplier_order_events where order_id = (select id from compra) and kind = 'shipped'), pg_temp.hace(9)::timestamptz, 'y salió con el primero');

-- 6. Ingresarla --------------------------------------------------------------------

select pg_temp.entra('a11e0000-0000-4000-8000-000000000091');
create temporary table entro on commit drop as
select public.supplier_order_receive_v1((select id from compra),
  (select jsonb_agg(jsonb_build_object('line', l ->> 'id', 'charged', (l ->> 'quantity')::integer, 'arrived', (l ->> 'quantity')::integer, 'product', l #>> '{product,id}'))
     from jsonb_array_elements(public.supplier_order_box_v1((select id from compra)) -> 'lines') l),
  jsonb_build_object('number', pg_temp.ref(), 'on', (select (ordered_at at time zone 'America/Santiago')::date from compra), 'total', 29611)) as r;
select is((select (r #>> '{invoice,number}') || ' ' || (r #>> '{invoice,total}')::numeric::integer || ' ' || (r #>> '{invoice,balance}')::numeric::integer from entro), pg_temp.ref() || ' 29611 0', 'entra como compra pagada');
select is((select r ->> 'paid_on' from entro), (select (paid_at at time zone 'America/Santiago')::date::text from compra), 'con la fecha en que se pagó');
select is((select m.code || ' ' || p.amount::integer from public.purchase_payments p join public.payment_methods m on m.id = p.payment_method_id where p.invoice_id = (select (r #>> '{invoice,id}')::uuid from entro)), 'card 41611', 'con tarjeta, por lo que se cobró: lo anulado queda a favor hasta que lo devuelvan (20261229060000)');
select is((select tax_treatment || ' ' || (date at time zone 'America/Santiago')::date from public.purchase_invoices where id = (select (r #>> '{invoice,id}')::uuid from entro)),
  'no_tax ' || (select (ordered_at at time zone 'America/Santiago')::date from compra), 'sin IVA aparte y con su fecha');
select is((select array_agg(sku || ' ' || stock_quantity order by sku) from public.products where tenant_id = pg_temp.t()), array['AL-11 2', 'AL-12 2', 'AL-13 4', 'AL-14 1', 'AL-15 0'], 'y sube el stock de lo que vino');
select is((select sum(l.debit_amount - l.credit_amount) from public.journal_lines l join public.journal_entries j on j.id = l.entry_id where j.tenant_id = pg_temp.t() and j.status = 'posted'), 0::numeric, 'los asientos cuadran');
select throws_ok(format($$select public.supplier_order_pack_v1(%L, '[{"units":2}]')$$, (select id from public.supplier_order_lines where order_id = (select id from compra) limit 1)), '55000', null, 'ya ingresada no se cambia');
select pg_temp.entra(null);

-- 7. La que alguien registró a mano ------------------------------------------------

create function pg_temp.vieja(p_id text, p_total numeric) returns jsonb language sql stable as $$
  select pg_temp.pedido(p_id, p_total, jsonb_build_array(jsonb_build_object('item_id', '1005000000000015', 'sku_id', right(p_id, 8), 'packs', 2, 'paid', p_total, 'title', 'Dirección')),
    jsonb_build_object('family', true, 'status', 'FINISH', 'logistics_status', 'BUYER_ACCEPT_GOODS',
      'created_text', to_char((now() - interval '60 days') at time zone 'Asia/Shanghai', 'YYYY-MM-DD HH24:MI:SS'),
      'packages', jsonb_build_array(jsonb_build_object('number', 'B9', 'last', jsonb_build_object('at', now() - interval '45 days', 'text', 'Delivered'))))) $$;
select ok(pg_temp.guarda(jsonb_build_array(pg_temp.vieja('8300000000905678', 6000), pg_temp.vieja('8300000000925678', 4000), pg_temp.vieja('8300000000945678', 7415))), 'se leen los pedidos de una compra vieja');
create temporary table vieja on commit drop as
  select so.*, (select string_agg(e.kind, ' ' order by e.kind) from public.supplier_order_events e where e.order_id = so.id) as kinds
    from public.supplier_orders so where so.tenant_id = pg_temp.t() and so.ordered_at < now() - interval '50 days';
select is((select total_amount::integer || ' ' || kinds from vieja where total_amount = 10000), '10000 delivered ordered registered shipped', 'lo que está en la compra registrada queda unido a ella');
select ok(pg_temp.guarda('[]'), 'en la pasada siguiente');
select is((select so.total_amount::integer || ' ' || right(so.order_ref, 2) || ' ' || (select string_agg(e.kind, ' ' order by e.kind) from public.supplier_order_events e where e.order_id = so.id)
             from public.supplier_orders so where so.tenant_id = pg_temp.t() and so.ordered_at < now() - interval '50 days' and so.total_amount <> 10000),
  '7415 -2 delivered ordered shipped', 'lo que se pagó y no quedó en ella espera que lo ingresen');

-- 8. Los precios -------------------------------------------------------------------

do $q$ declare v_run uuid := gen_random_uuid(); begin
  update public.aliexpress_reads set run_id = v_run where tenant_id = pg_temp.t();
  perform public.store_aliexpress_reading(pg_temp.t(), v_run, '[{"item_id":"1005000000000011","sku_id":"111","packs":2,"state":"ok","currency":"CLP","price":5000,"price_has_tax":false,"stock":9,"shipping":2700,"shipping_has_tax":true,"free_over":9000,"days_max":15}]', '[]', true, null);
  v_run := gen_random_uuid();
  update public.aliexpress_reads set run_id = v_run where tenant_id = pg_temp.t();
  perform public.store_aliexpress_reading(pg_temp.t(), v_run, '[{"item_id":"1005000000000011","sku_id":"111","packs":2,"state":"ok","currency":"CLP","price":5200,"price_has_tax":false,"stock":8,"error":"freight_508"}]', '[]', true, null);
end $q$;
select is((select price::integer || ' ' || shipping::integer || ' ' || free_over::integer || ' ' || days_max from public.aliexpress_quotes where tenant_id = pg_temp.t() and sku_id = '111'), '5200 2700 9000 15', 'sin envío nuevo vale el último que se supo');

-- 9. Quién puede -------------------------------------------------------------------

select is((select string_agg(p.proname || ': ' || r, ', ' order by p.proname, r)
    from pg_proc p cross join unnest(array['anon', 'authenticated']) r
   where p.pronamespace = 'public'::regnamespace and has_function_privilege(r, p.oid, 'execute')
     and p.proname in ('aliexpress_moment_internal', 'aliexpress_order_void_internal', 'aliexpress_order_here_internal', 'aliexpress_own_numbers_internal', 'supplier_pack_internal',
       'aliexpress_line_parts_internal', 'supplier_order_pack_internal', 'aliexpress_order_lines_internal', 'aliexpress_purchases_settle_internal', 'aliexpress_invoice_numbers_internal',
       'aliexpress_purchase_total_internal', 'aliexpress_reading_list_internal', 'ask_aliexpress_reading_internal', 'note_aliexpress_notice', 'follow_aliexpress_order_v1',
       'aliexpress_purchase_v1', 'supplier_order_pack_v1', 'store_aliexpress_reading', 'redeem_aliexpress_reading', 'supplier_order_box_v1', 'aliexpress_variants_internal', 'supplier_orders_settle_all_v1')),
  'aliexpress_purchase_v1: authenticated, follow_aliexpress_order_v1: authenticated, supplier_order_box_v1: authenticated, supplier_order_pack_v1: authenticated', 'sólo el equipo, y sólo lo que usa');
select pg_temp.entra('a11e0000-0000-4000-8000-000000000091');
select throws_ok($$select public.note_aliexpress_notice('7000005678', '8300000000015678', 'x')$$, '42501', null, 'un aviso no lo escribe una persona');

select * from finish();
rollback;
