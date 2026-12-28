-- Llegó la caja (20261218020000). Datos sintéticos, con rollback.
--   * La caja llega lista para revisar: cada línea con su producto o con los que
--     se le parecen, y el pago que está en el banco.
--   * Se ingresa entera o nada: compra con su asiento, pago con la fecha del
--     banco, movimiento conciliado y stock.
--   * Lo que no cobraron baja el total con el mismo descuento; lo que cobraron y
--     no venía queda como faltante.
--   * Lo que se elige para un código queda para la próxima.
--   * El mismo envío dos veces no la ingresa dos veces.
--   * Quien no anota pagos la ingresa igual, y la compra queda por pagar.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('ca1a0000-0000-4000-8000-000000000001', 'Taller Caja', 'caja@example.invalid', 'America/Santiago', true),
  ('ca1a0000-0000-4000-8000-000000000002', 'Otro Taller', 'otro-caja@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('ca1a0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'admin-caja@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('ca1a0000-0000-4000-8000-000000000092', 'authenticated', 'authenticated', 'mecanica-caja@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('ca1a0000-0000-4000-8000-000000000093', 'authenticated', 'authenticated', 'ajeno-caja@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id::text like 'ca1a0000-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('ca1a0000-0000-4000-8000-000000000091', 'ca1a0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('ca1a0000-0000-4000-8000-000000000092', 'ca1a0000-0000-4000-8000-000000000001', 'mechanic', '{}', true),
  ('ca1a0000-0000-4000-8000-000000000093', 'ca1a0000-0000-4000-8000-000000000002', 'admin', '{}', true);
insert into public.purchase_receipt_control_settings (tenant_id, control_mode, activated_at, activated_by) values
  ('ca1a0000-0000-4000-8000-000000000001', 'enforce', now(), 'ca1a0000-0000-4000-8000-000000000091')
on conflict (tenant_id) do update set control_mode = 'enforce';

create function pg_temp.entra(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true);
$$;
create function pg_temp.p(n text) returns uuid language sql immutable as $$ select ('ca1a0000-0000-4000-8000-0000000001' || n)::uuid $$;
create function pg_temp.o(n text) returns uuid language sql immutable as $$ select ('ca1a0000-0000-4000-8000-0000000002' || n)::uuid $$;
create function pg_temp.s(n text) returns uuid language sql immutable as $$ select ('ca1a0000-0000-4000-8000-0000000003' || n)::uuid $$;
create function pg_temp.stock(n text) returns integer language sql stable as $$ select stock_quantity from public.products where id = pg_temp.p(n) $$;
create function pg_temp.saldo(p_code text) returns numeric language sql stable as $$
  select coalesce(sum(l.debit_amount - l.credit_amount), 0) from public.journal_lines l join public.journal_entries j on j.id = l.entry_id
   where j.tenant_id = 'ca1a0000-0000-4000-8000-000000000001' and j.status = 'posted' and l.account_code = p_code $$;

insert into public.suppliers (id, tenant_id, name, rut) values
  (pg_temp.s('01'), 'ca1a0000-0000-4000-8000-000000000001', 'Repuestos Uno', '76.000.001-1'),
  (pg_temp.s('02'), 'ca1a0000-0000-4000-8000-000000000001', 'Comercial Dos', '76.000.002-2');
insert into public.products (id, tenant_id, name, website_name, sku, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock,
  is_set, is_active, supplier_id, inventory_qty, stock_quantity) values
  (pg_temp.p('11'), 'ca1a0000-0000-4000-8000-000000000001', 'CAMARA 26 X 1.95', 'Cámara aro 26', 'CA-11', 5000, 1000, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('01'), 2, 2),
  (pg_temp.p('12'), 'ca1a0000-0000-4000-8000-000000000001', 'CADENA 9 VEL', 'Cadena de 9', 'CA-12', 20000, 8000, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('01'), 0, 0),
  (pg_temp.p('13'), 'ca1a0000-0000-4000-8000-000000000001', 'PIOLA CAMBIO MTB 1.90 MTS LARGO', null, 'CA-13', 500, 100, 19, 'product', 'workshop_consumable', false, false, false, true, null, 0, 0),
  (pg_temp.p('14'), 'ca1a0000-0000-4000-8000-000000000001', 'CABLE CAMBIO 1.90 ARCHIVADO', null, 'CA-14', 500, 100, 19, 'product', 'workshop_consumable', false, false, false, false, null, 0, 0),
  (pg_temp.p('15'), 'ca1a0000-0000-4000-8000-000000000001', 'PEDAL PLANO', null, 'CA-15', 9000, 0, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('01'), 0, 0);

-- Uno: el proveedor descuenta 9 % sobre sus líneas. Dos: sin descuento.
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, net_amount, tax_amount, total_amount, lines_state) values
  (pg_temp.o('01'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.s('01'), 'portal', 'P-1', now() - interval '6 days', 27300, 5187, 32487, 'ok'),
  (pg_temp.o('02'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.s('02'), 'mail', 'D-1', now() - interval '5 days', 10000, 1900, 11900, 'ok'),
  (pg_temp.o('03'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.s('01'), 'portal', 'P-2', now() - interval '4 days', 18200, 3458, 21658, 'ok'),
  (pg_temp.o('04'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.s('01'), 'mail', 'P-3', now() - interval '3 days', null, null, 5000, 'none'),
  (pg_temp.o('05'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.s('02'), 'mail', 'D-2', now() - interval '2 days', 2000, 380, 2380, 'ok'),
  (pg_temp.o('06'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.s('02'), 'mail', 'D-3', now() - interval '2 days', 3000, 570, 3570, 'ok'),
  (pg_temp.o('07'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.s('02'), 'mail', 'D-4', now() - interval '1 day', 4000, 760, 4760, 'ok'),
  (pg_temp.o('08'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.s('01'), 'mail', 'P-4', now() - interval '1 day', 8000, 1520, 9520, 'ok');
insert into public.supplier_order_lines (id, tenant_id, order_id, line_no, supplier_code, description, quantity, unit_net, line_net, product_id) values
  (pg_temp.o('11'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.o('01'), 1, 'R1', 'CAMARA 26 X 1.95', 10, 1000, 10000, pg_temp.p('11')),
  (pg_temp.o('12'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.o('01'), 2, 'R2', 'CADENA 9 VEL', 2, 8000, 16000, pg_temp.p('12')),
  (pg_temp.o('13'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.o('01'), 3, 'R3', 'CABLE CAMBIO SOLO 1.90mt M.T.B.', 40, 100, 4000, null),
  (pg_temp.o('21'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.o('02'), 1, null, 'CAMARA 26 X 1.95', 10, 1000, 10000, pg_temp.p('11')),
  (pg_temp.o('31'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.o('03'), 1, 'R1', 'CAMARA 26 X 1.95', 10, 1200, 12000, pg_temp.p('11')),
  (pg_temp.o('32'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.o('03'), 2, 'R2', 'CADENA 9 VEL', 1, 8000, 8000, pg_temp.p('12')),
  (pg_temp.o('51'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.o('05'), 1, null, 'CAMARA 26 X 1.95', 2, 1000, 2000, pg_temp.p('11')),
  (pg_temp.o('61'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.o('06'), 1, null, 'CAMARA 26 X 1.95', 3, 1000, 3000, pg_temp.p('11')),
  (pg_temp.o('71'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.o('07'), 1, null, 'CAMARA 26 X 1.95', 4, 1000, 4000, pg_temp.p('11')),
  (pg_temp.o('81'), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.o('08'), 1, 'R8', 'PEDAL PLANO', 4, 2000, 8000, pg_temp.p('15'));
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details) values
  ('ca1a0000-0000-4000-8000-000000000001', pg_temp.s('01'), pg_temp.o('01'), 'delivered', now() - interval '1 day', 'mail', 'c1', '{}'),
  ('ca1a0000-0000-4000-8000-000000000001', pg_temp.s('02'), pg_temp.o('02'), 'delivered', now() - interval '20 hours', 'mail', 'c2', '{}'),
  ('ca1a0000-0000-4000-8000-000000000001', pg_temp.s('02'), pg_temp.o('02'), 'invoiced', now() - interval '2 days', 'mail', 'c3', '{"folio": "5551"}'),
  ('ca1a0000-0000-4000-8000-000000000001', pg_temp.s('01'), pg_temp.o('04'), 'delivered', now() - interval '2 hours', 'mail', 'c4', '{}');

insert into public.conversations (id, tenant_id, type, channel, title, context_type, context_id, status) values
  (pg_temp.o('e1'), 'ca1a0000-0000-4000-8000-000000000001', 'support', 'whatsapp', 'Comercial Dos', 'supplier', pg_temp.s('02'), 'active');

-- El banco: con qué nombre salen los dos se sabe por un pago ya conciliado.
create temp table medio on commit drop as
select (array_agg(id order by sort_order, id))[1] as id, (array_agg(account_id order by sort_order, id))[1] as cuenta
  from public.payment_methods where tenant_id = 'ca1a0000-0000-4000-8000-000000000001' and code = 'transfer' and is_active;
select ok((select id is not null and cuenta is not null from medio), 'el taller de prueba paga por transferencia');
insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, created_by)
select pg_temp.o('b1'), 'ca1a0000-0000-4000-8000-000000000001', cuenta, repeat('c', 64), 'ca1a0000-0000-4000-8000-000000000091' from medio;
insert into public.bank_statement_rows (id, tenant_id, import_id, source_row_id, ordinal, direction, description, normalized_description, counterparty_observed, amount, balance, booking_date,
  source_page, source_line_start, source_line_end, fingerprint)
select pg_temp.o(r.k), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.o('b1'), r.k, r.n, 'debit', 'TRASPASO A:' || r.quien, 'traspaso a ' || lower(r.quien), r.quien, r.monto, 900000 - r.n, current_date - r.dias, 1, r.n, r.n, repeat(r.n::text, 64)
  from (values ('c1', 1, 'Repuestos Uno S.a. Internet', 1000, 40), ('c2', 2, 'COMERCIAL DOS LT', 2000, 40),
               ('c3', 3, 'repuestos uno s.a.', 32487, 4), ('c4', 4, 'OTRA PERSONA', 11900, 4), ('c5', 5, 'repuestos uno s.a.', 20000, 2)) r(k, n, quien, monto, dias);
insert into public.bank_reconciliation_row_decisions (tenant_id, import_id, row_id, disposition, decided_by, action_kind)
select 'ca1a0000-0000-4000-8000-000000000001', pg_temp.o('b1'), pg_temp.o(k), case when k in ('c1', 'c2') then 'reconciled' else 'pending' end,
       'ca1a0000-0000-4000-8000-000000000091', case when k in ('c1', 'c2') then 'associate_existing' else 'pending' end
  from unnest(array['c1', 'c2', 'c3', 'c4', 'c5']) k;
set local session_replication_role = replica;
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, subtotal, net_amount, tax, iva_amount, total, paid_amount, tax_treatment, items) values
  (pg_temp.o('f1'), 'ca1a0000-0000-4000-8000-000000000001', '700', pg_temp.s('01'), 'Repuestos Uno', now() - interval '40 days', 'paid', 840, 840, 160, 160, 1000, 1000, 'tax_included', '[]'),
  (pg_temp.o('f2'), 'ca1a0000-0000-4000-8000-000000000001', '56', pg_temp.s('02'), 'Comercial Dos', now() - interval '40 days', 'paid', 1681, 1681, 319, 319, 2000, 2000, 'tax_included', '[]'),
  (pg_temp.o('f3'), 'ca1a0000-0000-4000-8000-000000000001', '5560', pg_temp.s('02'), 'Comercial Dos', now(), 'confirmed', 4000, 4000, 760, 760, 4760, 0, 'tax_included', '[]');
-- Los trabajos: Ana aprobó y espera la cadena, que no hay; Beto todavía no dice que
-- sí; la de Cami ya está lista; a Dani le falta una cámara, y de ésas hay; la de Eva
-- entró al día siguiente de la caja.
insert into public.customers (id, tenant_id, name, is_active)
select pg_temp.o('a' || v.n), 'ca1a0000-0000-4000-8000-000000000001', v.name, true
  from (values (1, 'Ana Ejemplo'), (2, 'Beto Ejemplo'), (3, 'Cami Ejemplo'), (4, 'Dani Ejemplo'), (5, 'Eva Ejemplo')) v(n, name);
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, quotation_status, workflow_kind, status, status_id, priority, total_cost, created_at)
select pg_temp.o('7' || chr(96 + v.n)), 'ca1a0000-0000-4000-8000-000000000001', 'PG-C-' || v.n, pg_temp.o('a' || v.n), v.kind,
       case when v.kind = 'quotation' then 'pending' end, v.kind, v.code,
       (select id from public.job_statuses s where s.tenant_id = 'ca1a0000-0000-4000-8000-000000000001' and upper(s.code) = v.code limit 1), 'NORMAL', 9000,
       case when v.n = 5 then now() + interval '1 day' else now() end
  from (values (1, 'service', 'EN_CURSO'), (2, 'quotation', 'PENDIENTE'), (3, 'service', 'FINALIZADO'), (4, 'service', 'EN_CURSO'), (5, 'service', 'EN_CURSO')) v(n, kind, code);
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type, quantity, unit_price, total_price, location_key)
select 'ca1a0000-0000-4000-8000-000000000001', pg_temp.o('7' || chr(96 + v.n)), pg_temp.p(v.p), 'Pieza', 'product', 1, 5000, 5000, 'none'
  from (values (1, '12'), (2, '12'), (3, '12'), (4, '11'), (5, '12')) v(n, p);
insert into public.purchase_payments (id, tenant_id, invoice_id, payment_method_id, amount, date)
select pago.id, 'ca1a0000-0000-4000-8000-000000000001', pago.compra, medio.id, pago.monto, now() - interval '40 days'
  from medio cross join (values (pg_temp.o('d1'), pg_temp.o('f1'), 1000), (pg_temp.o('d2'), pg_temp.o('f2'), 2000)) pago(id, compra, monto);
insert into public.bank_reconciliation_allocations (tenant_id, import_id, row_id, target_kind, target_id, bank_amount, target_amount, match_kind, confidence, provider, instrument, created_by) values
  ('ca1a0000-0000-4000-8000-000000000001', pg_temp.o('b1'), pg_temp.o('c1'), 'purchase_payment', pg_temp.o('d1'), 1000, 1000, 'direct', 'high', 'none', 'unknown', 'ca1a0000-0000-4000-8000-000000000091'),
  ('ca1a0000-0000-4000-8000-000000000001', pg_temp.o('b1'), pg_temp.o('c2'), 'purchase_payment', pg_temp.o('d2'), 2000, 2000, 'direct', 'high', 'none', 'unknown', 'ca1a0000-0000-4000-8000-000000000091');
set local session_replication_role = origin;

-- 1. Quién puede ------------------------------------------------------------------

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['supplier_box_jobs_v1(uuid)', 'supplier_box_products_v1(text)', 'supplier_order_box_v1(uuid)', 'supplier_order_receive_v1(uuid, jsonb, jsonb)', 'bank_counterparty_internal(text)',
       'supplier_order_payment_internal(public.supplier_orders, numeric)', 'supplier_line_candidates_internal(uuid, text)',
       'supplier_order_purchase_internal(public.supplier_orders)', 'supplier_order_boxes_waiting_internal(uuid, uuid)',
       'supplier_order_bank_link_internal(uuid, uuid, uuid, uuid, text)']) f
    cross join unnest(array['anon', 'authenticated']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'supplier_box_jobs_v1(uuid): authenticated, supplier_box_products_v1(text): authenticated, supplier_order_box_v1(uuid): authenticated, supplier_order_receive_v1(uuid, jsonb, jsonb): authenticated', 'lo de adentro no se llama desde afuera');
select throws_like($$select public.supplier_order_box_v1(pg_temp.o('01'))$$, '%supplier_orders_forbidden%', 'sin sesión no se ve la caja');
select throws_like($$select public.supplier_box_products_v1('camara')$$, '%supplier_orders_forbidden%', 'ni se busca en el catálogo');
select pg_temp.entra('ca1a0000-0000-4000-8000-000000000093');
select throws_like($$select public.supplier_order_box_v1(pg_temp.o('01'))$$, '%supplier_order_not_found%', 'otro taller no la ve');
select throws_like($$select public.supplier_order_receive_v1(pg_temp.o('01'), '[{"line":"x"}]')$$, '%supplier_order_not_found%', 'ni la ingresa');
select pg_temp.entra('ca1a0000-0000-4000-8000-000000000091');

-- 2. La caja lista para revisar ---------------------------------------------------

create temp table caja on commit drop as select public.supplier_order_box_v1(pg_temp.o('01')) as j;
select is((select array[j->>'supplier', j->>'ref', j->>'total', j->>'ready'] from caja), array['Repuestos Uno', 'P-1', '32487.00', 'true'], 'dice de quién es y cuánto costó');
select is((select string_agg((x->>'description') || ' ' || (x->>'quantity'), ' | ' order by n) from caja, jsonb_array_elements(j->'lines') with ordinality l(x, n)),
  'CAMARA 26 X 1.95 10 | CADENA 9 VEL 2 | CABLE CAMBIO SOLO 1.90mt M.T.B. 40', 'con lo que se pidió, en orden');
select is((select j#>>'{lines,0,product,name}' from caja), 'Cámara aro 26', 'cada línea con su producto, por el nombre de la tienda');
select is((select j#>>'{lines,0,product,stock}' from caja), '2', 'y lo que había');
select ok((select j#>'{lines,0,candidates}' is null and j#>'{lines,2,product}' is null from caja), 'sólo la que no tiene producto trae parecidos');
select is((select string_agg(c->>'sku', ',') from caja, jsonb_array_elements(j#>'{lines,2,candidates}') c), 'CA-13', 'el cable encuentra la piola, y no la archivada');
select is((select j->'paid' from caja), jsonb_build_object('on', current_date - 4, 'amount', 32487.00), 'y el pago que está en el banco');
select is((select j->'document' from caja), null, 'sin número si el proveedor no lo mandó');
select is((select jsonb_agg(w->>'supplier') from caja, jsonb_array_elements(j->'waiting') w), '["Comercial Dos"]'::jsonb, 'las otras cajas que esperan: la que no trae líneas no se ofrece');
select is((select j->'document'->>'number' from (select public.supplier_order_box_v1(pg_temp.o('02')) as j) x), '5551', 'el número que llegó por correo viene puesto');
select is((select j->'paid' from (select public.supplier_order_box_v1(pg_temp.o('02')) as j) x), null, 'un monto igual a nombre de otra persona no es su pago');
select is((select j->'paid'->>'amount' from (select public.supplier_order_box_v1(pg_temp.o('03')) as j) x), '20000.00', 'el que pagó otro monto se muestra si es el mismo proveedor');
select is((select j->>'ready' from (select public.supplier_order_box_v1(pg_temp.o('04')) as j) x), 'false', 'un pedido sin líneas no se puede revisar así');
select is((select array[uno.j->>'chat', dos.j->>'chat'] from (select public.supplier_order_box_v1(pg_temp.o('01')) as j) uno, (select public.supplier_order_box_v1(pg_temp.o('02')) as j) dos),
  array[null, pg_temp.o('e1')::text], 'y el chat donde se le reclama, si tiene');

create function pg_temp.busca(p_text text) returns text language sql stable as $$
  select string_agg(x->>'sku', ',' order by n) from jsonb_array_elements(public.supplier_box_products_v1(p_text)) with ordinality l(x, n) $$;
select is(pg_temp.busca('CÁMARA aro'), 'CA-11', 'se busca por palabras y sin tildes, también en el nombre de la tienda');
select is(pg_temp.busca('cable cambio'), 'CA-13', 'un cable es una piola, y lo archivado no sale');
select is(pg_temp.busca('ca-12'), 'CA-12', 'o por su código');
select is(array[pg_temp.busca(' '), pg_temp.busca('a'), pg_temp.busca('camara 29')], array[null, null, null]::text[], 'nada es nada');
select is((select x->>'name' from jsonb_array_elements(public.supplier_box_products_v1('cadena 9')) x), 'Cadena de 9', 'con el mismo nombre que en la caja');

-- 3. Lo que no se puede guardar no guarda nada --------------------------------------

create function pg_temp.lineas(p_order uuid, p_cambios jsonb default '{}') returns jsonb language sql stable as $$
  select jsonb_agg(jsonb_build_object('line', l.id, 'charged', l.quantity::integer, 'arrived', l.quantity::integer, 'product', l.product_id)
                   || coalesce(p_cambios->(l.line_no::text), '{}'::jsonb) order by l.line_no)
    from public.supplier_order_lines l where l.order_id = p_order $$;
select throws_like($$select public.supplier_order_receive_v1(pg_temp.o('01'), pg_temp.lineas(pg_temp.o('01')))$$, '%supplier_order_product_missing%', 'una línea sin producto se tiene que resolver');
select throws_like($$select public.supplier_order_receive_v1(pg_temp.o('01'), (pg_temp.lineas(pg_temp.o('01')) - 2))$$, '%supplier_order_lines_changed%', 'tienen que venir todas las líneas');
select throws_like($$select public.supplier_order_receive_v1(pg_temp.o('01'), pg_temp.lineas(pg_temp.o('01')) || (pg_temp.lineas(pg_temp.o('01'))->0))$$, '%supplier_order_lines_changed%', 'y ninguna repetida');
select throws_like($$select public.supplier_order_receive_v1(pg_temp.o('01'), pg_temp.lineas(pg_temp.o('01'), '{"1": {"arrived": 11}}'))$$, '%supplier_order_box_invalid%', 'no llegan más de las que cobraron');
select throws_like($$select public.supplier_order_receive_v1(pg_temp.o('01'), pg_temp.lineas(pg_temp.o('01'), '{"1": {"charged": 0, "arrived": 0}, "2": {"charged": 0, "arrived": 0}, "3": {"charged": 0, "arrived": 0}}'))$$, '%supplier_order_box_empty%', 'una caja vacía no es una caja');
select throws_like($$select public.supplier_order_receive_v1(pg_temp.o('01'), pg_temp.lineas(pg_temp.o('01'), '{"3": {"product": "ca1a0000-0000-4000-8000-000000000114"}}'))$$, '%supplier_order_product_missing%', 'ni con un producto archivado');
select throws_like($$select public.supplier_order_receive_v1(pg_temp.o('04'), '[{"line":"x"}]')$$, '%supplier_order_without_lines%', 'sin líneas no se ingresa por aquí');
select is((select count(*)::integer from public.purchase_invoices where tenant_id = 'ca1a0000-0000-4000-8000-000000000001'), 3, 'y nada quedó a medias');

-- 4. Completa ----------------------------------------------------------------------

create temp table hecho on commit drop as
select public.supplier_order_receive_v1(pg_temp.o('01'), pg_temp.lineas(pg_temp.o('01'), '{"3": {"product": "ca1a0000-0000-4000-8000-000000000113"}}'),
  jsonb_build_object('number', ' 676901 ', 'on', current_date - 2)) as r;
create temp table compra on commit drop as select p.* from public.purchase_invoices p, hecho where p.id = (r#>>'{invoice,id}')::uuid;
select is((select array[invoice_number, supplier_invoice_number, status, total::text, net_amount::text, tax::text, balance::text, discount_value::text, reference] from compra),
  array['676901', '676901', 'paid', '32487.00', '27300.00', '5187.00', '0.00', '2700', 'P-1'], 'la compra queda con su número, su descuento y pagada');
select is((select (date at time zone 'America/Santiago')::date from compra), current_date - 2, 'con la fecha del papel');
select is((select string_agg(l.account_code || ' ' || (l.debit_amount - l.credit_amount)::text, ', ' order by l.account_code)
     from public.journal_entries j join public.journal_lines l on l.entry_id = j.id
    where j.tenant_id = 'ca1a0000-0000-4000-8000-000000000001' and j.source_module = 'purchase_invoices' and j.source_reference = '676901'),
  '1105 23660.00, 2101 -32487.00, 2120 5187.00, 5101 3640.00', 'el asiento separa lo que es insumo y lleva el descuento');
select is((select (y.date at time zone 'America/Santiago')::date || ' ' || y.amount from public.purchase_payments y, compra where y.invoice_id = compra.id),
  (current_date - 4) || ' 32487.00', 'el pago lleva la fecha del banco');
select is((select d.disposition || ' ' || a.target_kind from public.bank_reconciliation_row_decisions d join public.bank_reconciliation_allocations a on a.row_id = d.row_id where d.row_id = pg_temp.o('c3')),
  'reconciled purchase_payment', 'y el movimiento queda conciliado');
select is((select string_agg(d.disposition, ',' order by d.row_id) from public.bank_reconciliation_row_decisions d where d.row_id in (pg_temp.o('c4'), pg_temp.o('c5'))), 'pending,pending', 'los demás siguen pendientes');
select is(array[pg_temp.stock('11'), pg_temp.stock('12'), pg_temp.stock('13')], array[12, 2, 0], 'sube el stock de lo que se vende; el insumo no lleva');
select is((select array[r->>'units', r->>'missing', r->>'supplies', r->>'paid_on', r->>'bank_linked'] from hecho), array['52', '0', '1', (current_date - 4)::text, 'true'], 'dice qué quedó hecho');
select is((select string_agg((x->>'name') || ' ' || (x->>'before') || '→' || (x->>'after'), ' | ') from hecho, jsonb_array_elements(r->'products') x), 'Cámara aro 26 2→12 | Cadena de 9 0→2', 'y cuánto hay ahora de cada cosa');
select is((select string_agg((x->>'number') || ' ' || (x->>'who') || ' ' || (x->>'products'), ' | ') from jsonb_array_elements(public.supplier_box_jobs_v1((select id from compra))) x),
  'PG-C-1 Ana ["Cadena de 9"]', 'y dice quién la esperaba: el que ya dijo que sí, no tiene la suya puesta y no había');
select is((select product_id from public.supplier_order_lines where id = pg_temp.o('13')), pg_temp.p('13'), 'lo que se eligió queda para la próxima');
select is((select string_agg(kind, ',' order by kind) from public.supplier_order_events where order_id = pg_temp.o('01') and kind in ('registered', 'received')), 'received,registered', 'el pedido sabe que entró');
select is((select count(*)::integer from jsonb_array_elements(public.supplier_orders_in_transit_internal('ca1a0000-0000-4000-8000-000000000001')->'orders') x where x->>'id' = pg_temp.o('01')::text), 0, 'y deja de estar en camino');
select is((select array[r->>'already', r#>>'{invoice,number}'] from (select public.supplier_order_receive_v1(pg_temp.o('01'), pg_temp.lineas(pg_temp.o('01')), '{"number": "otro"}') as r) x),
  array['true', '676901'], 'el segundo envío recibe la misma compra');
select is((select count(*)::integer from public.purchase_invoices where supplier_id = pg_temp.s('01')), 2, 'sin ingresarla dos veces');
select is(pg_temp.stock('11'), 12, 'ni sumar dos veces');
select is((select j->>'purchase_id' from (select public.supplier_order_box_v1(pg_temp.o('01')) as j) x), (select id::text from compra), 'y la caja dice en qué compra quedó');

-- 5. No cobraron todo, y algo que cobraron no venía -----------------------------------

select throws_like($$select public.supplier_order_receive_v1(pg_temp.o('03'), pg_temp.lineas(pg_temp.o('03')), '{"number": "676901"}')$$, '%supplier_order_number_used%', 'el mismo proveedor no repite número');
create temp table parte on commit drop as
select public.supplier_order_receive_v1(pg_temp.o('03'), pg_temp.lineas(pg_temp.o('03'), '{"1": {"charged": 6, "arrived": 4}}'), '{"number": "56"}') as r;
select is((select array[p.invoice_number, p.supplier_invoice_number, p.total::text, p.net_amount::text] from public.purchase_invoices p, parte where p.id = (r#>>'{invoice,id}')::uuid),
  array['56-REPU', '56', '16460.00', '13832.00'], 'lo que no cobraron baja el total con el mismo descuento, y el número de otro proveedor no se pisa');
select is((select count(*)::integer from public.journal_entries where tenant_id = 'ca1a0000-0000-4000-8000-000000000001' and source_module = 'purchase_invoices' and source_reference = '56-REPU'), 1, 'con su propio asiento');
select is((select array[r->>'units', r->>'missing', r->>'bank_linked'] from parte), array['5', '2', 'true'], 'faltan dos que cobraron');
select is(array[pg_temp.stock('11'), pg_temp.stock('12')], array[16, 3], 'sube sólo lo que venía');
select is((select string_agg(shortage_quantity || ' ' || discrepancy_reason, ',') from public.purchase_receipt_lines l, parte where l.purchase_invoice_id = (r#>>'{invoice,id}')::uuid and shortage_quantity > 0), '2 No venía en la caja', 'y lo que falta queda anotado');
select is((select amount from public.purchase_payments y, parte where y.invoice_id = (r#>>'{invoice,id}')::uuid), 20000.00, 'el pago es el que salió del banco');
select is((select supplier_credit_balance from public.purchase_invoices p, parte where p.id = (r#>>'{invoice,id}')::uuid), 3540.00, 'y lo de más queda a favor (20261229020000)');

-- 6. El total del papel manda, y quien no anota pagos ingresa igual ----------------------

select pg_temp.entra('ca1a0000-0000-4000-8000-000000000092');
create temp table papel on commit drop as
select public.supplier_order_receive_v1(pg_temp.o('02'), pg_temp.lineas(pg_temp.o('02')), '{"total": "11305"}') as r;
select is((select array[p.status, p.total::text, p.net_amount::text, p.discount_value::text, p.balance::text] from public.purchase_invoices p, papel where p.id = (r#>>'{invoice,id}')::uuid),
  array['confirmed', '11305.00', '9500.00', '500', '11305.00'], 'el total que dice el papel manda, y queda por pagar');
select ok((select invoice_number like 'FC-%' and supplier_invoice_number is null from public.purchase_invoices p, papel where p.id = (r#>>'{invoice,id}')::uuid), 'sin número, lleva uno del taller');
select ok((select r->'paid_on' = 'null'::jsonb from papel), 'sin pago anotado');
select is(pg_temp.stock('11'), 26, 'el stock sube igual');
select ok((select abs(cost - (2 * 1000 + 10 * 910 + 4 * 1092 + 10 * 950) / 26.0) < 1 from public.products where id = pg_temp.p('11')), 'al costo que de verdad se pagó');

select pg_temp.entra('ca1a0000-0000-4000-8000-000000000091');
create temp table sube on commit drop as
select public.supplier_order_receive_v1(pg_temp.o('08'), pg_temp.lineas(pg_temp.o('08')), '{"number": "808", "total": 10472}') as r;
select is((select string_agg(l.account_code || ' ' || (l.debit_amount - l.credit_amount)::text, ', ' order by l.account_code)
     from public.journal_entries j join public.journal_lines l on l.entry_id = j.id
    where j.tenant_id = 'ca1a0000-0000-4000-8000-000000000001' and j.source_module = 'purchase_invoices' and j.source_reference = '808'),
  '1105 8800.00, 2101 -10472.00, 2120 1672.00', 'si el papel dice más, se contabiliza eso');
select is((select array[p.net_amount::text, p.subtotal::text, p.discount_value::text] from public.purchase_invoices p, sube where p.id = (r#>>'{invoice,id}')::uuid), array['8800.00', '8800.00', '0'], 'sin descuento');
select is((select round(cost)::integer from public.products where id = pg_temp.p('15')), 2200, 'y el costo de cada una sube con eso');

-- 7. Sin ficha, como insumo; y lo que alguien ya ingresó por otro lado ---------------------

select pg_temp.entra('ca1a0000-0000-4000-8000-000000000091');
select lives_ok($$select public.supplier_order_receive_v1(pg_temp.o('05'), pg_temp.lineas(pg_temp.o('05'), '{"1": {"product": null, "supply": true}}'), '{"number": "D-9"}')$$, 'un insumo sin ficha entra');
select is((select string_agg(l.account_code, ',' order by l.account_code) from public.journal_entries j join public.journal_lines l on l.entry_id = j.id where j.tenant_id = 'ca1a0000-0000-4000-8000-000000000001' and j.source_reference = 'D-9' and j.source_module = 'purchase_invoices'), '2101,2120,5101', 'a consumibles, no a la bodega');
select is(pg_temp.stock('11'), 26, 'sin tocar el stock de nadie');
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id, details) values
  ('ca1a0000-0000-4000-8000-000000000001', pg_temp.s('02'), pg_temp.o('06'), 'registered', now(), 'purchase_invoice', pg_temp.o('f2')::text, '{}');
select is((select array[r->>'already', r#>>'{invoice,number}'] from (select public.supplier_order_receive_v1(pg_temp.o('06'), pg_temp.lineas(pg_temp.o('06')), '{}') as r) x), array['true', '56'], 'si la ingresaron a mano, muestra esa');
select is((select array[r->>'already', r#>>'{invoice,number}'] from (select public.supplier_order_receive_v1(pg_temp.o('07'), pg_temp.lineas(pg_temp.o('07')), '{}') as r) x), array['true', '5560'], 'y la que acaban de guardar, aunque todavía no esté enlazada');
select is(pg_temp.saldo('1105') + pg_temp.saldo('5101') + pg_temp.saldo('2120') + pg_temp.saldo('2101') + pg_temp.saldo('1110'), 0::numeric, 'y el libro cuadra');
select is((select j.n from (select count(*) as n from (select entry_id from public.journal_lines where tenant_id = 'ca1a0000-0000-4000-8000-000000000001' group by entry_id having sum(debit_amount) <> sum(credit_amount)) d) j), 0::bigint, 'asiento por asiento');

-- 8. Si se anula, se puede ingresar de nuevo ------------------------------------------------

select lives_ok($$select public.void_purchase_goods_receipt((select id from public.purchase_receipts where purchase_invoice_id = (select (r#>>'{invoice,id}')::uuid from sube)), 'Se ingresó por error', 'anula-808')$$, 'la recepción se anula como la de cualquier compra');
select is(pg_temp.stock('15'), 0, 'y devuelve el stock');
select lives_ok($$update public.purchase_invoices set status = 'cancelled' where id = (select (r#>>'{invoice,id}')::uuid from sube)$$, 'y la compra también');
create temp table de_nuevo on commit drop as
select public.supplier_order_receive_v1(pg_temp.o('08'), pg_temp.lineas(pg_temp.o('08')), '{"number": "808"}') as r;
select is((select array[r->>'already', r#>>'{invoice,number}', r->>'units'] from de_nuevo), array[null, '808', '4'], 'la caja entra otra vez, con su mismo número');
select is(pg_temp.stock('15'), 4, 'una sola vez');
-- Sólo las compras: la referencia de un pago es su identificador, al azar, y de vez en cuando
-- empieza con «808» (2026-12-19).
select is((select string_agg(l.account_code || ' ' || s, ', ' order by l.account_code) from (
     select l.account_code, sum(l.debit_amount - l.credit_amount)::text as s from public.journal_entries j join public.journal_lines l on l.entry_id = j.id
      where j.tenant_id = 'ca1a0000-0000-4000-8000-000000000001' and j.status = 'posted' and j.source_module = 'purchase_invoices' and j.source_reference like '808%' group by 1 having sum(l.debit_amount - l.credit_amount) <> 0) l),
  '1105 8000.00, 2101 -9520.00, 2120 1520.00', 'y el libro queda con una sola compra');

-- 9. Al que no cobra IVA aparte (20261228110000) ---------------------------------------------

insert into public.suppliers (id, tenant_id, name) values (pg_temp.s('03'), 'ca1a0000-0000-4000-8000-000000000001', 'Importadora Tres');
insert into public.products (id, tenant_id, name, sku, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock, is_set, is_active, supplier_id, inventory_qty, stock_quantity) values
  (pg_temp.p('16'), 'ca1a0000-0000-4000-8000-000000000001', 'DISCO 160', 'CA-16', 9000, 0, 19, 'product', 'inventory', false, true, false, true, pg_temp.s('03'), 0, 0);
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, net_amount, tax_amount, total_amount, lines_state)
select pg_temp.o(v.n), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.s('03'), 'portal', v.ref, now() - interval '3 days', v.net, v.tax, v.net + v.tax, 'ok'
  from (values ('09', 'I-1', 11900, 0), ('0a', 'I-2', 11900, 0), ('0b', 'I-3', 10000, 1900)) v(n, ref, net, tax);
insert into public.supplier_order_lines (id, tenant_id, order_id, line_no, supplier_code, description, quantity, unit_net, line_net, product_id)
select pg_temp.o(v.l), 'ca1a0000-0000-4000-8000-000000000001', pg_temp.o(v.n), 1, 'I16', 'DISCO 160', 10, 1000, 10000, pg_temp.p('16')
  from (values ('91', '09'), ('92', '0a'), ('93', '0b')) v(l, n);
select is((select j->'no_tax' from (select public.supplier_order_box_v1(pg_temp.o('09')) as j) x), null, 'de un proveedor nuevo no se supone que venga sin IVA');
set local session_replication_role = replica;
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, subtotal, net_amount, tax, iva_amount, total, paid_amount, tax_treatment, items) values
  (pg_temp.o('f4'), 'ca1a0000-0000-4000-8000-000000000001', 'AE-1', pg_temp.s('03'), 'Importadora Tres', now() - interval '40 days', 'received', 5000, 5000, 0, 0, 5000, 5000, 'no_tax', '[]');
set local session_replication_role = origin;
select is((select array[uno.j->>'no_tax', dos.j->>'no_tax', con.j->>'no_tax'] from (select public.supplier_order_box_v1(pg_temp.o('09')) as j) uno,
    (select public.supplier_order_box_v1(pg_temp.o('06')) as j) dos, (select public.supplier_order_box_v1(pg_temp.o('0b')) as j) con),
  array['true', null, null], 'la caja dice si viene sin IVA: lo dice la última compra, y manda el pedido que lo trae');
create temp table sin_iva on commit drop as
select public.supplier_order_receive_v1(pg_temp.o('09'), pg_temp.lineas(pg_temp.o('09')), '{"number": "I-1"}') as r;
select is((select array[p.tax_treatment, p.total::text, p.net_amount::text, p.tax::text, p.discount_value::text] from public.purchase_invoices p, sin_iva where p.id = (r#>>'{invoice,id}')::uuid),
  array['no_tax', '11900.00', '11900.00', '0.00', '0'], 'entra por todo lo que se pagó');
select is((select string_agg(l.account_code || ' ' || (l.debit_amount - l.credit_amount)::text, ', ' order by l.account_code)
     from public.journal_entries j join public.journal_lines l on l.entry_id = j.id
    where j.tenant_id = 'ca1a0000-0000-4000-8000-000000000001' and j.source_module = 'purchase_invoices' and j.source_reference = 'I-1' and l.debit_amount <> l.credit_amount),
  '1105 11900.00, 2101 -11900.00', 'sin un crédito de IVA que no existe');
select is((select round(cost)::integer from public.products where id = pg_temp.p('16')), 1190, 'y el costo de cada una lleva su parte del envío');
create temp table mitad on commit drop as
select public.supplier_order_receive_v1(pg_temp.o('0a'), pg_temp.lineas(pg_temp.o('0a'), '{"1": {"charged": 5, "arrived": 5}}'), '{"number": "I-2"}') as r;
select is((select p.total::text || ' ' || p.tax::text from public.purchase_invoices p, mitad where p.id = (r#>>'{invoice,id}')::uuid), '5950.00 0.00', 'si cobraron menos, tampoco se le suma');
create temp table con_iva on commit drop as
select public.supplier_order_receive_v1(pg_temp.o('0b'), pg_temp.lineas(pg_temp.o('0b')), '{"number": "I-3"}') as r;
select is((select array[p.tax_treatment, p.net_amount::text, p.tax::text] from public.purchase_invoices p, con_iva where p.id = (r#>>'{invoice,id}')::uuid),
  array['tax_included', '10000.00', '1900.00'], 'y el pedido que trae su IVA entra con él');

select * from finish();
rollback;
