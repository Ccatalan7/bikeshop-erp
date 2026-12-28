-- Cuánto cuesta hoy lo que ya se compró en AliExpress (20261228080000).
begin;
select plan(34);

insert into public.tenants (id, shop_name) values
  ('9f228080-0000-4000-8000-000000000001', 'Precios A'),
  ('9f228080-0000-4000-8000-000000000002', 'Precios B');
insert into auth.users (id, email, instance_id, aud, role) values
  ('9f228080-0001-4000-8000-000000000001', 'compra-a@example.test', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
delete from public.user_profiles where user_id = '9f228080-0001-4000-8000-000000000001';
insert into public.user_profiles (user_id, tenant_id, role, is_active, permissions) values
  ('9f228080-0001-4000-8000-000000000001', '9f228080-0000-4000-8000-000000000001', 'admin', true, '{}'::jsonb);
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  ('9f228080-0002-4000-8000-000000000001', '9f228080-0000-4000-8000-000000000001', 'AliExpress', 'https://www.aliexpress.com/', true),
  ('9f228080-0002-4000-8000-000000000002', '9f228080-0000-4000-8000-000000000001', 'Otro proveedor', 'https://otro.test/', true);
insert into public.products (id, tenant_id, name, sku, price, cost, is_active) values
  ('9f228080-0003-4000-8000-000000000001', '9f228080-0000-4000-8000-000000000001', 'Pastilla B01', 'P-1', 8000, 1400, true),
  ('9f228080-0003-4000-8000-000000000002', '9f228080-0000-4000-8000-000000000001', 'Pastilla SRAM', 'P-2', 8000, 5724, true),
  ('9f228080-0003-4000-8000-000000000003', '9f228080-0000-4000-8000-000000000001', 'Caliper delantero', 'P-3', 12000, 4555, true),
  ('9f228080-0003-4000-8000-000000000004', '9f228080-0000-4000-8000-000000000001', 'Caliper trasero', 'P-4', 12000, 4555, true);
insert into public.stock_needs (tenant_id, need_key, label, family) values
  ('9f228080-0000-4000-8000-000000000001', 'pastillas:b01', 'Pastillas B01', 'Frenos'),
  ('9f228080-0000-4000-8000-000000000001', 'pastillas:sram', 'Pastillas SRAM', 'Frenos'),
  ('9f228080-0000-4000-8000-000000000001', 'caliper:delantero', 'Caliper delantero', 'Frenos'),
  ('9f228080-0000-4000-8000-000000000001', 'caliper:trasero', 'Caliper trasero', 'Frenos');
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values
  ('9f228080-0000-4000-8000-000000000001', '9f228080-0003-4000-8000-000000000001', 'pastillas:b01', 60, '2026-09-28', 1400, '9f228080-0002-4000-8000-000000000001'),
  ('9f228080-0000-4000-8000-000000000001', '9f228080-0003-4000-8000-000000000002', 'pastillas:sram', 7, '2026-11-13', 5724, '9f228080-0002-4000-8000-000000000001'),
  ('9f228080-0000-4000-8000-000000000001', '9f228080-0003-4000-8000-000000000003', 'caliper:delantero', 15, '2026-11-13', 4555, '9f228080-0002-4000-8000-000000000001'),
  ('9f228080-0000-4000-8000-000000000001', '9f228080-0003-4000-8000-000000000004', 'caliper:trasero', 12, '2026-11-13', 4555, '9f228080-0002-4000-8000-000000000001');

-- Las variantes ya identificadas. Se escriben sin sus guardias: aquí se prueba
-- la lectura, no cómo se identifican.
set local session_replication_role = replica;
insert into public.supplier_variant_resolution_revisions (
  id, tenant_id, supplier_id, listing_id, variant_key, revision_number, state, resolution_kind, option_evidence_hash, option_pack_count,
  option_unit_class, pack_evidence_conflict, edge_set_hash, operation_id, request_fingerprint, decision_source, decision_evidence, decision_evidence_hash)
select v.id::uuid, '9f228080-0000-4000-8000-000000000001', v.supplier::uuid, v.listing, v.variant, v.rev, v.state, v.kind, repeat('a', 64), v.pack,
       v.unit, false, repeat('b', 64), gen_random_uuid(), repeat('c', 64), 'operator_confirmed', '{}'::jsonb, repeat('d', 64)
  from (values
    ('9f228080-0004-4000-8000-000000000001', '9f228080-0002-4000-8000-000000000001', '1005006114758950', 'sku:111', 1, 'active', 'homogeneous', 4, 'pair'),
    ('9f228080-0004-4000-8000-000000000002', '9f228080-0002-4000-8000-000000000001', '1005008348621271', 'sku:222', 1, 'active', 'single', 4, 'pair'),
    ('9f228080-0004-4000-8000-000000000003', '9f228080-0002-4000-8000-000000000001', '1005005789807730', 'sku:333', 1, 'active', 'composite', null, 'unknown'),
    ('9f228080-0004-4000-8000-000000000004', '9f228080-0002-4000-8000-000000000001', '1005000000000001', 'sku:444', 1, 'superseded', 'single', null, 'unknown'),
    ('9f228080-0004-4000-8000-000000000005', '9f228080-0002-4000-8000-000000000002', '1005000000000002', 'sku:555', 1, 'active', 'single', null, 'unknown')
  ) as v(id, supplier, listing, variant, rev, state, kind, pack, unit);
insert into public.supplier_variant_resolution_edges (tenant_id, revision_id, edge_ordinal, product_id, catalog_units_per_purchase, allocation_ratio, component_role)
values
  ('9f228080-0000-4000-8000-000000000001', '9f228080-0004-4000-8000-000000000001', 1, '9f228080-0003-4000-8000-000000000001', 4, 1, 'homogeneous'),
  ('9f228080-0000-4000-8000-000000000001', '9f228080-0004-4000-8000-000000000002', 1, '9f228080-0003-4000-8000-000000000002', 1, 1, 'catalog_product'),
  ('9f228080-0000-4000-8000-000000000001', '9f228080-0004-4000-8000-000000000003', 1, '9f228080-0003-4000-8000-000000000003', 1, 0.5, 'front'),
  ('9f228080-0000-4000-8000-000000000001', '9f228080-0004-4000-8000-000000000003', 2, '9f228080-0003-4000-8000-000000000004', 1, 0.5, 'rear'),
  ('9f228080-0000-4000-8000-000000000001', '9f228080-0004-4000-8000-000000000004', 1, '9f228080-0003-4000-8000-000000000001', 1, 1, 'catalog_product'),
  ('9f228080-0000-4000-8000-000000000001', '9f228080-0004-4000-8000-000000000005', 1, '9f228080-0003-4000-8000-000000000001', 1, 1, 'catalog_product');
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, items, subtotal, total, tax_treatment) values
  ('9f228080-0005-4000-8000-000000000001', '9f228080-0000-4000-8000-000000000001', 'AE-T1', '9f228080-0002-4000-8000-000000000001', 'AliExpress', now() - interval '45 days', 'paid',
   '[{"product_name":"x","source_order_numbers":["8200000000000001","8200000000000002"]},{"product_name":"y","source_order_numbers":["8200000000000001"]},{"product_name":"z"}]'::jsonb, 5724, 5724, 'no_tax'),
  ('9f228080-0005-4000-8000-000000000002', '9f228080-0000-4000-8000-000000000001', 'AE-T2', '9f228080-0002-4000-8000-000000000001', 'AliExpress', now() - interval '45 days', 'cancelled',
   '[{"product_name":"x","source_order_numbers":["9999999999999999"]}]'::jsonb, 1, 1, 'no_tax');
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, source_line_index, line_kind, product_id, line_nature, classification_status,
  description, quantity, unit_cost, discount_amount, net_amount, tax_rate, tax_amount, total_amount, currency_code, source_kind, source_item)
