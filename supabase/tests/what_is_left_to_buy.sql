-- Cuánto hay, qué viene y cuánto queda para comprar (20261218010000).
-- Necesita la forma de producción: scripts/db/test_production_shape.sh.
-- Todo inventado. La cuenta se prueba en un día fijo, el jueves 17-12-2026 a las
-- 08:00; los comandos, en el día en que corre la prueba.
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select no_plan();

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('d15b0000-0000-4000-8000-000000000001', 'Taller Disponible', 'disponible@example.invalid', 'America/Santiago', true),
  ('d15b0000-0000-4000-8000-000000000002', 'Taller Vecino', 'vecino-disponible@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id::uuid, 'authenticated', 'authenticated', v.mail, '', now(), '{"account_type":"erp_staff"}', jsonb_build_object('full_name', v.name), now(), now()
  from (values ('d15b0000-0000-4000-8000-000000000091', 'duena-disponible@example.invalid', 'Dueña Prueba'),
               ('d15b0000-0000-4000-8000-000000000092', 'meson-disponible@example.invalid', 'Mesón Prueba'),
               ('d15b0000-0000-4000-8000-000000000093', 'vecina-disponible@example.invalid', 'Vecina Prueba')) v(id, mail, name);
delete from public.user_profiles where user_id::text like 'd15b0000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('d15b0000-0000-4000-8000-000000000091', 'd15b0000-0000-4000-8000-000000000001', 'admin', '{"access_accounting":true}', true),
  ('d15b0000-0000-4000-8000-000000000092', 'd15b0000-0000-4000-8000-000000000001', 'mechanic', '{}', true),
  ('d15b0000-0000-4000-8000-000000000093', 'd15b0000-0000-4000-8000-000000000002', 'admin', '{"access_accounting":true}', true);
insert into public.company_settings (tenant_id, key, value) values
  ('d15b0000-0000-4000-8000-000000000001', 'agent_today_owner', 'd15b0000-0000-4000-8000-000000000091');
-- De lunes a sábado, 8 horas y media.
insert into public.website_settings (tenant_id, key, value)
select tenant, 'business_hours_json',
       jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from unnest(array['d15b0000-0000-4000-8000-000000000001', 'd15b0000-0000-4000-8000-000000000002']::uuid[]) tenant cross join generate_series(1, 6) d
 group by tenant
on conflict do nothing;
delete from public.workshop_calendar_days where tenant_id::text like 'd15b0000%';

create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user, true);
$$;
create function pg_temp.cuenta(p_code text, p_tenant uuid default 'd15b0000-0000-4000-8000-000000000001') returns uuid language sql as $$
  select id from public.accounts where tenant_id = p_tenant and code = p_code limit 1
$$;
create function pg_temp.saldo(p_code text) returns bigint language sql as $$
  select coalesce(sum(line.debit_amount - line.credit_amount), 0)::bigint
    from public.journal_lines line
    join public.journal_entries entry on entry.id = line.entry_id and entry.status = 'posted'
    join public.accounts account on account.id = line.account_id
   where line.tenant_id = 'd15b0000-0000-4000-8000-000000000001' and account.code = p_code
$$;
-- Un asiento de dos líneas, como lo habría dejado su módulo.
create function pg_temp.asiento(p_day date, p_module text, p_debit text, p_credit text, p_amount numeric, p_tenant uuid default 'd15b0000-0000-4000-8000-000000000001')
returns uuid language plpgsql as $$
declare v uuid := gen_random_uuid();
begin
  insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, source_module, status, total_debit, total_credit)
  values (v, p_tenant, 'PR-' || left(v::text, 8), p_day, 'Prueba', 'adjustment', p_module, 'posted', p_amount, p_amount);
  insert into public.journal_lines (tenant_id, entry_id, account_id, account_code, account_name, description, debit_amount, credit_amount)
  values (p_tenant, v, pg_temp.cuenta(p_debit, p_tenant), p_debit, p_debit, 'Prueba', p_amount, 0),
         (p_tenant, v, pg_temp.cuenta(p_credit, p_tenant), p_credit, p_credit, 'Prueba', 0, p_amount);
  return v;
end $$;

insert into public.accounts (tenant_id, code, name, type, category, is_active)
select 'd15b0000-0000-4000-8000-000000000001', code, 'Cuenta ' || code, 'expense', 'operatingExpense', true
  from unnest(array['6103', '6202', '7001']) code where pg_temp.cuenta(code) is null;
select is((select string_agg(code, ' ' order by code) from unnest(array['1101', '1110', '1130', '2101', '2120', '2150', '6103', '6201', '6202', '6801', '7001']) code where pg_temp.cuenta(code) is null),
  null, 'el taller de prueba tiene sus cuentas');

create temp table medios on commit drop as
select (array_agg(id order by id) filter (where code = 'cash'))[1] as efectivo,
       (array_agg(id order by id) filter (where code = 'transfer'))[1] as transferencia,
       (array_agg(id order by id) filter (where code = 'card_debit'))[1] as tarjeta,
       (array_agg(account_id order by id) filter (where code = 'transfer'))[1] as banco
  from public.payment_methods where tenant_id = 'd15b0000-0000-4000-8000-000000000001';
select ok((select efectivo is not null and transferencia is not null and tarjeta is not null and banco is not null from medios), 'y con sus medios de pago');

-- 1. Quién puede ------------------------------------------------------------------

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['cash_ahead_v1(integer)', 'save_planned_bill_v1(uuid, text, numeric, date, integer, boolean)', 'settle_bill_v1(text, numeric, date, text)',
       'undo_bill_settlement_v1(text)', 'cash_ahead_internal(uuid, integer, timestamptz)', 'funds_now_internal(uuid, timestamptz)',
       'vat_months_internal(uuid, date, date, timestamptz)', 'bills_ahead_internal(uuid, date, timestamptz)', 'learned_monthly_bills_internal(uuid, timestamptz)',
       'takings_by_month_internal(uuid, timestamptz)', 'contribution_account_internal(uuid)', 'agent_today_bills_internal(uuid, uuid, timestamptz)']) f
    cross join unnest(array['anon', 'authenticated']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'cash_ahead_v1(integer): authenticated, save_planned_bill_v1(uuid, text, numeric, date, integer, boolean): authenticated, settle_bill_v1(text, numeric, date, text): authenticated, undo_bill_settlement_v1(text): authenticated',
  'lo de adentro no se llama desde afuera');
