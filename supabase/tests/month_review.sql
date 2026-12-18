-- El mes, cerrado y explicado (20261218013000).
-- Necesita la forma de producción: scripts/db/test_production_shape.sh.
-- Todo inventado. Se mira desde el jueves 17-12-2026 a las 08:00 de Chile.
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select no_plan();

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('e15c0000-0000-4000-8000-000000000001', 'Taller Meses', 'meses@example.invalid', 'America/Santiago', true),
  ('e15c0000-0000-4000-8000-000000000002', 'Taller Vecino', 'vecino-meses@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id::uuid, 'authenticated', 'authenticated', v.mail, '', now(), '{"account_type":"erp_staff"}', jsonb_build_object('full_name', v.name), now(), now()
  from (values ('e15c0000-0000-4000-8000-000000000091', 'duena-meses@example.invalid', 'Dueña Prueba'),
               ('e15c0000-0000-4000-8000-000000000092', 'meson-meses@example.invalid', 'Mesón Prueba'),
               ('e15c0000-0000-4000-8000-000000000093', 'vecina-meses@example.invalid', 'Vecina Prueba')) v(id, mail, name);
delete from public.user_profiles where user_id::text like 'e15c0000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('e15c0000-0000-4000-8000-000000000091', 'e15c0000-0000-4000-8000-000000000001', 'admin', '{"access_accounting":true}', true),
  ('e15c0000-0000-4000-8000-000000000092', 'e15c0000-0000-4000-8000-000000000001', 'mechanic', '{}', true),
  ('e15c0000-0000-4000-8000-000000000093', 'e15c0000-0000-4000-8000-000000000002', 'admin', '{"access_accounting":true}', true);
insert into public.company_settings (tenant_id, key, value) values
  ('e15c0000-0000-4000-8000-000000000001', 'agent_today_owner', 'e15c0000-0000-4000-8000-000000000091');

create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user, true);
$$;
create function pg_temp.cuenta(p_code text) returns uuid language sql as $$
  select id from public.accounts where tenant_id = 'e15c0000-0000-4000-8000-000000000001' and code = p_code order by id limit 1
$$;
-- Un asiento de dos líneas, como lo habría dejado su módulo, anotado antes del cierre.
create function pg_temp.asiento(p_day date, p_module text, p_debit text, p_credit text, p_amount numeric,
  p_created timestamptz default '2026-12-01 09:00-03', p_ref text default null, p_text text default 'Prueba') returns uuid language plpgsql as $$
declare v uuid := gen_random_uuid();
begin
  insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, source_module, source_reference, status, total_debit, total_credit, created_at)
  values (v, 'e15c0000-0000-4000-8000-000000000001', 'PR-' || left(v::text, 8), p_day, p_text, 'adjustment', p_module, p_ref, 'posted', p_amount, p_amount, p_created);
  insert into public.journal_lines (tenant_id, entry_id, account_id, account_code, account_name, description, debit_amount, credit_amount)
  values ('e15c0000-0000-4000-8000-000000000001', v, pg_temp.cuenta(p_debit), p_debit, p_debit, 'Prueba', p_amount, 0),
         ('e15c0000-0000-4000-8000-000000000001', v, pg_temp.cuenta(p_credit), p_credit, p_credit, 'Prueba', 0, p_amount);
  return v;
end $$;

insert into public.accounts (tenant_id, code, name, type, category, is_active)
select 'e15c0000-0000-4000-8000-000000000001', code, name, type, category, true
  from (values ('5101', 'Consumibles de Taller', 'expense', 'costOfGoodsSold'), ('6199', 'Diferencias de Caja', 'expense', 'operatingExpense'),
               ('6101-91', 'Salario - Mecánica Prueba', 'expense', 'operatingExpense'), ('6101-92', 'Sueldo: Mesón Prueba', 'expense', 'operatingExpense'),
               ('6205', 'Internet', 'expense', 'operatingExpense'), ('1105', 'Inventarios', 'asset', 'currentAsset'),
               ('6198', 'Diferencias de Inventario', 'expense', 'operatingExpense'), ('4203', 'Ajustes Positivos', 'income', 'nonOperatingIncome')) a(code, name, type, category)
 where pg_temp.cuenta(code) is null;
