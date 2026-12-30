begin;
select no_plan();

-- «Disponible» resta lo que la cartola todavía no puede traer, y un sueldo sin pagar no desaparece por viejo (20261231022000).
-- Necesita la forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as $$ select ('d15c0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.a_las(p_day text, p_time text default '12:00') returns timestamptz language sql immutable as $$
  select (p_day || ' ' || p_time)::timestamp at time zone 'America/Santiago' $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Espera', 'espera@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Sin Cartola', 'sin-cartola@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.id(91), 'authenticated', 'authenticated', 'duena-espera@example.invalid', '', now(), '{"account_type":"erp_staff"}', '{}', now(), now());

create function pg_temp.cuenta(p_code text, p_tenant integer default 1) returns uuid language sql as $$
  select id from public.accounts where tenant_id = pg_temp.id(p_tenant) and code = p_code limit 1 $$;
create function pg_temp.asiento(p_tenant integer, p_day date, p_module text, p_debit text, p_credit text, p_amount numeric) returns uuid language plpgsql as $$
declare v uuid := gen_random_uuid();
begin
  insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, source_module, status, total_debit, total_credit)
  values (v, pg_temp.id(p_tenant), 'ES-' || left(v::text, 8), p_day, 'Prueba', 'adjustment', p_module, 'posted', p_amount, p_amount);
  insert into public.journal_lines (tenant_id, entry_id, account_id, account_code, account_name, description, debit_amount, credit_amount)
  values (pg_temp.id(p_tenant), v, pg_temp.cuenta(p_debit, p_tenant), p_debit, p_debit, 'Prueba', p_amount, 0),
         (pg_temp.id(p_tenant), v, pg_temp.cuenta(p_credit, p_tenant), p_credit, p_credit, 'Prueba', 0, p_amount);
  return v;
end $$;
-- La cartola del banco de las transferencias, hasta un día y con su saldo.
create function pg_temp.cartola(p_n integer, p_through date, p_read timestamptz, p_balance numeric) returns void language sql as $$
  insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, created_by, created_at)
  values (pg_temp.id(p_n), pg_temp.id(1), (select account_id from public.payment_methods where tenant_id = pg_temp.id(1) and code = 'transfer' order by id limit 1),
          lpad(p_n::text, 64, '0'), pg_temp.id(91), p_read);
  insert into public.bank_statement_rows (tenant_id, import_id, source_row_id, ordinal, direction, description, normalized_description, amount, balance, booking_date,
    source_page, source_line_start, source_line_end, fingerprint)
  values (pg_temp.id(1), pg_temp.id(p_n), 'f1', 1, 'credit', 'ABONO', 'abono', 1000, p_balance, p_through, 1, 1, 1, lpad(p_n::text, 64, '0'));
$$;

-- El mismo taller dos veces: con cartola hasta el 16 de diciembre, y sin ninguna. Un millón en el banco; el IVA de noviembre vence el 21,
-- el contador el 20, el arriendo es del 16 y hay dos semanas de sueldos guardadas sin pagar.
set local session_replication_role = replica;
select pg_temp.asiento(t, '2026-12-01', 'prueba', '1110', '6801', 1000000) from generate_series(1, 2) t;
select pg_temp.asiento(t, '2026-11-15', 'sales_invoices', '1130', '2150', 120000), pg_temp.asiento(t, '2026-11-15', 'purchase_invoices', '2120', '2101', 20000) from generate_series(1, 2) t;
insert into public.planned_bills (id, tenant_id, label, amount, first_on, every_months, account_id)
select pg_temp.id(30 + t), pg_temp.id(t), 'Contador', 60000, '2026-12-20', 1, pg_temp.cuenta('6801', t) from generate_series(1, 2) t;
insert into public.expenses (id, tenant_id, expense_number, supplier_name, issue_date, posting_status, payment_status, total_amount, subtotal)
select pg_temp.id(t * 100 + m), pg_temp.id(t), 'GTO-ES-' || t || m, 'Arriendo Prueba', pg_temp.a_las('2026-' || lpad(m::text, 2, '0') || '-16'), 'posted', 'paid', 400000, 400000
  from generate_series(1, 2) t cross join generate_series(7, 11) m;