select is((select string_agg(t || ' ' || r || ' ' || p, ', ' order by t, r, p)
     from unnest(array['planned_bills', 'bill_settlements']) t cross join unnest(array['anon', 'authenticated']) r
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) p
    where has_table_privilege(r, 'public.' || t, p)),
  'bill_settlements authenticated SELECT, planned_bills authenticated SELECT', 'las tablas se leen, y se escriben sólo con su comando');
select throws_like($$select public.cash_ahead_v1(6)$$, '%cash_ahead_forbidden%', 'sin sesión no se ve la cuenta');
select pg_temp.entra('d15b0000-0000-4000-8000-000000000092');
select throws_like($$select public.cash_ahead_v1(6)$$, '%cash_ahead_forbidden%', 'quien no lleva la contabilidad tampoco');
select throws_like($$select public.save_planned_bill_v1(gen_random_uuid(), 'Luz', 1000, current_date, 1)$$, '%cash_ahead_forbidden%', 'ni agrega un pago');
select throws_like($$select public.settle_bill_v1('vat:2026-11', 1000, current_date, 'bank')$$, '%cash_ahead_forbidden%', 'ni lo da por hecho');
select throws_like($$select public.undo_bill_settlement_v1('vat:2026-11')$$, '%cash_ahead_forbidden%', 'ni lo deshace');

-- 2. Un año de ventas, y lo que hay el jueves 17 de diciembre ---------------------

set local session_replication_role = replica;
insert into public.sales_invoices (id, tenant_id, invoice_number, status, source, subtotal, net_amount, iva_amount, total, paid_amount, balance, tax_treatment)
values ('d15b0000-0000-4000-8000-000000000021', 'd15b0000-0000-4000-8000-000000000001', 'FV-DIS-1', 'paid', 'quick_sale', 1, 1, 0, 1, 1, 0, 'no_tax');
-- $10.000 por hora abierta todos los días, y en enero y febrero $8.000.
insert into public.sales_payments (id, tenant_id, invoice_id, invoice_reference, payment_method_id, idempotency_key, amount, date)
select gen_random_uuid(), 'd15b0000-0000-4000-8000-000000000001', 'd15b0000-0000-4000-8000-000000000021', 'FV-DIS-1', medios.transferencia,
       'dia-' || day::date, case when extract(month from day) in (1, 2) then 68000 else 85000 end, (day::date + time '12:00') at time zone 'America/Santiago'
  from medios cross join generate_series(timestamp '2025-12-01', timestamp '2026-12-14', interval '1 day') day
 where extract(isodow from day) < 7;
-- Noviembre de 2025 a medio registrar: cinco días, con ventas enormes.
insert into public.sales_payments (id, tenant_id, invoice_id, invoice_reference, payment_method_id, idempotency_key, amount, date)
select gen_random_uuid(), 'd15b0000-0000-4000-8000-000000000001', 'd15b0000-0000-4000-8000-000000000021', 'FV-DIS-1', medios.transferencia,
       'nov-' || n, 900000, (date '2025-11-23' + n + time '12:00') at time zone 'America/Santiago'
  from medios cross join generate_series(1, 5) n;
-- Dos días con tarjeta: el banco ya abonó el primero.
insert into public.payment_terminal_profiles (id, tenant_id, provider_code, provider_name, terminal_name, clearing_account_id, commission_expense_account_id, settlement_account_id, descriptor_patterns, is_active)
select 'd15b0000-0000-4000-8000-0000000000b1', 'd15b0000-0000-4000-8000-000000000001', 'prueba', 'Red Prueba', 'Máquina', pg_temp.cuenta('1130'), pg_temp.cuenta('6801'), banco, array['abono red prueba'], true from medios;
update public.payment_methods set account_id = pg_temp.cuenta('1130') where tenant_id = 'd15b0000-0000-4000-8000-000000000001' and code like 'card%';
insert into public.sales_payments (id, tenant_id, invoice_id, invoice_reference, payment_method_id, idempotency_key, amount, date)
select gen_random_uuid(), 'd15b0000-0000-4000-8000-000000000001', 'd15b0000-0000-4000-8000-000000000021', 'FV-DIS-1', medios.tarjeta, 'tarjeta-' || n, 50000,
       (date '2026-12-14' + n + time '12:00') at time zone 'America/Santiago'
  from medios cross join generate_series(1, 2) n;

-- La caja con $100.000; el banco, $300.000 en la cartola del 16 y $20.000 que
-- salieron el 17. El libro no sabía de $41.000: manda la cartola.
select pg_temp.asiento('2026-12-01', 'prueba', '1101', '6801', 100000);
select pg_temp.asiento('2026-12-10', 'prueba', '1110', '6801', 341000);
select pg_temp.asiento('2026-12-17', 'prueba', '6801', '1110', 20000);
insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, created_by)
select 'd15b0000-0000-4000-8000-0000000000c1', 'd15b0000-0000-4000-8000-000000000001', banco, repeat('a', 64), 'd15b0000-0000-4000-8000-000000000091' from medios;
insert into public.bank_statement_rows (tenant_id, import_id, source_row_id, ordinal, direction, description, normalized_description, amount, balance, booking_date,
  source_page, source_line_start, source_line_end, fingerprint)