select is((select string_agg(code || ' ' || coalesce((select account.category from public.accounts account
       where account.tenant_id = 'e15c0000-0000-4000-8000-000000000001' and account.code = wanted.code order by account.id limit 1), '-'), ', ' order by code)
     from unnest(array['4100', '5100', '5101', '6101-91', '6199', '6201', '6205', '6801']) wanted(code)),
  '4100 operatingIncome, 5100 costOfGoodsSold, 5101 costOfGoodsSold, 6101-91 operatingExpense, 6199 operatingExpense, 6201 operatingExpense, 6205 operatingExpense, 6801 operatingExpense',
  'el taller de prueba tiene sus cuentas');
create temp table medios on commit drop as
select (array_agg(id order by id) filter (where code = 'card_debit'))[1] as tarjeta, (array_agg(id order by id) filter (where code = 'transfer'))[1] as transferencia,
       (array_agg(account_id order by id) filter (where code = 'transfer'))[1] as banco
  from public.payment_methods where tenant_id = 'e15c0000-0000-4000-8000-000000000001';
select ok((select tarjeta is not null and banco is not null from medios), 'y sus medios de pago');

-- 1. Quién puede ------------------------------------------------------------------

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['month_review_v1(date)', 'accept_month_v1(date)', 'month_review_internal(uuid, date, timestamptz)', 'month_details_internal(uuid, jsonb, timestamptz)',
       'month_checks_internal(uuid, jsonb, timestamptz)', 'month_figures_internal(jsonb)', 'month_name_internal(date)', 'close_months_internal(timestamptz)',
       'agent_today_month_internal(uuid, uuid, timestamptz)', 'business_result_internal(uuid, integer, timestamptz)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'accept_month_v1(date): authenticated, month_review_v1(date): authenticated', 'lo de adentro no se llama desde afuera');
select is((select string_agg(r || ' ' || p, ', ' order by r, p)
     from unnest(array['anon', 'authenticated']) r cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) p
    where has_table_privilege(r, 'public.month_closings', p)), 'authenticated SELECT', 'los cierres se leen, y se escriben solos');
select throws_like($$select public.month_review_v1()$$, '%month_review_forbidden%', 'sin sesión no se ve el mes');
select pg_temp.entra('e15c0000-0000-4000-8000-000000000092');
select throws_like($$select public.month_review_v1('2026-11-01')$$, '%month_review_forbidden%', 'quien no lleva la contabilidad tampoco');
select throws_like($$select public.accept_month_v1('2026-11-01')$$, '%month_review_forbidden%', 'ni acepta un cambio');

-- 2. Tres meses y lo que va de diciembre --------------------------------------------

set local session_replication_role = replica;
-- Septiembre, todo en los libros.
select pg_temp.asiento('2026-09-15', 'sales_invoices', '1130', '4100', 1000000), pg_temp.asiento('2026-09-15', 'sales_invoices', '5100', '1105', 400000),
       pg_temp.asiento('2026-09-28', 'payroll', '6101-91', '1110', 200000), pg_temp.asiento('2026-09-05', 'expenses', '6201', '1110', 100000),
       pg_temp.asiento('2026-09-20', 'expenses', '6801', '1110', 50000);
-- Octubre: se pasó stock a consumible y se corrigió una apertura, nadie anotó el
-- arriendo, faltó en la caja y se cobró con tarjeta una venta sin factura.
select pg_temp.asiento('2026-10-15', 'sales_invoices', '1130', '4100', 900000), pg_temp.asiento('2026-10-15', 'sales_invoices', '5100', '1105', 300000),
       pg_temp.asiento('2026-10-16', 'product_conversion', '5101', '1105', 80000), pg_temp.asiento('2026-10-17', 'inventory_regularization', '5100', '1105', 70000),
       pg_temp.asiento('2026-10-28', 'payroll', '6101-91', '1110', 200000), pg_temp.asiento('2026-10-20', 'expenses', '6801', '1110', 30000),
       pg_temp.asiento('2026-10-31', 'cash_counts', '6199', '1101', 15000);
