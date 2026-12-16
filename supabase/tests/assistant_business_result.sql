begin;
select no_plan();

-- 20261217070000: si el negocio gana o pierde, con arriendo y sueldos estimados
-- cuando nadie los anotó, y hasta qué día están al día los libros. Todo
-- sintético, mirado desde el 16 de octubre de 2026 a las 15:00 de Chile.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('b7a00000-0000-4000-8000-000000000001', 'Resultado A', 'resultado-a@example.invalid', 'America/Santiago', true),
  ('b7a00000-0000-4000-8000-000000000002', 'Resultado B', 'resultado-b@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select id::uuid, 'authenticated', 'authenticated', mail || '@example.invalid', '', now(), '{}', '{}', now(), now()
  from (values ('b7a00000-0000-4000-8000-000000000011', 'resultado-jefa'), ('b7a00000-0000-4000-8000-000000000012', 'resultado-caja')) u(id, mail);
delete from public.user_profiles where user_id in ('b7a00000-0000-4000-8000-000000000011', 'b7a00000-0000-4000-8000-000000000012');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b7a00000-0000-4000-8000-000000000011', 'b7a00000-0000-4000-8000-000000000001', 'manager', '{}', true),
  ('b7a00000-0000-4000-8000-000000000012', 'b7a00000-0000-4000-8000-000000000001', 'cashier', '{}', true);

-- Los disparadores escriben stock y libro; aquí sólo importa lo que se lee.
set local session_replication_role = replica;

delete from public.accounts where tenant_id in ('b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000002');
insert into public.accounts (id, tenant_id, code, name, type, category, is_active)
select ('b7a00000-0000-4000-8000-0000000001' || lpad(n::text, 2, '0'))::uuid, 'b7a00000-0000-4000-8000-000000000001', code, name, type, category, true
  from (values (1, '4100', 'Ingresos', 'income', 'operatingIncome'), (2, '5100', 'Costo', 'expense', 'costOfGoodsSold'),
               (3, '6201', 'Arriendo', 'expense', 'operatingExpense'), (4, '6101-01', 'Salario', 'expense', 'operatingExpense'),
               (5, '6198', 'Diferencias', 'expense', 'operatingExpense'), (6, '4203', 'Sobrantes', 'income', 'nonOperatingIncome'),
               (7, '6801', 'Varios', 'expense', 'operatingExpense'), (8, '1140-X', 'Por recibir', 'asset', null),
               (9, '1110', 'Banco', 'asset', null), (10, '6601-X', 'Comisión', 'expense', 'financialExpense')) a(n, code, name, type, category);
insert into public.accounts (id, tenant_id, code, name, type, category, is_active) values
  ('b7a00000-0000-4000-8000-000000000201', 'b7a00000-0000-4000-8000-000000000002', '4100', 'Ingresos', 'income', 'operatingIncome', true);

create function pg_temp.asiento(p_day date, p_account integer, p_debit numeric, p_credit numeric, p_status text default 'posted') returns void language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, status, total_debit, total_credit)
    values (v_id, 'b7a00000-0000-4000-8000-000000000001', 'RES-' || v_id, p_day, 'resultado', 'general', p_status, greatest(p_debit, p_credit), greatest(p_debit, p_credit));
  insert into public.journal_lines (tenant_id, entry_id, account_id, debit_amount, credit_amount)
    values ('b7a00000-0000-4000-8000-000000000001', v_id, ('b7a00000-0000-4000-8000-0000000001' || lpad(p_account::text, 2, '0'))::uuid, p_debit, p_credit);
end $$;

-- Agosto, con todo en los libros.
select pg_temp.asiento('2026-08-10', 1, 0, 1000000), pg_temp.asiento('2026-08-10', 2, 200000, 0), pg_temp.asiento('2026-08-05', 3, 300000, 0),
       pg_temp.asiento('2026-08-30', 4, 400000, 0), pg_temp.asiento('2026-08-12', 7, 50000, 0);
