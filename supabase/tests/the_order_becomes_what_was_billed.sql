-- La factura electrónica deja la compra lista (20261229010000). Datos sintéticos,
-- con rollback.
--   * El pedido pasa a ser lo facturado; lo que no vino queda anotado y ya no viene.
--   * Sin pedido, la compra nace de la factura, con el descuento del proveedor.
--   * La segunda factura del mismo pedido es otra compra.
--   * Lo ya ingresado no se reescribe, y una factura ya registrada no se repite.
--   * Con ella la caja trae su número, su fecha y su vencimiento.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.t() returns uuid language sql immutable as $$ select 'b1110000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.p(n text) returns uuid language sql immutable as $$ select ('b1110000-0000-4000-8000-0000000001' || n)::uuid $$;
create function pg_temp.o(n text) returns uuid language sql immutable as $$ select ('b1110000-0000-4000-8000-0000000002' || n)::uuid $$;
create function pg_temp.s(n text) returns uuid language sql immutable as $$ select ('b1110000-0000-4000-8000-0000000003' || n)::uuid $$;
create function pg_temp.d(n text) returns uuid language sql immutable as $$ select ('b1110000-0000-4000-8000-0000000004' || n)::uuid $$;
create function pg_temp.entra(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true);
$$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.t(), 'Taller Papel', 'papel@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('b1110000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'admin-papel@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id::text like 'b1110000-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values ('b1110000-0000-4000-8000-000000000091', pg_temp.t(), 'admin', '{}', true);
insert into public.purchase_receipt_control_settings (tenant_id, control_mode, activated_at, activated_by) values
  (pg_temp.t(), 'enforce', now(), 'b1110000-0000-4000-8000-000000000091') on conflict (tenant_id) do update set control_mode = 'enforce';
insert into public.suppliers (id, tenant_id, name, rut) values
  (pg_temp.s('01'), pg_temp.t(), 'Mayorista Uno', '76.000.111-1'), (pg_temp.s('02'), pg_temp.t(), 'Sólo Factura', '76.000.222-2'), (pg_temp.s('03'), pg_temp.t(), 'La Luz', '76.000.333-3');
insert into public.products (id, tenant_id, name, website_name, sku, supplier_code, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock, is_set, is_active, supplier_id, inventory_qty, stock_quantity) values
  (pg_temp.p('11'), pg_temp.t(), 'CAMARA 29', 'Cámara aro 29', 'PA-11', 'C29', 5000, 1000, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('01'), 1, 1),
  (pg_temp.p('12'), pg_temp.t(), 'CADENA 8V', null, 'PA-12', 'K8', 20000, 8000, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('01'), 0, 0),
  (pg_temp.p('13'), pg_temp.t(), 'PEDAL PLANO', 'Pedal plano negro', 'PA-13', null, 9000, 3000, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('01'), 0, 0),
  (pg_temp.p('21'), pg_temp.t(), 'LUZ TRASERA USB', null, 'PA-21', '9252', 9000, 3000, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('02'), 0, 0),
  (pg_temp.p('22'), pg_temp.t(), 'BOMBIN BETO', null, 'PA-22', null, 9000, 3000, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('02'), 0, 0);

-- Una compra vieja a cada mayorista: por eso su factura es de mercadería.
set local session_replication_role = replica;
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, subtotal, net_amount, tax, iva_amount, total, paid_amount, tax_treatment, items, created_at) values
  (pg_temp.o('f1'), pg_temp.t(), '100', pg_temp.s('01'), 'Mayorista Uno', now() - interval '200 days', 'paid', 840, 840, 160, 160, 1000, 1000, 'tax_included', '[]', now() - interval '200 days'),
  (pg_temp.o('f2'), pg_temp.t(), '200', pg_temp.s('02'), 'Sólo Factura', now() - interval '200 days', 'paid', 840, 840, 160, 160, 1000, 1000, 'tax_included', '[]', now() - interval '200 days'),
  (pg_temp.o('f3'), pg_temp.t(), '777', pg_temp.s('02'), 'Sólo Factura', now() - interval '20 days', 'paid', 1000, 1000, 190, 190, 1190, 1190, 'tax_included', '[]', now() - interval '20 days');