-- Noviembre, con una venta registrada y el resto sólo en los libros.
select pg_temp.asiento('2026-11-15', 'sales_invoices', '1130', '4100', 800000), pg_temp.asiento('2026-11-15', 'sales_invoices', '1130', '2150', 100000, p_ref => 'FV-MES-1'),
       pg_temp.asiento('2026-11-15', 'sales_invoices', '5100', '1105', 250000), pg_temp.asiento('2026-11-28', 'payroll', '6101-91', '1110', 150000),
       pg_temp.asiento('2026-11-28', 'payroll', '6101-92', '1110', 100000), pg_temp.asiento('2026-11-05', 'expenses', '6201', '1110', 110000),
       pg_temp.asiento('2026-11-20', 'expenses', '6801', '1110', 12000), pg_temp.asiento('2026-11-21', 'expenses', '6205', '1110', 8000);
-- Diciembre va en el día 17, con un conteo.
select pg_temp.asiento('2026-12-10', 'sales_invoices', '1130', '4100', 100000), pg_temp.asiento('2026-12-11', 'stock_adjustment', '6198', '1105', 4000),
       pg_temp.asiento('2026-12-11', 'stock_adjustment', '1105', '4203', 1500);
-- Lo que no cuenta: un borrador.
select set_config('prueba.borrador', pg_temp.asiento('2026-11-16', 'manual', '6801', '1110', 777777)::text, true);
update public.journal_entries set status = 'draft' where id = current_setting('prueba.borrador')::uuid;

insert into public.product_categories (id, tenant_id, name, full_path) values
  ('e15c0000-0000-4000-8000-000000000101', 'e15c0000-0000-4000-8000-000000000001', 'Cámaras', 'Componentes / Ruedas / Cámaras');
insert into public.products (id, tenant_id, name, category_id) values
  ('e15c0000-0000-4000-8000-000000000102', 'e15c0000-0000-4000-8000-000000000001', 'Cámara', 'e15c0000-0000-4000-8000-000000000101');
-- Ventas confirmadas: una factura «enviada» no es una venta (20261218040000).
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_name, date, status, source, subtotal, net_amount, iva_amount, total, paid_amount, balance, items) values
  ('e15c0000-0000-4000-8000-000000000021', 'e15c0000-0000-4000-8000-000000000001', 'FV-MES-1', 'Cliente Prueba', '2026-11-15 12:00-03', 'confirmed', 'quick_sale', 300000, 300000, 57000, 357000, 313000, 44000,
   '[{"product_id": "e15c0000-0000-4000-8000-000000000102", "product_name": "Cámara", "quantity": 10, "unit_price": 35700, "line_total": 357000, "cost": 10000}]'),
  ('e15c0000-0000-4000-8000-000000000023', 'e15c0000-0000-4000-8000-000000000001', 'FV-MES-3', 'Cliente Prueba', '2026-12-12 12:00-03', 'confirmed', 'manual_sale', 10000, 10000, 1900, 11900, 0, 11900,
   '[{"product_id": "e15c0000-0000-4000-8000-000000000102", "product_name": "Cámara", "quantity": 1, "unit_price": 11900, "line_total": 11900, "cost": 0}]'),
  ('e15c0000-0000-4000-8000-000000000022', 'e15c0000-0000-4000-8000-000000000001', 'FV-MES-2', 'Cliente Prueba', '2026-11-16 12:00-03', 'cancelled', 'quick_sale', 1, 1, 0, 1, 0, 90000, '[]');
insert into public.sales_payments (id, tenant_id, invoice_id, invoice_reference, payment_method_id, idempotency_key, amount, date)
select gen_random_uuid(), 'e15c0000-0000-4000-8000-000000000001', 'e15c0000-0000-4000-8000-000000000021', 'FV-MES-1', medios.tarjeta, 'tarjeta-oct', 119000, '2026-10-10 12:00-03' from medios;

-- La cartola: un movimiento sin explicar, otro que quedó apartado, y uno que sale
-- en dos cartolas y se resolvió en una.
insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, created_by)
select id::uuid, 'e15c0000-0000-4000-8000-000000000001', medios.banco, repeat(letter, 64), 'e15c0000-0000-4000-8000-000000000091'
  from medios cross join (values ('e15c0000-0000-4000-8000-0000000000c1', 'a'), ('e15c0000-0000-4000-8000-0000000000c2', 'b')) v(id, letter);
insert into public.bank_statement_rows (id, tenant_id, import_id, source_row_id, ordinal, direction, description, normalized_description, amount, balance, booking_date,
  source_page, source_line_start, source_line_end, fingerprint)