-- Septiembre: nadie anotó el arriendo, los sueldos van a medias y la bodega se ajustó.
select pg_temp.asiento('2026-09-10', 1, 0, 900000), pg_temp.asiento('2026-09-10', 2, 100000, 0), pg_temp.asiento('2026-09-06', 4, 50000, 0),
       pg_temp.asiento('2026-09-15', 7, 10000, 0), pg_temp.asiento('2026-09-20', 5, 700000, 0), pg_temp.asiento('2026-09-21', 6, 0, 5000);
-- Octubre va en el día 16. Lo de después, lo que está en borrador y lo de otro taller no cuentan.
select pg_temp.asiento('2026-10-08', 1, 0, 500000), pg_temp.asiento('2026-10-08', 2, 100000, 0),
       pg_temp.asiento('2026-10-20', 1, 0, 999999), pg_temp.asiento('2026-10-09', 1, 0, 777777, 'draft');
insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, status, total_debit, total_credit) values
  ('b7a00000-0000-4000-8000-000000000291', 'b7a00000-0000-4000-8000-000000000002', 'RES-B', '2026-10-08', 'ajeno', 'general', 'posted', 888888, 888888);
insert into public.journal_lines (tenant_id, entry_id, account_id, debit_amount, credit_amount) values
  ('b7a00000-0000-4000-8000-000000000002', 'b7a00000-0000-4000-8000-000000000291', 'b7a00000-0000-4000-8000-000000000201', 0, 888888);

insert into public.employees (id, tenant_id, first_name, last_name, hourly_rate, status) values
  ('b7a00000-0000-4000-8000-000000000301', 'b7a00000-0000-4000-8000-000000000001', 'Mecánica', 'Resultado', 4000, 'active'),
  ('b7a00000-0000-4000-8000-000000000302', 'b7a00000-0000-4000-8000-000000000001', 'Mesón', 'Resultado', 5000, 'active');
insert into public.attendances (tenant_id, employee_id, check_in, check_out, worked_hours) values
  ('b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000301', '2026-08-10 10:00-04', '2026-08-10 19:00-04', 100),
  ('b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000302', '2026-09-10 10:00-03', '2026-09-10 19:00-03', 80),
  ('b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000302', '2026-10-10 10:00-03', '2026-10-10 19:00-03', 20),
  -- Sigue adentro: todavía no tiene horas.
  ('b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000302', '2026-10-16 10:00-03', null, null);

insert into public.sales_invoices (id, tenant_id, invoice_number, customer_name, date, status, subtotal, total, paid_amount, balance, items) values
  ('b7a00000-0000-4000-8000-000000000401', 'b7a00000-0000-4000-8000-000000000001', 'RES-1', 'A', '2026-09-10 12:00-03', 'paid', 100000, 100000, 100000, 0, '[]'),
  -- El 16 a las once de la noche de Chile ya es 17 en la base, y cuenta en el 16.
  ('b7a00000-0000-4000-8000-000000000402', 'b7a00000-0000-4000-8000-000000000001', 'RES-2', 'A', '2026-09-16 23:00-03', 'paid', 50000, 50000, 50000, 0, '[]'),
  ('b7a00000-0000-4000-8000-000000000403', 'b7a00000-0000-4000-8000-000000000001', 'RES-3', 'A', '2026-09-20 12:00-03', 'paid', 70000, 70000, 70000, 0, '[]'),
  ('b7a00000-0000-4000-8000-000000000404', 'b7a00000-0000-4000-8000-000000000001', 'RES-4', 'A', '2026-09-11 12:00-03', 'cancelled', 60000, 60000, 0, 60000, '[]'),
  ('b7a00000-0000-4000-8000-000000000405', 'b7a00000-0000-4000-8000-000000000001', 'RES-5', 'A', '2026-10-12 12:00-03', 'sent', 50000, 50000, 20000, 30000, '[]');