values ('9f228080-0000-4000-8000-000000000001', '9f228080-0005-4000-8000-000000000001', 1, 0, 'item', '9f228080-0003-4000-8000-000000000002', 'inventory', 'classified',
  'Pastilla SRAM', 1, 5724, 0, 5724, 0, 0, 5724, 'CLP', 'legacy_json', '{"supplier_listing_id":"1005008348621271","supplier_variant_key":"sku:222"}'::jsonb);
set local session_replication_role = origin;

-- Qué trae cada paquete.
select is((select array_agg(need_key || ' ' || item_id || ' x' || units || case when pack_in_doubt then ' ?' else '' end order by need_key)
             from public.aliexpress_variants_internal('9f228080-0000-4000-8000-000000000001')),
  array['caliper:delantero 1005005789807730 x1', 'caliper:trasero 1005005789807730 x1', 'pastillas:b01 1005006114758950 x4', 'pastillas:sram 1005008348621271 x4 ?'],
  'cada variante vigente de AliExpress con lo que trae: «4 pares» son cuatro aunque entró uno, y se dice');
select is((select paid_unit from public.aliexpress_variants_internal('9f228080-0000-4000-8000-000000000001') where need_key = 'pastillas:sram'),
  1431.00, 'lo pagado se reparte en los cuatro');