insert into public.purchase_invoice_lines (id, tenant_id, purchase_invoice_id, line_number, product_id, description, product_sku_snapshot, quantity, unit_cost)
select gen_random_uuid(), pg_temp.t(), v.f, 1, v.p, 'Pieza', 'x', 1, 840 from (values (pg_temp.o('f1'), pg_temp.p('11')), (pg_temp.o('f2'), pg_temp.p('21')), (pg_temp.o('f3'), pg_temp.p('22'))) v(f, p);
set local session_replication_role = origin;

create function pg_temp.pedido(p_id text, p_supplier text, p_ref text, p_days integer, p_net numeric, p_lines jsonb) returns void language sql as $$
  insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, net_amount, tax_amount, total_amount, lines_state)
  values (pg_temp.o(p_id), pg_temp.t(), pg_temp.s(p_supplier), 'mail', p_ref, now() - make_interval(days => p_days), p_net, round(p_net * 0.19), p_net + round(p_net * 0.19), case when p_lines = '[]' then 'none' else 'ok' end);
  insert into public.supplier_order_lines (tenant_id, order_id, line_no, supplier_code, description, quantity, unit_net, line_net, product_id)
  select pg_temp.t(), pg_temp.o(p_id), n, l->>0, l->>1, (l->>2)::numeric, (l->>3)::numeric, (l->>2)::numeric * (l->>3)::numeric, (select id from public.products where tenant_id = pg_temp.t() and sku = l->>4)
    from jsonb_array_elements(p_lines) with ordinality as e(l, n) $$;
create function pg_temp.factura(p_id text, p_supplier text, p_folio text, p_days numeric, p_net numeric, p_lines jsonb, p_more jsonb default '{}', p_type text default '33') returns void language sql as $$
  insert into public.received_tax_documents (id, tenant_id, issuer_party_id, supplier_id, document_type_code, normalized_folio, display_folio, issued_on, received_at, net_amount, tax_amount, total_amount, status, source, metadata)
  select pg_temp.d(p_id), pg_temp.t(), s.party_id, s.id, p_type, p_folio, p_folio, (now() - make_interval(hours => (p_days * 24)::integer))::date, now() - make_interval(hours => (p_days * 24)::integer), p_net, round(p_net * 0.19), p_net + round(p_net * 0.19),
         'captured', 'integration', jsonb_build_object('message', pg_temp.d(p_id), 'lines', (
           select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('n', n, 'code', l->>0, 'name', l->>1, 'quantity', (l->>2)::numeric, 'price', (l->>3)::numeric, 'amount', (l->>4)::numeric, 'measure', l->>5)) order by n)
             from jsonb_array_elements(p_lines) with ordinality as e(l, n))) || p_more
    from public.suppliers s where s.id = pg_temp.s(p_supplier) $$;
create function pg_temp.lineas(p_order uuid) returns text[] language sql stable as $$
  select array_agg(coalesce(l.supplier_code, '-') || ' ' || l.quantity::integer || ' a ' || round(l.unit_net, 2)::text || ' ' || coalesce((select sku from public.products where id = l.product_id), '?') order by l.line_no) from public.supplier_order_lines l where l.order_id = p_order $$;
create function pg_temp.senal(p_order text, p_kind text, p_folio text default null, p_source text default null) returns void language sql as $$
  insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details)
  select so.tenant_id, so.supplier_id, so.id, p_kind, now() - interval '1 day', 'mail', coalesce(p_source, p_order || p_kind || coalesce(p_folio, '')), jsonb_strip_nulls(jsonb_build_object('folio', p_folio)) from public.supplier_orders so where so.id = pg_temp.o(p_order) $$;
create function pg_temp.pasada() returns jsonb language sql as $$ select public.supplier_orders_settle_internal(pg_temp.t()) $$;

-- 1. Facturaron menos que lo pedido --------------------------------------------------

select pg_temp.pedido('01', '01', '33434', 6, 34000, '[["C29", "CAMARA 29 X 2.1", 10, 1000, "PA-11"], ["K8", "CADENA 8 VEL", 2, 8000, "PA-12"], ["P7", "PEDAL PLANO", 4, 2000, "PA-13"]]');
select pg_temp.senal('01', 'invoiced', '53976', pg_temp.d('01')::text);
select pg_temp.factura('01', '01', '53976', 1, 20900, '[["C29", "Camara 29x2.1 AV", 6, 1000, 5700], ["K8", "Cadena 8v", 2, 8000, 15200]]', '{"due_on": "2027-06-30"}');
select is(pg_temp.pasada() ->> 'failed', '0', 'la pasada la une sin tropezar');
select results_eq($$ select tax_document_id, net_amount::integer, tax_amount::integer, total_amount::integer, lines_state from public.supplier_orders where id = pg_temp.o('01') $$,
  $$ values (pg_temp.d('01'), 20900, 3971, 24871, 'ok') $$, 'el pedido queda con el total de la factura');