insert into public.sales_payments (tenant_id, payment_method_id, invoice_id, invoice_reference, amount, date, deleted_at) values
  ('b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000409', 'b7a00000-0000-4000-8000-000000000401', 'RES-1', 80000, '2026-09-05 12:00-03', null),
  ('b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000409', 'b7a00000-0000-4000-8000-000000000403', 'RES-3', 20000, '2026-09-25 12:00-03', null),
  ('b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000409', 'b7a00000-0000-4000-8000-000000000401', 'RES-1', 33333, '2026-09-06 12:00-03', now()),
  ('b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000409', 'b7a00000-0000-4000-8000-000000000405', 'RES-5', 20000, '2026-10-12 12:00-03', null);

-- La máquina de tarjetas: 900 cobrados y 300 depositados el 3 de septiembre.
insert into public.payment_terminal_profiles (tenant_id, provider_code, provider_name, terminal_name,
  clearing_account_id, commission_expense_account_id, settlement_account_id, descriptor_patterns) values
  ('b7a00000-0000-4000-8000-000000000001', 'resultado', 'Resultado', 'Máquina resultado',
   'b7a00000-0000-4000-8000-000000000108', 'b7a00000-0000-4000-8000-000000000110', 'b7a00000-0000-4000-8000-000000000109', array['resultado']);
select pg_temp.asiento('2026-09-01', 8, 900, 0), pg_temp.asiento('2026-09-03', 8, 0, 300);
insert into public.bank_statement_rows (tenant_id, import_id, source_row_id, ordinal, booking_date, direction, amount,
  description, normalized_description, source_page, source_line_start, source_line_end, fingerprint)
select 'b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000501', 'r' || n, n, day::date, 'credit', 1, 'x', 'x', 1, n, n, md5(n::text) || md5(n::text)
  from (values (1, '2026-08-30'), (2, '2026-08-31')) r(n, day);

-- Presupuestos: uno espera al cliente; los demás ya se aprobaron, se terminaron
-- o no tienen precio. Y una bici que sigue en el taller con parte sin pagar.
insert into public.customers (id, tenant_id, name) values
  ('b7a00000-0000-4000-8000-000000000601', 'b7a00000-0000-4000-8000-000000000001', 'Persona Resultado');
insert into public.mechanic_jobs (tenant_id, customer_id, job_number, status, workflow_kind, intake_kind, quotation_status, total_cost, invoice_id, is_invoiced)
select 'b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000601', number, status, kind, 'bike', quote, cost, invoice::uuid, invoice is not null
  from (values ('RES-PG-1', 'ESPERANDO_APROBACION', 'quotation', 'pending', 30000, null),
               ('RES-PG-2', 'FINALIZADO', 'quotation', 'pending', 40000, null),
               ('RES-PG-3', 'EN_CURSO', 'quotation', 'approved', 20000, null),
               ('RES-PG-4', 'ESPERANDO_APROBACION', 'quotation', 'pending', 0, null),
               ('RES-PG-5', 'EN_CURSO', 'service', null, 50000, 'b7a00000-0000-4000-8000-000000000405')) j(number, status, kind, quote, cost, invoice);