select is((select share from public.aliexpress_variants_internal('9f228080-0000-4000-8000-000000000001') where need_key = 'caliper:trasero'),
  0.5, 'un juego delantero y trasero reparte su precio');
select is((select count(*)::integer from public.aliexpress_variants_internal('9f228080-0000-4000-8000-000000000002')), 0, 'otro taller no ve nada');

-- Los pedidos que conoce.
select is(public.aliexpress_reading_list_internal('9f228080-0000-4000-8000-000000000001') -> 'orders',
  '["8200000000000002", "8200000000000001"]'::jsonb, 'cada pedido una vez, sin los de una compra anulada');

-- Sin cuenta conectada no se pide nada.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is(public.ask_aliexpress_reading_internal('9f228080-0000-4000-8000-000000000001'), false, 'sin conexión no se pide');
select ok(public.store_aliexpress_connection('9f228080-0000-4000-8000-000000000001', '9f228080-0001-4000-8000-000000000001', null,
  'uso-1', now() + interval '30 days', 'renueva-1', now() + interval '60 days', 'compras@example.test', '1'), 'se conecta');
select is((select count(*)::integer from net.http_request_queue where url like '%/aliexpress-catalog' and body ->> 'tenant_id' = '9f228080-0000-4000-8000-000000000001'),
  1, 'y se lee de inmediato');
select is(public.ask_aliexpress_reading_internal('9f228080-0000-4000-8000-000000000001'), true, 'pedirla otra vez enseguida');
select is((select count(*)::integer from net.http_request_queue where url like '%/aliexpress-catalog' and body ->> 'tenant_id' = '9f228080-0000-4000-8000-000000000001'),
  1, 'espera la misma');
update public.aliexpress_connections set renewal_id = '9f228080-0009-4000-8000-000000000001' where tenant_id = '9f228080-0000-4000-8000-000000000001';
update public.aliexpress_reads set asked_at = now() - interval '1 hour' where tenant_id = '9f228080-0000-4000-8000-000000000001';
select ok(public.store_aliexpress_connection('9f228080-0000-4000-8000-000000000001', null, '9f228080-0009-4000-8000-000000000001',
  'uso-2', now() + interval '30 days', 'renueva-2', now() + interval '59 days', null, null), 'renovar la llave');
select is((select count(*)::integer from net.http_request_queue where url like '%/aliexpress-catalog' and body ->> 'tenant_id' = '9f228080-0000-4000-8000-000000000001'),
  1, 'no relee los precios');

-- El boleto.
update public.aliexpress_reads set ticket_hash = encode(extensions.digest('boleto', 'sha256'), 'hex'), ticket_until = now() + interval '5 minutes'
 where tenant_id = '9f228080-0000-4000-8000-000000000001';
select is(public.redeem_aliexpress_reading('9f228080-0000-4000-8000-000000000001', 'otro'), null, 'un boleto cualquiera no vale');
create temporary table lectura on commit drop as select public.redeem_aliexpress_reading('9f228080-0000-4000-8000-000000000001', 'boleto') as r;
select is((select r - 'run' - 'variants' from lectura),
  '{"country":"CL","currency":"CLP","language":"es_ES","orders":["8200000000000002","8200000000000001"]}'::jsonb, 'el suyo trae qué leer y para dónde');
select is(public.redeem_aliexpress_reading('9f228080-0000-4000-8000-000000000001', 'boleto'), null, 'una sola vez');

-- Lo leído.
select is(public.store_aliexpress_reading('9f228080-0000-4000-8000-000000000001', gen_random_uuid(), '[]', '[]', true, null), false, 'una lectura vieja no escribe');
select ok(public.store_aliexpress_reading('9f228080-0000-4000-8000-000000000001', (select (r ->> 'run')::uuid from lectura),
  '[{"item_id":"1005006114758950","sku_id":"111","packs":2,"state":"ok","title":"Pastillas 4 pares","variant":"B01","currency":"CLP","price":5000,"price_has_tax":true,"stock":90,"shipping":1000,"shipping_has_tax":true,"days_min":10,"days_max":20},
    {"item_id":"1005008348621271","sku_id":"222","packs":1,"state":"ok","currency":"CLP","price":6000,"price_has_tax":false,"stock":5,"shipping":0},
    {"item_id":"1005005789807730","sku_id":"333","packs":1,"state":"ok","currency":"CLP","price":9000,"error":"freight_500"}]'::jsonb,
  '[{"order_id":"8200000000000001","status":"FINISH","total":5724,"currency":"CLP","lines":[{"item_id":"1005008348621271","packs":1,"paid":5724}]},
    {"order_id":"8200000000000002","error":"order_unreadable"}]'::jsonb, false, null), 'lo leído se guarda por partes');

