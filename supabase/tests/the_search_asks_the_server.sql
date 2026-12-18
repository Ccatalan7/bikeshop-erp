-- El buscador rápido le pregunta al servidor (20261218130000). Datos sintéticos,
-- con rollback.
--   * Escribir el nombre de una contraparte trae su ficha y sus gastos, también
--     los que llegaron sólo con su nombre, con la plata contada en la ficha.
--   * Una clase con otra palabra filtra («gastos arrendadora»); sola es texto.
--   * Un mes, un monto y un estado («por cobrar», «sin stock») son obligatorios.
--   * Quien no ve finanzas no ve gastos, banco, pagos ni la plata de un
--     proveedor; quien no es de RR.HH. ve sólo su propia ficha.
--   * Una conversación interna ajena no aparece.
--   * Cada taller ve lo suyo; sin sesión no se lee.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5ea70000-0000-4000-8000-000000000001', 'Taller Buscador', 'buscador@example.invalid', 'America/Santiago', true),
  ('5ea70000-0000-4000-8000-000000000002', 'Otro Buscador', 'otro-buscador@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('5ea70000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'admin-buscador@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()),
  ('5ea70000-0000-4000-8000-000000000092', 'authenticated', 'authenticated', 'mecanico-buscador@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()),
  ('5ea70000-0000-4000-8000-000000000093', 'authenticated', 'authenticated', 'otro-buscador@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now());
delete from public.user_profiles where user_id::text like '5ea70000-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5ea70000-0000-4000-8000-000000000091', '5ea70000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5ea70000-0000-4000-8000-000000000092', '5ea70000-0000-4000-8000-000000000001', 'mechanic', '{}', true),
  ('5ea70000-0000-4000-8000-000000000093', '5ea70000-0000-4000-8000-000000000002', 'admin', '{}', true);

create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', '5ea70000-0000-4000-8000-0000000000' || p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce('5ea70000-0000-4000-8000-0000000000' || p_user, ''), true);
$$;
create function pg_temp.t(n text default '1') returns uuid language sql immutable as $$ select ('5ea70000-0000-4000-8000-00000000000' || n)::uuid $$;
create function pg_temp.id(p text, n text) returns uuid language sql immutable as $$ select ('5ea70000-0000-4000-8000-00000000' || p || n)::uuid $$;
create function pg_temp.busca(q text, p_tenant uuid default '5ea70000-0000-4000-8000-000000000001') returns jsonb language sql as $$
  select public.global_search_v1(p_tenant, q, 8, null) $$;
create function pg_temp.total(q text, k text) returns int language sql as $$
  select coalesce((pg_temp.busca(q)#>>array['kinds', k, 'total'])::int, 0) $$;
create function pg_temp.clases(q text) returns text language sql as $$
  select coalesce(string_agg(k, ' ' order by k), '') from jsonb_object_keys(pg_temp.busca(q)->'kinds') k $$;

set local session_replication_role = replica;
insert into public.suppliers (id, tenant_id, name, is_active) values
  (pg_temp.id('10', '01'), pg_temp.t(), 'Arrendadora Ejemplo', true),
  (pg_temp.id('10', '02'), pg_temp.t(), 'Bicicletas Ejemplo Ltda', true),
  (pg_temp.id('10', '03'), pg_temp.t('2'), 'Arrendadora Ejemplo', true);
insert into public.expense_categories (id, tenant_id, name) values
  (pg_temp.id('11', '01'), pg_temp.t(), 'Arriendo'),
  (pg_temp.id('11', '02'), pg_temp.t('2'), 'Arriendo');
-- Uno vinculado, dos sólo con el nombre (como los que crea la cartola) y uno
-- del otro taller con el mismo nombre.
insert into public.expenses (id, tenant_id, expense_number, supplier_id, supplier_name, category_id,
  notes, issue_date, total_amount, balance, payment_status, posting_status) values
  (pg_temp.id('12', '01'), pg_temp.t(), 'GTO-90001', pg_temp.id('10', '01'), 'Arrendadora Ejemplo', pg_temp.id('11', '01'),
   'Gasto Arriendo', '2025-10-05 12:00-03', 400000, 0, 'paid', 'posted'),
  (pg_temp.id('12', '02'), pg_temp.t(), 'GTO-90002', null, 'Arrendadora Ejemplo', pg_temp.id('11', '01'),
   null, '2025-12-05 12:00-03', 450000, 0, 'paid', 'posted'),
  (pg_temp.id('12', '03'), pg_temp.t(), 'GTO-90003', null, 'arrendadora  ejemplo ', pg_temp.id('11', '01'),
   null, '2026-11-05 12:00-03', 123450, 123450, 'pending', 'posted'),
  (pg_temp.id('12', '04'), pg_temp.t('2'), 'GTO-90004', pg_temp.id('10', '03'), 'Arrendadora Ejemplo', pg_temp.id('11', '02'),
   null, '2026-11-05 12:00-03', 999999, 0, 'paid', 'posted');
insert into public.bank_statement_rows (id, tenant_id, import_id, source_row_id, ordinal, direction, description,
  normalized_description, source_page, source_line_start, source_line_end, fingerprint, booking_date, amount) values
  (pg_temp.id('13', '01'), pg_temp.t(), pg_temp.id('14', '01'), 'r1', 1, 'debit', 'TRASPASO A:Arrendadora Ejemplo',
   'traspaso a arrendadora ejemplo', 1, 1, 1, repeat('a', 64), '2026-11-06', 123450);
insert into public.customers (id, tenant_id, name, rut, phone, is_active) values
  (pg_temp.id('15', '01'), pg_temp.t(), 'Ana Ejemplo', '11.111.111-1', '+56 9 1111 2222', true),
  (pg_temp.id('15', '02'), pg_temp.t('2'), 'Ana Ejemplo', '22.222.222-2', null, true);
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_name, total, balance, status, date) values
  (pg_temp.id('16', '01'), pg_temp.t(), 'FV-90001', 'Ana Ejemplo', 52000, 52000, 'confirmed', '2026-12-01 12:00-03'),
  (pg_temp.id('16', '02'), pg_temp.t(), 'FV-90002', 'Ana Ejemplo', 30000, 0, 'paid', '2026-12-02 12:00-03'),
  (pg_temp.id('16', '03'), pg_temp.t(), 'FV-90003', 'Ana Ejemplo', 10000, 10000, 'cancelled', '2026-12-03 12:00-03');
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, total, balance, status, date) values
  (pg_temp.id('20', '01'), pg_temp.t(), 'FC-90001', pg_temp.id('10', '02'), 'Bicicletas Ejemplo Ltda', 120000, 120000, 'received', '2026-12-04 12:00-03');
insert into public.products (id, tenant_id, name, sku, is_service, is_active, stock_quantity) values
  (pg_temp.id('17', '01'), pg_temp.t(), 'Cadena Prueba 9v', 'CP9', false, true, 0),
  (pg_temp.id('17', '02'), pg_temp.t(), 'Cadena Prueba 11v', 'CP11', false, true, 4);
-- Componentes / Llantas / Cubiertas, y Servicio / Llantas: lo que guarda cada
-- una se cuenta como la lista al abrirla (activos, con sus hijas, sin los
-- componentes de un juego).
insert into public.product_categories (id, tenant_id, name, full_path, parent_id, is_active) values
  (pg_temp.id('21', '01'), pg_temp.t(), 'Componentes', 'Componentes', null, true),
  (pg_temp.id('21', '02'), pg_temp.t(), 'Llantas', 'Componentes / Llantas', pg_temp.id('21', '01'), true),
  (pg_temp.id('21', '03'), pg_temp.t(), 'Cubiertas', 'Componentes / Llantas / Cubiertas', pg_temp.id('21', '02'), true),
  (pg_temp.id('21', '04'), pg_temp.t(), 'Servicio', 'Servicio', null, true),
  (pg_temp.id('21', '05'), pg_temp.t(), 'Llantas', 'Servicio / Llantas', pg_temp.id('21', '04'), true);
insert into public.products (id, tenant_id, name, sku, is_service, is_active, stock_quantity, category_id, parent_set_id) values
  (pg_temp.id('22', '01'), pg_temp.t(), 'Cubierta Prueba 29', 'CU29', false, true, 2, pg_temp.id('21', '03'), null),
  (pg_temp.id('22', '02'), pg_temp.t(), 'Cubierta Prueba 27', 'CU27', false, true, 0, pg_temp.id('21', '03'), null),
  (pg_temp.id('22', '03'), pg_temp.t(), 'Cubierta Retirada', 'CU00', false, false, 0, pg_temp.id('21', '03'), null),
  (pg_temp.id('22', '04'), pg_temp.t(), 'Cubierta de un juego', 'CUJ', false, true, 1, pg_temp.id('21', '03'), pg_temp.id('22', '01')),
  (pg_temp.id('22', '05'), pg_temp.t(), 'Llanta Prueba', 'LL1', false, true, 1, pg_temp.id('21', '02'), null),
  (pg_temp.id('22', '06'), pg_temp.t(), 'Centrado de llanta', 'SV1', true, true, 0, pg_temp.id('21', '05'), null),
  (pg_temp.id('22', '07'), pg_temp.t(), 'Enrayado de llanta', 'SV2', true, true, 0, pg_temp.id('21', '05'), null);
insert into public.employees (id, tenant_id, first_name, last_name, status) values
  (pg_temp.id('18', '01'), pg_temp.t(), 'Ejemplo', 'Uno', 'active'),
  (pg_temp.id('18', '02'), pg_temp.t(), 'Ejemplo', 'Dos', 'active');
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, status, title, created_by) values
  (pg_temp.id('19', '01'), pg_temp.t(), 'support', 'whatsapp', 'supplier', 'active', 'Arrendadora Ejemplo', '5ea70000-0000-4000-8000-000000000092'),
  (pg_temp.id('19', '02'), pg_temp.t(), 'internal', 'internal', 'internal', 'active', 'Arrendadora Ejemplo interno', '5ea70000-0000-4000-8000-000000000092');
set local session_replication_role = origin;

-- 1. Quién puede ----------------------------------------------------------------------

select ok(has_function_privilege('authenticated', 'public.global_search_v1(uuid, text, integer, text[])', 'execute'),
  'una sesión puede buscar');
select ok(not has_function_privilege('anon', 'public.global_search_v1(uuid, text, integer, text[])', 'execute'),
  'sin sesión no se llama');
select throws_ok($$ select pg_temp.busca('ana') $$, '42501', null, 'sin sesión no se lee');
select pg_temp.entra('91');
select throws_ok($$ select pg_temp.busca('ana', '5ea70000-0000-4000-8000-000000000002') $$, '42501', null,
  'otro taller no se lee');

-- 2. Cómo se lee lo escrito -----------------------------------------------------------

select is(public.global_search_parse_v1('gastos arrendadora diciembre')->'tokens',
  '[{"t": "gastos", "kind": "expense"}, {"t": "arrendadora"}, {"t": "diciembre", "month": 12}]'::jsonb,
  'una clase y un mes con otra palabra filtran');
select is(public.global_search_parse_v1('gastos')->'tokens', '[{"t": "gastos"}]'::jsonb,
  'una sola palabra de clase es texto');
select is((public.global_search_parse_v1('$123.450')->>'amount')::bigint, 123450::bigint, 'un monto');
select is(public.global_search_parse_v1('lo que debo')->'tokens', '[]'::jsonb, 'las palabras vacías no piden nada');
select ok((public.global_search_parse_v1('lo que debo')->>'payable')::boolean, 'debo: por pagar');
select ok(not (public.global_search_parse_v1('lo que debo')->>'receivable')::boolean, 'debo no es por cobrar');
select ok((public.global_search_parse_v1('facturas por cobrar')->>'receivable')::boolean, 'por cobrar');
select is(public.global_search_parse_v1('cadena sin stock')->>'stock', 'out', 'sin stock');
select is(public.global_search_parse_v1('Árbol ÑANDÚ')->>'folded', 'arbol nandu', 'pliega como el cliente');

-- 3. Una contraparte trae sus gastos ---------------------------------------------------

select is(pg_temp.clases('arrendadora'), 'conversation expense supplier', 'la ficha, sus gastos y su conversación');
select is(pg_temp.total('arrendadora', 'expense'), 3, 'los tres gastos, también los que sólo tienen el nombre');
select is((pg_temp.busca('arrendadora')#>>'{kinds,supplier,rows,0,expenses,count}')::int, 3,
  'la ficha cuenta los tres gastos');
select is((pg_temp.busca('arrendadora')#>>'{kinds,supplier,rows,0,expenses,total}')::numeric, 973450::numeric,
  'y su plata, sin la del otro taller');
select is((pg_temp.busca('arrendadora')#>>'{kinds,supplier,rows,0,expenses,pending}')::numeric, 123450::numeric,
  'lo que falta pagarle');
select is(pg_temp.busca('arrendadora')#>>'{kinds,expense,rows,0,expense_number}', 'GTO-90003', 'el más nuevo primero');
select is(pg_temp.busca('arrendadora')#>>'{kinds,expense,rows,0,category_name}', 'Arriendo', 'con su categoría');
select is(pg_temp.total('arriendo', 'expense'), 3, 'la categoría se busca');

select is(pg_temp.clases('gastos arrendadora'), 'expense', 'una clase con otra palabra deja sólo esa clase');
select is(pg_temp.total('gastos arrendadora diciembre', 'expense'), 1, 'el mes se cumple con la fecha');
select is(pg_temp.busca('gastos arrendadora diciembre')#>>'{kinds,expense,rows,0,expense_number}', 'GTO-90002',
  'el de diciembre');
select is(pg_temp.total('pagos arrendadora', 'expense'), 3, 'pagos de una contraparte son sus gastos');
select is(pg_temp.clases('gastos'), '', 'gastos solo es texto: acá nada dice «gastos»');
select is(pg_temp.clases('facturas de compra'), '', 'sólo clases: la contesta su pantalla');

-- 4. Montos y estados -----------------------------------------------------------------

select is(pg_temp.clases('$123.450'), 'bank expense', 'un monto trae el gasto y el movimiento del banco');
select is(pg_temp.total('123450', 'bank'), 1, 'también escrito sin puntos');
select is(pg_temp.total('arrendadora', 'bank'), 0, 'el banco sólo cuando se pide');
select is(pg_temp.clases('lo que debo'), 'expense purchase', 'por pagar: gastos y compras con saldo');
select is(pg_temp.total('lo que debo', 'purchase'), 1, 'la compra con saldo');
select is(pg_temp.clases('facturas por cobrar'), 'sales_invoice', 'por cobrar no trae compras');
select is(pg_temp.total('lo que debo', 'expense'), 1, 'sólo el gasto pendiente');
select is(pg_temp.total('facturas por cobrar', 'sales_invoice'), 1, 'por cobrar: con saldo, sin la anulada');
select is(pg_temp.clases('cadena sin stock'), 'product', 'sin stock: sólo productos');
select is(pg_temp.busca('cadena sin stock')#>>'{kinds,product,rows,0,sku}', 'CP9', 'el que no tiene');
select is(pg_temp.busca('cp11')#>>'{kinds,product,rows,0,sku}', 'CP11', 'el SKU exacto primero');
select is(pg_temp.total('bicicletas', 'supplier'), 1, 'una sola palabra de clase encuentra al proveedor que la lleva');
select is(pg_temp.busca('11111111')#>>'{kinds,customer,rows,0,name}', 'Ana Ejemplo', 'el RUT sin puntos');
select is(pg_temp.busca('56911112222')#>>'{kinds,customer,rows,0,name}', 'Ana Ejemplo', 'el teléfono sin espacios');

select is((pg_temp.busca('cubiertas')#>>'{kinds,category,rows,0,product_count}')::int, 2,
  'una categoría cuenta sus activos, sin los de un juego');
select is(pg_temp.total('llantas', 'category'), 3, 'las dos Llantas y la que está dentro de una');
select is((select string_agg(r->>'name', ' ' order by ord) from jsonb_array_elements(pg_temp.busca('llantas')#>'{kinds,category,rows}') with ordinality x(r, ord)),
  'Llantas Llantas Cubiertas', 'las que se llaman así primero');
select is((select (r->>'product_count')::int from jsonb_array_elements(pg_temp.busca('llantas')#>'{kinds,category,rows}') r
            where r->>'parent_path' = 'Componentes'), 3, 'la madre cuenta lo de sus hijas');
select is((select (r->>'service_count')::int from jsonb_array_elements(pg_temp.busca('llantas')#>'{kinds,category,rows}') r
            where r->>'parent_path' = 'Servicio'), 2, 'la de servicios cuenta servicios');

-- 5. Permisos -------------------------------------------------------------------------

select is(pg_temp.total('arrendadora', 'conversation'), 1, 'la conversación interna ajena no aparece');
select is(pg_temp.total('ejemplo', 'employee'), 2, 'el administrador ve el equipo');

select pg_temp.entra('92');
select is(pg_temp.clases('arrendadora'), 'conversation supplier', 'sin finanzas: ni gastos');
select ok(pg_temp.busca('arrendadora')#>'{kinds,supplier,rows,0,expenses}' = 'null'::jsonb,
  'ni la plata del proveedor');
select is(pg_temp.clases('$123.450'), '', 'ni el banco ni montos');
select is(pg_temp.total('ejemplo', 'employee'), 0, 'sin RR.HH. ni ficha propia: nadie del equipo');
select is(pg_temp.total('arrendadora', 'conversation'), 2, 'quien creó la interna sin participantes sí la ve');

-- 6. Cada taller lo suyo --------------------------------------------------------------

select pg_temp.entra('93');
select is((public.global_search_v1(pg_temp.t('2'), 'arrendadora', 8, null)#>>'{kinds,expense,total}')::int, 1,
  'el otro taller ve su gasto');
select is((public.global_search_v1(pg_temp.t('2'), 'ana', 8, null)#>>'{kinds,customer,total}')::int, 1,
  'y su cliente, no el del primero');

select * from finish();
rollback;