-- Parado: lo que lleva más de un año sin venderse, no lo que llegó hace poco ni
-- lo que se vendió con la ficha que se le unió.
insert into public.products (id, tenant_id, name, sku, category, cost, inventory_qty, stock_quantity, track_stock, is_service,
  purchase_treatment, is_active, is_set, created_at, merged_into_product_id) values
  ('b7a00000-0000-4000-8000-000000000701', 'b7a00000-0000-4000-8000-000000000001', 'Parado', 'RES-A', 'parts', 1000, 3, 3, true, false, 'inventory', true, false, '2024-10-01', null),
  ('b7a00000-0000-4000-8000-000000000702', 'b7a00000-0000-4000-8000-000000000001', 'Se vende', 'RES-B', 'parts', 5000, 2, 2, true, false, 'inventory', true, false, '2024-10-01', null),
  ('b7a00000-0000-4000-8000-000000000703', 'b7a00000-0000-4000-8000-000000000001', 'Recién llegado', 'RES-C', 'parts', 7000, 2, 2, true, false, 'inventory', true, false, '2026-09-20', null),
  ('b7a00000-0000-4000-8000-000000000704', 'b7a00000-0000-4000-8000-000000000001', 'Quedó de dos', 'RES-D', 'parts', 9000, 1, 1, true, false, 'inventory', true, false, '2024-10-01', null),
  ('b7a00000-0000-4000-8000-000000000705', 'b7a00000-0000-4000-8000-000000000001', 'La que se unió', 'RES-E', 'parts', 9000, 0, 0, true, false, 'inventory', false, false, '2024-10-01', 'b7a00000-0000-4000-8000-000000000704');
insert into public.stock_movements (tenant_id, product_id, movement_type, type, quantity, date, created_at) values
  ('b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000701', 'sale', 'OUT', -1, '2025-06-01', '2025-06-01'),
  ('b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000701', 'count_gain', 'IN', 1, '2026-10-01', '2026-10-01'),
  ('b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000702', 'sale', 'OUT', -1, '2026-07-01', '2026-07-01'),
  ('b7a00000-0000-4000-8000-000000000001', 'b7a00000-0000-4000-8000-000000000705', 'sale', 'OUT', -1, '2026-09-01', '2026-09-01');

set local session_replication_role = origin;

create temporary table resultado as
select public.business_result_internal('b7a00000-0000-4000-8000-000000000001', 3, '2026-10-16 15:00-03') as r;
create function pg_temp.mes(p_month text) returns jsonb language sql as $$
  select m from resultado, jsonb_array_elements(r->'months') m where m->>'month' = p_month $$;

select is((select string_agg(m->>'month', ' ' order by n) from resultado, jsonb_array_elements(r->'months') with ordinality x(m, n)),
  '2026-10 2026-09 2026-08', 'los meses pedidos, del más nuevo al más viejo');
select is(pg_temp.mes('2026-08') - 'invoiced' - 'collected',
  '{"month": "2026-08", "through": "2026-08-31", "partial": false, "netSales": 1000000, "goodsCost": 200000, "rent": 300000, "rentSource": "booked", "wages": 400000, "wagesSource": "booked", "otherExpenses": 50000, "result": 50000, "stockCorrections": 0}'::jsonb,
  'un mes con todo anotado sale de los libros');
select is(pg_temp.mes('2026-09') - 'invoiced' - 'collected',
  '{"month": "2026-09", "through": "2026-09-30", "partial": false, "netSales": 900000, "goodsCost": 100000, "rent": 300000, "rentSource": "estimated", "wages": 400000, "wagesSource": "estimated", "otherExpenses": 10000, "result": 90000, "stockCorrections": -695000}'::jsonb,
  'lo que nadie anotó se estima y se dice; el ajuste de la bodega va aparte');
select is(pg_temp.mes('2026-10') - 'invoiced' - 'collected',
  '{"month": "2026-10", "through": "2026-10-16", "partial": true, "netSales": 500000, "goodsCost": 100000, "rent": 154839, "rentSource": "estimated", "wages": 100000, "wagesSource": "estimated", "otherExpenses": 0, "result": 145161, "stockCorrections": 0}'::jsonb,
  'el mes que va corriendo lleva el arriendo de sus días, y nada de mañana, en borrador ni ajeno');
select is(pg_temp.mes('2026-09')->>'invoiced', '220000', 'lo vendido, sin la anulada');
select is(pg_temp.mes('2026-09')->>'collected', '100000', 'lo cobrado, sin el pago borrado');

