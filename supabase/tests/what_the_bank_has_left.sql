begin;
select no_plan();

-- La ficha de transferir avisa con lo que queda en el banco, y es la misma cifra de «Disponible» (20261231129000).
-- Necesita la forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as $$ select ('ba9c0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.a_las(p_day date, p_time text default '12:00') returns timestamptz language sql immutable as $$
  select (p_day || ' ' || p_time)::timestamp at time zone 'America/Santiago' $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Banco', 'banco@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Sin Cartola', 'banco-sin@example.invalid', 'America/Santiago', true),
  (pg_temp.id(3), 'Taller Transfiere', 'banco-transfiere@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.id(91), 'authenticated', 'authenticated', 'persona-banco@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.id(91);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.id(91), pg_temp.id(3), 'admin', '{}', true);

create function pg_temp.cuenta(p_code text, p_tenant integer) returns uuid language sql as $$
  select id from public.accounts where tenant_id = pg_temp.id(p_tenant) and code = p_code limit 1 $$;
create function pg_temp.asiento(p_tenant integer, p_day date, p_module text, p_debit text, p_credit text, p_amount numeric) returns void language plpgsql as $$
declare v uuid := gen_random_uuid();
begin
  insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, source_module, status, total_debit, total_credit)
  values (v, pg_temp.id(p_tenant), 'BL-' || left(v::text, 8), p_day, 'Prueba', 'adjustment', p_module, 'posted', p_amount, p_amount);
  insert into public.journal_lines (tenant_id, entry_id, account_id, account_code, account_name, description, debit_amount, credit_amount)
  values (pg_temp.id(p_tenant), v, pg_temp.cuenta(p_debit, p_tenant), p_debit, p_debit, 'Prueba', p_amount, 0),
         (pg_temp.id(p_tenant), v, pg_temp.cuenta(p_credit, p_tenant), p_credit, p_credit, 'Prueba', 0, p_amount);
end $$;
create function pg_temp.banco(p_tenant integer) returns uuid language sql as $$
  select account_id from public.payment_methods where tenant_id = pg_temp.id(p_tenant) and code = 'transfer' and account_id is not null order by is_active desc, sort_order limit 1 $$;
create function pg_temp.cartola(p_tenant integer, p_n integer, p_through date, p_read timestamptz, p_balance numeric) returns void language sql as $$
  insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, created_by, created_at)
  values (pg_temp.id(p_n), pg_temp.id(p_tenant), pg_temp.banco(p_tenant), lpad(p_n::text, 64, '0'), pg_temp.id(91), p_read);
  insert into public.bank_statement_rows (tenant_id, import_id, source_row_id, ordinal, direction, description, normalized_description, amount, balance, booking_date,
    source_page, source_line_start, source_line_end, fingerprint)
  values (pg_temp.id(p_tenant), pg_temp.id(p_n), 'f1', 1, 'credit', 'ABONO', 'abono', 1000, p_balance, p_through, 1, 1, 1, lpad(p_n::text, 64, '0'));
$$;

-- 1. La misma cifra que «Disponible», en cada caso -----------------------------------------

-- Cartola hasta el 16 de diciembre. El IVA de noviembre vence el 21, el contador el 20, el arriendo el 16; dos semanas de sueldos
-- guardadas sin pagar, y un seguro que vence el 20 de enero.
set local session_replication_role = replica;
select pg_temp.asiento(t, '2026-12-01', 'prueba', '1110', '6801', 1000000), pg_temp.asiento(t, '2026-11-15', 'sales_invoices', '1130', '2150', 120000),
       pg_temp.asiento(t, '2026-11-15', 'purchase_invoices', '2120', '2101', 20000) from generate_series(1, 2) t;
insert into public.planned_bills (id, tenant_id, label, amount, first_on, every_months, account_id)
select pg_temp.id(30 + t), pg_temp.id(t), 'Contador', 60000, date '2026-12-20', 1, pg_temp.cuenta('6801', t) from generate_series(1, 2) t
union all select pg_temp.id(40 + t), pg_temp.id(t), 'Seguro', 90000, date '2027-01-20', null::integer, pg_temp.cuenta('6801', t) from generate_series(1, 2) t;
insert into public.expenses (id, tenant_id, expense_number, supplier_name, issue_date, posting_status, payment_status, total_amount, subtotal)
select pg_temp.id(t * 100 + m), pg_temp.id(t), 'GTO-BL-' || t || m, 'Arriendo Prueba', pg_temp.a_las(make_date(2026, m, 16)), 'posted', 'paid', 400000, 400000
  from generate_series(1, 2) t cross join generate_series(7, 11) m;