values ('d15b0000-0000-4000-8000-000000000001', 'd15b0000-0000-4000-8000-0000000000c1', 'f1', 1, 'credit', 'ABONO RED PRUEBA', 'abono red prueba', 49000, 300000, '2026-12-16', 1, 1, 1, repeat('1', 64));

-- IVA: en septiembre sobran $40.000 de crédito, que bajan el de octubre a $20.000.
select pg_temp.asiento('2026-09-15', 'sales_invoices', '1130', '2150', 50000), pg_temp.asiento('2026-09-15', 'purchase_invoices', '2120', '2101', 90000);
select pg_temp.asiento('2026-10-15', 'sales_invoices', '1130', '2150', 100000), pg_temp.asiento('2026-10-15', 'purchase_invoices', '2120', '2101', 40000);
select pg_temp.asiento('2026-11-15', 'sales_invoices', '1130', '2150', 120000), pg_temp.asiento('2026-11-15', 'purchase_invoices', '2120', '2101', 20000);

-- El arriendo, el 15 de cada mes al mismo; una cosa suelta; y las planillas.
insert into public.expenses (id, tenant_id, expense_number, supplier_name, issue_date, posting_status, payment_status, total_amount, subtotal)
select ('d15b0000-0000-4000-8000-0000000001' || lpad(n::text, 2, '0'))::uuid, 'd15b0000-0000-4000-8000-000000000001', 'GTO-DIS-' || n, 'Corredora Prueba',
       (make_date(2026, 7 + n, 15) + time '12:00') at time zone 'America/Santiago', 'posted', 'paid', 400000, 400000 from generate_series(1, 5) n;
insert into public.expense_lines (tenant_id, expense_id, line_index, account_id, account_code, account_name, total)
select 'd15b0000-0000-4000-8000-000000000001', ('d15b0000-0000-4000-8000-0000000001' || lpad(n::text, 2, '0'))::uuid, 0, pg_temp.cuenta('6201'), '6201', 'Arriendo de Locales', 400000 from generate_series(1, 5) n;
insert into public.expenses (id, tenant_id, expense_number, supplier_name, issue_date, posting_status, payment_status, total_amount, subtotal)
values ('d15b0000-0000-4000-8000-000000000120', 'd15b0000-0000-4000-8000-000000000001', 'GTO-DIS-20', 'Ferretería Prueba', '2026-11-05 12:00-03', 'posted', 'paid', 130000, 130000);
insert into public.expense_lines (tenant_id, expense_id, line_index, account_id, account_code, account_name, total)
values ('d15b0000-0000-4000-8000-000000000001', 'd15b0000-0000-4000-8000-000000000120', 0, pg_temp.cuenta('7001'), '7001', 'Insumos', 130000);
insert into public.payroll_vouchers (tenant_id, voucher_number, period_start, period_end, total_amount, status, paid_at)
select 'd15b0000-0000-4000-8000-000000000001', 'LIQ-DIS-' || n, date '2026-12-07' - 7 * n, date '2026-12-13' - 7 * n, 100000, 'paid', '2026-12-14 12:00-03' from generate_series(0, 5) n;
-- Una compra recibida que se debe.
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_name, status, date, due_date, subtotal, total, balance, paid_amount)
values ('d15b0000-0000-4000-8000-000000000130', 'd15b0000-0000-4000-8000-000000000001', 'FC-DIS-1', 'Mayorista Prueba', 'received', '2026-12-10', '2026-12-22', 30000, 30000, 30000, 0);
set local session_replication_role = origin;

create function pg_temp.j(p_weeks integer default 4, p_at text default '2026-12-17 08:00') returns jsonb language sql as $$
  select public.cash_ahead_internal('d15b0000-0000-4000-8000-000000000001', p_weeks, p_at::timestamp at time zone 'America/Santiago')
$$;

select is(public.funds_now_internal('d15b0000-0000-4000-8000-000000000001', timestamp '2026-12-17 08:00' at time zone 'America/Santiago'),
  '{"cash": 100000, "bank": 280000, "bank_at": "2026-12-16", "cards": 49000, "cards_from": "2026-12-16", "cards_to": "2026-12-16"}'::jsonb,
  'la caja, el banco según la cartola y lo que el banco todavía no abona');
select is((select string_agg(concat_ws(' ', to_char(month, 'MM'), debit, credit, due, due_on, paid_on), ' / ' order by month)
     from public.vat_months_internal('d15b0000-0000-4000-8000-000000000001', '2026-09-01', '2026-11-01', timestamp '2026-12-17 08:00' at time zone 'America/Santiago')),
  '09 50000 90000 0 2026-10-20 / 10 100000 40000 20000 2026-11-20 / 11 120000 20000 100000 2026-12-21',
  'el crédito que sobra un mes baja el siguiente, y se paga hasta el 20 o el primer día hábil que sigue');
select is((select string_agg(to_char(month, 'YYYY-MM') || ' ' || round(rate), ' ' order by month) filter (where month < '2026-04-01')
     from public.takings_by_month_internal('d15b0000-0000-4000-8000-000000000001', timestamp '2026-12-17 08:00' at time zone 'America/Santiago')),
  '2025-12 10000 2026-01 8000 2026-02 8000 2026-03 10000', 'un mes con ventas en pocos días no cuenta para la temporada');

select is((select string_agg(concat_ws(' ', bill->>'title', bill->>'amount', bill->>'on', bill->>'unclear'), ' / ' order by n)
     from jsonb_array_elements(pg_temp.j(5)->'bills') with ordinality x(bill, n) where bill->>'kind' <> 'wages'),
  'IVA de octubre 20000 2026-11-20 true / IVA de noviembre 100000 2026-12-21 / Mayorista Prueba 30000 2026-12-22 / Arriendo de Locales 400000 2027-01-15',
  'el IVA, la compra que se debe y el arriendo que se aprendió solo; lo vencido se pregunta');