insert into public.payroll_vouchers (id, tenant_id, voucher_number, period_start, period_end, total_amount, status)
select pg_temp.id(t * 10 + 400 + n), pg_temp.id(t), 'NOM-ES-' || n, date '2026-12-14' + 7 * (n - 1), date '2026-12-20' + 7 * (n - 1), case n when 1 then 200000 else 150000 end, 'draft'
  from generate_series(1, 2) t cross join generate_series(1, 2) n;
insert into public.payroll_voucher_lines (id, tenant_id, voucher_id, employee_id, employee_name, worked_hours, hourly_rate, regular_amount, total_amount, payment_method, is_included)
select pg_temp.id(t * 10 + 500 + n), pg_temp.id(t), pg_temp.id(t * 10 + 400 + n), pg_temp.id(50 + t), 'Uno', 50, 4000, voucher.total_amount, voucher.total_amount, 'transfer', true
  from generate_series(1, 2) t cross join generate_series(1, 2) n join public.payroll_vouchers voucher on voucher.id = pg_temp.id(t * 10 + 400 + n);
select pg_temp.cartola(201, '2026-12-16', pg_temp.a_las('2026-12-17'), 1000000);
set local session_replication_role = origin;

create function pg_temp.j(p_at timestamptz default pg_temp.a_las('2026-12-29'), p_tenant integer default 1) returns jsonb language sql as $$
  select public.cash_ahead_internal(pg_temp.id(p_tenant), 3, p_at) $$;
-- Lo que viene, como lo leen las versiones ya instaladas; los sueldos que todavía no se guardan no van.
create function pg_temp.viene(p_j jsonb) returns text language sql as $$
  select coalesce(string_agg(concat_ws(' ', bill->>'title', to_char((bill->>'on')::date, 'DD-MM'), bill->>'amount', case when bill ? 'unclear' then '?' end,
           case when bill ? 'waits' then 'espera' end, 'falta en la del ' || to_char((bill->>'missing')::date, 'DD-MM')), ' / ' order by n), 'nada')
    from jsonb_array_elements(p_j->'bills') with ordinality x(bill, n)
   where not (bill->>'kind' = 'wages' and bill ? 'estimated') and (bill->>'on')::date <= (p_j->>'today')::date $$;