set local role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"9f228080-0001-4000-8000-000000000001"}', true);
create temporary table precios on commit drop as select public.aliexpress_prices_v1() as r;
select is((select r #>> '{connection,state}' from precios), 'active', 'el equipo ve la conexión');
select is((select (v ->> 'unit_cost')::numeric from precios, jsonb_array_elements(r -> 'variants') v where v ->> 'need' = 'pastillas:b01'),
  1375.00, 'dos paquetes de cuatro a $5.000 con $1.000 de envío son $1.375 cada una');
select is((select (v ->> 'unit_cost')::numeric from precios, jsonb_array_elements(r -> 'variants') v where v ->> 'need' = 'pastillas:sram'),
  1785.00, 'si el IVA no viene en el precio, se suma');
select ok((select not (v ? 'unit_cost') and (v ->> 'price')::numeric = 9000 from precios, jsonb_array_elements(r -> 'variants') v where v ->> 'need' = 'caliper:trasero'),
  'sin el envío no hay costo por unidad');
select is((select (v ->> 'arrives_to')::date - (v ->> 'arrives_from')::date from precios, jsonb_array_elements(r -> 'variants') v where v ->> 'need' = 'pastillas:b01'),
  10, 'y cuándo llegaría');
select ok((select (v ->> 'pack_in_doubt')::boolean from precios, jsonb_array_elements(r -> 'variants') v where v ->> 'need' = 'pastillas:sram'), 'el paquete dudoso queda a la vista');
select throws_ok($$select * from public.aliexpress_quotes$$, '42501', null, 'nadie mira la tabla');
select throws_ok($$select public.redeem_aliexpress_reading('9f228080-0000-4000-8000-000000000001', 'x')$$, '42501', null, 'ni canjea un boleto');
select is(public.refresh_aliexpress_prices_v1(), true, 'el equipo pide los de hoy');
reset role;

-- La vez siguiente.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is(public.aliexpress_reading_list_internal('9f228080-0000-4000-8000-000000000001') -> 'orders',
  '["8200000000000002"]'::jsonb, 'un pedido terminado no se vuelve a leer');
update public.aliexpress_reads set run_id = '9f228080-0008-4000-8000-000000000001' where tenant_id = '9f228080-0000-4000-8000-000000000001';
update public.aliexpress_quotes set read_at = now() - interval '1 day' where tenant_id = '9f228080-0000-4000-8000-000000000001';
select ok(public.store_aliexpress_reading('9f228080-0000-4000-8000-000000000001', '9f228080-0008-4000-8000-000000000001',
  '[{"item_id":"1005006114758950","sku_id":"111","packs":2,"state":null,"error":"timeout"}]'::jsonb, '[]', true, 'timeout'), 'una que no se pudo leer');
select ok((select price = 5000 and error = 'timeout' and read_at < now() - interval '23 hours' and failed_at is not null
  from public.aliexpress_quotes where item_id = '1005006114758950' and tenant_id = '9f228080-0000-4000-8000-000000000001'), 'conserva la anterior con su fecha');
select ok((select run_id is null and finished_at is not null and error = 'timeout' from public.aliexpress_reads where tenant_id = '9f228080-0000-4000-8000-000000000001'), 'y la lectura queda cerrada');
update public.aliexpress_reads set run_id = '9f228080-0008-4000-8000-000000000002' where tenant_id = '9f228080-0000-4000-8000-000000000001';
select ok(public.store_aliexpress_reading('9f228080-0000-4000-8000-000000000001', '9f228080-0008-4000-8000-000000000002',
  '[{"item_id":"1005006114758950","sku_id":"111","packs":2,"state":"sku_gone","title":"Pastillas","currency":"CLP","others":[{"sku_id":"999","variant":"B01S","price":5200}]}]'::jsonb, '[]', true, null), 'la de siempre ya no está');
select ok((select state = 'sku_gone' and price is null and error is null and others #>> '{0,sku_id}' = '999'
  from public.aliexpress_quotes where item_id = '1005006114758950' and tenant_id = '9f228080-0000-4000-8000-000000000001'), 'y quedan las otras para elegir, sin el precio viejo');

-- Cada madrugada.
update public.aliexpress_reads set asked_at = now() - interval '1 day' where tenant_id = '9f228080-0000-4000-8000-000000000001';
select ok(public.read_aliexpress_every_day() >= 1, 'cada madrugada se relee');
update public.aliexpress_connections set access_until = now() - interval '1 day' where tenant_id = '9f228080-0000-4000-8000-000000000001';
select is(public.ask_aliexpress_reading_internal('9f228080-0000-4000-8000-000000000001'), false, 'con la autorización vencida, no');

select * from finish();
rollback;