select is((select concat_ws(' ', bill->>'title', bill->>'amount', bill->>'on') from jsonb_array_elements(pg_temp.j(6)->'bills') bill where bill->>'key' = 'vat:2026-12'),
  'IVA de diciembre 10966 2027-01-20', 'el IVA del mes que corre: lo que va, más lo que falta por vender, menos lo que se suele recuperar');
select is((select string_agg(bill->>'on', ' ' order by n) from jsonb_array_elements(pg_temp.j()->'bills') with ordinality x(bill, n) where bill->>'kind' = 'wages'),
  '2026-12-21 2026-12-28 2027-01-04', 'los sueldos, cada lunes; la semana pasada ya se pagó');
select is((select string_agg(concat_ws(' ', w->>'income', w->>'others', w->>'bills', w->>'season', w->>'balance'), ' / ' order by n)
     from jsonb_array_elements(pg_temp.j()->'weeks') with ordinality x(w, n)),
  '255000 5000 0 0 679000 / 510000 10000 230000 0 949000 / 510000 10000 100000 0 1349000 / 408000 10000 100000 -20 1647000',
  'lo que queda cada semana: lo vencido sin aclarar no se descuenta y enero vende 20 % menos');
select is(pg_temp.j() - 'bills' - 'weeks' - 'funds',
  '{"today": "2026-12-17", "total": 429000, "normal": {"income": 510000, "wages": 100000, "others": 10000, "purchases": 0}, "cushion": 100000, "budget": 433000, "tight": "2027-01-04", "available": 429000}'::jsonb,
  'y cuánto se puede comprar por semana, guardando una de sueldos');

-- Un pago grande que no se alcanza: no queda para comprar, y dice cuánto falta.
insert into public.planned_bills (id, tenant_id, label, amount, first_on) values
  ('d15b0000-0000-4000-8000-000000000141', 'd15b0000-0000-4000-8000-000000000001', 'Máquina nueva', 3000000, '2026-12-23');
select is((select jsonb_build_object('budget', j->'budget', 'short', j->'short') from (select pg_temp.j() as j) x),
  '{"budget": 0, "short": 2151000}'::jsonb, 'si no alcanza, cero y cuánto falta');
delete from public.planned_bills where id = 'd15b0000-0000-4000-8000-000000000141';

-- Un taller que recién parte: sin un año de ventas, sin cartola y sin planillas.
select is((select jsonb_build_object('total', j->'total', 'budget', j->'budget', 'seasons', (select jsonb_agg(w->'season') from jsonb_array_elements(j->'weeks') w), 'bills', j->'bills')
     from (select public.cash_ahead_internal('d15b0000-0000-4000-8000-000000000002', 2, timestamp '2026-12-17 08:00' at time zone 'America/Santiago') as j) x),
  '{"total": 0, "budget": 0, "seasons": [0, 0], "bills": []}'::jsonb, 'un taller sin historia no hereda una temporada baja');

-- 3. Qué mes paga un IVA -----------------------------------------------------------

-- El de noviembre, pagado en su fecha: octubre sigue sin aparecer.
savepoint pagos;
select pg_temp.asiento('2026-12-18', 'bank_reconciliation', '2150', '1110', 97000);
select is((select string_agg(to_char(month, 'MM') || ' ' || coalesce(paid_on::text, 'no'), ' / ' order by month)
     from public.vat_months_internal('d15b0000-0000-4000-8000-000000000001', '2026-09-01', '2026-11-01', timestamp '2026-12-28 08:00' at time zone 'America/Santiago') where due > 0),
  '10 no / 11 2026-12-18', 'el pago de un mes no da por pagado el anterior');
rollback to savepoint pagos;
-- Los dos juntos.
select pg_temp.asiento('2026-12-19', 'bank_reconciliation', '2150', '1110', 118000);
select is((select string_agg(to_char(month, 'MM') || ' ' || coalesce(paid_on::text, 'no'), ' / ' order by month)
     from public.vat_months_internal('d15b0000-0000-4000-8000-000000000001', '2026-09-01', '2026-11-01', timestamp '2026-12-28 08:00' at time zone 'America/Santiago') where due > 0),
  '10 2026-12-19 / 11 2026-12-19', 'uno que alcanza para todo lo que se debía lo cubre entero');
rollback to savepoint pagos;
-- El de octubre, atrasado, lejos de la fecha del siguiente.
select pg_temp.asiento('2026-12-04', 'bank_reconciliation', '2150', '1110', 21000);
select is((select string_agg(to_char(month, 'MM') || ' ' || coalesce(paid_on::text, 'no'), ' / ' order by month)
     from public.vat_months_internal('d15b0000-0000-4000-8000-000000000001', '2026-09-01', '2026-11-01', timestamp '2026-12-17 08:00' at time zone 'America/Santiago') where due > 0),
  '10 2026-12-04 / 11 no', 'uno atrasado cubre el mes que más se le parece');
rollback to savepoint pagos;

-- La página del F29 dice lo mismo, y un pago a Tesorería no baja las ventas.
select pg_temp.asiento('2026-11-21', 'bank_reconciliation', '2150', '1110', 21000);
select pg_temp.entra('d15b0000-0000-4000-8000-000000000091');
select is(public.generate_f29_from_accounting('d15b0000-0000-4000-8000-000000000001', 2026, 11) - 'f29_id' - 'ventas_netas' - 'ppm_monto' - 'total_a_pagar',
  '{"success": true, "period": "11/2026", "iva_debito": 120000, "iva_credito": 20000, "iva_neto": 100000}'::jsonb, 'el F29 sale de la misma cuenta');
select is((select concat_ws(' ', f.due_date, f.iva_remanente_mes_anterior::bigint, f.total_a_pagar::bigint - f.ppm_monto::bigint)
     from public.f29_declarations f where f.tenant_id = 'd15b0000-0000-4000-8000-000000000001' and f.period_month = 11), '2026-12-21 0 100000', 'y vence el 21: el 20 cae domingo');