select ('e15c0000-0000-4000-8000-0000000002' || lpad(n::text, 2, '0'))::uuid, 'e15c0000-0000-4000-8000-000000000001', ('e15c0000-0000-4000-8000-0000000000' || source)::uuid,
       'f' || n, n, 'debit', 'MOVIMIENTO', 'movimiento', amount, balance, day::date, 1, n, n, md5('mes' || n) || md5('mes' || n)
  from (values (1, 'c1', '2026-11-10', 59000, 500000), (2, 'c1', '2026-11-12', 30000, 470000), (3, 'c2', '2026-11-12', 30000, 470000), (4, 'c1', '2026-11-20', 6000, 464000)) r(n, source, day, amount, balance);
insert into public.bank_reconciliation_row_decisions (tenant_id, import_id, row_id, disposition, decided_by) values
  ('e15c0000-0000-4000-8000-000000000001', 'e15c0000-0000-4000-8000-0000000000c2', 'e15c0000-0000-4000-8000-000000000203', 'ignored', 'e15c0000-0000-4000-8000-000000000091'),
  ('e15c0000-0000-4000-8000-000000000001', 'e15c0000-0000-4000-8000-0000000000c1', 'e15c0000-0000-4000-8000-000000000204', 'held', 'e15c0000-0000-4000-8000-000000000091');
set local session_replication_role = origin;

create function pg_temp.mes(p_month date default null, p_at text default '2026-12-17 08:00') returns jsonb language sql as $$
  select public.month_review_internal('e15c0000-0000-4000-8000-000000000001', p_month, p_at::timestamp at time zone 'America/Santiago')
