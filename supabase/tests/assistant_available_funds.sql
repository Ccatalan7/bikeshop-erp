-- El asistente sabe cuánto hay, qué viene y si una compra cabe en el presupuesto del mes (20261230170000), y descuenta lo que la
-- cartola todavía no muestra (20261231022000).
-- De dónde sale ese presupuesto se prueba en the_budget_comes_from_the_record.sql.
-- Necesita la forma de producción: scripts/db/test_production_shape.sh.
-- Todo inventado.
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select no_plan();

-- 1. La puerta del asistente ------------------------------------------------------

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('a5f00000-0000-4000-8000-000000000001', 'Taller Asistente', 'asistente-fondos@example.invalid', 'America/Santiago', true),
  ('a5f00000-0000-4000-8000-000000000002', 'Taller Vacío', 'vacio-fondos@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select id::uuid, 'authenticated', 'authenticated', mail || '@example.invalid', '', now(), '{"account_type":"erp_staff"}', '{}', now(), now()
  from (values ('a5f00000-0000-4000-8000-000000000091', 'fondos-jefa'), ('a5f00000-0000-4000-8000-000000000092', 'fondos-meson'),
               ('a5f00000-0000-4000-8000-000000000093', 'fondos-vacio')) u(id, mail);
delete from public.user_profiles where user_id::text like 'a5f00000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('a5f00000-0000-4000-8000-000000000091', 'a5f00000-0000-4000-8000-000000000001', 'manager', '{}', true),
  ('a5f00000-0000-4000-8000-000000000092', 'a5f00000-0000-4000-8000-000000000001', 'cashier', '{}', true),
  ('a5f00000-0000-4000-8000-000000000093', 'a5f00000-0000-4000-8000-000000000002', 'manager', '{}', true);

create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user, true);
$$;
create function pg_temp.hoy() returns date language sql as $$ select (now() at time zone 'America/Santiago')::date $$;

-- $900.000 en la caja, seis planillas de $100.000 ya pagadas, un pago en tres
-- días con una barra en el nombre, y uno que venció hace diez.
set local session_replication_role = replica;
insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, status, total_debit, total_credit) values
  ('a5f00000-0000-4000-8000-000000000021', 'a5f00000-0000-4000-8000-000000000001', 'AF-1', pg_temp.hoy() - 30, 'Prueba', 'adjustment', 'posted', 900000, 900000);
insert into public.journal_lines (tenant_id, entry_id, account_id, account_code, account_name, description, debit_amount, credit_amount)
select 'a5f00000-0000-4000-8000-000000000001', 'a5f00000-0000-4000-8000-000000000021', public.tenant_cash_account_internal('a5f00000-0000-4000-8000-000000000001'),
       '1101', 'Caja', 'Prueba', 900000, 0;
insert into public.payroll_vouchers (tenant_id, voucher_number, period_start, period_end, total_amount, status, paid_at)
select 'a5f00000-0000-4000-8000-000000000001', 'LIQ-AF-' || n, monday - 7 * n, monday - 7 * n + 6, 100000, 'paid', now()
  from (select date_trunc('week', pg_temp.hoy()::timestamp)::date - 7 as monday) last cross join generate_series(0, 5) n;
insert into public.planned_bills (id, tenant_id, label, amount, first_on) values
  ('a5f00000-0000-4000-8000-000000000031', 'a5f00000-0000-4000-8000-000000000001', 'Luz|agua', 30000, pg_temp.hoy() + 3),
  ('a5f00000-0000-4000-8000-000000000032', 'a5f00000-0000-4000-8000-000000000001', 'Seguro', 20000, pg_temp.hoy() - 10);
set local session_replication_role = origin;

create function pg_temp.fondos(p_spend numeric default null) returns jsonb language sql as $$ select public.assistant_available_funds_v2(p_spend)->'items'->0 $$;

select throws_ok($$select public.assistant_available_funds_v2(null)$$, '28000', null, 'sin sesión no se ve');
select pg_temp.entra('a5f00000-0000-4000-8000-000000000092');
select throws_ok($$select public.assistant_available_funds_v2(null)$$, '42501', 'AI tool is not available', 'quien no ve la contabilidad tampoco');