select is((public.generate_f29_from_accounting('d15b0000-0000-4000-8000-000000000001', 2026, 10)->>'iva_neto')::numeric, 20000::numeric, 'con el crédito que sobró en septiembre');
rollback to savepoint pagos;

-- 4. Agregar un pago ---------------------------------------------------------------

select pg_temp.entra('d15b0000-0000-4000-8000-000000000091');
select is(public.save_planned_bill_v1('d15b0000-0000-4000-8000-000000000151', '  Patente   comercial ', 70000, (now() at time zone 'America/Santiago')::date + 3, 6),
  jsonb_build_object('id', 'd15b0000-0000-4000-8000-000000000151', 'label', 'Patente comercial', 'amount', 70000, 'first_on', (now() at time zone 'America/Santiago')::date + 3, 'every', 6, 'active', true),
  'se agrega un pago que se repite');
select is((public.save_planned_bill_v1('d15b0000-0000-4000-8000-000000000151', 'Patente comercial', 72000, (now() at time zone 'America/Santiago')::date + 3, 6)->>'amount')::bigint, 72000::bigint, 'guardarlo de nuevo lo cambia');
select is((select count(*) from public.planned_bills where tenant_id = 'd15b0000-0000-4000-8000-000000000001'), 1::bigint, 'y no lo duplica');
select throws_like($$select public.save_planned_bill_v1(gen_random_uuid(), 'X', 1000, current_date, 1)$$, '%planned_bill_invalid%', 'un nombre de una letra no');
select throws_like($$select public.save_planned_bill_v1(gen_random_uuid(), 'Luz', 10.5, current_date, 1)$$, '%planned_bill_invalid%', 'ni un monto con decimales');
select throws_like($$select public.save_planned_bill_v1(gen_random_uuid(), 'Luz', 1000, current_date, 5)$$, '%planned_bill_invalid%', 'ni cada cinco meses');
select pg_temp.entra('d15b0000-0000-4000-8000-000000000093');
select throws_like($$select public.save_planned_bill_v1('d15b0000-0000-4000-8000-000000000151', 'Robado', 1, current_date, null)$$, '%planned_bill_not_found%', 'el vecino no cambia uno ajeno');
select is(jsonb_array_length(public.cash_ahead_v1(6)->'planned'), 0, 'ni lo ve');
select pg_temp.entra('d15b0000-0000-4000-8000-000000000091');
select is((select label || ' ' || amount from public.planned_bills where id = 'd15b0000-0000-4000-8000-000000000151'), 'Patente comercial 72000', 'y sigue como estaba');

-- 5. «Ya se pagó» ------------------------------------------------------------------

create function pg_temp.hoy() returns date language sql as $$ select (now() at time zone 'America/Santiago')::date $$;
insert into public.planned_bills (id, tenant_id, label, amount, first_on, every_months, account_id) values
  ('d15b0000-0000-4000-8000-000000000152', 'd15b0000-0000-4000-8000-000000000001', 'Contador', 50000, pg_temp.hoy() - 10, null, pg_temp.cuenta('6103')),
  ('d15b0000-0000-4000-8000-000000000153', 'd15b0000-0000-4000-8000-000000000001', 'Luz', 40000, pg_temp.hoy() - 6, null, pg_temp.cuenta('6202')),
  ('d15b0000-0000-4000-8000-000000000154', 'd15b0000-0000-4000-8000-000000000001', 'Permiso', 15000, pg_temp.hoy() + 2, null, null),
  ('d15b0000-0000-4000-8000-000000000155', 'd15b0000-0000-4000-8000-000000000001', 'Internet', 20000, pg_temp.hoy() - 2, null, null);
create function pg_temp.pendientes() returns text language sql as $$
  select coalesce(string_agg(public.bill_title_internal(kind, label, month) || case when unclear then '?' else '' end, ' ' order by label), '')
    from public.bills_ahead_internal('d15b0000-0000-4000-8000-000000000001', (now() at time zone 'America/Santiago')::date + 5, now()) where kind = 'planned'
$$;
create function pg_temp.llave(p_n text) returns text language sql as $$
  select 'planned:' || id || ':' || first_on from public.planned_bills where id = ('d15b0000-0000-4000-8000-000000000' || p_n)::uuid
$$;
select is(pg_temp.pendientes(), 'Contador? Internet Luz? Patente comercial Permiso', 'lo que vence pronto, y lo que venció hace más de tres días por aclarar');

create temp table antes on commit drop as select pg_temp.saldo('1101') as caja, pg_temp.saldo('3102') as aportes, pg_temp.saldo('6103') as contador;
select is(public.settle_bill_v1(pg_temp.llave('152'), 50000, pg_temp.hoy() - 9, 'owner') - 'entry_id' - 'key',
  '{"amount": 50000, "source": "owner", "title": "Contador", "replayed": false}'::jsonb, 'lo pagó otra persona');
select is((select jsonb_build_object('caja', pg_temp.saldo('1101') - caja, 'aportes', pg_temp.saldo('3102') - aportes, 'contador', pg_temp.saldo('6103') - contador) from antes),
  '{"caja": 0, "aportes": -50000, "contador": 50000}'::jsonb, 'es un gasto del taller y un aporte, y la caja no se mueve');
select is((public.settle_bill_v1(pg_temp.llave('152'), 50000, pg_temp.hoy() - 9, 'owner')->>'replayed')::boolean, true, 'repetirlo no lo anota dos veces');
select is((select jsonb_build_object('aportes', pg_temp.saldo('3102') - aportes) from antes), '{"aportes": -50000}'::jsonb, 'ni mueve el libro');
select is(pg_temp.pendientes(), 'Internet Luz? Patente comercial Permiso', 'y ya no se pregunta');

select is(public.settle_bill_v1(pg_temp.llave('153'), 41000, pg_temp.hoy() - 5, 'cash') - 'expense_id' - 'key',
  '{"amount": 41000, "source": "cash", "title": "Luz", "replayed": false}'::jsonb, 'con efectivo de la caja, y por otro monto');
