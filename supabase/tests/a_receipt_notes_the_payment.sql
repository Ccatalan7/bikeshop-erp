begin;
select no_plan();

-- El comprobante de una transferencia deja el pago anotado (20261231026000): primero mira si ya está, después qué se debe, y lo anota por el
-- comando de siempre. El mismo comprobante es un solo pago. Todo inventado: nombres, montos y números.
-- Necesita la forma de producción y 20261231126000: scripts/db/test_production_shape.sh.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as $$ select ('a0260000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.hoy() returns date language sql stable as $$ select (now() at time zone 'America/Santiago')::date $$;
-- El lunes de hace p_n semanas.
create function pg_temp.lunes(p_n integer) returns date language sql stable as $$ select (date_trunc('week', now() at time zone 'America/Santiago'))::date - 7 * p_n $$;
create function pg_temp.a_las(p_day date, p_time time default '12:00') returns timestamptz language sql stable as $$ select (p_day + p_time) at time zone 'America/Santiago' $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Comprobante', 'comprobante@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-comprobante@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(90 + n), 'authenticated', 'authenticated', 'comprobante-' || n || '@example.invalid', '', now(), '{"account_type":"erp_staff"}', '{}', now(), now() from generate_series(1, 4) n;
delete from public.user_profiles where user_id in (select pg_temp.id(90 + n) from generate_series(1, 4) n);
create function pg_temp.medio(p_code text) returns public.payment_methods language sql as $$
  select method from public.payment_methods method where method.tenant_id = pg_temp.id(1) and method.code = p_code order by method.id limit 1 $$;
create function pg_temp.cuenta(p_code text) returns public.accounts language sql as $$
  select account from public.accounts account where account.tenant_id = pg_temp.id(1) and account.code = p_code limit 1 $$;
-- Abre de lunes a sábado: la semana cierra el sábado.
insert into public.website_settings (tenant_id, key, value)
select pg_temp.id(1), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text from generate_series(1, 6) d
on conflict (tenant_id, key) do update set value = excluded.value;

set local session_replication_role = replica;
insert into public.accounts (id, tenant_id, code, name, type, category)
select pg_temp.id(70 + n), pg_temp.id(1), '61010' || n, 'Sueldo ' || n, 'expense', 'operatingExpense' from generate_series(1, 2) n
union all select pg_temp.id(75), pg_temp.id(1), '680199', 'Arriendo del local', 'expense', 'operatingExpense'
union all select pg_temp.id(76), pg_temp.id(1), '680198', 'Aseo del local', 'expense', 'operatingExpense';
insert into public.expense_categories (id, tenant_id, name, default_account_id) values (pg_temp.id(77), pg_temp.id(1), 'Local', pg_temp.id(75));
insert into public.employees (id, tenant_id, employee_number, first_name, last_name, job_title, hourly_rate, status, salary_account_id, preferred_payment_method_id)
select pg_temp.id(10 + n), pg_temp.id(1), 'C-' || n, (array['Zenón', 'Bruno'])[n], (array['Largo', 'Soto'])[n], 'Mecánico', 4000, 'active', pg_temp.id(70 + n),
       case n when 2 then (pg_temp.medio('cash')).id else (pg_temp.medio('transfer')).id end from generate_series(1, 2) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.id(91), pg_temp.id(1), 'accountant', '{"access_accounting":true}', true, null),
  (pg_temp.id(92), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(11)),
  (pg_temp.id(93), pg_temp.id(2), 'accountant', '{"access_accounting":true}', true, null),
  (pg_temp.id(94), pg_temp.id(1), 'manager', '{}', true, null);
-- Tres semanas guardadas y sin pagar, las tres iguales. La tercera es la que corre: todavía no termina.
insert into public.payroll_vouchers (id, tenant_id, voucher_number, period_start, period_end, period_label, total_hours, total_amount, employee_count, status, reconciliation_version)
select pg_temp.id(100 * s), pg_temp.id(1), 'COM-' || s, pg_temp.lunes(3 - s), pg_temp.lunes(3 - s) + 6, 'Semana ' || s, 60, 188000, 2, 'draft', 1 from generate_series(1, 3) s;
insert into public.payroll_voucher_lines (id, tenant_id, voucher_id, employee_id, employee_name, worked_hours, hourly_rate, regular_amount, total_amount, payment_method,
    payment_method_id, payment_account_id, salary_account_id, is_included)
select pg_temp.id(100 * s + n), pg_temp.id(1), pg_temp.id(100 * s), pg_temp.id(10 + n), (array['Zenón Largo', 'Bruno Soto'])[n], 20, 4000, (array[126700, 61300])[n], (array[126700, 61300])[n],
       case n when 2 then 'cash' else 'transfer' end, case n when 1 then (pg_temp.medio('transfer')).id else (pg_temp.medio('cash')).id end,
       case n when 1 then (pg_temp.medio('transfer')).account_id else (pg_temp.medio('cash')).account_id end, pg_temp.id(70 + n), true
  from generate_series(1, 3) s cross join generate_series(1, 2) n;
-- El arriendo, cinco meses seguidos por el mismo monto; el último, hace un mes.
insert into public.expenses (id, tenant_id, expense_number, category_id, supplier_name, document_type, issue_date, paid_at, posting_status, payment_status, total_amount, subtotal, notes,
    payment_method_id, payment_account_id)
select pg_temp.id(500 + m), pg_temp.id(1), 'GTO-C-' || m, pg_temp.id(77), 'Claudia Rivas', 'receipt', at.day, at.day, 'posted', 'paid', 420000, 420000, 'Arriendo',
       (pg_temp.medio('transfer')).id, (pg_temp.medio('transfer')).account_id
  from generate_series(1, 5) m
  cross join lateral (select pg_temp.a_las((date_trunc('month', pg_temp.hoy()::timestamp) - make_interval(months => m))::date + 4) as day) at;