insert into public.payroll_vouchers (id, tenant_id, voucher_number, period_start, period_end, total_amount, status)
select pg_temp.id(t * 10 + 400 + n), pg_temp.id(t), 'NOM-BL-' || n, date '2026-12-14' + 7 * (n - 1), date '2026-12-20' + 7 * (n - 1), case n when 1 then 200000 else 150000 end, 'draft'
  from generate_series(1, 2) t cross join generate_series(1, 2) n;
insert into public.payroll_voucher_lines (id, tenant_id, voucher_id, employee_id, employee_name, worked_hours, hourly_rate, regular_amount, total_amount, payment_method, is_included)
select pg_temp.id(t * 10 + 500 + n), pg_temp.id(t), pg_temp.id(t * 10 + 400 + n), pg_temp.id(50 + t), 'Uno', 50, 4000, voucher.total_amount, voucher.total_amount, 'transfer', true
  from generate_series(1, 2) t cross join generate_series(1, 2) n join public.payroll_vouchers voucher on voucher.id = pg_temp.id(t * 10 + 400 + n);
select pg_temp.cartola(1, 201, '2026-12-16', pg_temp.a_las('2026-12-17'), 1000000);
set local session_replication_role = origin;

-- Cuánto falta, y si «Disponible» resta lo mismo.
create function pg_temp.falta(p_day date default '2026-12-29', p_tenant integer default 1) returns text language sql as $$
  select concat_ws(' ', bank.waiting, case when bank.waiting = ahead.total - ahead.available then 'igual' else 'distinto de ' || (ahead.total - ahead.available) end)
    from (select public.bank_waiting_internal(pg_temp.id(p_tenant), pg_temp.a_las(p_day)) as waiting) bank
    cross join (select (j->>'total')::bigint as total, (j->>'available')::bigint as available
                  from (select public.cash_ahead_internal(pg_temp.id(p_tenant), 6, pg_temp.a_las(p_day)) as j) x) ahead $$;
create function pg_temp.contesta(p_key text, p_amount numeric, p_on date, p_source text, p_at timestamptz default now()) returns void language sql as $$
  insert into public.bill_settlements (tenant_id, bill_key, amount, paid_on, source, settled_by, settled_at) values (pg_temp.id(1), p_key, p_amount, p_on, p_source, pg_temp.id(91), p_at) $$;

select is(pg_temp.falta(), '0 igual', 'sin el ajuste no falta nada');
insert into public.company_settings (tenant_id, key, value) select pg_temp.id(t), 'agent_today_statement_mode', 'on' from generate_series(1, 3) t;
select is(pg_temp.falta(), '760000 igual', 'el arriendo, el contador, el IVA y la semana del 21');
select is(pg_temp.falta('2026-12-31'), '760000 igual', 'a los tres días de vencer, la semana siguiente todavía no');
select is(pg_temp.falta('2027-01-01'), '910000 igual', 'al cuarto sí');
select is(pg_temp.falta('2027-01-25'), '660000 igual', 'cuarenta días sin cartola: siguen faltando los de diciembre, y ya vencieron el contador de enero y el seguro');

savepoint base;
select pg_temp.contesta('planned:' || pg_temp.id(31) || ':2026-12-20', 55000, '2026-12-21', 'bank');
select is(pg_temp.falta(), '755000 igual', 'contestar «ya se pagó, del banco» no lo hace aparecer');
rollback to savepoint base;
select pg_temp.contesta('planned:' || pg_temp.id(31) || ':2026-12-20', 60000, '2026-12-15', 'bank');
select is(pg_temp.falta(), '700000 igual', 'pagado antes de la última cartola, ya está en el saldo');
rollback to savepoint base;
select pg_temp.contesta('planned:' || pg_temp.id(31) || ':2026-12-20', 60000, '2026-12-29', 'none');
select is(pg_temp.falta(), '700000 igual', 'lo que no se debía no falta');
rollback to savepoint base;
select pg_temp.contesta('planned:' || pg_temp.id(41) || ':2027-01-20', 90000, '2026-12-28', 'bank');
select is(pg_temp.falta(), '850000 igual', 'uno que se pagó antes de vencer también falta');
rollback to savepoint base;
select pg_temp.contesta(bill.bill_key, 400000, bill.due_on, 'bank', pg_temp.a_las('2026-12-29', '09:00'))
  from public.bills_ahead_internal(pg_temp.id(1), '2026-12-31', pg_temp.a_las('2026-12-29')) bill where bill.kind = 'monthly' and bill.due_on = '2026-12-16';
