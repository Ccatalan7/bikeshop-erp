begin;
select no_plan();

-- El pedido que ya sale ofrece lo que se acabó y ese proveedor también vende (20261231201000). Necesita la
-- forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['stock_order_offers_internal(uuid, timestamptz)', 'stock_order_offers_v1()', 'stock_cart_release_v1(text, integer)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'stock_cart_release_v1(text, integer): authenticated, stock_order_offers_v1(): authenticated', 'sólo el equipo lo lee y lo cambia');

-- Un taller con dos proveedores: «Lejana» vende las cámaras de siempre y le toca en un mes; a «Cerca» le toca hoy.
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('0ffe0000-0000-4000-8000-000000000001', 'Taller Ofertas', 'ofertas@example.invalid', 'America/Santiago', true),
  ('0ffe0000-0000-4000-8000-000000000002', 'Taller Ajeno', 'ajeno-ofertas@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id::uuid, 'authenticated', 'authenticated', v.mail, '', now(), '{}', '{}', now(), now()
  from (values ('0ffe0000-0000-4000-8000-000000000091', 'equipo-ofertas@example.invalid'),
               ('0ffe0000-0000-4000-8000-000000000092', 'ajeno-ofertas2@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id::text like '0ffe0000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('0ffe0000-0000-4000-8000-000000000091', '0ffe0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('0ffe0000-0000-4000-8000-000000000092', '0ffe0000-0000-4000-8000-000000000002', 'admin', '{}', true);
insert into public.product_categories (id, tenant_id, name, full_path, level) values
  ('0ffe0000-0000-4000-8000-000000000011', '0ffe0000-0000-4000-8000-000000000001', 'Cámaras', 'Componentes / Ruedas / Cámaras', 3),
  ('0ffe0000-0000-4000-8000-000000000012', '0ffe0000-0000-4000-8000-000000000001', 'Ejes', 'Componentes / Ruedas / Ejes', 3);
insert into public.product_brands (id, tenant_id, name) values
  ('0ffe0000-0000-4000-8000-000000000021', '0ffe0000-0000-4000-8000-000000000001', 'Marca Buena'),
  ('0ffe0000-0000-4000-8000-000000000022', '0ffe0000-0000-4000-8000-000000000001', 'Marca Justa');
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  ('0ffe0000-0000-4000-8000-000000000031', '0ffe0000-0000-4000-8000-000000000001', 'Distribuidora Lejana', null, true),
  ('0ffe0000-0000-4000-8000-000000000032', '0ffe0000-0000-4000-8000-000000000001', 'Distribuidora Cerca', null, true),
  ('0ffe0000-0000-4000-8000-000000000033', '0ffe0000-0000-4000-8000-000000000001', 'AliExpress', 'https://es.aliexpress.com', true);
insert into public.stock_supplier_cycles (tenant_id, supplier_id, every_days, lead_days) values
  ('0ffe0000-0000-4000-8000-000000000001', '0ffe0000-0000-4000-8000-000000000031', 40, 7),
  ('0ffe0000-0000-4000-8000-000000000001', '0ffe0000-0000-4000-8000-000000000032', 40, 7),
  ('0ffe0000-0000-4000-8000-000000000001', '0ffe0000-0000-4000-8000-000000000033', 40, 7);
insert into public.products (id, tenant_id, name, sku, category_id, brand_id, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, supplier_code, created_at) values
  ('0ffe0000-0000-4000-8000-000000000101', '0ffe0000-0000-4000-8000-000000000001', 'Cámara Siempre 29x1.9 FV48', 'L1', '0ffe0000-0000-4000-8000-000000000011', '0ffe0000-0000-4000-8000-000000000022', 0, 0, 7000, 2500, true, false, null, null, now() - interval '2 years'),
  ('0ffe0000-0000-4000-8000-000000000102', '0ffe0000-0000-4000-8000-000000000001', 'Cámara Otra 29x2.1 FV48', 'C1', '0ffe0000-0000-4000-8000-000000000011', '0ffe0000-0000-4000-8000-000000000022', 0, 0, 7000, 2400, true, false, '0ffe0000-0000-4000-8000-000000000032', 'OTRA', now() - interval '2 years'),
  ('0ffe0000-0000-4000-8000-000000000103', '0ffe0000-0000-4000-8000-000000000001', 'Eje trasero perforado 3/8', 'E1', '0ffe0000-0000-4000-8000-000000000012', null, 0, 0, 5000, 1500, true, false, null, null, now() - interval '2 years'),
  ('0ffe0000-0000-4000-8000-000000000104', '0ffe0000-0000-4000-8000-000000000001', 'Cámara Afuera 29x2.1 FV48', 'A1', '0ffe0000-0000-4000-8000-000000000011', null, 0, 0, 7000, 900, true, false, '0ffe0000-0000-4000-8000-000000000033', null, now() - interval '2 years'),
  ('0ffe0000-0000-4000-8000-000000000105', '0ffe0000-0000-4000-8000-000000000001', 'Eje delantero perforado 9 mm', 'E2', '0ffe0000-0000-4000-8000-000000000012', null, 0, 0, 5000, 1500, true, false, '0ffe0000-0000-4000-8000-000000000033', null, now() - interval '2 years');
insert into public.sales_invoices (tenant_id, invoice_number, status, date, items)
select '0ffe0000-0000-4000-8000-000000000001', 'O-' || w, 'paid', now() - w * interval '7 days' - interval '1 day',
       jsonb_build_array(jsonb_build_object('product_id', '0ffe0000-0000-4000-8000-000000000101', 'quantity', 1),
                         jsonb_build_object('product_id', '0ffe0000-0000-4000-8000-000000000103', 'quantity', 1),
                         jsonb_build_object('product_id', '0ffe0000-0000-4000-8000-000000000105', 'quantity', 1))
  from generate_series(0, 51) w;
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, total, status, date, created_at, tax_treatment) values
  ('0ffe0000-0000-4000-8000-000000000041', '0ffe0000-0000-4000-8000-000000000001', '0ffe0000-0000-4000-8000-000000000031', 'L-1', 30000, 'received', now() - interval '10 days', now(), 'tax_included'),
  ('0ffe0000-0000-4000-8000-000000000042', '0ffe0000-0000-4000-8000-000000000001', '0ffe0000-0000-4000-8000-000000000032', 'C-1', 12000, 'received', now() - interval '60 days', now(), 'tax_included');
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount) values
  ('0ffe0000-0000-4000-8000-000000000001', '0ffe0000-0000-4000-8000-000000000041', 1, '0ffe0000-0000-4000-8000-000000000101', 'Cámara Siempre', 10, 2500, 25000),
  ('0ffe0000-0000-4000-8000-000000000001', '0ffe0000-0000-4000-8000-000000000042', 1, '0ffe0000-0000-4000-8000-000000000103', 'Eje', 6, 1500, 9000);
set local session_replication_role = origin;
select public.refresh_stock_needs_internal('0ffe0000-0000-4000-8000-000000000001');

create function pg_temp.ofrece() returns text language sql as $$
  select coalesce(string_agg(concat_ws(' · ', supplier.name, o.label, o.state, o.buy->>'name', (o.buy->>'cost')::numeric::integer, o.units || ' u', coalesce(o.cost_on::text, 'sin fecha'), case when o.due then 'le toca' end),
                    E'\n' order by supplier.name, o.place), 'nada')
    from public.stock_order_offers_internal('0ffe0000-0000-4000-8000-000000000001') o join public.suppliers supplier on supplier.id = o.supplier_id $$;
create function pg_temp.pide() returns integer language sql as $$
  select suggest from public.stock_needs_now_internal('0ffe0000-0000-4000-8000-000000000001') where need_key = 'camara:29:francesa' $$;

-- 1. Lo de siempre viene en un mes; el que sale hoy también la tiene.
select is((select supplier from public.stock_supplier_turns_internal('0ffe0000-0000-4000-8000-000000000001') where due), 'Distribuidora Cerca', 'hoy sale el pedido a uno solo');
select is(pg_temp.ofrece(), 'Distribuidora Cerca · Cámara 29, válvula francesa · none · Cámara Otra 29x2.1 FV48 · 2400 · ' || pg_temp.pide() || ' u · sin fecha · le toca',
  'se ofrece ahí, con todo lo que falta porque cuesta menos, y sin fecha porque nunca se le compró; a AliExpress no se le suma');
select is((select sooner from public.stock_order_offers_internal('0ffe0000-0000-4000-8000-000000000001')), 30, 'llega treinta días antes');

-- 2. Más cara: sólo las que alcanzan a pagar la diferencia. Mucho más cara: ninguna.
set local session_replication_role = replica;
update public.products set cost = 3200 where id = '0ffe0000-0000-4000-8000-000000000102';
set local session_replication_role = origin;
select ok((select units between 1 and pg_temp.pide() - 1 from public.stock_order_offers_internal('0ffe0000-0000-4000-8000-000000000001')), 'más cara, menos unidades');
set local session_replication_role = replica;
update public.products set cost = 5600 where id = '0ffe0000-0000-4000-8000-000000000102';
set local session_replication_role = origin;
select is(pg_temp.ofrece(), 'nada', 'si la diferencia se come la ganancia, no se ofrece');
-- De la de siempre no se sabe el costo: no es gratis, es que no hay con qué comparar.
set local session_replication_role = replica;
update public.products set cost = 0 where id = '0ffe0000-0000-4000-8000-000000000101';
update public.stock_need_products set bought_cost = 0 where product_id = '0ffe0000-0000-4000-8000-000000000101';
set local session_replication_role = origin;
select is((select coalesce((buy->>'cost')::numeric, 0) from public.stock_needs_now_internal('0ffe0000-0000-4000-8000-000000000001') where need_key = 'camara:29:francesa'), 0::numeric, 'la de siempre, sin costo conocido');
select is((select concat_ws(' ', units = pg_temp.pide(), coalesce(usual_cost::text, 'sin comparar')) from public.stock_order_offers_internal('0ffe0000-0000-4000-8000-000000000001')), 't sin comparar', 'se ofrece igual, sin comparar');
set local session_replication_role = replica;
update public.products set cost = 2500 where id = '0ffe0000-0000-4000-8000-000000000101';
update public.stock_need_products set bought_cost = 2500 where product_id = '0ffe0000-0000-4000-8000-000000000101';
set local session_replication_role = origin;
set local session_replication_role = replica;
update public.products set cost = 2400 where id = '0ffe0000-0000-4000-8000-000000000102';

-- 3. Dos para lo mismo: la de igual o mejor nota; entre iguales, la de precio conocido.
insert into public.products (id, tenant_id, name, sku, category_id, brand_id, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, supplier_code, created_at) values
  ('0ffe0000-0000-4000-8000-000000000106', '0ffe0000-0000-4000-8000-000000000001', 'Cámara Mejor 29x2.1 FV48', 'C2', '0ffe0000-0000-4000-8000-000000000011', '0ffe0000-0000-4000-8000-000000000021', 0, 0, 7000, 2450, true, false, '0ffe0000-0000-4000-8000-000000000032', 'MEJOR', now() - interval '2 years');
insert into public.part_grades (tenant_id, kind, brand_id, grade, source) values
  ('0ffe0000-0000-4000-8000-000000000001', 'camara', '0ffe0000-0000-4000-8000-000000000021', 4, 'team'),
  ('0ffe0000-0000-4000-8000-000000000001', 'camara', '0ffe0000-0000-4000-8000-000000000022', 3, 'team');
set local session_replication_role = origin;
select public.refresh_stock_needs_internal('0ffe0000-0000-4000-8000-000000000001');
select is((select buy->>'name' from public.stock_order_offers_internal('0ffe0000-0000-4000-8000-000000000001')), 'Cámara Otra 29x2.1 FV48', 'las dos cumplen y ninguna tiene precio conocido: la más barata');
set local session_replication_role = replica;
update public.part_grades set grade = 2 where tenant_id = '0ffe0000-0000-4000-8000-000000000001' and brand_id = '0ffe0000-0000-4000-8000-000000000022';
insert into public.part_grades (tenant_id, kind, product_id, grade, source) values ('0ffe0000-0000-4000-8000-000000000001', 'camara', '0ffe0000-0000-4000-8000-000000000101', 3, 'team');
set local session_replication_role = origin;
select is((select concat_ws(' ', buy->>'name', (grade->>'value')::numeric::integer, usual_grade::integer) from public.stock_order_offers_internal('0ffe0000-0000-4000-8000-000000000001')),
  'Cámara Mejor 29x2.1 FV48 4 3', 'una sola llega a la nota de la de siempre');
set local session_replication_role = replica;
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount) values
  ('0ffe0000-0000-4000-8000-000000000001', '0ffe0000-0000-4000-8000-000000000042', 2, '0ffe0000-0000-4000-8000-000000000102', 'Cámara Otra', 1, 2400, 2400);
update public.part_grades set grade = 3 where tenant_id = '0ffe0000-0000-4000-8000-000000000001' and brand_id = '0ffe0000-0000-4000-8000-000000000022';
set local session_replication_role = origin;
select public.refresh_stock_needs_internal('0ffe0000-0000-4000-8000-000000000001');
select is((select concat_ws(' ', buy->>'name', cost_on = current_date - 60) from public.stock_order_offers_internal('0ffe0000-0000-4000-8000-000000000001')), 'Cámara Otra 29x2.1 FV48 t', 'con las dos a la altura, la que ya se le compró, con su fecha');

-- La de siempre es mejor que las dos: de la que más se acerca, sólo lo que cubre la espera.
set local session_replication_role = replica;
update public.part_grades set grade = 5 where tenant_id = '0ffe0000-0000-4000-8000-000000000001' and product_id = '0ffe0000-0000-4000-8000-000000000101';
set local session_replication_role = origin;
select is((select concat_ws(' ', buy->>'name', units between 1 and pg_temp.pide() - 1) from public.stock_order_offers_internal('0ffe0000-0000-4000-8000-000000000001')),
  'Cámara Mejor 29x2.1 FV48 t', 'con peor nota no reemplaza el pedido de siempre');
-- Peor y además más cara: sólo si no queda ninguna.
set local session_replication_role = replica;
update public.products set cost = 2600 where id in ('0ffe0000-0000-4000-8000-000000000102', '0ffe0000-0000-4000-8000-000000000106');
update public.stock_need_products set bought_cost = 2600 where product_id = '0ffe0000-0000-4000-8000-000000000102';
set local session_replication_role = origin;
select is((select concat_ws(' ', buy->>'name', have) from public.stock_order_offers_internal('0ffe0000-0000-4000-8000-000000000001')), 'Cámara Mejor 29x2.1 FV48 0', 'no queda ninguna: sirve para salir del paso');
set local session_replication_role = replica;
update public.products set stock_quantity = 1, inventory_qty = 1 where id = '0ffe0000-0000-4000-8000-000000000101';
set local session_replication_role = origin;
select is((select concat_ws(' ', have, suggest > 0) from public.stock_needs_now_internal('0ffe0000-0000-4000-8000-000000000001') where need_key = 'camara:29:francesa'), '1 t', 'queda una y sigue faltando');
select is(pg_temp.ofrece(), 'nada', 'peor y más cara, con una en el estante, no');
set local session_replication_role = replica;
update public.products set stock_quantity = 0, inventory_qty = 0 where id = '0ffe0000-0000-4000-8000-000000000101';
update public.products set cost = 2400 where id = '0ffe0000-0000-4000-8000-000000000102';
update public.products set cost = 2450 where id = '0ffe0000-0000-4000-8000-000000000106';
update public.stock_need_products set bought_cost = 2400 where product_id = '0ffe0000-0000-4000-8000-000000000102';
update public.part_grades set grade = 3 where tenant_id = '0ffe0000-0000-4000-8000-000000000001' and product_id = '0ffe0000-0000-4000-8000-000000000101';

-- 4. Su archivo dice si hoy lo tiene: lo que no le queda no se ofrece.
insert into public.supplier_catalog_feeds (id, tenant_id, supplier_id, feed_key, format, endpoint_template, account_discount_percent, enabled) values
  ('0ffe0000-0000-4000-8000-000000000051', '0ffe0000-0000-4000-8000-000000000001', '0ffe0000-0000-4000-8000-000000000032', 'cerca', 'mkr_csv_v1', 'https://example.invalid/a.csv?token={token}', 10, true);
insert into public.supplier_catalog_feed_items (tenant_id, feed_id, supplier_id, supplier_sku, name, content_hash, stock, price_net, is_listed) values
  ('0ffe0000-0000-4000-8000-000000000001', '0ffe0000-0000-4000-8000-000000000051', '0ffe0000-0000-4000-8000-000000000032', 'OTRA', 'Otra', 'x', 0, 2600, true),
  ('0ffe0000-0000-4000-8000-000000000001', '0ffe0000-0000-4000-8000-000000000051', '0ffe0000-0000-4000-8000-000000000032', 'MEJOR', 'Mejor', 'y', 9, 2000, true);
set local session_replication_role = origin;
select public.refresh_stock_prices_internal('0ffe0000-0000-4000-8000-000000000001');
select is((select concat_ws(' ', buy->>'name', (buy->>'cost')::numeric::integer, coalesce(cost_on::text, 'sin fecha')) from public.stock_order_offers_internal('0ffe0000-0000-4000-8000-000000000001')),
  'Cámara Mejor 29x2.1 FV48 2450 sin fecha', 'la que tiene, al costo que mostrará el carro');
set local session_replication_role = replica;
delete from public.supplier_catalog_feed_items where tenant_id = '0ffe0000-0000-4000-8000-000000000001';
delete from public.supplier_catalog_feeds where tenant_id = '0ffe0000-0000-4000-8000-000000000001';
select public.refresh_stock_prices_internal('0ffe0000-0000-4000-8000-000000000001');

-- 5. Dijo que no le quedaba: tres semanas sin volver a ofrecerla.
insert into public.stock_need_asks (tenant_id, supplier_id, product_id, need_key, quantity, offered, asked_at, answered_at, cancelled_at) values
  ('0ffe0000-0000-4000-8000-000000000001', '0ffe0000-0000-4000-8000-000000000032', '0ffe0000-0000-4000-8000-000000000102', 'camara:29:francesa', 3, 0, now() - interval '3 days', now() - interval '2 days', now() - interval '2 days');
set local session_replication_role = origin;
select is((select buy->>'name' from public.stock_order_offers_internal('0ffe0000-0000-4000-8000-000000000001')), 'Cámara Mejor 29x2.1 FV48', 'se ofrece la otra');

-- 6. Lo lee el equipo del taller.
create function pg_temp.soy(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user, true) $$;
select pg_temp.soy('0ffe0000-0000-4000-8000-000000000091');
select is((select concat_ws(' · ', o->>'key', o->>'units' = pg_temp.pide()::text, o->>'sooner', o->>'usual_supplier', o->>'due', o#>>'{buy,supplier}', (o#>>'{grade,value}')::numeric::integer, o#>>'{brand,name}')
             from jsonb_array_elements(public.stock_order_offers_v1()) o),
  'camara:29:francesa · t · 30 · Distribuidora Lejana · true · Distribuidora Cerca · 4 · Marca Buena', 'lo que la pantalla necesita');
select pg_temp.soy('0ffe0000-0000-4000-8000-000000000092');
select is(public.stock_order_offers_v1(), '[]'::jsonb, 'otro taller no ve nada de éste');
select pg_temp.soy('0ffe0000-0000-4000-8000-000000000091');
insert into public.company_settings (tenant_id, key, value) values ('0ffe0000-0000-4000-8000-000000000001', 'stock_order_offers_mode', 'off');
select is(public.stock_order_offers_v1(), '[]'::jsonb, 'el ajuste lo apaga');
delete from public.company_settings where tenant_id = '0ffe0000-0000-4000-8000-000000000001' and key = 'stock_order_offers_mode';

-- 7. Al sumarla, pasa de un pedido al otro y deja de ofrecerse.
create function pg_temp.pedido(p_supplier text) returns text language sql as $$
  select string_agg(l.value->>'label', ', ' order by l.value->>'label') from public.stock_orders_internal('0ffe0000-0000-4000-8000-000000000001') o
   cross join lateral jsonb_array_elements(o.needs) l where o.supplier = p_supplier $$;
select is(pg_temp.pedido('Distribuidora Lejana'), 'Cámara 29, válvula francesa', 'va en el pedido de siempre');
select lives_ok($$select public.stock_cart_save_v1(jsonb_build_object('kind', 'need', 'need_key', 'camara:29:francesa', 'quantity', 4,
  'supplier_id', '0ffe0000-0000-4000-8000-000000000032', 'product_id', '0ffe0000-0000-4000-8000-000000000106'), 0)$$, 'alguien la suma');
select is(pg_temp.pedido('Distribuidora Lejana'), null, 'ya no va ahí');
select is(pg_temp.pedido('Distribuidora Cerca'), 'Cámara 29, válvula francesa, Eje trasero perforado', 'va en el que sale hoy');
select is(pg_temp.ofrece(), 'nada', 'y no se ofrece dos veces');
-- Sacarla de ahí la devuelve a su proveedor, tal como estaba.
select is((select concat_ws(' ', r->>'ok', r#>>'{line,quantity}', r#>>'{line,supplier}') from (select public.stock_cart_release_v1('camara:29:francesa', 0) r) s), 'false 4 Distribuidora Cerca', 'si otro la cambió, primero se ve');
select is(public.stock_cart_release_v1('camara:29:francesa', 1), '{"ok": true}'::jsonb, 'con la que está a la vista, sí');
select is(concat_ws(' / ', pg_temp.pedido('Distribuidora Lejana'), pg_temp.pedido('Distribuidora Cerca')), 'Cámara 29, válvula francesa / Eje trasero perforado', 'cada una con el suyo');
select is((select concat_ws(' ', count(*) filter (where not superseded), bool_and(actor_id = '0ffe0000-0000-4000-8000-000000000091')) from public.stock_cart_lines
            where tenant_id = '0ffe0000-0000-4000-8000-000000000001'), '0 t', 'no queda una decisión que nadie tomó, y el historial dice de quién fue');
select isnt(pg_temp.ofrece(), 'nada', 'y se vuelve a ofrecer');
select is(public.stock_cart_release_v1('camara:29:francesa', 1), '{"ok": true}'::jsonb, 'devolverla dos veces no es un error');
select throws_ok($$select public.stock_cart_release_v1('', 1)$$, '22023', null, 'sin decir cuál no');
-- Se pide una parte: lo que sigue faltando vuelve al pedido de siempre.
create temp table antes as select pg_temp.pide() as pide;
select public.stock_cart_save_v1(jsonb_build_object('kind', 'need', 'need_key', 'camara:29:francesa', 'quantity', 2,
  'supplier_id', '0ffe0000-0000-4000-8000-000000000032', 'product_id', '0ffe0000-0000-4000-8000-000000000106'), 0);
select pg_temp.soy('0ffe0000-0000-4000-8000-000000000092');
select is(public.stock_cart_release_v1('camara:29:francesa', 1), '{"ok": true}'::jsonb, 'otro taller no encuentra nada que soltar');
select pg_temp.soy('0ffe0000-0000-4000-8000-000000000091');
select is((select quantity from public.stock_cart_open_internal('0ffe0000-0000-4000-8000-000000000001')), 2, 'y lo de éste sigue igual');
select public.stock_cart_ask_v1('0ffe0000-0000-4000-8000-000000000032', (select jsonb_agg(data || '{"kind":"need"}'::jsonb) from public.stock_cart_rows_internal('0ffe0000-0000-4000-8000-000000000001')), null);
select is((select concat_ws(' ', coming::integer, suggest = antes.pide - 2) from public.stock_needs_now_internal('0ffe0000-0000-4000-8000-000000000001'), antes where need_key = 'camara:29:francesa'), '2 t', 'vienen dos y falta el resto');
select is(pg_temp.pedido('Distribuidora Lejana'), 'Cámara 29, válvula francesa', 'el resto, donde siempre');
set local session_replication_role = replica;
delete from public.stock_need_asks where tenant_id = '0ffe0000-0000-4000-8000-000000000001';
set local session_replication_role = origin;

-- 8. Si al de siempre también le toca hoy, no hay nada que adelantar.
set local session_replication_role = replica;
delete from public.stock_cart_lines where tenant_id = '0ffe0000-0000-4000-8000-000000000001';
update public.purchase_invoices set date = now() - interval '60 days' where id = '0ffe0000-0000-4000-8000-000000000041';
set local session_replication_role = origin;
select is((select count(*)::integer from public.stock_supplier_turns_internal('0ffe0000-0000-4000-8000-000000000001') where due), 2, 'hoy salen los dos');
select is(pg_temp.ofrece(), 'nada', 'cada cosa con el suyo');

select * from finish();
rollback;