insert into public.expense_lines (tenant_id, expense_id, line_index, account_id, account_code, account_name, description, quantity, unit_price, subtotal, tax_rate, tax_amount, total)
select pg_temp.id(1), pg_temp.id(500 + m), 0, pg_temp.id(75), '680199', 'Arriendo del local', 'Arriendo', 1, 420000, 420000, 0, 0, 420000 from generate_series(1, 5) m;
-- Quien hace el aseo: siempre a la misma cuenta, con montos distintos.
insert into public.expenses (id, tenant_id, expense_number, supplier_name, document_type, issue_date, paid_at, posting_status, payment_status, total_amount, subtotal, payment_method_id, payment_account_id)
select pg_temp.id(520 + n), pg_temp.id(1), 'GTO-A-' || n, 'Ana Lagos', 'other', now() - make_interval(days => 20 * n), now() - make_interval(days => 20 * n), 'posted', 'paid', 10000 * n, 10000 * n,
       (pg_temp.medio('transfer')).id, (pg_temp.medio('transfer')).account_id from generate_series(1, 3) n;
insert into public.expense_lines (tenant_id, expense_id, line_index, account_id, account_code, account_name, description, quantity, unit_price, subtotal, tax_rate, tax_amount, total)
select pg_temp.id(1), pg_temp.id(520 + n), 0, pg_temp.id(76), '680198', 'Aseo del local', 'Aseo', 1, 10000 * n, 10000 * n, 0, 0, 10000 * n from generate_series(1, 3) n;
set local session_replication_role = origin;
insert into public.suppliers (id, tenant_id, name, legal_name, rut, is_active) values
  (pg_temp.id(31), pg_temp.id(1), 'Rodados del Sur', 'Importadora Rodados SpA', '76.000.111-1', true),
  (pg_temp.id(32), pg_temp.id(1), 'Repuestos Norte', null, '76.000.222-2', true);
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, net_amount, tax_amount, total_amount, lines_state)
values (pg_temp.id(41), pg_temp.id(1), pg_temp.id(31), 'mail', '48213', pg_temp.a_las(pg_temp.lunes(0) - 3), 138571, 26329, 164900, 'ok');

create function pg_temp.soy(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_n = 0 then '{}' else jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(90 + p_n))::text end, true),
         set_config('request.jwt.claim.sub', case when p_n = 0 then '' else pg_temp.id(90 + p_n)::text end, true) $$;
create function pg_temp.mira(p_payee text, p_amount numeric, p_on date default null, p_reference text default null, p_who integer default 1) returns jsonb language plpgsql as $$
declare v jsonb; begin
  perform pg_temp.soy(p_who); v := public.transfer_receipt_sheet_v1(p_amount, coalesce(p_on, pg_temp.hoy()), p_payee, p_reference); perform pg_temp.soy(0); return v; end $$;
create function pg_temp.anota(p_key text, p_payee text, p_amount numeric, p_pays jsonb, p_reference text default null, p_on date default null, p_who integer default 1) returns jsonb language plpgsql as $$
declare v jsonb; begin
  perform pg_temp.soy(p_who);
  v := public.transfer_receipt_note_v1('prueba-' || p_key, jsonb_strip_nulls(jsonb_build_object('amount', p_amount, 'on', coalesce(p_on, pg_temp.hoy()), 'time', '10:32', 'payee', p_payee,
         'reference', p_reference)), p_pays);
  perform pg_temp.soy(0); return v; end $$;
create function pg_temp.deshace(p_receipt jsonb, p_who integer default 1) returns jsonb language plpgsql as $$
declare v jsonb; begin perform pg_temp.soy(p_who); v := public.transfer_receipt_undo_v1((p_receipt->>'id')::uuid); perform pg_temp.soy(0); return v; end $$;
-- Lo que paga una semana: la persona como la mostró la ficha.
create function pg_temp.sueldo(p_week integer, p_person integer) returns jsonb language sql as $$
  select jsonb_build_object('kind', 'wages', 'voucher', voucher.id, 'version', voucher.reconciliation_version, 'line', pg_temp.id(100 * p_week + p_person))
    from public.payroll_vouchers voucher where voucher.id = pg_temp.id(100 * p_week) $$;