select is(pg_temp.lineas(pg_temp.o('01')), array['C29 6 a 950.00 PA-11', 'K8 2 a 7600.00 PA-12'], 'y con lo que facturaron, a lo que lo cobraron y con su producto');
select is((select unbilled from public.supplier_orders where id = pg_temp.o('01')),
  jsonb_build_array(jsonb_build_object('code', 'C29', 'description', 'CAMARA 29 X 2.1', 'quantity', 4, 'product_id', pg_temp.p('11')), jsonb_build_object('code', 'P7', 'description', 'PEDAL PLANO', 'quantity', 4, 'product_id', pg_temp.p('13'))),
  'lo que no vino en ella queda anotado');
select results_eq($$ select product_id, sum(quantity)::integer from public.supplier_incoming_lines_internal(pg_temp.t()) where order_id = pg_temp.o('01') group by 1 order by 1 $$,
  $$ values (pg_temp.p('11'), 6), (pg_temp.p('12'), 2) $$, 'y ya no se cuenta como en camino');
select is((select status from public.received_tax_documents where id = pg_temp.d('01')), 'validated', 'la factura queda usada');
select is((select count(*) from public.supplier_order_events where order_id = pg_temp.o('01') and kind = 'invoiced'), 1::bigint, 'con una sola señal');
select is((select details from public.supplier_order_events where order_id = pg_temp.o('01') and kind = 'invoiced'),
  jsonb_build_object('folio', '53976', 'total', 24871, 'on', (now() - interval '1 day')::date), 'que ahora dice el total y la fecha del papel');

