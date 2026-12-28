begin;
select no_plan();

-- Lo que viene en camino, donde se decide comprar (20261216110000): el
-- asistente lo lista, «qué hay que reponer» lo descuenta y la app sabe cuánto
-- viene de cada producto. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['supplier_incoming_products_internal(uuid)', 'products_incoming_v1()',
                       'assistant_list_incoming_orders_v1(integer)',
                       'assistant_find_inventory_risks_v2(text, text, integer)',
                       'supplier_order_json_internal(public.supplier_orders)']) f
    cross join unnest(array['anon', 'authenticated']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'assistant_find_inventory_risks_v2(text, text, integer): authenticated, assistant_list_incoming_orders_v1(integer): authenticated, products_incoming_v1(): authenticated',
  'la app y el asistente alcanzan sus tres lecturas, y nadie sin sesión');
select is((select risk || ' ' || policy_decision || ' ' || max_result_count
     from assistant_runtime.assistant_tool_receipt_contract_internal_v1('list_incoming_orders')),
  'read allowed 10', 'la herramienta nueva puede anotar su recibo');
select is((select count(*)::integer from unnest(array['search_inventory', 'check_supplier_stock', 'prepare_task',
      'report_capability_gap', 'prepare_problem_report']) t
    where exists (select 1 from assistant_runtime.assistant_tool_receipt_contract_internal_v1(t))), 5,
  'y las de antes siguen');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e7b0000-0000-4000-8000-000000000001', 'Taller Viene', 'viene@example.invalid', 'America/Santiago', true),
  ('5e7b0000-0000-4000-8000-000000000002', 'Taller Ajeno', 'ajeno@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('5e7b0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'equipo-viene@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('5e7b0000-0000-4000-8000-000000000092', 'authenticated', 'authenticated', 'equipo-ajeno@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id in (
  '5e7b0000-0000-4000-8000-000000000091', '5e7b0000-0000-4000-8000-000000000092');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e7b0000-0000-4000-8000-000000000091', '5e7b0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5e7b0000-0000-4000-8000-000000000092', '5e7b0000-0000-4000-8000-000000000002', 'admin', '{}', true);

set local session_replication_role = replica;
insert into public.suppliers (id, tenant_id, name, is_active) values
  ('5e7b0000-0000-4000-8000-000000000021', '5e7b0000-0000-4000-8000-000000000001', 'Valle', true);
insert into public.products (id, tenant_id, name, sku, category, inventory_qty, stock_quantity, min_stock_level,
  track_stock, is_service, purchase_treatment, is_active, is_set) values
  ('5e7b0000-0000-4000-8000-000000000031', '5e7b0000-0000-4000-8000-000000000001', E'Viene cadena\n6 vel', 'VIE-1', 'parts', 0, 0, 12, true, false, 'inventory', true, false),
  ('5e7b0000-0000-4000-8000-000000000032', '5e7b0000-0000-4000-8000-000000000001', 'Viene cámara 26', 'VIE-2', 'parts', 0, 0, 5, true, false, 'inventory', true, false),
  ('5e7b0000-0000-4000-8000-000000000033', '5e7b0000-0000-4000-8000-000000000001', 'Viene guía de freno', 'VIE-3', 'parts', 1, 1, 4, true, false, 'inventory', true, false);
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, total, status, sent_date) values
  ('5e7b0000-0000-4000-8000-000000000041', '5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000021', 'FC-7', 9000, 'sent', now() - interval '1 day');
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost) values
  ('5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000041', 1, '5e7b0000-0000-4000-8000-000000000033', 'Guía', 2, 400);
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, total_amount, lines_state, purchase_invoice_id) values
  ('5e7b0000-0000-4000-8000-000000000051', '5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000021', 'portal', '9001', now() - interval '3 days', 50000, 'ok', null),
  ('5e7b0000-0000-4000-8000-000000000052', '5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000021', 'mail', '9002', now() - interval '20 days', 30000, 'ok', null),
  ('5e7b0000-0000-4000-8000-000000000053', '5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000021', 'mail', '9003', now() - interval '60 days', 10000, 'ok', null),
  ('5e7b0000-0000-4000-8000-000000000054', '5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000021', 'mail', '9004', now() - interval '70 days', 10000, 'ok', null),
  ('5e7b0000-0000-4000-8000-000000000055', '5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000021', 'erp', 'FC-7', now() - interval '1 day', 9000, 'none', '5e7b0000-0000-4000-8000-000000000041');