select is((select pg_temp.saldo('1101') - caja from antes), -41000::bigint, 'sale de la caja');
select is((select concat_ws(' ', expense.total_amount::bigint, expense.posting_status, line.account_code, (expense.issue_date at time zone 'America/Santiago')::date = pg_temp.hoy() - 5)
     from public.bill_settlements settled join public.expenses expense on expense.id = settled.expense_id join public.expense_lines line on line.expense_id = expense.id
    where settled.bill_key = pg_temp.llave('153')), '41000 posted 6202 t', 'como un gasto de su cuenta, en su día');
select is((public.settle_bill_v1(pg_temp.llave('154'), 15000, pg_temp.hoy(), 'bank')->>'entry_id'), null, 'el del banco sólo se marca: lo trae la cartola');
select is(pg_temp.pendientes(), 'Internet Patente comercial', 'y sale de lo que viene');
savepoint no_era;
select is(public.settle_bill_v1(pg_temp.llave('155'), 20000, pg_temp.hoy(), 'none') - 'key', '{"amount": 20000, "source": "none", "title": "Internet", "replayed": false}'::jsonb, 'si no se debía, se dice');
select is(pg_temp.pendientes(), 'Patente comercial', 'y no se pregunta más, sin tocar el libro');
rollback to savepoint no_era;
select throws_like($$select public.settle_bill_v1(pg_temp.llave('155'), 20000, pg_temp.hoy() + 1, 'bank')$$, '%bill_settlement_invalid%', 'no se paga en el futuro');
select throws_like($$select public.settle_bill_v1(pg_temp.llave('155'), 20000, pg_temp.hoy(), 'tarjeta')$$, '%bill_settlement_invalid%', 'ni de una parte que no existe');
select throws_like($$select public.settle_bill_v1('planned:otra:2026-01-01', 20000, pg_temp.hoy(), 'bank')$$, '%bill_not_found%', 'ni una cuenta que no está');
select throws_like($$select public.settle_bill_v1('purchase:d15b0000-0000-4000-8000-000000000130', 30000, pg_temp.hoy(), 'bank')$$, '%bill_not_found%', 'una compra se paga en Compras');

-- Deshacer, o revertirlo desde Asientos, lo devuelve a la lista.
select is(public.undo_bill_settlement_v1(pg_temp.llave('152')), '{"undone": true}'::jsonb, 'se deshace');
select is((select jsonb_build_object('aportes', pg_temp.saldo('3102') - aportes, 'contador', pg_temp.saldo('6103') - contador) from antes),
  '{"aportes": 0, "contador": 0}'::jsonb, 'con su reverso');
select is(pg_temp.pendientes(), 'Contador? Internet Patente comercial', 'y vuelve a preguntarse');
select is(public.undo_bill_settlement_v1(pg_temp.llave('152')), '{"undone": false}'::jsonb, 'dos veces no hace nada');
select is((public.settle_bill_v1(pg_temp.llave('152'), 50000, pg_temp.hoy() - 9, 'handed')->>'replayed')::boolean, false, 'se puede anotar de nuevo, ahora con el efectivo que iba al banco');
select is(pg_temp.saldo('1102'), -50000::bigint, 'y sale de ahí');
select lives_ok($$select public.reverse_manual_journal_v1('prueba-reverso', (select journal_entry_id from public.bill_settlements where bill_key = pg_temp.llave('152')), 'No era')$$, 'alguien lo revierte desde Asientos');
select is(pg_temp.pendientes(), 'Contador? Internet Patente comercial', 'y vuelve a deberse sin tocar nada más');
select throws_like($$select public.undo_bill_settlement_v1(pg_temp.llave('153'))$$, '%bill_expense_still_posted%', 'un gasto de la caja se borra por su camino');
select lives_ok($$delete from public.expenses where id = (select expense_id from public.bill_settlements where bill_key = pg_temp.llave('153'))$$, 'que es borrar el gasto');
select is(pg_temp.pendientes(), 'Contador? Internet Luz? Patente comercial', 'y vuelve solo');
select is(public.undo_bill_settlement_v1(pg_temp.llave('153')), '{"undone": true}'::jsonb, 'la marca que quedó se limpia');
select is((select pg_temp.saldo('1101') - caja from antes), 0::bigint, 'y la caja queda como estaba');

-- El IVA, que no es un gasto: baja la deuda.
select pg_temp.asiento((date_trunc('month', pg_temp.hoy()::timestamp) - interval '20 days')::date, 'sales_invoices', '1130', '2150', 77000);
create temp table iva on commit drop as
select bill.bill_key, bill.amount from public.bills_ahead_internal('d15b0000-0000-4000-8000-000000000001', pg_temp.hoy() + 40, now()) bill
 where bill.kind = 'vat' and bill.month = (date_trunc('month', pg_temp.hoy()::timestamp) - interval '1 month')::date;
select is((select count(*) from iva), 1::bigint, 'el IVA del mes que cerró está por pagar');
select lives_ok($$select public.settle_bill_v1((select bill_key from iva), (select amount from iva), pg_temp.hoy(), 'owner')$$, 'lo pagó otra persona');
select is((select count(*) from public.bills_ahead_internal('d15b0000-0000-4000-8000-000000000001', pg_temp.hoy() + 40, now()) bill where bill.bill_key = (select bill_key from iva)), 0::bigint, 'y deja de deberse');
select is((select string_agg(account.code || ' ' || (line.debit_amount - line.credit_amount)::bigint, ' ' order by account.code)
     from public.bill_settlements settled join public.journal_lines line on line.entry_id = settled.journal_entry_id join public.accounts account on account.id = line.account_id
    where settled.bill_key = (select bill_key from iva)),
  (select '2150 ' || amount || ' 3102 -' || amount from iva), 'contra la deuda del IVA, no contra un gasto');