create function pg_temp.dice(p jsonb) returns text language sql as $$
  select concat_ws(' ', p->>'kind', p->>'amount', p#>>'{party,name}', case when p ? 'replayed' then 'repetido' end, case when p ? 'already' then 'ya estaba' end, case when p ? 'undone' then 'deshecho' end) $$;
create function pg_temp.libro() returns text language sql as $$
  select concat_ws(' ', 'banco', coalesce(sum(case when line.account_id = (pg_temp.medio('transfer')).account_id then line.debit_amount - line.credit_amount else 0 end), 0)::bigint,
      'caja', coalesce(sum(case when line.account_id = (pg_temp.medio('cash')).account_id then line.debit_amount - line.credit_amount else 0 end), 0)::bigint,
      'anticipos', coalesce(sum(case when line.account_id = (pg_temp.cuenta('1135')).id then line.debit_amount - line.credit_amount else 0 end), 0)::bigint,
      'a proveedores', coalesce(sum(case when line.account_id = (pg_temp.cuenta('1136')).id then line.debit_amount - line.credit_amount else 0 end), 0)::bigint,
      'arriendo', coalesce(sum(case when line.account_id = pg_temp.id(75) then line.debit_amount - line.credit_amount else 0 end), 0)::bigint,
      'cuadra', coalesce(sum(line.debit_amount) = sum(line.credit_amount), true))
    from public.journal_lines line join public.journal_entries entry on entry.id = line.entry_id where line.tenant_id = pg_temp.id(1) and entry.status = 'posted' $$;
create function pg_temp.semanas(p jsonb, p_name text) returns text language sql as $$
  select string_agg(concat_ws(' ', (week->>'from')::date - pg_temp.lunes(0), week->>'to_pay', week->>'advanced'), ' / ' order by n)
    from jsonb_array_elements(p->'weeks') with ordinality x(week, n) where week->>'name' = p_name $$;

-- 1. Apagado no existe --------------------------------------------------------------------------------------------------------------------------------

select pg_temp.soy(1);
select is(public.transfer_receipt_open_v1(), '{"on": false}'::jsonb, 'sin el ajuste no está para nadie');
select throws_ok($$select pg_temp.mira('Zenón Largo', 126700)$$, '55000', 'transfer_receipt_off', 'ni mira');
select throws_ok($$select pg_temp.anota('apagado', 'Zenón Largo', 126700, pg_temp.sueldo(1, 1))$$, '55000', 'transfer_receipt_off', 'ni anota');
-- La app de prueba de quien administra lo ve sin prenderlo (20261231210000); otra cuenta, no.
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.id(95), 'authenticated', 'authenticated', 'comprobante-5@example.invalid', '', now(), '{"account_type":"erp_staff"}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.id(95);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.id(95), pg_temp.id(1), 'admin', '{}', true);
select set_config('request.headers', '{"x-vinabike-trying":"on"}', true);
select is(public.transfer_receipt_open_v1(), '{"on": false}'::jsonb, 'la app de prueba de quien no administra, tampoco');
select pg_temp.soy(5);
select is(public.transfer_receipt_open_v1()->>'on', 'true', 'la de quien administra, sí');
select set_config('request.headers', '', true);
select is(public.transfer_receipt_open_v1(), '{"on": false}'::jsonb, 'y sin ese encabezado sigue apagado');
select pg_temp.soy(0);
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'transfer_receipt_mode', pg_temp.id(91)::text);
create function pg_temp.puede(p_who integer) returns text language plpgsql as $$
declare v text; begin perform pg_temp.soy(p_who); v := public.transfer_receipt_open_v1()->>'on'; perform pg_temp.soy(0); return v; end $$;
select is(concat_ws(' ', pg_temp.puede(1), pg_temp.puede(4)), 'true false', 'con el id de una persona lo prueba sólo ella');
update public.company_settings set value = 'on' where tenant_id = pg_temp.id(1) and key = 'transfer_receipt_mode';
select is(concat_ws(' ', pg_temp.puede(1), pg_temp.puede(4)), 'true true', 'con «on», quien lleve la contabilidad');
select pg_temp.soy(1);
select is(public.transfer_receipt_open_v1(), jsonb_build_object('on', true, 'shop', pg_temp.id(1), 'endings', '[]'::jsonb), 'prendido, quien lleva la contabilidad puede');
select pg_temp.soy(2);
select is(public.transfer_receipt_open_v1(), '{"on": false}'::jsonb, 'un mecánico no lo ve');
select throws_ok($$select pg_temp.mira('Zenón Largo', 126700, p_who => 2)$$, '42501', 'transfer_receipt_forbidden', 'ni lee los sueldos por ahí');
select throws_ok($$select pg_temp.anota('mecanico', 'Zenón Largo', 126700, pg_temp.sueldo(1, 1), p_who => 2)$$, '42501', 'transfer_receipt_forbidden', 'ni anota');
select throws_ok($$select pg_temp.mira('Zenón Largo', 126700, p_who => 3)$$, '55000', 'transfer_receipt_off', 'el taller vecino tiene su propio ajuste');
select pg_temp.soy(0);

-- 2. Qué puede ser ------------------------------------------------------------------------------------------------------------------------------------------

create temp table ficha as select pg_temp.mira('Zenon Largo Pino', 126700, pg_temp.lunes(0)) as f;
select is((select pg_temp.semanas(f, 'Zenón Largo') from ficha), '-7 126700 / -14 126700', 'sus dos semanas terminadas, la más cercana primero; la que corre todavía no se paga');
select is((select concat_ws(' ', supply->>'ref', supply->>'total', party->>'name', party->>'sells') from ficha, jsonb_array_elements(f->'supplies') supply, jsonb_array_elements(f->'parties') party
            where party->>'id' = supply->>'supplier'), '48213 164900 Rodados del Sur true', 'lo que espera un proveedor');
select is((select concat_ws(' ', bill->>'label', bill->>'amount', bill->>'payee', bill->>'last_amount') from ficha, jsonb_array_elements(f->'bills') bill order by bill->>'due_on' limit 1),
  'Arriendo del local 420000 Claudia Rivas 420000', 'y la cuenta del mes, con a quién se le paga');
select is((select party->'names' from ficha, jsonb_array_elements(f->'parties') party where party->>'name' = 'Rodados del Sur'), '["Importadora Rodados SpA", "Rodados del Sur"]'::jsonb,
  'cada uno con todos sus nombres');