insert into public.supplier_order_lines (tenant_id, order_id, line_no, supplier_code, description, quantity, unit_net, line_net, product_id) values
  ('5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000051', 1, '11', 'CADENA 6 VEL', 10, 2990, 29900, '5e7b0000-0000-4000-8000-000000000031'),
  ('5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000051', 2, '12', 'CABLE SIN FICHA', 50, 120, 6000, null),
  ('5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000052', 1, '13', 'CAMARA 26', 5, 1800, 9000, '5e7b0000-0000-4000-8000-000000000032'),
  -- Hace dos meses y sin ninguna señal: no se da por hecho que venga.
  ('5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000053', 1, '11', 'CADENA 6 VEL', 40, 2990, 119600, '5e7b0000-0000-4000-8000-000000000031'),
  -- Ya contado en el local.
  ('5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000054', 1, '11', 'CADENA 6 VEL', 70, 2990, 209300, '5e7b0000-0000-4000-8000-000000000031');
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details) values
  ('5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000021', '5e7b0000-0000-4000-8000-000000000051', 'shipped', now() - interval '1 day', 'mail', 'v1', '{"freight_order": "285000001", "carrier": "Transporte Prueba", "due": 9000}'),
  ('5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000021', '5e7b0000-0000-4000-8000-000000000052', 'delivered', now() - interval '10 days', 'mail', 'v2', '{"freight_order": "285000002", "carrier": "Transporte Prueba"}'),
  ('5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000021', '5e7b0000-0000-4000-8000-000000000054', 'received', now() - interval '50 days', 'purchase_receipt', 'v3', '{}'),
  ('5e7b0000-0000-4000-8000-000000000001', '5e7b0000-0000-4000-8000-000000000021', null, 'shipped', now() - interval '2 hours', 'mail', 'v4', '{"freight_order": "285000003", "carrier": "Transporte Prueba", "due": 7000}');
set local session_replication_role = origin;

select set_config('request.jwt.claims', '{"sub": "5e7b0000-0000-4000-8000-000000000091", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7b0000-0000-4000-8000-000000000091', true);
set local role authenticated;

create temp table viene as select public.assistant_list_incoming_orders_v1(10) as r;
select is((select string_agg(coalesce(i->>'orderNumber', '-') || ' ' || (i->>'state'), ', ' order by ord)
     from viene, jsonb_array_elements(r->'items') with ordinality as e(i, ord)),
  '9002 arrived, FC-7 ordered, 9001 shipping, 9003 ordered, - shipping',
  'primero lo que está en el local sin ingresar, después lo demás y al final los bultos sin pedido');
select is((select (r#>'{items,2}') - 'entityId' - 'orderedOn' - 'shippedOn' - 'expectedOn' - 'expectedBy' from viene),
  jsonb_build_object('supplierName', 'Valle', 'orderNumber', '9001', 'state', 'shipping', 'arrivedOn', null,
    'carrier', 'Transporte Prueba', 'freightNumber', '285000001', 'freightDue', 9000, 'total', 50000.00,
    'purchaseRegistered', false, 'noNewsForAMonth', false, 'linesComplete', true, 'lineCount', 2,
    'lines', jsonb_build_array('10 × Viene cadena 6 vel · stock hoy 0 · $2.990 neto c/u',
                               '50 × CABLE SIN FICHA · sin ficha en el ERP · $120 neto c/u')),
  'cada pedido con lo que cobra el transporte y sus líneas escritas');
select is((select array_agg(jsonb_typeof(i->'expectedOn') || ' ' || jsonb_typeof(i->'expectedBy') order by ord) from viene, jsonb_array_elements(r->'items') with ordinality as e(i, ord)),
  array['null null', 'string string', 'string string', 'string string', 'null null'], 'y cuándo llega el que todavía no está aquí');
select is((select (r->'items'->3->>'noNewsForAMonth') from viene), 'true', 'un pedido viejo sin señales lo dice');
select is((select (r->>'totalMatches') || ' ' || (r->>'hasMore') from viene), '5 false', 'y cuántos son');
select is(public.assistant_list_incoming_orders_v1(2)->>'hasMore', 'true', 'con tope, avisa que hay más');
select throws_ok('select public.assistant_list_incoming_orders_v1(50)', '22023', 'Invalid AI tool arguments', 'el tope es el del recibo');

select is((select string_agg((i->>'sku') || ' ' || (i->>'suggestedOrder') || ' ' || (i->>'incomingQuantity') || ' ' || (i->>'arrivedNotEntered'),
       ', ' order by i->>'sku')
     from jsonb_array_elements(public.assistant_find_inventory_risks_v2('viene', 'any', 10)->'items') i),
  'VIE-1 2 10 0, VIE-2 0 5 5, VIE-3 1 2 0',
  'lo que hay que pedir ya descuenta lo que viene, también lo que se mandó desde el ERP');

select is((select string_agg((i->>'coming')::numeric::integer || ' ' || (i->>'on_site')::numeric::integer, ', ' order by i->>'product_id')
     from jsonb_array_elements(public.products_incoming_v1()) i),
  '10 0, 0 5, 2 0', 'la app sabe cuánto viene y cuánto está en una caja sin ingresar');
select is((select l->>'stock' from jsonb_array_elements(public.supplier_orders_in_transit_v1()->'orders') o,
       jsonb_array_elements(o->'lines') l where o->>'ref' = 'FC-7'), '1', 'cada línea trae el stock de hoy');

reset role;
select set_config('request.jwt.claims', '{"sub": "5e7b0000-0000-4000-8000-000000000092", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7b0000-0000-4000-8000-000000000092', true);
set local role authenticated;
select is(public.assistant_list_incoming_orders_v1(10)->>'status', 'verifiedEmpty', 'otro taller no ve nada');
select is(public.products_incoming_v1(), '[]'::jsonb, 'ni cuánto viene');
reset role;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select throws_ok('select public.products_incoming_v1()', '42501', 'supplier_orders_forbidden', 'sin sesión, nada');

select * from finish();
rollback;