$$;
create function pg_temp.partes(p_review jsonb) returns text language sql as $$
  select string_agg(concat_ws(' ', part->>'key', part->>'value', part->>'before', case when (part->>'estimated')::boolean then '~' end), ' / ' order by n)
    from jsonb_array_elements(p_review#>'{month,parts}') with ordinality x(part, n)
$$;
create function pg_temp.adentro(p_review jsonb, p_part text) returns text language sql as $$
  select string_agg((line->>'label') || ' ' || (line->>'value') || coalesce(' (' || (line->>'before') || ')', ''), ' / ' order by n)
    from jsonb_array_elements(p_review#>'{month,parts}') part cross join lateral jsonb_array_elements(part->'rows') with ordinality x(line, n) where part->>'key' = p_part
$$;
create function pg_temp.revisar(p_review jsonb) returns text language sql as $$
  select coalesce(string_agg(concat_ws(' ', one->>'key', one->>'state', one->>'count', one->>'title', one->>'amount', one->>'on'), ' / ' order by n), 'nada')
    from jsonb_array_elements(p_review#>'{month,checks}') with ordinality x(one, n)
$$;

select is((select string_agg(concat_ws(' ', one->>'month', one->>'netSales', one->>'goodsCost', one->>'wages', one->>'rent', one->>'otherExpenses', one->>'result', one->>'stockCorrections'), ' / ' order by one->>'month')
     from jsonb_array_elements(public.business_result_internal('e15c0000-0000-4000-8000-000000000001', 4, '2026-12-17 08:00-03')->'months') one where one->>'month' < '2026-12'),
  '2026-09 1000000 400000 200000 100000 50000 250000 0 / 2026-10 881000 300000 200000 100000 45000 236000 -150000 / 2026-11 800000 250000 250000 110000 20000 170000 0',
  'pasar stock a consumible y corregir una apertura no son costo de lo vendido, y lo vendido va sin el IVA de las tarjetas');
select is(public.business_result_internal('e15c0000-0000-4000-8000-000000000001', 4, '2026-12-17 08:00-03')->'cardVat', '{"2026-10": 19000}'::jsonb, 'que va aparte, con su mes');
select is(jsonb_array_length(public.business_result_internal('e15c0000-0000-4000-8000-000000000001', 40, '2026-12-17 08:00-03')->'months'), 24, 'hasta dos años');
select is((select string_agg((r->>'label') || ' ' || (r->>'value'), ' / ' order by n) from jsonb_array_elements(public.business_cut_internal('e15c0000-0000-4000-8000-000000000001',
     'result', 'detail', null, '2026-10-01', '2026-10-31', '[{"by":"part","key":"sales"}]', 'none', 12, '2026-12-17 08:00-03')->'rows') with ordinality x(r, n)),
  'IVA de ventas con tarjeta -19000 / Ajustes de los libros 900000', 'y en el gráfico del chat, con su nombre');

-- 3. Se cierra solo ----------------------------------------------------------------

create function pg_temp.cerrados() returns text language sql as $$
  select coalesce(string_agg(to_char(month, 'MM') || ' ' || (figures->>'result') || ' ' || to_char(closed_at at time zone 'America/Santiago', 'DD-MM'), ' / ' order by month), 'ninguno')
    from public.month_closings where tenant_id = 'e15c0000-0000-4000-8000-000000000001'
$$;
select lives_ok($$select public.close_months_internal('2026-10-05 08:00-03')$$, 'a comienzos de octubre');
select is(pg_temp.cerrados(), '09 250000 05-10', 'septiembre cierra con sus sueldos y su arriendo: todavía no hay cartola que esperar');
select lives_ok($$select public.close_months_internal('2026-11-09 08:00-03')$$, 'el 9 de noviembre');
select is(pg_temp.cerrados(), '09 250000 05-10', 'octubre espera: nadie anotó el arriendo');
select lives_ok($$select public.close_months_internal('2026-11-11 08:00-03')$$, 'el 11');
select is(pg_temp.cerrados(), '09 250000 05-10 / 10 236000 11-11', 'a los diez días se cierra con lo que hay');
select lives_ok($$select public.close_months_internal('2026-12-04 08:00-03')$$, 'el 4 de diciembre');
select is(pg_temp.cerrados(), '09 250000 05-10 / 10 236000 11-11', 'noviembre tiene todo, pero la cartola llega hasta el 20');
set local session_replication_role = replica;
insert into public.bank_statement_rows (tenant_id, import_id, source_row_id, ordinal, direction, description, normalized_description, amount, balance, booking_date, source_page, source_line_start, source_line_end, fingerprint)
values ('e15c0000-0000-4000-8000-000000000001', 'e15c0000-0000-4000-8000-0000000000c1', 'f9', 9, 'credit', 'ABONO', 'abono', 1000, 465000, '2026-12-01', 1, 9, 9, repeat('9', 64));
insert into public.bank_reconciliation_row_decisions (tenant_id, import_id, row_id, disposition, decided_by)
select tenant_id, import_id, id, 'ignored', 'e15c0000-0000-4000-8000-000000000091' from public.bank_statement_rows where tenant_id = 'e15c0000-0000-4000-8000-000000000001' and source_row_id = 'f9';
set local session_replication_role = origin;
select lives_ok($$select public.close_months_internal('2026-12-04 08:00-03')$$, 'llegó la del 1');
select is(pg_temp.cerrados(), '09 250000 05-10 / 10 236000 11-11 / 11 170000 04-12', 'y cierra');
select lives_ok($$select public.close_months_internal('2026-12-17 08:00-03')$$, 'pasar de nuevo');
select is(pg_temp.cerrados(), '09 250000 05-10 / 10 236000 11-11 / 11 170000 04-12', 'no lo cierra dos veces, ni cierra el que va corriendo');

-- 4. Un mes contra el otro -----------------------------------------------------------

select is((select string_agg(concat_ws(' ', one->>'month', one->>'result', case when (one->>'partial')::boolean then 'va' end, case when (one->>'estimated')::boolean then '~' end), ' / ' order by n)
     from jsonb_array_elements(pg_temp.mes()->'months') with ordinality x(one, n)),
  '2026-09 250000 / 2026-10 236000 ~ / 2026-11 170000 / 2026-12 ' || (100000 - round(110000 * 17 / 31.0)) || ' va ~', 'desde el primer mes con ventas');
select is(jsonb_build_object('month', pg_temp.mes()#>'{month,month}', 'result', pg_temp.mes()#>'{month,result}', 'before', pg_temp.mes()#>'{month,before}', 'previous', pg_temp.mes()#>'{month,previous}'),
  '{"month": "2026-11", "result": 170000, "before": 236000, "previous": "2026-10"}'::jsonb, 'sin pedir uno, el último que terminó, contra el anterior');
select is(pg_temp.partes(pg_temp.mes()), 'sales 800000 881000 / goods 250000 300000 / wages 250000 200000 / rent 110000 100000 / other 20000 45000', 'en partes');
select is(pg_temp.adentro(pg_temp.mes(), 'sales'), 'Ventas sin registrar 500000 (900000) / Repuestos 300000 (0) / IVA de ventas con tarjeta 0 (-19000)', 'lo vendido, con lo que nadie registró aparte');
select is(pg_temp.adentro(pg_temp.mes('2026-12-01'), 'sales'), 'Ventas sin registrar 100000 / Repuestos 10000 / Sin contabilizar -10000', 'una venta que nunca llegó al libro resta en su propia línea');
select is(pg_temp.adentro(pg_temp.mes(), 'goods'), 'Consumibles y ajustes de costo 150000 (300000) / Repuestos 100000 (0)', 'lo que costó');
select is(pg_temp.adentro(pg_temp.mes(), 'wages'), 'Mecánica Prueba 150000 (200000) / Mesón Prueba 100000 (0)', 'los sueldos, por persona');
select is((select string_agg((line->>'value') || ' (' || (line->>'before') || ')', ' / ' order by n)
     from jsonb_array_elements(pg_temp.mes()#>'{month,parts,4,rows}') with ordinality x(line, n)), '12000 (30000) / 8000 (0) / 0 (15000)', 'lo demás, por cuenta');
select is((select string_agg((part->>'key') || ' ' || ((part->>'value')::bigint - (select sum((line->>'value')::bigint) from jsonb_array_elements(part->'rows') line)), ', ' order by n)
     from jsonb_array_elements(pg_temp.mes()#>'{month,parts}') with ordinality x(part, n)),
  'sales 0, goods 0, wages 0, rent 0, other 0', 'lo de adentro suma cada parte');
select is((select string_agg((part->>'key') || ' ' || ((part->>'before')::bigint - (select sum((line->>'before')::bigint) from jsonb_array_elements(part->'rows') line)), ', ' order by n)
     from jsonb_array_elements(pg_temp.mes()#>'{month,parts}') with ordinality x(part, n) where part->>'key' <> 'rent'),
  'sales 0, goods 0, wages 0, other 0', 'y lo del mes anterior, la suya');
select is(pg_temp.mes('2026-10-01')#>'{month,warehouse}', '-150000'::jsonb, 'la bodega va aparte');
select is((select string_agg((line->>'label') || ' ' || (line->>'value'), ' / ' order by n) from jsonb_array_elements(pg_temp.mes('2026-10-01')#>'{month,warehouse_rows}') with ordinality x(line, n)),
  'Pasó a consumible -80000 / Correcciones de costo -70000', 'y dice de qué es');
select is((select string_agg((line->>'label') || ' ' || (line->>'value'), ' / ' order by n) from jsonb_array_elements(pg_temp.mes('2026-12-01')#>'{month,warehouse_rows}') with ordinality x(line, n)),
  'Faltó al contar -4000 / Sobró al contar 1500', 'lo que faltó y lo que sobró, cada uno con su signo');
select is(pg_temp.mes()#>'{month,warehouse_rows}', null, 'sin ajustes no hay nada que abrir');
select is(pg_temp.partes(pg_temp.mes('2026-10-01')), 'sales 881000 1000000 / goods 300000 400000 / wages 200000 200000 / rent 100000 100000 ~ / other 45000 50000', 'un arriendo que nadie anotó se dice');
select is((pg_temp.mes('2026-12-01')->'month') - 'parts' - 'checks' - 'result' - 'warehouse' - 'warehouse_rows', '{"month": "2026-12", "through": "2026-12-17", "partial": true, "changes": [], "later": []}'::jsonb,
  'el que va corriendo no se compara ni está cerrado');
select throws_ok($$select pg_temp.mes('2024-01-01')$$, 'P0002', 'month_not_found', 'uno que no está');
select is(public.month_review_internal('e15c0000-0000-4000-8000-000000000002', null, '2026-12-17 08:00-03'), '{"today": "2026-12-17", "months": []}'::jsonb, 'un taller sin ventas no tiene meses');

-- 5. Lo que falta para creerle ---------------------------------------------------------

select is(pg_temp.revisar(pg_temp.mes()), 'bank look 2 65000 2026-11-10 / bill wait IVA de noviembre 100000 2026-12-20 / owed look 1 44000',
  'lo que nadie explicó en el banco, el IVA que todavía no vence y la venta que deben');
select is(pg_temp.revisar(pg_temp.mes(p_at => '2026-12-28 08:00')), 'bank look 2 65000 2026-11-10 / bill look IVA de noviembre 100000 2026-12-20 / owed look 1 44000',
  'el IVA vencido, por revisar');
select is((select string_agg(concat_ws(' ', one->>'key', line->>'id', line->>'title', line->>'number', line->>'on', line->>'amount'), ' / ' order by n, m)
     from jsonb_array_elements(pg_temp.mes()#>'{month,checks}') with ordinality x(one, n) cross join lateral jsonb_array_elements(one->'rows') with ordinality y(line, m)),
  'bank MOVIMIENTO 2026-11-10 -59000 / bank MOVIMIENTO 2026-11-20 -6000 / owed e15c0000-0000-4000-8000-000000000021 Cliente Prueba FV-MES-1 2026-11-15 44000',
  'con cuáles son: lo que salió del banco va con su signo, y la venta se puede abrir');
select is(pg_temp.revisar(pg_temp.mes('2026-10-01')), 'cash look 15000 / rent look / bill look IVA de octubre 19000 2026-11-20', 'la caja, el arriendo y el IVA de octubre');
select is(pg_temp.revisar(pg_temp.mes('2026-09-01')), 'nada', 'septiembre no debe nada');
select is((select string_agg(concat_ws(' ', one->>'key', one->>'state', one->>'on'), ' / ') from jsonb_array_elements(pg_temp.mes('2026-12-01')#>'{month,checks}') one where one->>'key' = 'statement'),
  'statement look 2026-12-01', 'sin cartola hace más de diez días');
select is((select string_agg(concat_ws(' ', one->>'key', one->>'state', one->>'on'), ' / ') from jsonb_array_elements(pg_temp.mes('2026-12-01', '2026-12-08 08:00')#>'{month,checks}') one where one->>'key' = 'statement'),
  'statement wait 2026-12-01', 'y de hace una semana, llega sola');

-- 6. Lo que cambia después de cerrar ----------------------------------------------------

select is(pg_temp.mes()#>'{month,changes}', '[]'::jsonb, 'recién cerrado no ha cambiado nada');
insert into public.expenses (id, tenant_id, expense_number, supplier_name, issue_date, posting_status, payment_status, total_amount, subtotal)
select 'e15c0000-0000-4000-8000-000000000120', 'e15c0000-0000-4000-8000-000000000001', 'GTO-MES-1', 'Ferretería Prueba', '2026-11-05 12:00-03', 'draft', 'pending', 40000, 40000;
set local session_replication_role = replica;
select pg_temp.asiento('2026-11-05', 'expenses', '6801', '1110', 40000, '2026-12-08 10:00-03', 'GTO-MES-1');
select pg_temp.asiento('2026-11-25', 'sales_invoices', '1130', '4100', 5000, '2026-12-09 10:00-03', null, 'Venta que faltaba');
select pg_temp.asiento('2026-11-25', 'product_conversion', '5101', '1105', 3000, '2026-12-09 10:00-03');
select pg_temp.asiento('2026-12-02', 'expenses', '6801', '1110', 9000, '2026-12-09 10:00-03');
set local session_replication_role = origin;
select is(pg_temp.mes()#>'{month,changes}', '[{"key": "other", "now": 60000, "was": 20000}, {"key": "sales", "now": 805000, "was": 800000}]'::jsonb, 'lo que se anota después en ese mes se ve');
select is((select string_agg(concat_ws(' ', one->>'kind', one->>'title', one->>'on', one->>'amount'), ' / ' order by n) from jsonb_array_elements(pg_temp.mes()#>'{month,later}') with ordinality x(one, n)),
  'expense Ferretería Prueba 2026-11-05 -40000 / journal_entry Venta que faltaba 2026-11-25 5000', 'con qué fue, sin la bodega ni lo de otro mes');
select is(pg_temp.mes()#>'{month,later,0,id}', '"e15c0000-0000-4000-8000-000000000120"'::jsonb, 'y el gasto se puede abrir');
select is(pg_temp.mes('2026-10-01')#>'{month,changes}', '[]'::jsonb, 'octubre no se mueve');

-- 7. En «Hoy» ---------------------------------------------------------------------------

select is((select string_agg(concat_ws(' ', item_key, kind, grp, audience, data), ' / ') from public.agent_today_month_internal('e15c0000-0000-4000-8000-000000000001', null, '2026-12-17 08:00-03')),
  'month:2026-11 month_review calm owner {"month": {"month": "2026-11", "title": "Noviembre", "before": 236000, "result": 170000}}', 'el mes que cerró, a quien manda');
select is((select count(*) from public.agent_today_month_internal('e15c0000-0000-4000-8000-000000000001', null, '2026-12-28 08:00-03')), 0::bigint, 'veinte días y sale');
select is((select count(*) from public.agent_today_month_internal('e15c0000-0000-4000-8000-000000000001', null, '2027-01-03 08:00-03')), 0::bigint, 'en enero se habla de diciembre');
select is(public.agent_today_title_internal('month_review', '{"month": {"title": "Noviembre"}}'), 'Noviembre', 'su nombre en lo hecho');
select is(public.agent_today_line_internal('month_review', '{"month": {"title": "Noviembre", "result": 170000}}', now(), 'America/Santiago'), 'Noviembre cerró · quedaron $170.000 después de pagar todo', 'y cómo lo cuenta el asistente');
select is(public.agent_today_line_internal('month_review', '{"month": {"title": "Agosto", "result": -45000}}', now(), 'America/Santiago'), 'Agosto cerró · faltaron $45.000 después de pagar todo', 'cuando faltó');
savepoint en_hoy;
insert into public.month_closings (tenant_id, month, figures, closed_at)
select 'e15c0000-0000-4000-8000-000000000001', (date_trunc('month', now() at time zone 'America/Santiago') - interval '1 month')::date, '{"result": 5000}', now()
on conflict (tenant_id, month) do update set closed_at = excluded.closed_at, closed_by = null;
select pg_temp.entra('e15c0000-0000-4000-8000-000000000091');
select ok(exists (select 1 from jsonb_array_elements(public.agent_today_v1()->'items') item where item->>'kind' = 'month_review'), 'la dueña lo ve');
select is((select count(*) from jsonb_array_elements(public.agent_today_v1()->'items') item where item->>'kind' = 'source_down'), 0::bigint, 'y ninguna parte de «Hoy» falla');
select pg_temp.entra('e15c0000-0000-4000-8000-000000000092');
select ok(not exists (select 1 from jsonb_array_elements(public.agent_today_v1()->'items') item where item->>'kind' = 'month_review'), 'el mesón no');
rollback to savepoint en_hoy;

-- 8. «Dejar así» --------------------------------------------------------------------------

select pg_temp.entra('e15c0000-0000-4000-8000-000000000093');
select throws_like($$select public.accept_month_v1('2026-11-01')$$, '%month_not_found%', 'el vecino no toca un mes ajeno');
select is(public.month_review_v1()->'months', '[]'::jsonb, 'ni lo ve');
select pg_temp.entra('e15c0000-0000-4000-8000-000000000091');
select is(public.accept_month_v1('2026-11-20'), '{"month": "2026-11"}'::jsonb, 'la dueña lo deja así');
select is(pg_temp.mes()#>'{month,changes}', '[]'::jsonb, 'y deja de contarse como cambio');
select is((select concat_ws(' ', figures->>'result', closed_by) from public.month_closings where tenant_id = 'e15c0000-0000-4000-8000-000000000001' and month = '2026-11-01'),
  '135000 e15c0000-0000-4000-8000-000000000091', 'con lo que quedó y quién');
select is((select count(*) from public.agent_today_month_internal('e15c0000-0000-4000-8000-000000000001', null, '2026-12-17 08:00-03')), 0::bigint, 'ya lo miró: sale de «Hoy»');
select throws_like($$select public.accept_month_v1((now() at time zone 'America/Santiago')::date)$$, '%month_not_found%', 'el que va corriendo no se acepta');
select is(public.month_review_v1('2026-11-18')#>>'{month,month}', '2026-11', 'la app lo pide por cualquier día del mes');

-- 9. Cada taller los suyos -------------------------------------------------------------------

set local role authenticated;
select pg_temp.entra('e15c0000-0000-4000-8000-000000000093');
select is((select count(*) from public.month_closings), 0::bigint, 'el vecino no lee nada ajeno');
select pg_temp.entra('e15c0000-0000-4000-8000-000000000092');
select is((select count(*) from public.month_closings), 0::bigint, 'ni quien no lleva la contabilidad');
select pg_temp.entra('e15c0000-0000-4000-8000-000000000091');
select is((select count(*) from public.month_closings), 3::bigint, 'la dueña sí');
reset role;

select * from finish();
rollback;