select is((select party#>>'{account,name}' from jsonb_array_elements(pg_temp.mira('ANA LAGOS PEREZ', 15000)->'parties') party where party->>'name' = 'Ana Lagos'), 'Aseo del local',
  'a quien siempre va a la misma cuenta se le conoce');
select is((select count(*)::integer from ficha, jsonb_array_elements(f->'parties') party where party ? 'account'), 0, 'y no se busca para quien no se parece');
select is((select concat_ws(' ', f#>>'{accounts,0,name}', f#>>'{accounts,0,uses}', f->'accounts' @> '[{"name": "Sueldo 1"}]') from ficha), 'Arriendo del local 5 f', 'en qué se va la plata, lo más usado primero y sin los sueldos');
select is((select f::text !~ '\d{1,2}\.\d{3}\.\d{3}-[\dkK]' from ficha), true, 'sin un solo RUT');
select throws_ok($$select pg_temp.mira('Zenón Largo', 126700, pg_temp.hoy() + 1)$$, '22023', 'transfer_receipt_invalid', 'una transferencia de mañana no existe');

-- 3. Un sueldo ------------------------------------------------------------------------------------------------------------------------------------------------

select is(pg_temp.libro(), 'banco 0 caja 0 anticipos 0 a proveedores 0 arriendo 0 cuadra t', 'el libro parte vacío');
create temp table uno as select pg_temp.anota('sueldo-1', 'Zenon Largo Pino', 126700, pg_temp.sueldo(2, 1), 'TRX-0001', pg_temp.lunes(0)) as r;
select is((select pg_temp.dice(r) from uno), 'wages 126700 Zenón Largo', 'queda anotado a esa persona');
select is((select concat_ws(' ', (r#>>'{detail,from}')::date - pg_temp.lunes(0), r->>'time', r#>>'{send,user}' = pg_temp.id(92)::text) from uno), '-7 10:32 t', 'con su semana, su hora y por dónde mandárselo');
select is(pg_temp.libro(), 'banco -126700 caja 0 anticipos 0 a proveedores 0 arriendo 0 cuadra t', 'salió del banco y cuadra');
select is((select concat_ws(' ', status, (select string_agg(person.to_pay::bigint::text, ' ' order by person.name) from public.wages_people_internal(pg_temp.id(1), voucher.id) person))
             from public.payroll_vouchers voucher where id = pg_temp.id(200)), 'partial 61300 0', 'a Bruno se le sigue debiendo la suya');
select is((select concat_ws(' ', (payment.payment_date at time zone 'America/Santiago')::date - pg_temp.lunes(0), payment.amount::bigint, method.code, payment.reference)
             from uno join public.expense_payments payment on payment.id = (r#>>'{target,id}')::uuid join public.payment_methods method on method.id = payment.payment_method_id),
  '0 126700 transfer TRX-0001', 'el pago lleva el día y el número de la transferencia');
select is(pg_temp.dice(pg_temp.anota('sueldo-1', 'Zenon Largo Pino', 126700, pg_temp.sueldo(2, 1), 'TRX-0001', pg_temp.lunes(0))), 'wages 126700 Zenón Largo repetido', 'el mismo toque dos veces es uno');
select is(pg_temp.dice(pg_temp.anota('sueldo-1b', 'Zenon Largo Pino', 126700, pg_temp.sueldo(1, 1), 'TRX-0001', pg_temp.lunes(0), p_who => 4)), 'wages 126700 Zenón Largo ya estaba',
  'el mismo comprobante desde otro aparato, y por otra semana, recibe el que ya está');
select is(pg_temp.mira('Zenon Largo Pino', 126700, pg_temp.lunes(0), 'TRX-0001') #>> '{noted,id}', (select r->>'id' from uno), 'y al mirarlo sale anotado');
select is(pg_temp.libro(), 'banco -126700 caja 0 anticipos 0 a proveedores 0 arriendo 0 cuadra t', 'la plata salió una vez');
select throws_ok($$select pg_temp.anota('sueldo-1', 'Zenon Largo Pino', 100000, pg_temp.sueldo(2, 1), 'TRX-0001', pg_temp.lunes(0))$$, '23505', 'transfer_receipt_key_reused', 'una clave usada no cambia de monto');
select throws_ok($$select pg_temp.anota('sueldo-x', 'Zenon Largo Pino', 126600, pg_temp.sueldo(1, 1), 'TRX-0009')$$, '55000', 'wages_changed', 'por otro monto no paga la semana');
select throws_ok($$select pg_temp.anota('sueldo-y', 'Zenon Largo Pino', 126700, pg_temp.sueldo(3, 1), 'TRX-0009', pg_temp.lunes(0))$$, '22023', 'wages_day_invalid', 'ni una semana que no había terminado');
select is((select count(*)::integer from public.transfer_receipts where tenant_id = pg_temp.id(1)), 1, 'lo que falló no deja nada');

-- Una transferencia real igual, con otro número: es la otra semana.
select is((select string_agg(concat_ws(' ', paid->>'what', paid->>'proof'), ', ') from jsonb_array_elements(pg_temp.mira('Zenon Largo Pino', 126700, pg_temp.lunes(0), 'TRX-0002')->'registered') paid), 'wages other',
  'el pago que ya tiene otro comprobante se reconoce como otra transferencia');
select is((select string_agg(concat_ws(' ', paid->>'what', paid->>'proof'), ', ') from jsonb_array_elements(pg_temp.mira('Zenon Largo Pino', 126700, pg_temp.lunes(0))->'registered') paid), 'wages same',
  'sin número no se sabe: puede ser el mismo');
select is(pg_temp.dice(pg_temp.anota('sueldo-2', 'Zenon Largo Pino', 126700, pg_temp.sueldo(1, 1), 'TRX-0002', pg_temp.lunes(0))), 'wages 126700 Zenón Largo', 'y se anota');

-- 4. El banco conoce ese nombre --------------------------------------------------------------------------------------------------------------------------------

create function pg_temp.en_el_banco(p_target text) returns jsonb language sql as $$
  select candidate->'counterparty_names' from jsonb_array_elements(public.bank_candidates_internal(pg_temp.id(1), pg_temp.id(91), (pg_temp.medio('transfer')).account_id,
      pg_temp.lunes(1), pg_temp.hoy())->'candidates') candidate where candidate->>'target_id' = p_target $$;
select is((select pg_temp.en_el_banco(r#>>'{target,id}') from uno), '["Zenon Largo Pino", "Zenón Largo"]'::jsonb, 'la cartola lo busca también con el nombre que imprime');

-- 5. Deshacer ---------------------------------------------------------------------------------------------------------------------------------------------------

select is((select pg_temp.dice(pg_temp.deshace(r)) from uno), 'wages 126700 Zenón Largo deshecho', 'se deshace');
select is(pg_temp.libro(), 'banco -126700 caja 0 anticipos 0 a proveedores 0 arriendo 0 cuadra t', 'vuelve lo suyo y queda el otro');
select is((select count(*)::integer from public.transfer_receipts where tenant_id = pg_temp.id(1) and undone_at is not null and undone_by = pg_temp.id(91)), 1, 'con quién lo deshizo');
select is(pg_temp.mira('Zenon Largo Pino', 126700, pg_temp.lunes(0), 'TRX-0001') ? 'noted', false, 'y el comprobante queda libre');
create temp table otra as select pg_temp.anota('sueldo-3', 'Zenon Largo Pino', 126700, pg_temp.sueldo(2, 1), 'TRX-0001', pg_temp.lunes(0)) as r;
select is((select pg_temp.dice(r) from otra), 'wages 126700 Zenón Largo', 'el mismo comprobante se anota de nuevo');
-- La cartola lo mostró.
set local session_replication_role = replica;
insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, source_metadata, created_by)
values (pg_temp.id(50), pg_temp.id(1), (pg_temp.medio('transfer')).account_id, repeat('c', 64), '{"account_ending": "4321"}', pg_temp.id(91));
insert into public.bank_statement_rows (id, tenant_id, import_id, source_row_id, ordinal, direction, description, normalized_description, amount, balance, booking_date,
  source_page, source_line_start, source_line_end, fingerprint)
values (pg_temp.id(51), pg_temp.id(1), pg_temp.id(50), 'f1', 1, 'debit', 'TRASPASO A: Zenon Largo Pino', 'traspaso a zenon largo pino', 126700, 0, pg_temp.lunes(0), 1, 1, 1, repeat('c', 64));
insert into public.bank_reconciliation_allocations (id, tenant_id, import_id, row_id, target_kind, target_id, bank_amount, target_amount, match_kind, confidence, created_by)
select pg_temp.id(52), pg_temp.id(1), pg_temp.id(50), pg_temp.id(51), 'expense_payment', (r#>>'{target,id}')::uuid, 126700, 126700, 'direct', 'high', pg_temp.id(91) from otra;
set local session_replication_role = origin;
select is(pg_temp.mira('Zenon Largo Pino', 126700, pg_temp.lunes(0), 'TRX-0001') #>> '{noted,bank_on}', pg_temp.lunes(0)::text, 'dice que ya salió en la cartola');
select throws_ok($$select pg_temp.deshace(r) from otra$$, '55000', 'transfer_receipt_in_bank', 'y entonces no se deshace');
select is((select paid->>'seen' from jsonb_array_elements(pg_temp.mira('Zenon Largo Pino', 126700, pg_temp.lunes(0), 'TRX-0003')->'registered') paid, otra where paid->>'id' = r#>>'{target,id}'), pg_temp.lunes(0)::text,
  'un pago que la cartola ya mostró dice qué día');
select pg_temp.soy(1);
select is(public.transfer_receipt_open_v1()->'endings', '["4321"]'::jsonb, 'con la cartola se sabe cómo termina la cuenta del taller');
select pg_temp.soy(0);

-- 6. A quien se le paga en efectivo también se le puede transferir ----------------------------------------------------------------------------------------------

select is(pg_temp.dice(pg_temp.anota('bruno', 'Bruno Soto Leiva', 61300, pg_temp.sueldo(1, 2), 'TRX-0010', pg_temp.lunes(0))), 'wages 61300 Bruno Soto', 'el comprobante manda sobre la ficha');
select is(pg_temp.libro(), 'banco -314700 caja 0 anticipos 0 a proveedores 0 arriendo 0 cuadra t', 'sale del banco y no de la caja');

-- 7. Un pago que alguien ya escribió ------------------------------------------------------------------------------------------------------------------------------

select pg_temp.soy(1);
select public.wages_paid_v1('a-mano-1', pg_temp.id(200), (select reconciliation_version from public.payroll_vouchers where id = pg_temp.id(200)),
         jsonb_build_array(jsonb_build_object('line', pg_temp.id(202), 'amount', 61300, 'on', pg_temp.lunes(0), 'how', 'transfer')));
select pg_temp.soy(0);
create temp table escrito as select paid from jsonb_array_elements(pg_temp.mira('Bruno Soto Leiva', 61300, pg_temp.lunes(0), 'TRX-0011')->'registered') paid where not paid ? 'proof';
select is((select concat_ws(' ', count(*), min(paid->>'what'), min((paid->>'from')::date - pg_temp.lunes(0))) from escrito), '1 wages -7', 'sale antes que las deudas, con su semana');
create temp table atado as select pg_temp.anota('atado', 'Bruno Soto Leiva', 61300, jsonb_build_object('kind', 'linked', 'target_kind', paid->>'kind', 'target_id', paid->>'id'), 'TRX-0011', pg_temp.lunes(0)) as r from escrito;
select is((select concat_ws(' ', pg_temp.dice(r), (r#>>'{detail,from}')::date - pg_temp.lunes(0)) from atado), 'linked 61300 Bruno Soto -7', 'se le guarda su comprobante');
select is(pg_temp.libro(), 'banco -376000 caja 0 anticipos 0 a proveedores 0 arriendo 0 cuadra t', 'sin pagar de nuevo');
select is((select pg_temp.dice(pg_temp.deshace(r)) from atado), 'linked 61300 Bruno Soto deshecho', 'se suelta');
select is(pg_temp.libro(), 'banco -376000 caja 0 anticipos 0 a proveedores 0 arriendo 0 cuadra t', 'y el pago de esa persona queda: no lo anotó el comprobante');

-- 8. Un anticipo ----------------------------------------------------------------------------------------------------------------------------------------------------

create temp table anticipo as select pg_temp.anota('anticipo', 'Bruno Soto Leiva', 25000, jsonb_build_object('kind', 'advance', 'employee', pg_temp.id(12)), 'TRX-0020') as r;
select is((select pg_temp.dice(r) from anticipo), 'advance 25000 Bruno Soto', 'queda como anticipo');
select is(pg_temp.libro(), 'banco -401000 caja 0 anticipos 25000 a proveedores 0 arriendo 0 cuadra t', 'sale del banco a Anticipos al Personal');
select is((select pg_temp.en_el_banco(r#>>'{target,id}') from anticipo), '["Bruno Soto", "Bruno Soto Leiva"]'::jsonb, 'y la cartola lo conoce');
select throws_ok($$select pg_temp.anota('anticipo-2', 'Bruno Soto Leiva', 25000, jsonb_build_object('kind', 'advance', 'employee', pg_temp.id(12)), 'TRX-0021')$$, '55000', 'transfer_receipt_changed',
  'uno igual el mismo día se pregunta');
select is((select pg_temp.dice(pg_temp.deshace(r)) from anticipo), 'advance 25000 Bruno Soto deshecho', 'se deshace');
select is(concat_ws(' · ', pg_temp.libro(), (select status from public.employee_advances where tenant_id = pg_temp.id(1))), 'banco -376000 caja 0 anticipos 0 a proveedores 0 arriendo 0 cuadra t · voided', 'con su reverso, y ya no se descuenta');

-- 9. Un proveedor ---------------------------------------------------------------------------------------------------------------------------------------------------

create temp table pedido as select pg_temp.anota('pedido', 'IMPORTADORA RODADOS SPA', 164900, jsonb_build_object('kind', 'supplier', 'key', 'order:' || pg_temp.id(41)), 'TRX-0030') as r;
select is((select concat_ws(' ', pg_temp.dice(r), r#>>'{detail,ref}') from pedido), 'supplier 164900 Rodados del Sur 48213', 'queda con su pedido');
select is(pg_temp.libro(), 'banco -540900 caja 0 anticipos 0 a proveedores 164900 arriendo 0 cuadra t', 'como plata adelantada, hasta que llegue la compra');
select is((select count(*)::integer from jsonb_array_elements(pg_temp.mira('IMPORTADORA RODADOS SPA', 164900)->'supplies')), 0, 'y ya no se debe');
select is((select pg_temp.dice(pg_temp.deshace(r)) from pedido), 'supplier 164900 Rodados del Sur deshecho', 'se deshace con lo suyo');
select is((select supply->>'key' from jsonb_array_elements(pg_temp.mira('IMPORTADORA RODADOS SPA', 164900)->'supplies') supply), 'order:' || pg_temp.id(41), 'y vuelve a esperar');
-- Alguien la anotó por el chat: el comprobante se le agrega, y deshacerlo no la toca.
select pg_temp.soy(1);
select public.supplier_transfer_note_v1('por-el-chat-1', 'order:' || pg_temp.id(41), 164900, pg_temp.hoy(), 'bank');
select pg_temp.soy(0);
create temp table chat as select pg_temp.anota('pedido-2', 'IMPORTADORA RODADOS SPA', 164900, jsonb_build_object('kind', 'supplier', 'key', 'order:' || pg_temp.id(41)), 'TRX-0030') as r;
select is((select pg_temp.dice(r) from chat), 'linked 164900 Rodados del Sur', 'la que ya estaba recibe el comprobante');
select is((select pg_temp.dice(pg_temp.deshace(r)) from chat), 'linked 164900 Rodados del Sur deshecho', 'se suelta');
select is(pg_temp.libro(), 'banco -540900 caja 0 anticipos 0 a proveedores 164900 arriendo 0 cuadra t', 'y la transferencia sigue anotada una vez');

-- 10. La cuenta del mes ------------------------------------------------------------------------------------------------------------------------------------------------

create function pg_temp.arriendo() returns text language sql as $$
  select bill->>'key' from jsonb_array_elements(pg_temp.mira('CLAUDIA RIVAS MORA', 420000)->'bills') bill where bill->>'label' = 'Arriendo del local' order by bill->>'due_on' limit 1 $$;
create temp table debe as select pg_temp.arriendo() as bill;
-- Dijeron que salió del banco: espera la cartola y sigue sin su gasto.
select pg_temp.soy(1);
select public.settle_bill_v1((select bill from debe), 420000, pg_temp.hoy(), 'bank');
select pg_temp.soy(0);
select is(pg_temp.arriendo(), (select bill from debe), 'la que espera la cartola también la puede pagar un comprobante');
create temp table arriendo as select pg_temp.anota('arriendo', 'CLAUDIA RIVAS MORA', 420000, jsonb_build_object('kind', 'bill', 'key', (select bill from debe)), 'TRX-0040') as r;
select is((select concat_ws(' ', pg_temp.dice(r), r#>>'{detail,label}') from arriendo), 'bill 420000 Claudia Rivas Arriendo del local', 'queda como el del mes pasado');
select is(pg_temp.libro(), 'banco -960900 caja 0 anticipos 0 a proveedores 164900 arriendo 420000 cuadra t', 'el gasto entero, sin IVA inventado');
select is((select concat_ws(' ', expense.category_id = pg_temp.id(77), expense.document_type, expense.reference, expense.payment_status, expense.supplier_name) from arriendo join public.expenses expense on expense.id = (r->>'source')::uuid),
  't receipt TRX-0040 paid Claudia Rivas', 'con su categoría, su número y a quién');
select isnt(pg_temp.arriendo(), (select bill from debe), 'el de este mes ya no se debe');
select is((select count(*)::integer from public.bills_ahead_all_internal(pg_temp.id(1), pg_temp.hoy() + 40, now()) bill, debe where bill.bill_key = debe.bill), 0, 'ni espera la cartola');
select throws_ok($$select pg_temp.anota('arriendo-2', 'CLAUDIA RIVAS MORA', 420000, jsonb_build_object('kind', 'bill', 'key', (select bill from debe)), 'TRX-0041')$$, '55000', 'transfer_receipt_changed', 'otra vez el mismo mes, no');
select is((select pg_temp.dice(pg_temp.deshace(r)) from arriendo), 'bill 420000 Claudia Rivas deshecho', 'se deshace');
select is(concat_ws(' · ', pg_temp.libro(), pg_temp.arriendo() = (select bill from debe)), 'banco -540900 caja 0 anticipos 0 a proveedores 164900 arriendo 0 cuadra t · t', 'y se vuelve a deber, esperando la cartola como antes');

-- 11. Otro gasto -------------------------------------------------------------------------------------------------------------------------------------------------------

create temp table aseo as select pg_temp.anota('aseo', 'ANA LAGOS PEREZ', 15000, '{"kind": "expense", "name": "Ana Lagos"}', 'TRX-0050') as r;
select is((select concat_ws(' ', pg_temp.dice(r), r#>>'{detail,label}') from aseo), 'expense 15000 Ana Lagos Aseo del local', 'a quien siempre va a la misma cuenta, de un toque');
select throws_ok($$select pg_temp.anota('perno', 'FERRETERIA EL PERNO', 23990, '{"kind": "expense"}', 'TRX-0051')$$, '23514', 'transfer_receipt_account_missing', 'a quien no se conoce le falta la categoría');
select throws_ok($$select pg_temp.anota('aseo-2', 'ANA LAGOS PEREZ', 15000, '{"kind": "expense", "name": "Ana Lagos"}', 'TRX-0052')$$, '55000', 'transfer_receipt_changed', 'uno igual el mismo día se pregunta');
select is((select party->>'name' from (select pg_temp.mira('ANA LAGOS PEREZ', 9000)->'known' as party) x), 'Ana Lagos', 'y ese nombre del banco ya se sabe de quién es');
-- El que se completó en el formulario de Gastos, con su categoría: se le ata el comprobante.
create temp table formulario as
select (public.post_paid_expense_internal(pg_temp.medio('transfer'), pg_temp.id(91), pg_temp.cuenta('6801'), null, null, 'Ferretería El Perno', null, 'other', null, null, now(), 23990, 0, 'Pernos')).id;
select is(pg_temp.dice(pg_temp.anota('perno-2', 'FERRETERIA EL PERNO', 23990, jsonb_build_object('kind', 'linked', 'target_kind', 'expense', 'target_id', (select id from formulario)), 'TRX-0051')),
  'linked 23990 Ferretería El Perno', 'el que se completó a mano recibe el suyo');
select throws_ok($$select pg_temp.anota('perno-3', 'FERRETERIA EL PERNO', 23990, jsonb_build_object('kind', 'linked', 'target_kind', 'expense', 'target_id', (select id from formulario)), 'TRX-0053')$$,
  '55000', 'transfer_receipt_changed', 'un pago lleva un solo comprobante');
select throws_ok($$select pg_temp.anota('vecino', 'FERRETERIA EL PERNO', 23990, jsonb_build_object('kind', 'linked', 'target_kind', 'expense', 'target_id', gen_random_uuid()), 'TRX-0054')$$,
  '55000', 'transfer_receipt_changed', 'ni se ata a algo que no es de este taller');

-- 12. Lo borraron en otra pantalla ----------------------------------------------------------------------------------------------------------------------------------------

select pg_temp.soy(1);
select public.remove_expense_v1((select (r->>'source')::uuid from aseo), 'borrado-en-gastos');
select pg_temp.soy(0);
select is(pg_temp.mira('ANA LAGOS PEREZ', 15000, p_reference => 'TRX-0050') ? 'noted', false, 'un pago que ya no está no cuenta como anotado');
select is(pg_temp.dice(pg_temp.anota('aseo-3', 'ANA LAGOS PEREZ', 15000, '{"kind": "expense", "name": "Ana Lagos"}', 'TRX-0050')), 'expense 15000 Ana Lagos', 'y su comprobante se puede volver a usar');

-- 13. Una compra ya ingresada ------------------------------------------------------------------------------------------------------------------------------------------------

insert into public.products (id, tenant_id, name, sku, supplier_code, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock, is_set, is_active, supplier_id, inventory_qty, stock_quantity)
values (pg_temp.id(65), pg_temp.id(1), 'Cámara de prueba', 'C-65', 'C65', 5000, 1000, 19, 'product', 'inventory', false, true, false, true, pg_temp.id(32), 0, 0);
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_invoice_number, source_document_kind, supplier_id, supplier_name, date, status, items, subtotal, net_amount, tax, iva_amount, total, balance, tax_treatment, prepayment_model)
select pg_temp.id(60 + n), pg_temp.id(1), 'F-77' || n, 'F-77' || n, 'tax_invoice', pg_temp.id(32), 'Repuestos Norte', now(), 'draft',
       jsonb_build_array(jsonb_build_object('line_id', gen_random_uuid(), 'product_id', pg_temp.id(65), 'product_name', 'Cámara de prueba', 'purchase_treatment', 'inventory', 'quantity', 1,
                                            'unit_cost', 50000, 'discount', 0, 'iva_rate', 0.19)), 50000, 50000, 9500, 9500, 59500, 59500, 'tax_included', true from generate_series(1, 2) n;
update public.purchase_invoices set status = 'confirmed', sent_date = now(), confirmed_date = now() where tenant_id = pg_temp.id(1);
select is((select string_agg(supply->>'ref', ' ' order by supply->>'ref') from jsonb_array_elements(pg_temp.mira('REPUESTOS NORTE LTDA', 59500)->'supplies') supply where supply->>'supplier' = pg_temp.id(32)::text), 'F-771 F-772',
  'dos compras iguales, las dos se ven');
create temp table compra as select pg_temp.anota('compra', 'REPUESTOS NORTE LTDA', 59500, jsonb_build_object('kind', 'supplier', 'key', 'purchase:' || pg_temp.id(62)), 'TRX-0060') as r;
select is((select concat_ws(' ', pg_temp.dice(r), r#>>'{detail,ref}') from compra), 'supplier 59500 Repuestos Norte F-772', 'paga la que se eligió');
select is((select string_agg(balance::integer::text, ' ' order by id) from public.purchase_invoices where tenant_id = pg_temp.id(1)), '59500 0', 'y la otra se sigue debiendo');
select is((select pg_temp.dice(pg_temp.deshace(r)) from compra), 'supplier 59500 Repuestos Norte deshecho', 'se deshace entera');
select is((select string_agg(balance::integer::text, ' ' order by id) from public.purchase_invoices where tenant_id = pg_temp.id(1)), '59500 59500', 'y vuelve a deberse');
-- Alguien la había anotado por el chat, sin decir de qué compra (20261231232000): el comprobante la usa en ésa, y deshacerlo no se la anula.
select pg_temp.soy(1);
select public.supplier_transfer_note_v1('por-el-chat-2', 'supplier:' || pg_temp.id(32), 59500, pg_temp.hoy(), 'bank');
select pg_temp.soy(0);
create temp table antes_del_comprobante as select pg_temp.libro() as libro;
create temp table compra_del_chat as select pg_temp.anota('compra-2', 'REPUESTOS NORTE LTDA', 59500, jsonb_build_object('kind', 'supplier', 'key', 'purchase:' || pg_temp.id(62)), 'TRX-0061') as r;
select is((select concat_ws(' ', pg_temp.dice(r), r#>>'{detail,ref}') from compra_del_chat), 'linked 59500 Repuestos Norte F-772', 'la que ya estaba recibe el comprobante y paga esa compra');
select is((select string_agg(balance::integer::text, ' ' order by id) from public.purchase_invoices where tenant_id = pg_temp.id(1)), '59500 0', 'sólo ésa');
select is((select pg_temp.dice(pg_temp.deshace(r)) from compra_del_chat), 'linked 59500 Repuestos Norte deshecho', 'se suelta');
select is((select string_agg(balance::integer::text, ' ' order by id) from public.purchase_invoices where tenant_id = pg_temp.id(1)), '59500 59500', 'y la compra vuelve a deberse');
select is((select count(*)::integer from public.supplier_advances advance where advance.tenant_id = pg_temp.id(1) and advance.operation_key = 'por-el-chat-2' and advance.voided_at is null), 1,
  'pero la transferencia sigue anotada, como la dejó quien la anotó');
select is((select split_part(libro, ' ', 2) from antes_del_comprobante), split_part(pg_temp.libro(), ' ', 2), 'el banco no se mueve');

-- 14. La imagen la ven quien la subió y quien lleva la contabilidad ----------------------------------------------------------------------------------------------------------

insert into public.app_files (id, tenant_id, file_name, storage_bucket, storage_path, mime_type, size_bytes, source_type, context_type, context_id, uploaded_by)
select pg_temp.id(80), pg_temp.id(1), 'comprobante.jpg', 'vinabike-files', pg_temp.id(1) || '/transfer_receipt/uno.jpg', 'image/jpeg', 1000, 'transfer_receipt', 'transfer_receipt', r->>'id', pg_temp.id(91) from otra
union all select pg_temp.id(81), pg_temp.id(1), 'suelta.jpg', 'vinabike-files', pg_temp.id(1) || '/job/dos.jpg', 'image/jpeg', 1000, 'job', 'job', r->>'id', pg_temp.id(91) from otra;
insert into storage.objects (bucket_id, name, owner_id) values
  ('vinabike-files', pg_temp.id(1) || '/transfer_receipt/uno.jpg', pg_temp.id(91)::text), ('vinabike-files', pg_temp.id(1) || '/job/dos.jpg', pg_temp.id(91)::text);
select pg_temp.soy(1);
select is((select public.transfer_receipt_proof_v1((r->>'id')::uuid, pg_temp.id(80))->>'file' from otra), pg_temp.id(80)::text, 'se le guarda la imagen después de anotarlo');
select throws_ok($$select public.transfer_receipt_proof_v1((r->>'id')::uuid, pg_temp.id(81)) from otra$$, '22023', 'transfer_receipt_proof_missing', 'una guardada en otro contexto, que vería el taller entero, no');
select pg_temp.soy(2);
select throws_ok($$select public.transfer_receipt_proof_v1((r->>'id')::uuid, pg_temp.id(80)) from otra$$, '42501', 'transfer_receipt_forbidden', 'un mecánico no la cambia');
select pg_temp.soy(0);
create function pg_temp.ve(p_who integer) returns text language plpgsql as $$
declare v text; begin
  perform pg_temp.soy(p_who);
  set local role authenticated;
  select concat_ws(' ', (select count(*) from public.app_files where context_type = 'transfer_receipt'), (select count(*) from storage.objects where name like '%/transfer_receipt/%'),
                        (select count(*) from storage.objects where name like '%/job/dos.jpg')) into v;
  reset role; perform pg_temp.soy(0); return v; end $$;
select is(pg_temp.ve(1), '1 1 1', 'quien la subió la ve');
select is(pg_temp.ve(4), '1 1 1', 'quien lleva la contabilidad, también');
select is(pg_temp.ve(2), '0 0 1', 'otra cuenta del taller, no: ni el registro ni la imagen');
select is(pg_temp.ve(3), '0 0 0', 'y el taller vecino, nada');
create function pg_temp.lee(p_who integer) returns text language plpgsql as $$
declare v text; begin
  perform pg_temp.soy(p_who); set local role authenticated;
  begin execute 'select count(*)::text from public.transfer_receipts' into v; exception when insufficient_privilege then v := 'no'; end;
  reset role; perform pg_temp.soy(0); return v; end $$;
select is(concat_ws(' ', pg_temp.lee(1), pg_temp.lee(2)), 'no no', 'la tabla no se lee directo: trae sueldos');

-- 15. Lo que no se guarda, y quién puede llamarlas ------------------------------------------------------------------------------------------------------------------------------

select is((select string_agg(column_name, ' ' order by ordinal_position) from information_schema.columns where table_schema = 'public' and table_name = 'transfer_receipts'
             and column_name ~ '(rut|account|cuenta|bank)'), null, 'no hay dónde guardar un RUT ni un número de cuenta');
select throws_ok($$select pg_temp.anota('numero', 'Zenón Largo', 1000, '{"kind": "expense"}', '12.345.678-9 cuenta')$$, '22023', 'transfer_receipt_invalid', 'el número de la transacción no admite otra cosa');
select is((select string_agg(f || ' ' || r, ', ' order by f, r) from unnest(array['transfer_receipt_note_v1(text, jsonb, jsonb)', 'transfer_receipt_open_v1()', 'transfer_receipt_proof_v1(uuid, uuid)',
             'transfer_receipt_sheet_v1(numeric, date, text, text)', 'transfer_receipt_undo_v1(uuid)']) f cross join unnest(array['anon']) r where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  null, 'sin cuenta no se llama ninguna');
select is((select count(*)::integer from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'transfer_receipt%internal' or p.proname in ('transfer_method_internal', 'post_paid_expense_internal'))
             and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute'))), 0, 'las de adentro no se llaman desde afuera');

select * from finish();
rollback;