select pg_temp.entra('a5f00000-0000-4000-8000-000000000091');
set local role authenticated;
select is((select jsonb_build_object('total', j->'total', 'cash', j->'cash', 'bank', j->'bank', 'cards', j->'cardsToArrive', 'wages', j->'weeklyWages',
    'counted', j->'cashCountedOn', 'season', j->'season', 'month', j->'month', 'share', j->'purchaseShare', 'left', j->'monthLeft', 'byMonth', j->'purchasesByMonth')
     from (select pg_temp.fondos() as j) x),
  jsonb_build_object('total', 900000, 'cash', 900000, 'bank', 0, 'cards', 0, 'wages', 100000, 'counted', null, 'season', '[]'::jsonb,
    'month', to_char(pg_temp.hoy(), 'YYYY-MM'), 'share', null, 'left', null, 'byMonth', jsonb_build_array(to_char(pg_temp.hoy(), 'YYYY-MM') || '|0|0')),
  'cuánto hay; sin compras registradas, ningún presupuesto');
select is((select j->'coming' from (select pg_temp.fondos() as j) x),
  (select jsonb_agg(line order by on_day, line) from (values
     (pg_temp.hoy() + 3, (pg_temp.hoy() + 3) || '|Luz agua|30000'),
     (date_trunc('week', pg_temp.hoy()::timestamp)::date + 7, (date_trunc('week', pg_temp.hoy()::timestamp)::date + 7) || '|Sueldos, cada lunes|100000|estimado')) l(on_day, line)),
  'lo que viene, con los sueldos dichos una vez');
select is((select j->'notSeenPaid' from (select pg_temp.fondos() as j) x), jsonb_build_array((pg_temp.hoy() - 10) || '|Seguro|20000'), 'y aparte lo que no aparece pagado');
select is((select array_agg(key order by key) from jsonb_each(pg_temp.fondos()) e where e.key like 'spend%'), array['spend', 'spendLeaves', 'spendState'],
  'las mismas claves aunque no se pregunte por una compra');
select is((select count(*) from jsonb_each(pg_temp.fondos()) e where e.key like 'spend%' and e.value <> 'null'), 0::bigint, 'y vacías');
select is((select concat_ws(' ', j->>'spend', j->>'spendState', j->>'spendLeaves') from (select pg_temp.fondos(10000) as j) x), '10000', 'sin presupuesto no hay con qué juzgar una compra');
select throws_ok($$select public.assistant_available_funds_v2(0)$$, '22023', null, 'ni cero');
select throws_ok($$select public.assistant_available_funds_v2(10.5)$$, '22023', null, 'ni con decimales');
select throws_ok($$select public.assistant_available_funds_v2(100000000)$$, '22023', null, 'ni cien millones');
reset role;