-- 6. En «Hoy», sólo a quien manda ---------------------------------------------------

select is((select string_agg(concat_ws(' ', kind, grp, audience, data#>>'{bill,title}'), ' / ' order by data#>>'{bill,title}')
     from public.agent_today_bills_internal('d15b0000-0000-4000-8000-000000000001', null, now()) where data#>>'{bill,kind}' = 'planned'),
  'bill_unclear calm owner Contador / bill_due first owner Internet / bill_unclear calm owner Luz / bill_due calm owner Patente comercial',
  'lo que vence mañana o ya venció va primero; lo que no aparece pagado, con calma');
select ok(exists (select 1 from jsonb_array_elements(public.agent_today_v1()->'items') item where item->>'key' = 'bill:' || pg_temp.llave('155')), 'la dueña lo ve en «Hoy»');
select pg_temp.entra('d15b0000-0000-4000-8000-000000000092');
select ok(not exists (select 1 from jsonb_array_elements(public.agent_today_v1()->'items') item where item->>'key' like 'bill:%'), 'el mesón no');
select is((select count(*) from jsonb_array_elements(public.agent_today_v1()->'items') item where item->>'kind' = 'source_down'), 0::bigint, 'y ninguna parte de «Hoy» falla');
select is(public.agent_today_title_internal('bill_due', '{"bill": {"title": "IVA de noviembre"}}'), 'IVA de noviembre', 'su nombre en lo hecho');
select is(public.agent_today_line_internal('bill_due', '{"bill": {"title": "IVA de noviembre", "amount": 120000, "on": "2026-12-20", "estimated": true}}', now(), 'America/Santiago'),
  'Pagar IVA de noviembre · $120.000 estimado, vence el 20-12', 'y cómo lo cuenta el asistente');
select is(public.agent_today_line_internal('bill_unclear', '{"bill": {"title": "Contador", "amount": 50000, "on": "2026-11-20"}}', now(), 'America/Santiago'),
  'Contador no aparece pagado · $50.000, venció el 20-11', 'y lo que no aparece');

-- 7. Los sueldos: lo que falta pagar de la nómina guardada ---------------------------

select pg_temp.entra('d15b0000-0000-4000-8000-000000000091');
create function pg_temp.sueldos(p_at text, p_weeks integer default 3) returns text language sql as $$
  select coalesce(string_agg(concat_ws(' ', bill->>'on', bill->>'amount', case when bill ? 'estimated' then 'estimado' end, case when bill ? 'ref' then 'guardada' end), ' / ' order by n), 'nada')
    from jsonb_array_elements(pg_temp.j(p_weeks, p_at)->'bills') with ordinality x(bill, n) where bill->>'kind' = 'wages'
$$;
create function pg_temp.sueldos_hoy(p_at text) returns text language sql as $$
  select coalesce(string_agg(concat_ws(' ', kind, grp, audience, data#>>'{bill,title}', data#>>'{bill,amount}', data#>>'{bill,on}', case when data->'bill' ? 'estimated' then 'estimado' end), ' / '), 'nada')
    from public.agent_today_bills_internal('d15b0000-0000-4000-8000-000000000001', null, p_at::timestamp at time zone 'America/Santiago') where data#>>'{bill,kind}' = 'wages'
$$;
create function pg_temp.se_debe(p_at text) returns numeric language sql as $$
  select amount from public.wages_owed_internal('d15b0000-0000-4000-8000-000000000001', p_at::timestamp at time zone 'America/Santiago') where voucher_id = 'd15b0000-0000-4000-8000-000000000161'
$$;
select ok(not has_function_privilege('authenticated', 'public.wages_owed_internal(uuid, timestamptz)', 'execute'), 'una sesión no elige de qué taller se leen los sueldos');
select is(pg_temp.sueldos('2026-12-19 19:00'), '2026-12-21 100000 estimado / 2026-12-28 100000 estimado', 'sin guardar, el promedio de las últimas');
select is(pg_temp.sueldos_hoy('2026-12-19 19:00'), 'nada', 'y «Hoy» todavía no los nombra');
set local session_replication_role = replica;
insert into public.payroll_vouchers (id, tenant_id, voucher_number, period_start, period_end, total_amount, status)
values ('d15b0000-0000-4000-8000-000000000161', 'd15b0000-0000-4000-8000-000000000001', 'LIQ-DIS-HOY', '2026-12-14', '2026-12-20', 200000, 'draft');
insert into public.payroll_voucher_lines (id, tenant_id, voucher_id, employee_id, employee_name, worked_hours, hourly_rate, regular_amount, total_amount, payment_method, is_included) values
  ('d15b0000-0000-4000-8000-000000000171', 'd15b0000-0000-4000-8000-000000000001', 'd15b0000-0000-4000-8000-000000000161', gen_random_uuid(), 'Uno', 30, 4000, 120000, 120000, 'transfer', true),
  ('d15b0000-0000-4000-8000-000000000172', 'd15b0000-0000-4000-8000-000000000001', 'd15b0000-0000-4000-8000-000000000161', gen_random_uuid(), 'Dos', 20, 3000, 60000, 60000, 'transfer', true),
  ('d15b0000-0000-4000-8000-000000000173', 'd15b0000-0000-4000-8000-000000000001', 'd15b0000-0000-4000-8000-000000000161', gen_random_uuid(), 'Tres', 5, 4000, 20000, 20000, 'cash', true),
  ('d15b0000-0000-4000-8000-000000000174', 'd15b0000-0000-4000-8000-000000000001', 'd15b0000-0000-4000-8000-000000000161', gen_random_uuid(), 'Cuatro', 0, 4000, 0, 0, 'transfer', false);
set local session_replication_role = origin;
select is(pg_temp.sueldos('2026-12-19 19:00'), '2026-12-21 200000 guardada / 2026-12-28 100000 estimado', 'guardada, vale su monto y no el promedio');
select is(pg_temp.sueldos_hoy('2026-12-19 19:00'), 'bill_due calm owner Sueldos de la semana 200000 2026-12-21', '«Hoy» la muestra desde que se guarda');
select is(pg_temp.sueldos_hoy('2026-12-20 10:00'), 'bill_due first owner Sueldos de la semana 200000 2026-12-21', 'y el día antes, primero');

-- El sábado se le paga a uno en efectivo, y otro tenía un anticipo.
set local session_replication_role = replica;
insert into public.expenses (id, tenant_id, expense_number, supplier_name, issue_date, posting_status, payment_status, total_amount, subtotal)
values ('d15b0000-0000-4000-8000-000000000181', 'd15b0000-0000-4000-8000-000000000001', 'GTO-DIS-SUELDO', 'Tres', '2026-12-19 17:30-03', 'posted', 'paid', 20000, 20000);
insert into public.expense_payments (tenant_id, expense_id, payment_method_id, amount, payment_date)
select 'd15b0000-0000-4000-8000-000000000001', 'd15b0000-0000-4000-8000-000000000181', medios.transferencia, 20000, '2026-12-19 18:00-03' from medios;
update public.payroll_voucher_lines set expense_id = 'd15b0000-0000-4000-8000-000000000181' where id = 'd15b0000-0000-4000-8000-000000000173';
insert into public.employee_advance_allocations (tenant_id, advance_id, voucher_line_id, amount)
values ('d15b0000-0000-4000-8000-000000000001', gen_random_uuid(), 'd15b0000-0000-4000-8000-000000000172', 7000);
update public.payroll_vouchers set status = 'partial' where id = 'd15b0000-0000-4000-8000-000000000161';
set local session_replication_role = origin;
select is(pg_temp.sueldos('2026-12-19 19:00'), '2026-12-21 173000 guardada / 2026-12-28 100000 estimado', 'lo que ya se pagó no se cuenta dos veces');
select is(pg_temp.se_debe('2026-12-19 19:00'), (select sum(balance) from public.get_payroll_voucher_line_settlements_internal('d15b0000-0000-4000-8000-000000000161')), 'es la misma cuenta que hace Nóminas');
select is(pg_temp.se_debe('2026-12-18 12:00'), 193000::numeric, 'y mirada desde el viernes, el pago del sábado no existía');

-- Pagada el lunes.
set local session_replication_role = replica;
update public.payroll_vouchers set status = 'paid', paid_at = '2026-12-21 09:00-03' where id = 'd15b0000-0000-4000-8000-000000000161';
set local session_replication_role = origin;
select is(pg_temp.sueldos('2026-12-21 10:00'), '2026-12-28 116667 estimado / 2027-01-04 116667 estimado', 'pagada, deja de deberse y entra al promedio');
select is(pg_temp.sueldos_hoy('2026-12-21 10:00'), 'nada', 'y sale de «Hoy»');

-- La semana terminó y nadie la guardó: lo marcado, por el valor de cada uno.
set local session_replication_role = replica;
delete from public.payroll_voucher_lines where voucher_id = 'd15b0000-0000-4000-8000-000000000161';
delete from public.payroll_vouchers where id = 'd15b0000-0000-4000-8000-000000000161';
insert into public.employees (id, tenant_id, first_name, last_name, hourly_rate) values ('d15b0000-0000-4000-8000-000000000191', 'd15b0000-0000-4000-8000-000000000001', 'Persona', 'Prueba', 4000);
insert into public.attendances (tenant_id, employee_id, check_in, check_out, worked_hours, status) values
  ('d15b0000-0000-4000-8000-000000000001', 'd15b0000-0000-4000-8000-000000000191', '2026-12-15 10:00-03', '2026-12-15 20:00-03', 10, 'completed'),
  ('d15b0000-0000-4000-8000-000000000001', 'd15b0000-0000-4000-8000-000000000191', '2026-12-21 09:00-03', '2026-12-21 10:00-03', 1, 'completed');
set local session_replication_role = origin;
select is(pg_temp.sueldos('2026-12-21 10:00'), '2026-12-21 40000 estimado / 2026-12-28 100000 estimado / 2027-01-04 100000 estimado', 'sin guardar, la que terminó vale las horas marcadas');
select is(pg_temp.sueldos_hoy('2026-12-21 10:00'), 'bill_due first owner Sueldos de la semana 40000 2026-12-21 estimado', 'y «Hoy» la pide desde el lunes');
select is((select count(*) from public.wages_owed_internal('d15b0000-0000-4000-8000-000000000002', timestamp '2026-12-21 10:00' at time zone 'America/Santiago')), 0::bigint, 'el otro taller no debe nada');

-- 8. Las tablas, cada taller las suyas ---------------------------------------------

set local role authenticated;
select pg_temp.entra('d15b0000-0000-4000-8000-000000000093');
select is((select count(*) from public.planned_bills) + (select count(*) from public.bill_settlements), 0::bigint, 'el vecino no lee nada ajeno');
select pg_temp.entra('d15b0000-0000-4000-8000-000000000092');
select is((select count(*) from public.planned_bills) + (select count(*) from public.bill_settlements), 0::bigint, 'ni quien no lleva la contabilidad');
select pg_temp.entra('d15b0000-0000-4000-8000-000000000091');
select ok((select count(*) from public.planned_bills) > 0, 'la dueña sí');
reset role;

-- Al final: un feriado también cierra el taller ese día y mueve lo de arriba.
insert into public.chile_public_holidays (holiday_date, name, source) values ('2026-12-21', 'Feriado de prueba', 'prueba');
select is((select due_on from public.vat_months_internal('d15b0000-0000-4000-8000-000000000001', '2026-11-01', '2026-11-01', timestamp '2026-12-17 08:00' at time zone 'America/Santiago')),
  date '2026-12-22', 'si ese lunes es feriado, el martes');

select * from finish();
rollback;