create function pg_temp.espera(p_j jsonb) returns text language sql as $$
  select coalesce((select concat_ws(' ', p_j#>>'{waiting,total}', to_char((p_j#>>'{waiting,through}')::date, 'DD-MM')) || ': '
                          || string_agg(concat_ws(' ', item->>'title', to_char((item->>'on')::date, 'DD-MM'), item->>'amount', 'pagado ' || to_char((item->>'paid')::date, 'DD-MM')), ' / ' order by n)
                     from jsonb_array_elements(p_j#>'{waiting,items}') with ordinality x(item, n)), 'nada') $$;
create function pg_temp.saldos(p_j jsonb) returns text language sql as $$
  select string_agg(w->>'balance', ' ' order by n) from jsonb_array_elements(p_j->'weeks') with ordinality x(w, n) $$;

-- 1. Un sueldo sin pagar no desaparece por viejo ---------------------------------------

create temp table apagado on commit drop as select pg_temp.j() as j;
select is((select pg_temp.viene(j) from apagado),
  'Arriendo Prueba 16-12 400000 ? / Contador 20-12 60000 ? / IVA de noviembre 21-12 100000 ? / Sueldos 21-12 200000 / Sueldos 28-12 150000',
  'la semana que vencía el 21 sigue a la vista después de otro lunes');
select is((select pg_temp.espera(j) || ' ' || (j->>'total') || ' ' || (j->>'available') from apagado), 'nada 1000000 1000000', 'sin el ajuste, nada espera la cartola');
select is((select split_part(pg_temp.saldos(j), ' ', 1) from apagado), '650000', 'y se descuentan las dos semanas');

-- 2. Lo que espera la cartola se resta, y se dice cuánto y qué ---------------------------

insert into public.company_settings (tenant_id, key, value) select pg_temp.id(t), 'agent_today_statement_mode', 'on' from generate_series(1, 2) t;
create temp table prendido on commit drop as select pg_temp.j() as j;
select is((select pg_temp.espera(j) from prendido),
  '760000 16-12: Arriendo Prueba 16-12 400000 / Contador 20-12 60000 / IVA de noviembre 21-12 100000 / Sueldos 21-12 200000',
  'cuánto falta que aparezca, hasta dónde llega la última y qué es');
select is((select concat_ws(' ', j->>'total', j->>'available', j#>>'{funds,bank}') from prendido), '1000000 240000 1000000',
  'el total sigue siendo la suma de sus partes, y lo que queda es otra cifra');
select is((select (j#>>'{waiting,total}')::bigint from prendido), (public.agent_today_waiting_internal(pg_temp.id(1), pg_temp.a_las('2026-12-29'))->>'total')::bigint, 'es la misma suma de «Hoy»');
select is((select pg_temp.viene(j) from prendido),
  'Arriendo Prueba 16-12 400000 ? espera / Contador 20-12 60000 ? espera / IVA de noviembre 21-12 100000 ? espera / Sueldos 28-12 150000',
  'una versión instalada sigue viendo lo de siempre, y la semana de ahora no la tapa la de antes');
select is((select string_agg((after.w->>'balance')::bigint - (before.w->>'balance')::bigint || '', ' ' order by after.n)
     from prendido, apagado, jsonb_array_elements(prendido.j->'weeks') with ordinality after(w, n), jsonb_array_elements(apagado.j->'weeks') with ordinality before(w, n) where after.n = before.n),
  '-560000 -560000 -560000', 'el saldo de cada semana baja lo mismo: la semana del 21 ya se descontaba y no se descuenta dos veces');
select is((select split_part(pg_temp.saldos(j), ' ', 1) from prendido), '90000', 'un millón menos lo que espera y la semana que venció ayer');

-- El cuarto día, la semana siguiente también espera, y se cuenta una sola vez.
select is(pg_temp.espera(pg_temp.j(pg_temp.a_las('2026-12-31'))),
  '760000 16-12: Arriendo Prueba 16-12 400000 / Contador 20-12 60000 / IVA de noviembre 21-12 100000 / Sueldos 21-12 200000', 'a los tres días de vencer todavía no');
select is(pg_temp.espera(pg_temp.j(pg_temp.a_las('2027-01-01'))),
  '910000 16-12: Arriendo Prueba 16-12 400000 / Contador 20-12 60000 / IVA de noviembre 21-12 100000 / Sueldos 21-12 200000 / Sueldos 28-12 150000', 'al cuarto sí');
select is(pg_temp.viene(pg_temp.j(pg_temp.a_las('2027-01-01'))),
  'Arriendo Prueba 16-12 400000 ? espera / Contador 20-12 60000 ? espera / IVA de noviembre 21-12 100000 ? espera / Sueldos 28-12 150000 espera', 'la versión instalada no la pierde');
select is((select concat_ws(' ', j->>'available', split_part(pg_temp.saldos(j), ' ', 1)) from (select pg_temp.j(pg_temp.a_las('2027-01-01')) as j) x), '90000 90000', 'y el saldo de la semana es el mismo que ayer');
select is((select (j->>'total')::bigint - (j->>'available')::bigint from (select pg_temp.j(pg_temp.a_las('2027-01-25')) as j) x),
  (select (j#>>'{waiting,total}')::bigint from (select pg_temp.j(pg_temp.a_las('2027-01-25')) as j) x), 'a los cuarenta días sin cartola siguen restados: la plata no vuelve sola');
select ok(pg_temp.espera(pg_temp.j(pg_temp.a_las('2027-01-25'))) like '%Contador 20-12 60000%Sueldos 21-12 200000%', 'y con su nombre');

-- 3. Lo que alguien contesta ------------------------------------------------------------

savepoint contestado;
insert into public.bill_settlements (tenant_id, bill_key, amount, paid_on, source, settled_by) values (pg_temp.id(1), 'planned:' || pg_temp.id(31) || ':2026-12-20', 55000, '2026-12-21', 'bank', pg_temp.id(91));
select is(pg_temp.espera(pg_temp.j()),
  '755000 16-12: Arriendo Prueba 16-12 400000 / Contador 20-12 55000 pagado 21-12 / IVA de noviembre 21-12 100000 / Sueldos 21-12 200000',
  '«Ya se pagó, del banco» no devuelve la plata: sigue faltando que aparezca, por lo que de verdad se pagó');
select is(pg_temp.viene(pg_temp.j()), 'Arriendo Prueba 16-12 400000 ? espera / IVA de noviembre 21-12 100000 ? espera / Sueldos 28-12 150000', 'y ya no se pregunta');
select ok(public.agent_today_waiting_internal(pg_temp.id(1), pg_temp.a_las('2026-12-29'))->>'total' = '700000', 'en «Hoy» tampoco');
-- Alguien anota después el gasto por transferencia: el libro ya lo tiene.
savepoint anotado;
set local session_replication_role = replica;
insert into public.expenses (id, tenant_id, expense_number, supplier_name, issue_date, posting_status, payment_status, total_amount, subtotal)
values (pg_temp.id(601), pg_temp.id(1), 'GTO-ES-CON', 'Contadora Prueba', pg_temp.a_las('2026-12-21'), 'posted', 'paid', 55000, 55000);
insert into public.expense_lines (tenant_id, expense_id, line_index, account_id, account_code, account_name, total) values (pg_temp.id(1), pg_temp.id(601), 0, pg_temp.cuenta('6801'), '6801', 'Prueba', 55000);
select pg_temp.asiento(1, '2026-12-21', 'expenses', '6801', '1110', 55000);
set local session_replication_role = origin;
select is((select concat_ws(' ', j->>'total', j->>'available') from (select pg_temp.j() as j) x), '945000 245000', 'y no se resta dos veces');
rollback to savepoint anotado;
-- La cartola que llega a ese día ya lo trae en su saldo.
set local session_replication_role = replica;
select pg_temp.cartola(202, '2026-12-21', pg_temp.a_las('2026-12-22'), 900000);
set local session_replication_role = origin;
select ok(pg_temp.espera(pg_temp.j()) not like '%Contador%', 'cuando la cartola llega a ese día, su saldo ya lo descontó');
rollback to savepoint contestado;

insert into public.bill_settlements (tenant_id, bill_key, amount, paid_on, source, settled_by) values (pg_temp.id(1), 'planned:' || pg_temp.id(31) || ':2026-12-20', 60000, '2026-12-15', 'bank', pg_temp.id(91));
select ok(pg_temp.espera(pg_temp.j()) not like '%Contador%', 'pagado antes del último día de la cartola, tampoco se resta de nuevo');
update public.bill_settlements set source = 'none', paid_on = '2026-12-29' where tenant_id = pg_temp.id(1);
select ok(pg_temp.espera(pg_temp.j()) not like '%Contador%', 'y lo que no se debía no se resta');
rollback to savepoint contestado;

-- El formulario trae puesto el día en que vencía. El arriendo es del 16, y la cartola llega al 16 sin traerlo: salió después.
insert into public.bill_settlements (tenant_id, bill_key, amount, paid_on, source, settled_by, settled_at)
select pg_temp.id(1), bill.bill_key, 400000, bill.due_on, 'bank', pg_temp.id(91), pg_temp.a_las('2026-12-29', '09:00')
  from public.bills_ahead_internal(pg_temp.id(1), '2026-12-31', pg_temp.a_las('2026-12-29')) bill where bill.kind = 'monthly' and bill.due_on = '2026-12-16';
select is(pg_temp.espera(pg_temp.j()),
  '760000 16-12: Arriendo Prueba 16-12 400000 pagado 16-12 / Contador 20-12 60000 / IVA de noviembre 21-12 100000 / Sueldos 21-12 200000',
  'contestar con la fecha que viene puesta tampoco devuelve la plata');
update public.bill_settlements set settled_at = pg_temp.a_las('2026-12-16', '18:00') where tenant_id = pg_temp.id(1);
select ok(pg_temp.espera(pg_temp.j()) not like '%Arriendo%', 'si se contestó antes de leer la cartola, ésa ya lo trae');
rollback to savepoint contestado;
-- El IVA vence el 21 y la cartola que llega al 28 todavía no contesta por él.
set local session_replication_role = replica;
select pg_temp.cartola(206, '2026-12-28', pg_temp.a_las('2026-12-29', '08:30'), 900000);
set local session_replication_role = origin;
insert into public.bill_settlements (tenant_id, bill_key, amount, paid_on, source, settled_by, settled_at) values (pg_temp.id(1), 'vat:2026-11', 100000, '2026-12-21', 'bank', pg_temp.id(91), pg_temp.a_las('2026-12-29', '10:00'));
select ok(pg_temp.espera(pg_temp.j()) like '%IVA de noviembre 21-12 100000 pagado 21-12%', 'el mismo día que llegó, igual');
savepoint otra;
update public.bill_settlements set paid_on = '2026-12-24' where tenant_id = pg_temp.id(1);
select ok(pg_temp.espera(pg_temp.j()) not like '%IVA%', 'una fecha que alguien puso a mano se le cree: está en el saldo, aunque nadie lo haya calzado');
rollback to savepoint otra;
set local session_replication_role = replica;
select pg_temp.cartola(207, '2026-12-30', pg_temp.a_las('2026-12-31', '08:30'), 700000);
set local session_replication_role = origin;
select ok(pg_temp.espera(pg_temp.j(pg_temp.a_las('2026-12-31'))) not like '%IVA%', 'y con la próxima se acaba: su saldo ya lo descontó');
rollback to savepoint contestado;

-- 4. Llega la cartola -------------------------------------------------------------------

set local session_replication_role = replica;
select pg_temp.cartola(203, '2026-12-30', pg_temp.a_las('2026-12-31', '08:00'), 800000);
set local session_replication_role = origin;
create temp table llego on commit drop as select pg_temp.j(pg_temp.a_las('2026-12-31')) as j;
select is((select pg_temp.espera(j) from llego), '160000 30-12: Contador 20-12 60000 / IVA de noviembre 21-12 100000', 'el IVA y lo anotado se pagan más tarde: siguen esperando');
select is((select pg_temp.viene(j) from llego),
  'Arriendo Prueba 16-12 400000 falta en la del 30-12 / Contador 20-12 60000 ? espera / IVA de noviembre 21-12 100000 ? espera / Sueldos 21-12 200000 falta en la del 30-12 / Sueldos 28-12 150000',
  'lo que la cartola cubre y no trae se debe: está en lo que viene, con hasta qué día se miró');
select is((select concat_ws(' ', j->>'total', j->>'available', split_part(pg_temp.saldos(j), ' ', 1)) from llego), '800000 640000 -110000', 'y se descuenta de la semana');
-- A los días de llegar, el mismo pago no cambia de lado: «Hoy» deja de preguntarlo, pero la plata es la misma.
set local session_replication_role = replica;
select pg_temp.cartola(204, '2027-01-03', pg_temp.a_las('2027-01-04', '08:00'), 800000);
set local session_replication_role = origin;
select is(pg_temp.espera(pg_temp.j(pg_temp.a_las('2027-01-05'))), 'nada', 'doce días después de vencer, la cartola ya contesta por el IVA y el contador');
select is(pg_temp.viene(pg_temp.j(pg_temp.a_las('2027-01-05'))),
  'Arriendo Prueba 16-12 400000 falta en la del 03-01 / Contador 20-12 60000 falta en la del 03-01 / IVA de noviembre 21-12 100000 falta en la del 03-01 / Sueldos 21-12 200000 falta en la del 03-01 / Sueldos 28-12 150000 falta en la del 03-01',
  'y todos se deben');
select is((select concat_ws(' ', pg_temp.viene(j) = pg_temp.viene(pg_temp.j(pg_temp.a_las('2027-01-05'))), pg_temp.espera(j), j->>'available') from (select pg_temp.j(pg_temp.a_las('2027-01-12')) as j) x), 't nada 800000', 'una semana después es lo mismo');
select is(public.agent_today_waiting_internal(pg_temp.id(1), pg_temp.a_las('2027-01-12'))->>'total', '160000', 'aunque «Hoy» ya no los pregunte hasta la próxima');
rollback to savepoint contestado;

-- 5. Una semana que nadie guardó ----------------------------------------------------------

insert into public.employees (id, tenant_id, first_name, last_name, hourly_rate, hire_date) values (pg_temp.id(61), pg_temp.id(1), 'Dos', 'Prueba', 4000, '2026-01-01');
set local session_replication_role = replica;
insert into public.attendances (id, tenant_id, employee_id, check_in, check_out, worked_hours) values
  (pg_temp.id(62), pg_temp.id(1), pg_temp.id(61), pg_temp.a_las('2026-12-09', '10:30'), pg_temp.a_las('2026-12-09', '18:30'), 8),
  (pg_temp.id(63), pg_temp.id(1), pg_temp.id(61), pg_temp.a_las('2026-12-16', '10:30'), pg_temp.a_las('2026-12-16', '18:30'), 8),
  (pg_temp.id(64), pg_temp.id(1), pg_temp.id(61), pg_temp.a_las('2026-10-07', '10:30'), pg_temp.a_las('2026-10-07', '18:30'), 8);
set local session_replication_role = origin;
select is((select string_agg(concat_ws(' ', to_char(owed.week, 'DD-MM'), round(owed.amount), case when owed.estimated then 'estimada' end), ' / ' order by owed.week)
     from public.wages_owed_internal(pg_temp.id(1), pg_temp.a_las('2026-12-29')) owed),
  '07-12 32000 estimada / 14-12 200000 / 21-12 150000', 'las horas marcadas de una semana sin nómina se deben aunque pase otro lunes, y una guardada no se cuenta dos veces');
select ok((select bool_or(bill->>'key' = 'wages:2026-12-07' and (bill->>'amount')::bigint = 32000 and not bill ? 'waits') from jsonb_array_elements(pg_temp.j()->'bills') bill),
  'está en lo que viene: la cartola no tiene con qué calzarla');
select is((select count(*) from public.wages_owed_internal(pg_temp.id(1), pg_temp.a_las('2027-02-09')) owed where owed.week = '2026-12-07'), 0::bigint, 'a los dos meses deja de buscarse: eso ya no es un olvido');
rollback to savepoint contestado;

-- 6. Sin ninguna cartola, y el vecino -------------------------------------------------------

select is(pg_temp.espera(pg_temp.j(pg_temp.a_las('2026-12-29'), 2)), 'nada', 'quien no carga cartolas no tiene qué esperar, ni la del vecino');
select is(pg_temp.viene(pg_temp.j(pg_temp.a_las('2026-12-29'), 2)),
  'Arriendo Prueba 16-12 400000 ? / Contador 20-12 60000 ? / IVA de noviembre 21-12 100000 ? / Sueldos 21-12 200000 / Sueldos 28-12 150000', 'se le pregunta como siempre, y sus sueldos tampoco desaparecen');
select is((select concat_ws(' ', j->>'total', j->>'available') from (select pg_temp.j(pg_temp.a_las('2026-12-29'), 2) as j) x), '1000000 1000000', 'sin restar nada');

-- 7. Lo de siempre no cambia -----------------------------------------------------------------

select is((select string_agg(concat_ws(' ', bill.kind, bill.amount, bill.due_on, bill.unclear), ' / ' order by bill.due_on, bill.kind) from public.bills_ahead_internal(pg_temp.id(1), '2027-01-10', pg_temp.a_las('2026-12-29')) bill),
  'monthly 400000 2026-12-16 t / planned 60000 2026-12-20 t / vat 100000 2026-12-21 t', 'la lista de pagos es la misma');
insert into public.bill_settlements (tenant_id, bill_key, amount, paid_on, source, settled_by) values (pg_temp.id(1), 'vat:2026-11', 100000, '2026-12-21', 'bank', pg_temp.id(91));
select is((select string_agg(bill.kind, ' ' order by bill.kind) from public.bills_ahead_internal(pg_temp.id(1), '2027-01-10', pg_temp.a_las('2026-12-29')) bill), 'monthly planned', 'uno contestado no vuelve a preguntarse');
rollback to savepoint contestado;
select ok(not exists (select 1 from unnest(array['anon', 'authenticated']) r
                        cross join unnest(array['bills_ahead_all_internal(uuid, date, timestamptz)', 'bills_ahead_internal(uuid, date, timestamptz)', 'cash_ahead_internal(uuid, integer, timestamptz)',
                                                'wages_owed_internal(uuid, timestamptz)', 'bill_statement_covers_internal(date, boolean, date)', 'bill_statement_says_internal(date, date, boolean, date, date)']) f
                       where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')), 'ninguna sesión llama a las piezas de adentro');

select * from finish();
rollback;