-- Seis meses vendiendo $100.000 al día, con la quinta parte en compras, y el mes que corre ya con lo suyo.
set local session_replication_role = replica;
insert into public.website_settings (tenant_id, key, value)
select 'a5f00000-0000-4000-8000-000000000001', 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text from generate_series(1, 6) d
on conflict do nothing;
insert into public.sales_invoices (id, tenant_id, invoice_number, status, source, subtotal, net_amount, iva_amount, total, paid_amount, balance, tax_treatment)
values ('a5f00000-0000-4000-8000-000000000041', 'a5f00000-0000-4000-8000-000000000001', 'FV-AF-1', 'paid', 'quick_sale', 1, 1, 0, 1, 1, 0, 'no_tax');
insert into public.sales_payments (id, tenant_id, invoice_id, invoice_reference, payment_method_id, idempotency_key, amount, date)
select gen_random_uuid(), 'a5f00000-0000-4000-8000-000000000001', 'a5f00000-0000-4000-8000-000000000041', 'FV-AF-1',
       (select id from public.payment_methods where tenant_id = 'a5f00000-0000-4000-8000-000000000001' and code = 'transfer' order by id limit 1),
       'af-' || day::date, 100000, (day::date + time '12:00') at time zone 'America/Santiago'
  from generate_series(date_trunc('month', pg_temp.hoy()::timestamp) - interval '6 months', pg_temp.hoy()::timestamp - interval '1 day', interval '1 day') day;
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_name, status, date, subtotal, total, balance, paid_amount)
select ('a5f00000-0000-4000-8000-00000000005' || n)::uuid, 'a5f00000-0000-4000-8000-000000000001', 'FC-AF-' || n, 'Mayorista Prueba', 'received',
       (date_trunc('month', pg_temp.hoy()::timestamp) - make_interval(months => n) + interval '5 days 12 hours') at time zone 'America/Santiago', sold.amount / 5, sold.amount / 5, 0, sold.amount / 5
  from generate_series(1, 6) n cross join lateral (
    select sum(payment.amount) as amount from public.sales_payments payment
     where payment.invoice_id = 'a5f00000-0000-4000-8000-000000000041' and date_trunc('month', payment.date at time zone 'America/Santiago') = date_trunc('month', pg_temp.hoy()::timestamp) - make_interval(months => n)) sold;
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_name, status, date, subtotal, total, balance, paid_amount)
values ('a5f00000-0000-4000-8000-000000000059', 'a5f00000-0000-4000-8000-000000000001', 'FC-AF-9', 'Mayorista Prueba', 'received', now(), 40000, 40000, 0, 40000);
set local session_replication_role = origin;
create temp table presupuesto on commit drop as select public.purchase_month_internal('a5f00000-0000-4000-8000-000000000001', now()) as m;
grant select on presupuesto to authenticated;
set local role authenticated;
select is((select jsonb_build_object('share', j->'purchaseShare', 'income', j->'monthIncome', 'expected', j->'monthIncomeExpected', 'budget', j->'monthBudget', 'bought', j->'monthBought',
    'ordered', j->'monthOrdered', 'left', j->'monthLeft', 'next', j->'nextMonthBudget') from (select pg_temp.fondos() as j) x),
  (select jsonb_build_object('share', 20.0, 'income', m->'income', 'expected', m->'expected', 'budget', m->'budget', 'bought', 40000, 'ordered', 0, 'left', m->'left', 'next', m#>'{next,budget}') from presupuesto),
  'el mes, con las mismas cifras de la app');
select is((select jsonb_array_length(j->'purchasesByMonth') || ' ' || (j#>>'{purchasesByMonth,0}' like '%|20')::text from (select pg_temp.fondos() as j) x), '7 true', 'mes a mes: lo que entró, lo que se compró y qué parte es');
select is((select concat_ws(' ', j->>'spendState', j->>'spendLeaves') from presupuesto, lateral (select pg_temp.fondos((m->>'left')::numeric) as j) x), 'fits 0', 'cabe hasta el último peso');
select is((select concat_ws(' ', j->>'spendState', j->>'spendLeaves') from presupuesto, lateral (select pg_temp.fondos((m->>'left')::numeric + 1) as j) x), 'over -1', 'y uno más se pasa');
reset role;

-- La nómina de esta semana ya está guardada.
set local session_replication_role = replica;
insert into public.payroll_vouchers (tenant_id, voucher_number, period_start, period_end, total_amount, status)
select 'a5f00000-0000-4000-8000-000000000001', 'LIQ-AF-HOY', monday, monday + 6, 200000, 'draft'
  from (select date_trunc('week', pg_temp.hoy()::timestamp)::date as monday) esta;
set local session_replication_role = origin;
set local role authenticated;
select is((select jsonb_agg(line order by n) from jsonb_array_elements(pg_temp.fondos()->'coming') with ordinality x(line, n) where line #>> '{}' like '%Sueldos%'),
  (select jsonb_build_array((monday + 7) || '|Sueldos de la semana|200000', (monday + 14) || '|Sueldos, cada lunes|100000|estimado')
     from (select date_trunc('week', pg_temp.hoy()::timestamp)::date as monday) esta),
  'la semana guardada va con su monto, y las que vienen se dicen una vez');
reset role;

-- Lo que la cartola todavía no muestra: la v3 lo dice aparte y descontado; la v2, que es la que lee la puerta que ya está puesta, con
-- las mismas claves de siempre.
create function pg_temp.fondos3() returns jsonb language sql as $$ select public.assistant_available_funds_v3(null)->'items'->0 $$;
set local role authenticated;
select is((select concat_ws(' ', j->>'total', j->>'notOnStatementTotal', j->>'available', j->'notOnStatement', j->'notSeenPaid') from (select pg_temp.fondos3() as j) x),
  '900000 0 900000 [] ["' || (pg_temp.hoy() - 10) || '|Seguro|20000"]', 'sin cartolas no hay qué esperar: se pregunta');
reset role;
insert into public.company_settings (tenant_id, key, value) values ('a5f00000-0000-4000-8000-000000000001', 'agent_today_statement_mode', 'on');
set local session_replication_role = replica;
insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, created_by)
select 'a5f00000-0000-4000-8000-000000000061', 'a5f00000-0000-4000-8000-000000000001', account_id, repeat('a', 64), 'a5f00000-0000-4000-8000-000000000091'
  from public.payment_methods where tenant_id = 'a5f00000-0000-4000-8000-000000000001' and code = 'transfer' order by id limit 1;
insert into public.bank_statement_rows (tenant_id, import_id, source_row_id, ordinal, direction, description, normalized_description, amount, balance, booking_date,
  source_page, source_line_start, source_line_end, fingerprint)
values ('a5f00000-0000-4000-8000-000000000001', 'a5f00000-0000-4000-8000-000000000061', 'f1', 1, 'credit', 'ABONO', 'abono', 50000, 50000, pg_temp.hoy() - 12, 1, 1, 1, repeat('1', 64));
-- La semana de hace dos lunes, guardada y sin pagar.
update public.payroll_vouchers set total_amount = 70000, status = 'draft', paid_at = null
 where tenant_id = 'a5f00000-0000-4000-8000-000000000001' and period_start = date_trunc('week', pg_temp.hoy()::timestamp)::date - 14;
set local session_replication_role = origin;
create temp table vieja on commit drop as select date_trunc('week', pg_temp.hoy()::timestamp)::date - 7 as vence;
grant select on vieja to authenticated;
set local role authenticated;
select is((select concat_ws(' ', j->>'total', j->>'notOnStatementTotal', j->>'available', j->>'bankStatementThrough') from (select pg_temp.fondos3() as j) x),
  '950000 90000 860000 ' || (pg_temp.hoy() - 12), 'con una cartola: cuánto hay, cuánto no se ha visto salir y cuánto queda');
select is((select jsonb_build_array(j->'notOnStatement', j->'notSeenPaid') from (select pg_temp.fondos3() as j) x),
  (select jsonb_build_array((select jsonb_agg(line order by on_day, line desc) from (values (pg_temp.hoy() - 10, (pg_temp.hoy() - 10) || '|Seguro|20000'), (vence, vence || '|Sueldos de la semana|70000')) l(on_day, line)), '[]'::jsonb) from vieja),
  'qué es cada uno, y nada queda como pregunta');
select ok((select not exists (select 1 from jsonb_array_elements_text(pg_temp.fondos3()->'coming') line, vieja where line like vence || '|%')), 'ni se repite en lo que viene');
select is((select array_agg(k order by k collate "C") from jsonb_object_keys(pg_temp.fondos()) k),
  array['bank', 'bankStatementThrough', 'cardsToArrive', 'cash', 'cashCountedOn', 'coming', 'month', 'monthBought', 'monthBudget', 'monthIncome', 'monthIncomeExpected', 'monthLeft', 'monthOrdered',
        'nextMonthBudget', 'notSeenPaid', 'purchaseShare', 'purchasesByMonth', 'season', 'spend', 'spendLeaves', 'spendState', 'takenToBankNotArrived', 'total', 'weeklyWages'],
  'la v2 trae exactamente las claves que exige la puerta puesta');
select is((select array_agg(k order by k) from jsonb_object_keys(pg_temp.fondos3()) k where not pg_temp.fondos() ? k), array['available', 'notOnStatement', 'notOnStatementTotal'], 'y la v3, tres más');
select is((select jsonb_array_length(j->'notSeenPaid') || ' ' || (j->>'total') from (select pg_temp.fondos() as j) x), '2 950000', 'ahí los dos no aparecen pagados, y el total es la suma de sus partes');
reset role;
insert into public.bill_settlements (tenant_id, bill_key, amount, paid_on, source, settled_by)
values ('a5f00000-0000-4000-8000-000000000001', 'planned:a5f00000-0000-4000-8000-000000000032:' || (pg_temp.hoy() - 10), 21000, pg_temp.hoy() - 9, 'bank', 'a5f00000-0000-4000-8000-000000000091');
set local role authenticated;
select ok((select j->'notOnStatement' ? ((pg_temp.hoy() - 10) || '|Seguro|21000|pagado') and (j->>'available')::bigint = 859000 from (select pg_temp.fondos3() as j) x), 'uno que alguien dijo que salió del banco sigue descontado, y no se pregunta');
select ok((select j->'notSeenPaid' = jsonb_build_array(vence || '|Sueldos de la semana|70000') from vieja, (select pg_temp.fondos() as j) x), 'en la v2 tampoco');
reset role;

select pg_temp.entra('a5f00000-0000-4000-8000-000000000093');
set local role authenticated;
select is((select jsonb_build_object('status', r->'status', 'total', r#>'{items,0,total}', 'budget', r#>'{items,0,monthBudget}', 'coming', r#>'{items,0,coming}', 'unseen', r#>'{items,0,notSeenPaid}')
    from (select public.assistant_available_funds_v2(null) as r) x),
  '{"status": "success", "total": 0, "budget": null, "coming": [], "unseen": []}'::jsonb, 'un taller vacío no ve nada del vecino');
reset role;

select is((select risk || ' ' || policy_decision || ' ' || max_result_count from assistant_runtime.assistant_tool_receipt_contract_internal_v1('check_available_funds')),
  'read allowed 1', 'con su recibo');
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
    from unnest(array['assistant_available_funds_v2(numeric)', 'assistant_available_funds_v3(numeric)']) f
   cross join unnest(array['anon', 'authenticated', 'service_role']) r
   where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'assistant_available_funds_v2(numeric): authenticated, assistant_available_funds_v3(numeric): authenticated', 'una sola puerta');

select * from finish();
rollback;