select is(pg_temp.falta(), '760000 igual', 'con la fecha que viene puesta, y contestado después de leer la cartola, sigue faltando');
update public.bill_settlements set settled_at = pg_temp.a_las('2026-12-16', '18:00') where tenant_id = pg_temp.id(1);
select is(pg_temp.falta(), '360000 igual', 'contestado antes de leerla, ésa ya lo trae');
rollback to savepoint base;
set local session_replication_role = replica;
select pg_temp.cartola(1, 202, '2026-12-30', pg_temp.a_las('2026-12-31', '08:00'), 800000);
set local session_replication_role = origin;
select is(pg_temp.falta('2026-12-31'), '160000 igual', 'llega la cartola: lo que cubre y no trae se debe, ya no falta que aparezca');
rollback to savepoint base;
select is(pg_temp.falta('2026-12-29', 2), '0 igual', 'quien no carga cartolas no espera nada, ni lo del vecino');

-- 2. La ficha de transferir ----------------------------------------------------------------

-- Medio millón en la cartola de hace veinte días, una venta con tarjeta de ayer y un pago que venció hace diez y no ha aparecido.
set local session_replication_role = replica;
select pg_temp.asiento(3, current_date - 30, 'prueba', '1110', '6801', 500000);
select pg_temp.cartola(3, 203, current_date - 20, now() - interval '19 days', 500000);
insert into public.planned_bills (id, tenant_id, label, amount, first_on, every_months, account_id) values (pg_temp.id(33), pg_temp.id(3), 'Contador', 60000, current_date - 10, null, pg_temp.cuenta('6801', 3));
insert into public.payment_terminal_profiles (id, tenant_id, provider_code, provider_name, terminal_name, clearing_account_id, commission_expense_account_id, settlement_account_id, descriptor_patterns, is_active)
values (pg_temp.id(34), pg_temp.id(3), 'prueba', 'Red Prueba', 'Máquina', pg_temp.cuenta('1130', 3), pg_temp.cuenta('6801', 3), pg_temp.banco(3), array['abono red prueba'], true);
update public.payment_methods set account_id = pg_temp.cuenta('1130', 3) where tenant_id = pg_temp.id(3) and code like 'card%';
insert into public.sales_payments (id, tenant_id, invoice_id, invoice_reference, payment_method_id, idempotency_key, amount, date)
select pg_temp.id(35), pg_temp.id(3), pg_temp.id(36), 'FV-BL-1', method.id, 'tarjeta-bl', 100000, now() - interval '1 day'
  from public.payment_methods method where method.tenant_id = pg_temp.id(3) and method.code like 'card%' order by method.sort_order, method.id limit 1;
insert into public.suppliers (id, tenant_id, name) values (pg_temp.id(37), pg_temp.id(3), 'Mayorista Prueba');
insert into public.supplier_quotes (id, tenant_id, supplier_id, conversation_id, message_id, said_at, quote_ref, net_amount, total_amount, lines)
values (pg_temp.id(38), pg_temp.id(3), pg_temp.id(37), gen_random_uuid(), gen_random_uuid(), now() - interval '1 hour', '77', 453782, 540000, '[]');
set local session_replication_role = origin;
select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id(91), 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', pg_temp.id(91)::text, true);

create function pg_temp.ficha() returns text language sql as $$
  select concat_ws(' ', s->>'total', s#>>'{funds,bank}') from (select public.supplier_transfer_sheet_v1('quote:' || pg_temp.id(38) || ':pay') as s) x $$;
select is(pg_temp.ficha(), '540000 538000', 'la cartola más la tarjeta, menos lo que falta que aparezca: no alcanza por dos mil');
update public.company_settings set value = 'off' where tenant_id = pg_temp.id(3) and key = 'agent_today_statement_mode';
select is(pg_temp.ficha(), '540000 598000', 'con el ajuste apagado sólo se suma la tarjeta');
update public.company_settings set value = 'on' where tenant_id = pg_temp.id(3) and key = 'agent_today_statement_mode';
select is((select ((s#>>'{funds,bank}')::bigint = (j->>'available')::bigint - coalesce((j#>>'{funds,cash}')::bigint, 0))::text
             from (select public.supplier_transfer_sheet_v1('quote:' || pg_temp.id(38) || ':pay') as s, public.cash_ahead_v1(6) as j) x), 'true', 'es «Disponible» sin la caja');

select ok(not exists (select 1 from unnest(array['anon', 'authenticated', 'service_role']) r
                        cross join unnest(array['bank_waiting_internal(uuid, timestamptz)', 'bill_unseen_internal(text, date, text, date, timestamptz, date, timestamptz)',
                                                'bill_by_statement_internal(text, boolean, date, date, date, date)']) f
                       where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')), 'ninguna sesión llama a las piezas de adentro');

select * from finish();
rollback;