select is((select r->'books' from resultado),
  '{"invoicedSamePointLastMonth": 150000, "collectedSamePointLastMonth": 80000, "unbookedCosts": 904839, "bankStatementThrough": "2026-08-31", "lastCardDepositOn": "2026-09-03", "cardDepositsPending": 600, "owedByBikesInWorkshop": 30000, "quotesAwaiting": 1, "quotesAwaitingAmount": 30000, "idleStockProducts": 1, "idleStockCost": 3000}'::jsonb,
  'hasta dónde están al día los libros, lo que espera al cliente y lo parado');

-- Un mes antes del primer arriendo anotado no se inventa.
select is((select m->>'rentSource' from jsonb_array_elements(public.business_result_internal('b7a00000-0000-4000-8000-000000000001', 6, '2026-10-16 15:00-03')->'months') m
  where m->>'month' = '2026-07'), 'unknown', 'antes del primer arriendo anotado no hay con qué estimarlo');
select is((public.business_result_internal('b7a00000-0000-4000-8000-000000000001', 1, '2026-10-16 15:00-03')#>>'{books,unbookedCosts}'), '904839',
  'lo que falta anotar no depende de cuántos meses se pidan');
-- El 31 se compara con el último día del mes anterior.
select is((public.business_result_internal('b7a00000-0000-4000-8000-000000000001', 1, '2026-10-31 15:00-03')#>>'{books,invoicedSamePointLastMonth}'), '220000',
  'un 31 se compara con el mes anterior entero');
-- Un taller sin nada anotado.
select is((select string_agg(distinct m->>'rentSource' || ' ' || (m->>'wagesSource'), ', ') from jsonb_array_elements(
  public.business_result_internal('b7a00000-0000-4000-8000-000000000002', 2, '2026-10-16 15:00-03')->'months') m), 'unknown unknown',
  'sin arriendo, sueldos ni horas, lo dice');

-- La puerta del asistente.
select set_config('request.jwt.claims', '{"sub": "b7a00000-0000-4000-8000-000000000011", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', 'b7a00000-0000-4000-8000-000000000011', true);
set local role authenticated;
select is((public.assistant_business_result_v1(4)->>'resultCount')::int, 4, 'una fila por mes');
select is((select string_agg((i ? 'bankStatementThrough')::text || ' ' || (i->>'bankStatementThrough' is not null)::text, ', ' order by n)
  from jsonb_array_elements(public.assistant_business_result_v1(3)->'items') with ordinality x(i, n)), 'true true, true false, true false',
  'el estado de los libros va sólo en la primera, y todas traen las mismas claves');
select throws_ok($$select public.assistant_business_result_v1(0)$$, '22023', null, 'ni cero meses');
select throws_ok($$select public.assistant_business_result_v1(7)$$, '22023', null, 'ni más de seis');
select throws_ok($$select public.assistant_business_result_v1(null)$$, '22023', null, 'ni sin decir cuántos');
select throws_ok($$select public.business_result_internal('b7a00000-0000-4000-8000-000000000001', 1, now())$$, '42501', null, 'la cuenta no se llama desde la app');
select set_config('request.jwt.claims', '{"sub": "b7a00000-0000-4000-8000-000000000012", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', 'b7a00000-0000-4000-8000-000000000012', true);
select throws_ok($$select public.assistant_business_result_v1(1)$$, '42501', 'AI tool is not available', 'quien no ve la contabilidad no ve el resultado');
reset role;

select is((select risk || ' ' || policy_decision || ' ' || max_result_count from assistant_runtime.assistant_tool_receipt_contract_internal_v1('analyze_business_result')),
  'read allowed 6', 'con su recibo');
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
    from unnest(array['business_result_internal(uuid, integer, timestamptz)', 'assistant_business_result_v1(integer)']) f
   cross join unnest(array['anon', 'authenticated', 'service_role']) r
   where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'assistant_business_result_v1(integer): authenticated', 'una sola puerta');

select * from finish();
rollback;
