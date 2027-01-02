begin;
select no_plan();

-- Una compra se decide con lo que las cosas cuestan hoy, y una caja atrasada no tapa lo que falta (20261231193000).
-- Necesita la forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['public.stock_fact_mode_internal(uuid, text)', 'public.stock_costs_internal(uuid, jsonb)', 'public.stock_prices_known_internal(uuid, jsonb)',
                       'public.refresh_stock_prices_internal(uuid)', 'public.stock_need_incoming_internal(uuid)',
                       'public.stock_facts_compared_internal(uuid)', 'public.note_stock_facts_internal(uuid)',
                       'private.supplier_feed_cost_v1(numeric, numeric, numeric, numeric)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, f::regprocedure, 'execute')), null, 'todo esto es de adentro');
select is((select string_agg(r || ' ' || p, ', ') from unnest(array['anon', 'authenticated']) r
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE']) p where has_table_privilege(r, 'public.stock_fact_notes', p)), null, 'y la nota también');

-- ---------------------------------------------------------------------------
-- Un taller con cuatro proveedores: uno manda su archivo, otro descuenta al pie de su factura, otro cotiza por su chat y del
-- otro se leyó la tienda. Una cámara de cada uno, y se vende una por semana.
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('0c050000-0000-4000-8000-000000000001', 'Taller Costos', 'costos@example.invalid', 'America/Santiago', true),
  ('0c050000-0000-4000-8000-000000000002', 'Taller Ajeno', 'ajeno-costos@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id::uuid, 'authenticated', 'authenticated', v.mail, '', now(), '{}', '{}', now(), now()
  from (values ('0c050000-0000-4000-8000-000000000091', 'equipo-costos@example.invalid'),
               ('0c050000-0000-4000-8000-000000000092', 'ajeno-costos2@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id::text like '0c050000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('0c050000-0000-4000-8000-000000000091', '0c050000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('0c050000-0000-4000-8000-000000000092', '0c050000-0000-4000-8000-000000000002', 'admin', '{}', true);
insert into public.product_categories (id, tenant_id, name, full_path, level) values
  ('0c050000-0000-4000-8000-000000000011', '0c050000-0000-4000-8000-000000000001', 'Cámaras', 'Componentes / Ruedas / Cámaras', 3);
insert into public.suppliers (id, tenant_id, name, is_active) values
  ('0c050000-0000-4000-8000-000000000031', '0c050000-0000-4000-8000-000000000001', 'Archivo', true),
  ('0c050000-0000-4000-8000-000000000032', '0c050000-0000-4000-8000-000000000001', 'Pie', true),
  ('0c050000-0000-4000-8000-000000000033', '0c050000-0000-4000-8000-000000000001', 'Chat', true),
  ('0c050000-0000-4000-8000-000000000034', '0c050000-0000-4000-8000-000000000001', 'Tienda', true);
insert into public.stock_supplier_cycles (tenant_id, supplier_id, every_days, lead_days)
select tenant_id, id, 40, 7 from public.suppliers where tenant_id = '0c050000-0000-4000-8000-000000000001';
insert into public.products (id, tenant_id, name, sku, category_id, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, supplier_code, barcode, created_at)
select ('0c050000-0000-4000-8000-000000000' || v.n)::uuid, '0c050000-0000-4000-8000-000000000001', v.name, 'SKU' || v.n, '0c050000-0000-4000-8000-000000000011',
       0, 0, 12000, v.cost, true, false, ('0c050000-0000-4000-8000-0000000000' || v.s)::uuid, v.code, v.bar, now() - interval '2 years'
  from (values ('101', 'Cámara Archivo 29x1.9 FV48', 3100, '31', 'ARCH', null),
               ('102', 'Cámara Pie 26x1.9 AV48', 2100, '32', 'PIE', null),
               ('103', 'Cámara Chat 20x1.9 AV48', 1700, '33', 'CHAT', null),
               ('104', 'Cámara Tienda 24x1.9 AV48', 4000, '34', 'TDA', null),
               ('105', 'Cámara Ficha 16x1.9 AV48', 1800, '32', 'FICHA', null),
               ('106', 'Cámara Barras 27.5x2.1 FV48', 9000, '31', null, '7800000000017')) v(n, name, cost, s, code, bar);
insert into public.sales_invoices (tenant_id, invoice_number, status, date, items)
select '0c050000-0000-4000-8000-000000000001', 'V-' || w, 'paid', now() - w * interval '7 days' - interval '1 day',
       (select jsonb_agg(jsonb_build_object('product_id', p.id, 'quantity', 1)) from public.products p where p.tenant_id = '0c050000-0000-4000-8000-000000000001')
  from generate_series(0, 51) w;
-- «Pie» descuenta siempre 5 %, y 20 % una sola vez: la última.
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, subtotal, total, status, date, created_at, tax_treatment)
select ('0c050000-0000-4000-8000-0000000004' || lpad(v.n::text, 2, '0'))::uuid, '0c050000-0000-4000-8000-000000000001', ('0c050000-0000-4000-8000-0000000000' || v.s)::uuid,
       'C-' || v.n, v.net, round(v.net * 1.19), 'received', at.noon, at.noon, 'tax_included'
  from (values (1, '32', 9500, 300), (2, '32', 9500, 250), (3, '32', 9500, 200), (4, '32', 9500, 150), (5, '32', 9500, 100), (6, '32', 16000, 60),
               (7, '31', 30000, 60), (8, '33', 15000, 200)) v(n, s, net, days)
 -- A mediodía: de noche, el día en Chile y el de la base no son el mismo.
 cross join lateral (select ((now() at time zone 'America/Santiago')::date - v.days + time '12:00') at time zone 'America/Santiago' as noon) at;
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount)
select '0c050000-0000-4000-8000-000000000001', ('0c050000-0000-4000-8000-0000000004' || lpad(v.n::text, 2, '0'))::uuid, 1, v.p::uuid, 'Línea', 10, v.unit, v.unit * 10
  from (values (1, null, 1000), (2, null, 1000), (3, null, 1000), (4, null, 1000), (5, null, 1000), (6, '0c050000-0000-4000-8000-000000000102', 2000),
               (7, '0c050000-0000-4000-8000-000000000101', 3000), (8, '0c050000-0000-4000-8000-000000000103', 1500)) v(n, p, unit);
insert into public.supplier_catalog_feeds (id, tenant_id, supplier_id, feed_key, format, endpoint_template, account_discount_percent, enabled, last_ok_at) values
  ('0c050000-0000-4000-8000-000000000051', '0c050000-0000-4000-8000-000000000001', '0c050000-0000-4000-8000-000000000031', 'archivo', 'mkr_csv_v1', 'https://example.invalid/a.csv?token={token}', 5, true, now() - interval '1 minute');
insert into public.supplier_catalog_feed_items (tenant_id, feed_id, supplier_id, supplier_sku, barcode, name, content_hash, stock, price_net, is_listed) values
  ('0c050000-0000-4000-8000-000000000001', '0c050000-0000-4000-8000-000000000051', '0c050000-0000-4000-8000-000000000031', 'ARCH', '', 'Archivo', 'x', 30, 4000, true),
  ('0c050000-0000-4000-8000-000000000001', '0c050000-0000-4000-8000-000000000051', '0c050000-0000-4000-8000-000000000031', 'OTRO', '7800000000017', 'Barras', 'y', 8, 6000, true);
insert into public.supplier_quotes (tenant_id, supplier_id, conversation_id, message_id, said_at, net_amount, total_amount, lines) values
  ('0c050000-0000-4000-8000-000000000001', '0c050000-0000-4000-8000-000000000033', gen_random_uuid(), gen_random_uuid(), now() - interval '3 days', 18000, 21420,
   '[{"code": "CHAT", "unit": 2000, "quantity": 10, "product_id": "0c050000-0000-4000-8000-000000000103"}]');
insert into public.supplier_store_readings (tenant_id, supplier_id, query, query_key, method, browser_method, read_by, account_session, status, checked_at, offers) values
  ('0c050000-0000-4000-8000-000000000001', '0c050000-0000-4000-8000-000000000034', 'cámara 24', 'camara 24', 'erp_browser', 'page_cards', 'erp_browser', 'signed_in', 'ok', now() - interval '10 days',
   '[{"sku": "TDA", "name": "Cámara 24", "price": 2500, "priceNote": "neto"}]');
set local session_replication_role = origin;
-- La pasada de cada hora: la corre la base, sin nadie conectado.
create function pg_temp.pasada() returns void language plpgsql as $$
declare v_who text := current_setting('request.jwt.claims', true); v_sub text := current_setting('request.jwt.claim.sub', true);
begin
  perform set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
  perform public.refresh_stock_needs_all_internal();
  perform set_config('request.jwt.claims', v_who, true), set_config('request.jwt.claim.sub', v_sub, true);
end $$;
select pg_temp.pasada();

create function pg_temp.regla(p_key text, p_value text) returns void language sql as $$
  insert into public.company_settings (tenant_id, key, value) values ('0c050000-0000-4000-8000-000000000001', p_key, p_value)
  on conflict (tenant_id, key) do update set value = excluded.value $$;
-- «2850 file hace 0» · «1900 bought hace 60» · «1800 card», con los precios recién buscados.
create function pg_temp.sale(p_product text) returns text language sql as $$
  select public.refresh_stock_prices_internal('0c050000-0000-4000-8000-000000000001');
  select concat_ws(' ', c.cost::integer, c.source, 'hace ' || ((now() at time zone 'America/Santiago')::date - c.priced_on))
    from public.stock_costs_internal('0c050000-0000-4000-8000-000000000001') c where c.product_id = ('0c050000-0000-4000-8000-000000000' || p_product)::uuid $$;
create function pg_temp.todos() returns text language sql as $$
  select string_agg(pg_temp.sale(n::text), ' · ' order by n) from generate_series(101, 106) n $$;
create function pg_temp.falta(p_key text) returns text language sql as $$
  select public.refresh_stock_prices_internal('0c050000-0000-4000-8000-000000000001');
  select concat_ws(' ', n.buy->>'supplier', (n.buy->>'cost')::numeric::integer, case when n.suggest > 0 then 'falta' else 'no falta' end,
                   case when n.buy ? 'gone' then 'no tiene' end, case when n.buy ? 'late' then 'lo debe' end, 'viene ' || nullif(n.coming, 0)::integer, 'aquí ' || nullif(n.on_site, 0)::integer)
    from public.stock_needs_now_internal('0c050000-0000-4000-8000-000000000001') n where n.need_key = p_key $$;
create function pg_temp.pedido(p_supplier text) returns text language sql as $$
  select string_agg(l.value->>'label', ', ' order by l.value->>'label') from public.stock_orders_internal('0c050000-0000-4000-8000-000000000001') o
   cross join lateral jsonb_array_elements(o.needs) l where o.supplier = p_supplier $$;
create function pg_temp.soy(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', p_user, true) $$;

-- ---------------------------------------------------------------------------
-- 1. En sombra decide lo de siempre, y queda anotado qué cambiaría.
select is(public.stock_fact_mode_internal('0c050000-0000-4000-8000-000000000001', 'stock_cost_today'), 'shadow', 'sin ajuste, parte en sombra');
select is(pg_temp.todos(), '3000 bought hace 60 · 2000 bought hace 60 · 1500 bought hace 200 · 4000 card · 1800 card · 9000 card', 'la línea de la última compra o la ficha, como siempre');
select is((select jsonb_agg(distinct c.said) from public.stock_costs_internal('0c050000-0000-4000-8000-000000000001') c), '[{}]'::jsonb, 'y no dice nada nuevo');
select is((select count(*)::integer from public.stock_fact_notes where tenant_id = '0c050000-0000-4000-8000-000000000001'), 1, 'la pasada de cada hora dejó la nota del día');
select is((select data->'list' from public.stock_fact_notes where tenant_id = '0c050000-0000-4000-8000-000000000001'),
  '{"things": 6, "never_bought": 1, "priced_today": 4, "older_than_180_days": 0}'::jsonb, 'cuántas cosas faltan y de dónde saldría su costo');
select is((select string_agg(concat_ws(' ', o->>'supplier', o#>>'{pays,0}' <> o#>>'{pays,1}'), ', ' order by o->>'supplier')
             from public.stock_fact_notes n cross join lateral jsonb_array_elements(n.data->'orders') o where n.tenant_id = '0c050000-0000-4000-8000-000000000001'),
  'Archivo t, Chat t, Pie t, Tienda t', 'y cuánto se movería cada pedido');
select is(current_setting('vinabike.stock_cost_today', true), '', 'después de mirar los dos lados no queda nada prendido');
select is(public.stock_facts_compared_internal('0c050000-0000-4000-8000-000000000001')->'list', (select data->'list' from public.stock_fact_notes where tenant_id = '0c050000-0000-4000-8000-000000000001'),
  'se puede mirar en cualquier momento');
select pg_temp.pasada();
select is((select count(*)::integer from public.stock_fact_notes where tenant_id = '0c050000-0000-4000-8000-000000000001'), 1, 'una fila por día');

-- ---------------------------------------------------------------------------
-- 2. Prendida: el precio más nuevo del mismo proveedor.
select pg_temp.regla('stock_cost_today', 'on');
select is(pg_temp.sale('101'), '3800 file hace 0', 'su archivo de hoy, con el descuento de la cuenta');
select is(pg_temp.sale('102'), '1900 bought hace 60', 'la última compra con el descuento de siempre, no con el de una sola vez');
select is(pg_temp.sale('103'), '1800 quote hace 3', 'lo que cotizó, con el descuento de esa cotización');
select is(pg_temp.sale('104'), '2500 store hace 10', 'lo que mostró su tienda con la cuenta');
select is(pg_temp.sale('105'), '1800 card', 'la ficha, sólo si no hay otro, y sin fecha');
select is(pg_temp.sale('106'), '5700 file hace 0', 'también por el código de barras');
select is((select c.said from public.stock_costs_internal('0c050000-0000-4000-8000-000000000001') c where c.product_id = '0c050000-0000-4000-8000-000000000101'),
  jsonb_build_object('cost_from', 'file', 'cost_on', (now() at time zone 'America/Santiago')::date, 'paid', 3000), 'dice de dónde y de cuándo es, y lo que se pagó antes');
select is((select string_agg(c.said::text, '') from public.stock_costs_internal('0c050000-0000-4000-8000-000000000001') c where c.source in ('bought', 'card')), '{}{}', 'de una compra o de la ficha no hay nada que agregar');

-- Un recargo al pie (un flete) no sube lo que cuesta la cosa.
set local session_replication_role = replica;
update public.purchase_invoices set subtotal = 24000 where tenant_id = '0c050000-0000-4000-8000-000000000001' and supplier_id = '0c050000-0000-4000-8000-000000000032';
set local session_replication_role = origin;
select is(pg_temp.sale('102'), '2000 bought hace 60', 'un recargo al pie no es el precio de la cosa');
set local session_replication_role = replica;
update public.purchase_invoices set subtotal = case when invoice_number = 'C-6' then 16000 else 9500 end
 where tenant_id = '0c050000-0000-4000-8000-000000000001' and supplier_id = '0c050000-0000-4000-8000-000000000032';
set local session_replication_role = origin;
-- Una compra anotada sin proveedor también dice cuánto costó.
set local session_replication_role = replica;
update public.stock_need_products set supplier_id = null where product_id = '0c050000-0000-4000-8000-000000000102';
update public.products set supplier_id = null where id = '0c050000-0000-4000-8000-000000000102';
set local session_replication_role = origin;
select is(pg_temp.sale('102'), '2000 bought hace 60', 'sin saber a quién, lo que decía la compra');
set local session_replication_role = replica;
update public.stock_need_products set supplier_id = '0c050000-0000-4000-8000-000000000032' where product_id = '0c050000-0000-4000-8000-000000000102';
update public.products set supplier_id = '0c050000-0000-4000-8000-000000000032' where id = '0c050000-0000-4000-8000-000000000102';
set local session_replication_role = origin;

-- La oferta del archivo, sólo si baja.
set local session_replication_role = replica;
update public.supplier_catalog_feed_items set price_offer_net = 3500 where supplier_sku = 'ARCH';
set local session_replication_role = origin;
select is(pg_temp.sale('101'), '3500 file hace 0', 'su oferta');
set local session_replication_role = replica;
update public.supplier_catalog_feed_items set price_before_net = 3200 where supplier_sku = 'ARCH';
set local session_replication_role = origin;
select is(pg_temp.sale('101'), '3800 file hace 0', 'una «oferta» sobre el precio de antes no es oferta');
-- La pasada lo busca aunque en el taller no haya cambiado nada.
set local session_replication_role = replica;
update public.supplier_catalog_feed_items set price_net = 4400, price_before_net = null, price_offer_net = null where supplier_sku = 'ARCH';
update public.stock_need_runs set computed_at = clock_timestamp() where tenant_id = '0c050000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
select pg_temp.pasada();
select is((select concat_ws(' ', price_net::integer, price_from, paid_net::integer, theirs) from public.stock_need_products where product_id = '0c050000-0000-4000-8000-000000000101'), '4180 file 3000 30', 'el precio nuevo del archivo entra en la pasada siguiente');
set local session_replication_role = replica;
update public.supplier_catalog_feed_items set price_net = 4000 where supplier_sku = 'ARCH';
set local session_replication_role = origin;
-- Lo que ya no publica, o de un archivo que se dejó de usar, no vale.
set local session_replication_role = replica;
update public.supplier_catalog_feed_items set price_offer_net = null, price_before_net = null, is_listed = false where supplier_sku = 'ARCH';
set local session_replication_role = origin;
select is(pg_temp.sale('101'), '3000 bought hace 60', 'fuera del archivo, la última compra');
set local session_replication_role = replica;
update public.supplier_catalog_feed_items set is_listed = true where supplier_sku = 'ARCH';
update public.supplier_catalog_feeds set enabled = false where id = '0c050000-0000-4000-8000-000000000051';
set local session_replication_role = origin;
select is(pg_temp.sale('101') || ' · ' || pg_temp.sale('106'), '3000 bought hace 60 · 9000 card', 'con el archivo apagado, lo de antes');
-- Si dejó de llegar hace meses, manda lo que se compró después.
set local session_replication_role = replica;
update public.supplier_catalog_feeds set enabled = true, last_ok_at = now() - interval '90 days' where id = '0c050000-0000-4000-8000-000000000051';
set local session_replication_role = origin;
select is(pg_temp.sale('101') || ' · ' || pg_temp.sale('106'), '3000 bought hace 60 · 5700 file hace 90', 'el más nuevo, y dice de cuándo es');
set local session_replication_role = replica;
update public.supplier_catalog_feeds set last_ok_at = now() - interval '1 minute' where id = '0c050000-0000-4000-8000-000000000051';

-- Lo cotizado antes de comprar, o que alguien descartó, no vale. Ni la tienda sin la cuenta.
update public.supplier_quotes set said_at = now() - interval '210 days' where tenant_id = '0c050000-0000-4000-8000-000000000001';
update public.supplier_store_readings set account_session = 'signed_out' where tenant_id = '0c050000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
select is(pg_temp.sale('103') || ' · ' || pg_temp.sale('104'), '1500 bought hace 200 · 4000 card', 'ni una cotización anterior a la compra ni el precio público');
set local session_replication_role = replica;
update public.supplier_quotes set said_at = now() - interval '3 days', dropped_at = now() where tenant_id = '0c050000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
select is(pg_temp.sale('103'), '1500 bought hace 200', 'una cotización descartada tampoco');
set local session_replication_role = replica;
update public.supplier_quotes set dropped_at = null where tenant_id = '0c050000-0000-4000-8000-000000000001';
update public.supplier_store_readings set account_session = 'signed_in' where tenant_id = '0c050000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
select pg_temp.pasada();

-- ---------------------------------------------------------------------------
-- 3. Es el mismo número en todas partes.
select is((select string_agg((n.buy->>'cost')::numeric::integer::text, ' ' order by n.buy->>'sku') from public.stock_need_position_internal('0c050000-0000-4000-8000-000000000001') n),
  '3800 1900 1800 2500 1800 5700', 'la lista');
select is((select round(n.ratio, 3) from public.stock_need_position_internal('0c050000-0000-4000-8000-000000000001') n where n.need_key = 'camara:26:auto'), round(12000 / 1.19 / 1900 - 1, 3), 'y con él se decide qué devuelve la plata antes');
select pg_temp.soy('0c050000-0000-4000-8000-000000000091');
select is((select string_agg((p->>'cost')::numeric::integer::text || coalesce(' ' || (p->>'cost_from'), ''), ', ' order by p->>'sku')
             from jsonb_array_elements(public.stock_needs_v1()->'needs') n cross join lateral jsonb_array_elements(n->'products') p),
  '3800 file, 1900, 1800 quote, 2500 store, 1800, 5700 file', 'los productos que abre la app');
select is((select o.net from public.stock_orders_internal('0c050000-0000-4000-8000-000000000001') o where o.supplier = 'Chat'),
  (select 1800 * n.suggest::numeric from public.stock_needs_now_internal('0c050000-0000-4000-8000-000000000001') n where n.need_key = 'camara:20:auto'), 'el pedido');
select lives_ok($$select public.stock_cart_save_v1(jsonb_build_object('kind', 'need', 'need_key', 'camara:20:auto', 'quantity', 2,
  'supplier_id', '0c050000-0000-4000-8000-000000000033', 'product_id', '0c050000-0000-4000-8000-000000000103'), 0)$$, 'alguien cambia la cantidad');
select is((select concat_ws(' ', (r.data#>>'{buy,cost}')::numeric::integer, r.data#>>'{buy,cost_from}', r.data#>>'{buy,paid}') from public.stock_cart_rows_internal('0c050000-0000-4000-8000-000000000001') r), '1800 quote 1500', 'el carro');
select is((select o.net from public.stock_orders_internal('0c050000-0000-4000-8000-000000000001') o where o.supplier = 'Chat'), 3600::numeric, 'y el pedido otra vez');
-- Con otro proveedor vale el precio de ése, no la última compra al de siempre.
set local session_replication_role = replica;
insert into public.supplier_catalog_feed_items (tenant_id, feed_id, supplier_id, supplier_sku, barcode, name, content_hash, stock, price_net, is_listed) values
  ('0c050000-0000-4000-8000-000000000001', '0c050000-0000-4000-8000-000000000051', '0c050000-0000-4000-8000-000000000031', 'CHAT', '', 'La misma', 'z', 5, 1000, true);
update public.stock_cart_lines set supplier_id = '0c050000-0000-4000-8000-000000000031' where tenant_id = '0c050000-0000-4000-8000-000000000001' and not superseded;
set local session_replication_role = origin;
select is((select concat_ws(' ', (r.data#>>'{buy,cost}')::numeric::integer, r.data#>>'{buy,cost_from}', coalesce(r.data#>>'{buy,paid}', 'nunca')) from public.stock_cart_rows_internal('0c050000-0000-4000-8000-000000000001') r), '950 file nunca', 'el de ese proveedor');
set local session_replication_role = replica;
delete from public.stock_cart_lines where tenant_id = '0c050000-0000-4000-8000-000000000001';
delete from public.supplier_catalog_feed_items where supplier_sku = 'CHAT';
-- Lo pedido sin respuesta se descuenta del mes a lo que cuesta hoy.
insert into public.stock_need_asks (id, tenant_id, supplier_id, product_id, need_key, quantity, asked_at) values
  ('0c050000-0000-4000-8000-000000000061', '0c050000-0000-4000-8000-000000000001', '0c050000-0000-4000-8000-000000000031', '0c050000-0000-4000-8000-000000000101', 'camara:29:francesa', 2, now() - interval '1 day');
set local session_replication_role = origin;
select is(public.purchases_on_order_internal('0c050000-0000-4000-8000-000000000001'), round(2 * 3800 * 1.19), 'lo pedido, a lo que cuesta hoy');
set local session_replication_role = replica;
delete from public.stock_need_asks where tenant_id = '0c050000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
-- El asistente dice de dónde sale.
select is((select substring(i->>'detail' from 'El costo es [^.]*') from jsonb_array_elements(public.assistant_list_stock_needs_v1('camara 29', 'to_order', 5)->'items') i),
  'El costo es el de hoy en el archivo de Archivo (la última compra salió a 3000)', 'y el asistente dice de dónde sale');

-- ---------------------------------------------------------------------------
-- 4. Su archivo dice que hoy no le queda.
set local session_replication_role = replica;
update public.supplier_catalog_feed_items set stock = 0 where supplier_sku = 'ARCH';
set local session_replication_role = origin;
select is(pg_temp.falta('camara:29:francesa'), 'Archivo 3800 falta no tiene', 'no hay otra: sigue faltando, y se dice por qué');
select is(pg_temp.pedido('Archivo'), 'Cámara 27.5, válvula francesa', 'y no va sola en su pedido');
select is((select concat_ws(' ', i->>'group', substring(i->>'detail' from 'Archivo hoy no lo tiene[^.]*')) from jsonb_array_elements(public.assistant_list_stock_needs_v1('camara 29', 'to_order', 5)->'items') i),
  'falta pedir Archivo hoy no lo tiene: no va en su pedido hasta que vuelva a tener', 'el asistente también lo dice');
-- Otro que la vende la ofrece en el pedido que ya sale.
set local session_replication_role = replica;
insert into public.products (id, tenant_id, name, sku, category_id, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, supplier_code, created_at) values
  ('0c050000-0000-4000-8000-000000000107', '0c050000-0000-4000-8000-000000000001', 'Cámara Reserva 29x2.1 FV48', 'SKU107', '0c050000-0000-4000-8000-000000000011', 0, 0, 12000, 2200, true, false, '0c050000-0000-4000-8000-000000000032', 'RES', now() - interval '2 years');
set local session_replication_role = origin;
select public.refresh_stock_needs_internal('0c050000-0000-4000-8000-000000000001');
select is(pg_temp.falta('camara:29:francesa'), 'Archivo 3800 falta no tiene', 'una que nunca se compró no la reemplaza sola');
select is((select concat_ws(' · ', o.buy->>'supplier', o.buy->>'name', o.usual_supplier, o.units > 0) from public.stock_order_offers_internal('0c050000-0000-4000-8000-000000000001') o where o.need_key = 'camara:29:francesa'),
  'Pie · Cámara Reserva 29x2.1 FV48 · Archivo · t', 'se ofrece donde la tienen');
-- Si esa otra ya se compró, se propone ella.
set local session_replication_role = replica;
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount) values
  ('0c050000-0000-4000-8000-000000000001', '0c050000-0000-4000-8000-000000000405', 2, '0c050000-0000-4000-8000-000000000107', 'Reserva', 10, 2300, 23000);
update public.purchase_invoices set subtotal = 31350 where id = '0c050000-0000-4000-8000-000000000405';
set local session_replication_role = origin;
select public.refresh_stock_needs_internal('0c050000-0000-4000-8000-000000000001');
select is(pg_temp.falta('camara:29:francesa'), 'Pie 2185 falta', 'se le pide a quien la tiene');
set local session_replication_role = replica;
update public.supplier_catalog_feed_items set stock = 12 where supplier_sku = 'ARCH';
set local session_replication_role = origin;
select is(pg_temp.falta('camara:29:francesa'), 'Archivo 3800 falta', 'y cuando le vuelve a llegar, vuelve a la de siempre');
set local session_replication_role = replica;
update public.supplier_catalog_feed_items set stock = 0 where supplier_sku = 'ARCH';
update public.supplier_catalog_feeds set last_ok_at = now() - interval '4 days' where id = '0c050000-0000-4000-8000-000000000051';
set local session_replication_role = origin;
select is(pg_temp.falta('camara:29:francesa'), 'Archivo 3800 falta', 'un archivo de hace cuatro días ya no dice qué le queda hoy');
set local session_replication_role = replica;
update public.supplier_catalog_feeds set last_ok_at = now() - interval '1 minute' where id = '0c050000-0000-4000-8000-000000000051';
delete from public.purchase_invoice_lines where product_id = '0c050000-0000-4000-8000-000000000107';
delete from public.stock_need_products where product_id = '0c050000-0000-4000-8000-000000000107';
delete from public.products where id = '0c050000-0000-4000-8000-000000000107';
set local session_replication_role = origin;
-- Entre dos que nunca se compraron, también va después la que no tienen.
set local session_replication_role = replica;
insert into public.products (id, tenant_id, name, sku, category_id, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, supplier_code, created_at) values
  ('0c050000-0000-4000-8000-000000000108', '0c050000-0000-4000-8000-000000000001', 'Cámara Par 27.5x2.1 FV48', 'SKU108', '0c050000-0000-4000-8000-000000000011', 0, 0, 12000, 3000, true, false, '0c050000-0000-4000-8000-000000000032', 'PAR', now() - interval '2 years');
set local session_replication_role = origin;
select public.refresh_stock_needs_internal('0c050000-0000-4000-8000-000000000001');
select is(pg_temp.falta('camara:27.5:francesa'), 'Archivo 5700 falta', 'la que se vende, mientras la tengan');
set local session_replication_role = replica;
update public.supplier_catalog_feed_items set stock = 0 where supplier_sku = 'OTRO';
set local session_replication_role = origin;
select is(pg_temp.falta('camara:27.5:francesa'), 'Pie 3000 falta', 'si no, la que sí hay');
set local session_replication_role = replica;
update public.supplier_catalog_feed_items set stock = 8 where supplier_sku = 'OTRO';
delete from public.stock_need_products where product_id = '0c050000-0000-4000-8000-000000000108';
delete from public.products where id = '0c050000-0000-4000-8000-000000000108';
set local session_replication_role = origin;
select public.refresh_stock_needs_internal('0c050000-0000-4000-8000-000000000001');
-- Pedírsela igual lo decide una persona.
select public.stock_cart_save_v1(jsonb_build_object('kind', 'need', 'need_key', 'camara:29:francesa', 'quantity', 1,
  'supplier_id', '0c050000-0000-4000-8000-000000000031', 'product_id', '0c050000-0000-4000-8000-000000000101'), 0);
select is(pg_temp.pedido('Archivo'), 'Cámara 27.5, válvula francesa, Cámara 29, válvula francesa', 'si alguien la pide igual, va');
select is((select r.data#>>'{buy,gone}' from public.stock_cart_rows_internal('0c050000-0000-4000-8000-000000000001') r), 'true', 'y el carro lo dice');
set local session_replication_role = replica;
delete from public.stock_cart_lines where tenant_id = '0c050000-0000-4000-8000-000000000001';
update public.supplier_catalog_feed_items set stock = 30 where supplier_sku = 'ARCH';

-- ---------------------------------------------------------------------------
-- 5. Una caja atrasada. «Tienda» ha demorado cuatro días a lo más, en tres pedidos.
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, lines_state)
select ('0c050000-0000-4000-8000-0000000007' || n)::uuid, '0c050000-0000-4000-8000-000000000001', '0c050000-0000-4000-8000-000000000034', 'mail', 'P-' || n,
       now() - case n when 72 then 6 else n + 5 end * interval '1 day', 'ok' from unnest(array[72, 80, 85, 90]) n;
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id)
select '0c050000-0000-4000-8000-000000000001', '0c050000-0000-4000-8000-000000000034', ('0c050000-0000-4000-8000-0000000007' || n)::uuid, kind,
       now() - (n + 5 - case kind when 'delivered' then 4 else 5 end) * interval '1 day', 'mail', gen_random_uuid()
  from unnest(array[80, 85, 90]) n cross join unnest(array['delivered', 'received']) kind;
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id) values
  ('0c050000-0000-4000-8000-000000000001', '0c050000-0000-4000-8000-000000000034', '0c050000-0000-4000-8000-000000000772', 'invoiced', now() - interval '6 days', 'mail', gen_random_uuid());
insert into public.supplier_order_lines (tenant_id, order_id, line_no, description, quantity, product_id) values
  ('0c050000-0000-4000-8000-000000000001', '0c050000-0000-4000-8000-000000000772', 1, 'Cámara 24', 40, '0c050000-0000-4000-8000-000000000104');
set local session_replication_role = origin;
create function pg_temp.pedida_hace(p_days integer) returns void language plpgsql as $$
begin
  set local session_replication_role = replica;
  update public.supplier_orders set ordered_at = now() - p_days * interval '1 day' where id = '0c050000-0000-4000-8000-000000000772';
  update public.supplier_order_events set occurred_at = now() - p_days * interval '1 day' where order_id = '0c050000-0000-4000-8000-000000000772' and kind = 'invoiced';
  set local session_replication_role = origin;
end $$;
select is(pg_temp.falta('camara:24:auto'), 'Tienda 2500 no falta viene 40', 'viene: no falta');
select pg_temp.pedida_hace(30);
select is(pg_temp.falta('camara:24:auto'), 'Tienda 2500 no falta viene 40', 'en sombra, una caja de hace un mes la sigue tapando');
select is(public.stock_facts_compared_internal('0c050000-0000-4000-8000-000000000001')#>>'{late,0,need}', 'camara:24:auto', 'y la comparación la nombra');
select pg_temp.regla('stock_late_boxes', 'on');
select is(pg_temp.falta('camara:24:auto'), 'Tienda 2500 falta lo debe', 'prendida, ya no la tapa');
select is(pg_temp.pedido('Tienda'), null, 'no se le pide solo de nuevo a quien la debe');
select is((select n->'late' from jsonb_array_elements(public.stock_needs_v1()->'needs') n where n->>'key' = 'camara:24:auto'),
  jsonb_build_array(jsonb_build_object('order_id', '0c050000-0000-4000-8000-000000000772', 'units', 40, 'supplier', 'Tienda', 'asked_on', (now() at time zone 'America/Santiago')::date - 30,
    'due_on', (public.supplier_order_arrival_internal((select so from public.supplier_orders so where so.id = '0c050000-0000-4000-8000-000000000772'))->>'latest')::date)), 'la app dice cuántas, de quién y desde cuándo');
select ok((select i->>'detail' like '%40 atrasadas de Tienda, pedidas el %ya no se cuentan como que vienen%A Tienda no se le pide solo de nuevo: ya lo debe%'
             from jsonb_array_elements(public.assistant_list_stock_needs_v1('camara 24', 'to_order', 5)->'items') i), 'el asistente lo dice igual');
-- Justo hasta una semana después de su plazo más largo todavía viene.
do $$
declare v_days integer := 4;
begin
  -- Cuatro días es lo más que ha demorado; su plazo cae en el siguiente día abierto.
  loop
    perform pg_temp.pedida_hace(v_days);
    exit when (select bool_or(late) from public.stock_need_incoming_internal('0c050000-0000-4000-8000-000000000001')) or v_days > 25;
    v_days := v_days + 1;
  end loop;
  perform set_config('prueba.dias', v_days::text, true);
end $$;
select ok(current_setting('prueba.dias')::integer between 12 and 15, 'cuatro días, su semana de gracia y el fin de semana');
-- Con menos de tres pedidos no se sabe cuánto demora: al menos diez días y su semana.
set local session_replication_role = replica;
update public.supplier_order_events set kind = 'invoiced' where order_id = '0c050000-0000-4000-8000-000000000780' and kind = 'received';
update public.supplier_orders set closed_at = now(), closed_reason = 'mistake' where id in ('0c050000-0000-4000-8000-000000000780', '0c050000-0000-4000-8000-000000000785');
delete from public.supplier_order_events where order_id in ('0c050000-0000-4000-8000-000000000780', '0c050000-0000-4000-8000-000000000785');
set local session_replication_role = origin;
select pg_temp.pedida_hace(16);
select is(pg_temp.falta('camara:24:auto'), 'Tienda 2500 no falta viene 40', 'con un solo pedido conocido, a los dieciséis días todavía viene');
select pg_temp.pedida_hace(30);
select is(pg_temp.falta('camara:24:auto'), 'Tienda 2500 falta lo debe', 'y a los treinta, no');
-- Lo que ya está en el local sin ingresar no está atrasado: está.
select pg_temp.pedida_hace(30);
set local session_replication_role = replica;
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id) values
  ('0c050000-0000-4000-8000-000000000001', '0c050000-0000-4000-8000-000000000034', '0c050000-0000-4000-8000-000000000772', 'delivered', now() - interval '25 days', 'mail', gen_random_uuid());
set local session_replication_role = origin;
select is(pg_temp.falta('camara:24:auto'), 'Tienda 2500 no falta aquí 40', 'llegó y falta ingresarla');
set local session_replication_role = replica;
delete from public.supplier_order_events where order_id = '0c050000-0000-4000-8000-000000000772' and kind = 'delivered';
set local session_replication_role = origin;
-- «No viene»: el pedido se cierra y la cosa vuelve al de siempre.
select public.supplier_order_close_v1('0c050000-0000-4000-8000-000000000772', 'not_coming');
select is(pg_temp.falta('camara:24:auto') || ' / ' || pg_temp.pedido('Tienda'), 'Tienda 2500 falta / Cámara 24, válvula auto', 'cerrado el pedido, se le vuelve a pedir');
-- Lo que sólo se pidió, sin pedido que mirar, igual.
set local session_replication_role = replica;
insert into public.stock_need_asks (tenant_id, supplier_id, product_id, need_key, quantity, asked_at) values
  ('0c050000-0000-4000-8000-000000000001', '0c050000-0000-4000-8000-000000000034', '0c050000-0000-4000-8000-000000000104', 'camara:24:auto', 40, now() - interval '16 days');
set local session_replication_role = origin;
select is(pg_temp.falta('camara:24:auto'), 'Tienda 2500 no falta viene 40', 'lo pedido hace dieciséis días viene');
set local session_replication_role = replica;
update public.stock_need_asks set asked_at = now() - interval '19 days' where tenant_id = '0c050000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
select is(pg_temp.falta('camara:24:auto'), 'Tienda 2500 falta lo debe', 'a los diecinueve, no');
-- A quien nunca se le vio llegar nada y no se le escribió por chat, se le espera más: suele venir de afuera.
set local session_replication_role = replica;
delete from public.supplier_order_lines where tenant_id = '0c050000-0000-4000-8000-000000000001';
delete from public.supplier_order_events where tenant_id = '0c050000-0000-4000-8000-000000000001';
delete from public.supplier_orders where tenant_id = '0c050000-0000-4000-8000-000000000001';
update public.stock_need_asks set asked_at = now() - interval '50 days' where tenant_id = '0c050000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
select is(pg_temp.falta('camara:24:auto'), 'Tienda 2500 no falta viene 40', 'a los cincuenta días todavía viene');
set local session_replication_role = replica;
delete from public.stock_need_asks where tenant_id = '0c050000-0000-4000-8000-000000000001';
set local session_replication_role = origin;

-- ---------------------------------------------------------------------------
-- 6. Apagar deja todo como estaba, y las dos prendidas no anotan nada.
delete from public.stock_fact_notes where tenant_id = '0c050000-0000-4000-8000-000000000001';
select pg_temp.pasada();
select is((select count(*)::integer from public.stock_fact_notes where tenant_id = '0c050000-0000-4000-8000-000000000001'), 0, 'con las dos prendidas no hay nada que comparar');
select pg_temp.regla('stock_cost_today', 'off');
select is(pg_temp.todos(), '3000 bought hace 60 · 2000 bought hace 60 · 1500 bought hace 200 · 4000 card · 1800 card · 9000 card', 'apagada, lo de siempre');
select pg_temp.regla('stock_late_boxes', 'off');
select pg_temp.pasada();
select is((select count(*)::integer from public.stock_fact_notes where tenant_id = '0c050000-0000-4000-8000-000000000001'), 0, 'apagada tampoco anota');
-- La nota nunca frena la lista.
select pg_temp.regla('stock_cost_today', 'shadow');
alter table public.stock_fact_notes add constraint prueba_no_deja check (day < '2000-01-01') not valid;
update public.stock_need_runs set computed_at = '2000-01-01' where tenant_id = '0c050000-0000-4000-8000-000000000001';
select lives_ok('select pg_temp.pasada()', 'si la nota falla, la pasada sigue');
select ok((select computed_at > '2001-01-01' from public.stock_need_runs where tenant_id = '0c050000-0000-4000-8000-000000000001'), 'y la lista se calcula igual');
select is(current_setting('vinabike.stock_cost_today', true), '', 'y no queda nada prendido a medias');

-- ---------------------------------------------------------------------------
-- 7. Cada taller con lo suyo.
select pg_temp.regla('stock_cost_today', 'on');
select is((select count(*)::integer from public.stock_costs_internal('0c050000-0000-4000-8000-000000000002',
  '[{"product_id": "0c050000-0000-4000-8000-000000000101", "supplier_id": "0c050000-0000-4000-8000-000000000031"}]')), 0, 'otro taller no saca un costo de éste');
select is((select count(*)::integer from public.stock_prices_known_internal('0c050000-0000-4000-8000-000000000002',
  '[{"product_id": "0c050000-0000-4000-8000-000000000101", "supplier_id": "0c050000-0000-4000-8000-000000000031"}]')), 0, 'ni busca su precio');
select is(public.stock_fact_mode_internal('0c050000-0000-4000-8000-000000000002', 'stock_cost_today'), 'shadow', 'ni su ajuste');
select pg_temp.soy('0c050000-0000-4000-8000-000000000092');
select is(public.stock_needs_v1()->'needs', '[]'::jsonb, 'ni ve su lista');

select * from finish();
rollback;