select pg_temp.entra('b1110000-0000-4000-8000-000000000091');
create temp table caja on commit drop as select public.supplier_order_box_v1(pg_temp.o('01')) as j;
select is(j -> 'document', jsonb_build_object('number', '53976', 'on', (now() - interval '1 day')::date), 'la caja trae el número y la fecha de la factura') from caja;
select is(j -> 'unbilled', '[{"description": "Cámara aro 29", "quantity": 4}, {"description": "Pedal plano negro", "quantity": 4}]'::jsonb, 'y dice lo que no facturaron, con su nombre') from caja;
select is((j ->> 'total')::numeric, 24871::numeric, 'con el total que hay que pagar') from caja;
select ok((j ->> 'ready')::boolean and jsonb_array_length(j -> 'lines') = 2, 'lista para revisar') from caja;
create temp table entro on commit drop as
select public.supplier_order_receive_v1(pg_temp.o('01'), (select jsonb_agg(jsonb_build_object('line', l ->> 'id', 'charged', (l ->> 'quantity')::integer, 'arrived', (l ->> 'quantity')::integer, 'product', l #>> '{product,id}')) from caja, jsonb_array_elements(j -> 'lines') l),
  (select jsonb_build_object('number', j #>> '{document,number}', 'on', j #>> '{document,on}', 'total', (j ->> 'total')::numeric) from caja)) as j;
select results_eq($$ select pi.invoice_number, pi.total::integer, pi.net_amount::integer, (pi.due_date at time zone 'America/Santiago')::date from public.purchase_invoices pi, entro where pi.id = (entro.j #>> '{invoice,id}')::uuid $$,
  $$ values ('53976', 24871, 20900, '2027-06-30'::date) $$, 'entra con su número, su neto y el día en que vence');
select is((select array_agg(stock_quantity order by sku) from public.products where id in (pg_temp.p('11'), pg_temp.p('12'), pg_temp.p('13'))), array[7, 2, 0], 'y sube el stock de lo que vino');
select pg_temp.entra(null);

-- 2. Sin pedido, la compra nace de la factura ---------------------------------------------

select pg_temp.factura('02', '02', '146853', 0.5, 19000, '[["9252", "LUZ TRASERA USB COB", 4, 3000, 12000], ["7397", "BOMBIN BETO", 8, 1000, 8000]]', '{"adjustments": [{"kind": "D", "unit": "%", "value": 5}]}');
select is(pg_temp.pasada() ->> 'failed', '0', 'la que no tiene pedido tampoco tropieza');
create temp table nueva on commit drop as select * from public.supplier_orders where tax_document_id = pg_temp.d('02');
select results_eq($$ select order_ref, origin, net_amount::integer, total_amount::integer, lines_state from nueva $$, $$ values ('Factura 146853', 'mail', 19000, 22610, 'ok') $$, 'queda una compra con su nombre y su total');
select is(pg_temp.lineas((select id from nueva)), array['9252 4 a 3000.00 PA-21', '7397 8 a 1000.00 PA-22'], 'sus líneas traen el producto, por su código o por su nombre');
select is(pg_temp.pasada() ->> 'orders', '0', 'pasar de nuevo no crea otra');
select is((select count(*) from public.supplier_orders where supplier_id = pg_temp.s('02')), 1::bigint, 'queda una sola');
select is((select count(*) from public.supplier_order_events where order_id = (select id from nueva) and kind = 'invoiced'), 1::bigint, 'con su señal de facturada');
select pg_temp.entra('b1110000-0000-4000-8000-000000000091');
select is(public.supplier_order_box_v1((select id from nueva)) -> 'document' ->> 'number', '146853', 'su caja trae el número');
select is(public.supplier_order_box_v1((select id from nueva)) -> 'unbilled', null, 'y nada que falte');
select pg_temp.entra(null);

-- 3. La que el correo ya nombraba, sin su detalle --------------------------------------------

select pg_temp.pedido('03', '02', 'Factura 146900', 1, 1000, '[]');
select pg_temp.senal('03', 'invoiced', '146900');
select pg_temp.factura('03', '02', '146900', 0.4, 3000, '[["9252", "LUZ TRASERA USB COB", 1, 3000, 3000]]');
select pg_temp.pasada();
select is(pg_temp.lineas(pg_temp.o('03')), array['9252 1 a 3000.00 PA-21'], 'recibe su detalle');
select results_eq($$ select tax_document_id, total_amount::integer, unbilled from public.supplier_orders where id = pg_temp.o('03') $$, $$ values (pg_temp.d('03'), 3570, null::jsonb) $$, 'y no inventa que falte algo');

-- 4. Dos facturas del mismo pedido -------------------------------------------------------------

select pg_temp.pedido('04', '01', '40000', 5, 26000, '[["C29", "CAMARA 29 X 2.1", 10, 1000, "PA-11"], ["K8", "CADENA 8 VEL", 2, 8000, "PA-12"]]');
select pg_temp.senal('04', 'invoiced', '60001'); select pg_temp.senal('04', 'invoiced', '60002');
select pg_temp.factura('05', '01', '60002', 0.3, 16000, '[["K8", "Cadena 8v", 2, 8000, 16000]]');
select pg_temp.factura('04', '01', '60001', 0.3, 10000, '[["C29", "Camara 29x2.1", 10, 1000, 10000]]');
select is(pg_temp.pasada() ->> 'failed', '0', 'dos facturas del mismo pedido no tropiezan');
select is((select array_agg(order_ref || ' ' || total_amount::integer order by total_amount) from public.supplier_orders where tax_document_id in (pg_temp.d('04'), pg_temp.d('05'))), array['Factura 60001 11900', '40000 19040'], 'cada una es una compra');
select is((select unbilled from public.supplier_orders where id = pg_temp.o('04')), null, 'y lo que vino en la otra no queda como que falta');
select is((select count(distinct order_id) from public.supplier_order_events where kind = 'invoiced' and details ->> 'folio' in ('60001', '60002')), 2::bigint, 'cada señal con la suya');

-- 5. Lo que dice lo mismo, o no suma, o ya entró --------------------------------------------------

select pg_temp.pedido('06', '01', '50000', 3, 10000, '[["C29", "CAMARA 29 X 2.1", 10, 1000, "PA-11"]]');
create temp table antes on commit drop as select id from public.supplier_order_lines where order_id = pg_temp.o('06');
select pg_temp.factura('06', '01', '70001', 0.2, 10000, '[["C29", "Camara 29x2.1 valvula auto", 10, 1000, 10000]]');
select pg_temp.pasada();
select is((select array_agg(l.id) from public.supplier_order_lines l where l.order_id = pg_temp.o('06')), (select array_agg(id) from antes), 'si dice lo mismo las líneas no cambian: alguien puede estar revisándola');
select is((select tax_document_id from public.supplier_orders where id = pg_temp.o('06')), pg_temp.d('06'), 'y queda con su factura');

select pg_temp.pedido('07', '01', '50001', 2, 9000, '[["P7", "PEDAL PLANO", 3, 3000, "PA-13"]]');
select pg_temp.factura('07', '01', '70002', 0.2, 9000, '[["P7", "Pedal", 3, 3000, 7000]]');
select pg_temp.pasada();
select is(pg_temp.lineas(pg_temp.o('07')), array['P7 3 a 3000.00 PA-13'], 'una que no suma su neto no toca las líneas');
select is((select tax_document_id from public.supplier_orders where id = pg_temp.o('07')), pg_temp.d('07'), 'pero sí le da su número');

select pg_temp.pedido('08', '01', '50002', 9, 3000, '[["P7", "PEDAL PLANO", 1, 3000, "PA-13"]]');
select pg_temp.senal('08', 'invoiced', '70003'); select pg_temp.senal('08', 'received');
select pg_temp.factura('08', '01', '70003', 0.1, 2000, '[["P7", "Pedal", 1, 2000, 2000]]');
select pg_temp.pasada();
select is(pg_temp.lineas(pg_temp.o('08')) || (select array[total_amount::integer::text] from public.supplier_orders where id = pg_temp.o('08')), array['P7 1 a 3000.00 PA-13', '3570'], 'lo que ya entró no se reescribe');

-- 6. Lo que no es mercadería por llegar -------------------------------------------------------------

select pg_temp.factura('09', '02', '777', 19, 1000, '[["7397", "BOMBIN BETO", 1, 1000, 1000]]');
select pg_temp.factura('10', '03', '88', 1, 1000, '[[null, "Consumo de electricidad", 1, 1000, 1000]]');
select pg_temp.factura('11', '02', '89', 1, 1000, '[["7397", "BOMBIN BETO", 1, 1000, 1000]]', '{}', '61');
select pg_temp.factura('12', '02', '90', 130, 1000, '[["7397", "BOMBIN BETO", 1, 1000, 1000]]');
select is(pg_temp.pasada() ->> 'failed', '0', 'ninguna tropieza');
select is((select count(*) from public.supplier_orders where tax_document_id in (pg_temp.d('09'), pg_temp.d('10'), pg_temp.d('11'), pg_temp.d('12'))), 0::bigint, 'la ya registrada, la de la luz, una nota de crédito y una vieja no son una caja por llegar');
select is((select array_agg(status order by normalized_folio) from public.received_tax_documents where id in (pg_temp.d('09'), pg_temp.d('10'), pg_temp.d('11'), pg_temp.d('12'))), array['validated', 'validated', 'captured', 'captured'], 'la nota de crédito y la vieja siguen guardadas');

-- 7. Lo que no se cuenta por unidad, y quién puede -------------------------------------------------------

select is(public.tax_document_lines_internal(row(null, null, null, null, null, '33', '1', '1', null, now(), 'CLP', 5000, 0, 950, 5950, 'captured', 'integration',
  '{"lines": [{"n": 1, "code": "F", "name": "FUNDA", "detail": "negra", "quantity": 2.5, "measure": "MT", "amount": 5000}, {"n": 2, "name": "Texto sin monto"}]}', null, now(), now())::public.received_tax_documents),
  '[{"code": "F", "description": "FUNDA negra (2.5 MT)", "quantity": 1, "unit": 5000.0000, "total": 5000}]'::jsonb, 'dos metros y medio entran como uno, con su medida escrita');
select is((select count(*) from unnest(array['anon', 'authenticated']) r, unnest(array['public.supplier_order_bill_internal(uuid)', 'public.tax_document_lines_internal(public.received_tax_documents)']) f where has_function_privilege(r, f, 'execute')), 0::bigint, 'sólo el servidor');
select ok(has_function_privilege('authenticated', 'public.supplier_order_box_v1(uuid)', 'execute') and has_function_privilege('authenticated', 'public.supplier_order_receive_v1(uuid,jsonb,jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.supplier_order_box_v1(uuid)', 'execute') and not has_function_privilege('authenticated', 'public.supplier_orders_settle_internal(uuid)', 'execute'), 'y cada función sigue con sus permisos');

select * from finish();
rollback;
