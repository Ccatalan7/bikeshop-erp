begin;
select no_plan();

-- Una cuenta y los sueldos de la semana se anotan desde «Hoy» (20261231126000): lo mismo que muestra Nóminas, de una
-- vez y con sus comandos; el mismo toque dos veces es un pago; deshacerlo deja el libro como estaba. Todo inventado.
-- Necesita la forma de producción: scripts/db/test_production_shape.sh.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as $$ select ('a1260000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
-- El lunes de hace p_n semanas, en el día del taller.
create function pg_temp.lunes(p_n integer) returns date language sql stable as $$
  select (date_trunc('week', now() at time zone 'America/Santiago'))::date - 7 * p_n $$;
create function pg_temp.hoy() returns date language sql stable as $$ select (now() at time zone 'America/Santiago')::date $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Paga', 'paga@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-paga@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(90 + n), 'authenticated', 'authenticated', 'paga-' || n || '@example.invalid', '', now(), '{"account_type":"erp_staff"}', '{}', now(), now() from generate_series(1, 3) n;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id in (pg_temp.id(91), pg_temp.id(92), pg_temp.id(93));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(91), pg_temp.id(1), 'accountant', '{"access_accounting":true}', true),
  (pg_temp.id(92), pg_temp.id(1), 'mechanic', '{}', true),
  (pg_temp.id(93), pg_temp.id(2), 'accountant', '{"access_accounting":true}', true);
-- Abre de lunes a sábado: la semana cierra el sábado.
insert into public.website_settings (tenant_id, key, value)
select pg_temp.id(1), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text from generate_series(1, 6) d
on conflict (tenant_id, key) do update set value = excluded.value;

create function pg_temp.soy(p_n integer) returns text language sql as $$
  select set_config('request.jwt.claims', case when p_n = 0 then '{}' else jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(90 + p_n))::text end, true) $$;
create function pg_temp.cuenta(p_code text, p_tenant integer default 1) returns uuid language sql as $$
  select id from public.accounts where tenant_id = pg_temp.id(p_tenant) and code = p_code limit 1 $$;
create function pg_temp.medio(p_code text) returns public.payment_methods language sql as $$
  select method from public.payment_methods method where method.tenant_id = pg_temp.id(1) and method.code = p_code order by method.id limit 1 $$;

set local session_replication_role = replica;
insert into public.accounts (id, tenant_id, code, name, type, category)
select pg_temp.id(70 + n), pg_temp.id(1), '61010' || n, 'Sueldo ' || n, 'expense', 'operatingExpense' from generate_series(1, 3) n;
insert into public.employees (id, tenant_id, employee_number, first_name, last_name, job_title, hourly_rate, status, salary_account_id, preferred_payment_method_id)
select pg_temp.id(10 + n), pg_temp.id(1), 'P-' || n, (array['Uno', 'Dos', 'Tres'])[n], 'Prueba', 'Mecánico', 4000, 'active', pg_temp.id(70 + n),
       case n when 2 then null when 3 then (pg_temp.medio('cash')).id else (pg_temp.medio('transfer')).id end from generate_series(1, 3) n;
-- Tres semanas guardadas. Uno, por transferencia; Dos, sólo dice «transferencia»; Tres, en efectivo.
insert into public.payroll_vouchers (id, tenant_id, voucher_number, period_start, period_end, period_label, total_hours, total_amount, employee_count, status, reconciliation_version)
select pg_temp.id(100 * s), pg_temp.id(1), 'PAG-' || s, pg_temp.lunes(4 - s), pg_temp.lunes(4 - s) + 6, 'Semana ' || s, 60, 240000, 3, 'draft', 1 from generate_series(1, 3) s;
insert into public.payroll_voucher_lines (id, tenant_id, voucher_id, employee_id, employee_name, worked_hours, hourly_rate, regular_amount, total_amount, payment_method,
    payment_method_id, payment_account_id, salary_account_id, is_included)
select pg_temp.id(100 * s + n), pg_temp.id(1), pg_temp.id(100 * s), pg_temp.id(10 + n), (array['Uno', 'Dos', 'Tres'])[n] || ' Prueba', 20, 4000, 10000 * (11 - n), 10000 * (11 - n),
       case n when 3 then 'cash' else 'transfer' end, case n when 1 then (pg_temp.medio('transfer')).id when 3 then (pg_temp.medio('cash')).id end,
       case n when 1 then (pg_temp.medio('transfer')).account_id when 3 then (pg_temp.medio('cash')).account_id end, pg_temp.id(70 + n), true
  from generate_series(1, 3) s cross join generate_series(1, 3) n;
update public.payroll_vouchers voucher set total_amount = (select sum(total_amount) from public.payroll_voucher_lines line where line.voucher_id = voucher.id) where tenant_id = pg_temp.id(1);
set local session_replication_role = origin;

-- Un adelanto vigente de cada tipo: uno chico de Uno, y uno de Dos que sobra para la semana siguiente.
create function pg_temp.adelanto(p_person integer, p_amount numeric, p_day date) returns void language plpgsql as $$
begin
  perform pg_temp.soy(1);
  perform public.register_employee_advance_v2('prueba:adelanto:' || p_person, pg_temp.id(p_person), p_amount, (pg_temp.medio('cash')).id, (pg_temp.medio('cash')).account_id,
            (p_day + time '12:00') at time zone 'America/Santiago', null, 'Prueba');
  perform pg_temp.soy(0);
end $$;
select pg_temp.adelanto(11, 20000, pg_temp.lunes(3) + 2), pg_temp.adelanto(12, 100000, pg_temp.lunes(3) + 3);

create function pg_temp.ficha(p_week integer) returns jsonb language plpgsql as $$
declare v jsonb; begin perform pg_temp.soy(1); v := public.wages_sheet_v1(pg_temp.id(100 * p_week)); perform pg_temp.soy(0); return v; end $$;
create function pg_temp.gente(p_week integer) returns text language sql as $$
  select string_agg(concat_ws(' ', split_part(p->>'name', ' ', 1), p->>'total', p->>'to_pay', p->>'how',
           nullif((select '-' || string_agg(a->>'amount', '-') from jsonb_array_elements(p->'advances') a), '-')), ' / ' order by n)
    from jsonb_array_elements(pg_temp.ficha(p_week)->'people') with ordinality x(p, n) $$;
-- Lo que manda la app: a cada uno lo que vio, y su día.
create function pg_temp.todos(p_week integer, p_only text default null, p_add integer default 0, p_on date default null) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('line', p->>'line', 'amount', (p->>'to_pay')::integer + p_add,
           'on', coalesce(p_on, case p->>'how' when 'cash' then (f->>'closes')::date else pg_temp.hoy() end)))
    from (select pg_temp.ficha(p_week) as f) ficha cross join lateral jsonb_array_elements(ficha.f->'people') p where p_only is null or p->>'name' like p_only || '%' $$;
create function pg_temp.paga(p_key text, p_week integer, p_people jsonb, p_version bigint default null) returns jsonb language plpgsql as $$
declare v jsonb; begin
  perform pg_temp.soy(1);
  v := public.wages_paid_v1(p_key, pg_temp.id(100 * p_week), coalesce(p_version, (select reconciliation_version from public.payroll_vouchers where id = pg_temp.id(100 * p_week))), p_people);
  perform pg_temp.soy(0); return v; end $$;
create function pg_temp.dice(p jsonb) returns text language sql as $$
  select concat_ws(' ', p->>'status', p->>'people', p->>'amount', p->>'advances', p->>'left', case when p ? 'replayed' then 'repetido' end) $$;
create function pg_temp.deshace(p_key text) returns text language plpgsql as $$
declare v jsonb; begin perform pg_temp.soy(1); v := public.wages_unpaid_v1(p_key); perform pg_temp.soy(0); return (v->>'undone') || ' ' || (v->>'status'); end $$;
-- El libro por cuenta: debe menos haber de las que se mueven al pagar.
create function pg_temp.libro() returns text language sql as $$
  select concat_ws(' ', 'banco', sum(case when line.account_id = (pg_temp.medio('transfer')).account_id then line.debit_amount - line.credit_amount else 0 end)::bigint,
      'caja', sum(case when line.account_id = (pg_temp.medio('cash')).account_id then line.debit_amount - line.credit_amount else 0 end)::bigint,
      'adelantos', sum(case when line.account_id = pg_temp.cuenta('1135') then line.debit_amount - line.credit_amount else 0 end)::bigint,
      'por pagar', sum(case when line.account_id = pg_temp.cuenta('2106') then line.debit_amount - line.credit_amount else 0 end)::bigint,
      'cuadra', sum(line.debit_amount) = sum(line.credit_amount))
    from public.journal_lines line join public.journal_entries entry on entry.id = line.entry_id where line.tenant_id = pg_temp.id(1) and entry.status = 'posted' $$;
create function pg_temp.debe() returns text language sql as $$
  select coalesce(string_agg(round(amount)::text, ' / ' order by week), 'nada') from public.wages_owed_internal(pg_temp.id(1), now()) where week < pg_temp.lunes(0) $$;

-- 1. A quién, cuánto y cómo -----------------------------------------------------------------------------------

select is(pg_temp.gente(1), 'Uno 100000 80000 transfer -20000 / Dos 90000 0 transfer -90000 / Tres 80000 80000 cash',
  'cada uno con lo que ya recibió descontado; quien sólo dice «transferencia» también tiene por dónde');
select is(pg_temp.gente(2), 'Uno 100000 100000 transfer / Dos 90000 80000 transfer -10000 / Tres 80000 80000 cash', 'lo que sobró del adelanto baja la semana siguiente');
select is((select concat_ws(' ', f->>'on', f->>'status', f->>'number', (f->>'closes')::date - (f->>'from')::date, (f->>'to')::date - (f->>'from')::date) from (select pg_temp.ficha(1) f) x),
  'true draft PAG-1 5 6', 'la semana cierra el sábado');
select is(pg_temp.debe(), '160000 / 260000 / 270000', 'suma lo mismo que «Disponible» y la fila de «Hoy»');
select is((select string_agg((select sum((p->>'to_pay')::integer) from jsonb_array_elements(pg_temp.ficha(s)->'people') p)::text, ' / ' order by s) from generate_series(1, 3) s),
  '160000 / 260000 / 270000', 'semana por semana');

-- 2. Quién puede ----------------------------------------------------------------------------------------------

select pg_temp.soy(2);
select throws_ok(format('select public.wages_sheet_v1(%L)', pg_temp.id(100)), '42501', 'wages_forbidden', 'el mecánico no ve los sueldos');
select throws_ok(format('select public.wages_paid_v1(%L, %L, 1, %L)', 'hoy:sueldos:mecanico', pg_temp.id(100), '[]'), '42501', 'wages_forbidden', 'ni los anota');
select throws_ok($$ select public.wages_unpaid_v1('hoy:sueldos:mecanico') $$, '42501', 'wages_forbidden', 'ni los deshace');
select throws_ok($$ select public.bill_sheet_v1('vat:2026-11') $$, '42501', 'cash_ahead_forbidden', 'ni ve de dónde sale el IVA');
select pg_temp.soy(3);
select throws_ok(format('select public.wages_sheet_v1(%L)', pg_temp.id(100)), 'P0002', 'wages_not_found', 'otro taller no ve los de éste');
select throws_ok(format('select public.wages_paid_v1(%L, %L, 1, %L)', 'hoy:sueldos:vecino', pg_temp.id(100),
  jsonb_build_array(jsonb_build_object('line', pg_temp.id(101), 'amount', 80000, 'on', pg_temp.hoy()))), 'P0002', 'wages_not_found', 'ni los anota');
select pg_temp.soy(0);
select ok(not has_function_privilege('anon', 'public.wages_sheet_v1(uuid)', 'execute') and not has_function_privilege('anon', 'public.wages_paid_v1(text,uuid,bigint,jsonb)', 'execute')
      and not has_function_privilege('anon', 'public.wages_unpaid_v1(text)', 'execute') and not has_function_privilege('anon', 'public.bill_sheet_v1(text)', 'execute')
      and not has_function_privilege('authenticated', 'public.wages_people_internal(uuid,uuid)', 'execute')
      and not has_function_privilege('authenticated', 'public.wages_from_today_on_internal(uuid)', 'execute')
      and not has_function_privilege('authenticated', 'public.wages_paid_json_internal(public.payroll_money_operations)', 'execute'), 'sin sesión nada, y las piezas de adentro no se abren');

-- 3. Lo que no se anota ---------------------------------------------------------------------------------------

create temp table antes on commit drop as select pg_temp.libro() as libro;
select pg_temp.soy(1);
select throws_ok(format('select pg_temp.paga(%L, 1, %L)', 'hoy:sueldos:otro-monto', pg_temp.todos(1, null, 1)), '55000', 'wages_changed', 'con otro monto que el de la ficha, alguien la cambió');
select throws_ok(format('select pg_temp.paga(%L, 1, %L, 99)', 'hoy:sueldos:otra-version', pg_temp.todos(1)), '55000', 'wages_changed', 'ni si la semana se guardó de nuevo');
select throws_ok(format('select pg_temp.paga(%L, 1, %L)', 'hoy:sueldos:de-otra', pg_temp.todos(2)), '55000', 'wages_changed', 'ni la gente de otra semana');
select throws_ok(format('select pg_temp.paga(%L, 1, %L)', 'hoy:sueldos:antes', pg_temp.todos(1, 'Uno', 0, pg_temp.lunes(3) + 4)), '22023', 'wages_day_invalid', 'antes del cierre es un adelanto');
select throws_ok(format('select pg_temp.paga(%L, 1, %L)', 'hoy:sueldos:manana', pg_temp.todos(1, 'Uno', 0, pg_temp.hoy() + 1)), '22023', 'wages_day_invalid', 'ni mañana');
select throws_ok(format('select pg_temp.paga(%L, 1, %L)', 'hoy:sueldos:dos-veces', pg_temp.todos(1, 'Uno') || pg_temp.todos(1, 'Uno')), '22023', 'wages_invalid', 'nadie dos veces en el mismo pago');
select throws_ok(format('select pg_temp.paga(%L, 1, %L)', 'hoy:sueldos:nadie', '[]'), '22023', 'wages_invalid', 'ni sin nadie');
select throws_ok(format('select pg_temp.paga(%L, 1, %L)', 'hoy:sueldos:raro', '{"line":"x"}'), '22023', 'wages_invalid', 'ni con otra forma');
select throws_ok(format('select pg_temp.paga(%L, 1, %L)', 'hoy:sueldos:decimal', jsonb_build_array(jsonb_build_object('line', pg_temp.id(101), 'amount', 80000.5, 'on', pg_temp.hoy()))), '22023', 'wages_invalid', 'ni con centavos');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'wages_from_today_mode', 'off');
select is(pg_temp.ficha(1)->>'on', 'false', 'apagado, la ficha lo dice y se va a Nóminas');
select throws_ok(format('select pg_temp.paga(%L, 1, %L)', 'hoy:sueldos:apagado', pg_temp.todos(1)), '55000', 'wages_off', 'y no se anota');
delete from public.company_settings where tenant_id = pg_temp.id(1) and key = 'wages_from_today_mode';
select is((select status || ' ' || reconciliation_version from public.payroll_vouchers where id = pg_temp.id(100)), 'draft 1', 'la semana sigue en borrador');
select is(pg_temp.libro(), (select libro from antes), 'y el libro, igual');

-- 4. La semana entera -----------------------------------------------------------------------------------------

select is(pg_temp.dice(pg_temp.paga('hoy:sueldos:semana-1', 1, pg_temp.todos(1))), 'paid 3 160000 110000 0', 'de borrador a pagada de un toque: tres personas y dos adelantos');
select is(pg_temp.libro(), 'banco -80000 caja -200000 adelantos 10000 por pagar 0 cuadra t', 'el banco baja lo transferido, la caja lo entregado, y el adelanto queda aplicado');
select is((select string_agg(concat_ws(' ', split_part(line.employee_name, ' ', 1), payment.amount::bigint, (payment.payment_date at time zone 'America/Santiago')::date - pg_temp.lunes(3)), ' / ' order by line.employee_name desc)
             from public.payroll_voucher_lines line join public.expense_payments payment on payment.expense_id = line.expense_id and payment.tenant_id = line.tenant_id where line.voucher_id = pg_temp.id(100)),
  'Uno 80000 ' || (pg_temp.hoy() - pg_temp.lunes(3)) || ' / Tres 80000 5', 'cada pago con su día: hoy la transferencia, el sábado el efectivo');
select is((select string_agg(status || ' ' || amount_applied::bigint, ' / ' order by employee_id) from public.employee_advances where tenant_id = pg_temp.id(1)), 'applied 20000 / partially_applied 90000', 'lo que sobra del adelanto queda para la otra semana');
select is(pg_temp.dice(pg_temp.paga('hoy:sueldos:semana-1', 1, pg_temp.todos(1))), 'paid 3 160000 110000 0 repetido', 'el mismo toque dos veces es un solo pago');
select is(pg_temp.dice(pg_temp.paga('hoy:sueldos:semana-1', 1, '[{"line":"a1260000-0000-4000-8000-000000000101","amount":1,"on":"2020-01-01"}]')), 'paid 3 160000 110000 0 repetido', 'también si la respuesta se perdió y lo que se ve ya es otra cosa');
select is((select count(*)::integer from public.expense_payments where tenant_id = pg_temp.id(1)), 2, 'dos pagos, no cuatro');
select throws_ok(format('select pg_temp.paga(%L, 2, %L)', 'hoy:sueldos:semana-1', pg_temp.todos(2)), '23505', 'wages_key_reused', 'la misma llave no paga otra semana');
select throws_ok(format('select pg_temp.paga(%L, 1, %L)', 'hoy:sueldos:de-nuevo', jsonb_build_array(jsonb_build_object('line', pg_temp.id(101), 'amount', 80000, 'on', pg_temp.hoy()))), '55000', 'wages_already_paid', 'ni una pagada se paga de nuevo');
select is(pg_temp.debe(), '260000 / 270000', 'y sale de lo que se debe');

-- 5. Deshacerlo -----------------------------------------------------------------------------------------------

select is(pg_temp.deshace('hoy:sueldos:semana-1'), '4 confirmed', 'se devuelven los dos pagos y los dos adelantos; la semana queda confirmada');
select is(pg_temp.libro(), replace((select libro from antes), 'por pagar 0', 'por pagar -270000'), 'el banco, la caja y los adelantos quedan como estaban, y el sueldo por pagar');
select is((select string_agg(status || ' ' || amount_applied::bigint, ' / ' order by employee_id) from public.employee_advances where tenant_id = pg_temp.id(1)), 'open 0 / open 0', 'los adelantos vuelven a estar vigentes');
select is(pg_temp.deshace('hoy:sueldos:semana-1'), '0 confirmed', 'deshacerlo otra vez no hace nada');
select is(pg_temp.debe(), '160000 / 260000 / 270000', 'y vuelve a deberse lo mismo');
select is(pg_temp.dice(pg_temp.paga('hoy:sueldos:semana-1-otra', 1, pg_temp.todos(1, 'Tres'))), 'partial 1 80000 0 80000', 'se paga a una sola persona y dice cuánto falta');
select is(pg_temp.gente(1), 'Uno 100000 80000 transfer -20000 / Dos 90000 0 transfer -90000 / Tres 80000 0 cash', 'la ficha muestra a quién le falta');
select is(pg_temp.dice(pg_temp.paga('hoy:sueldos:semana-1-resto', 1, pg_temp.todos(1, 'Uno') || pg_temp.todos(1, 'Dos'))), 'paid 2 80000 110000 0', 'y después al resto: a quien ya recibió todo, sólo se le aplica su adelanto');
select throws_ok($$ select pg_temp.deshace('hoy:sueldos:no-existe') $$, 'P0002', 'wages_not_found', 'sólo se deshace lo que se anotó aquí');

-- 6. Lo que ya se vio en el banco -------------------------------------------------------------------------------

set local session_replication_role = replica;
insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, created_by) values (pg_temp.id(201), pg_temp.id(1), (pg_temp.medio('transfer')).account_id, repeat('a', 64), pg_temp.id(91));
insert into public.bank_statement_rows (id, tenant_id, import_id, source_row_id, ordinal, direction, description, normalized_description, amount, booking_date, source_page, source_line_start, source_line_end, fingerprint)
values (pg_temp.id(202), pg_temp.id(1), pg_temp.id(201), 'f1', 1, 'debit', 'TRASPASO', 'traspaso', 80000, pg_temp.hoy(), 1, 1, 1, repeat('a', 64));
insert into public.bank_reconciliation_allocations (tenant_id, import_id, row_id, target_kind, target_id, bank_amount, target_amount, match_kind, confidence, created_by)
select pg_temp.id(1), pg_temp.id(201), pg_temp.id(202), 'expense_payment', payment.id, 80000, 80000, 'direct', 'high', pg_temp.id(91)
  from public.payroll_voucher_lines line join public.expense_payments payment on payment.expense_id = line.expense_id and payment.reversal_of_id is null
 where line.id = pg_temp.id(101) and not exists (select 1 from public.expense_payments undone where undone.reversal_of_id = payment.id);
set local session_replication_role = origin;
create temp table con_banco on commit drop as select pg_temp.libro() as libro;
select throws_ok($$ select pg_temp.deshace('hoy:sueldos:semana-1-resto') $$, '55000', 'wages_in_bank', 'la cartola ya lo mostró: esa plata salió');
select is(pg_temp.libro(), (select libro from con_banco), 'y no se deshace nada a medias');

-- 7. Sin medio de pago, y el conteo de caja -----------------------------------------------------------------------

update public.payroll_voucher_lines set payment_method = null, payment_method_id = null, payment_account_id = null where id = pg_temp.id(302);
select is((select p ? 'how' from jsonb_array_elements(pg_temp.ficha(3)->'people') p where p->>'name' like 'Dos%'), false, 'quien no tiene cómo se le paga, se ve');
select throws_ok(format('select pg_temp.paga(%L, 3, %L)', 'hoy:sueldos:sin-medio', pg_temp.todos(3)), '23514', 'wages_method_missing', 'y no se anota adivinando');
insert into public.cash_counts (id, tenant_id, cash_account_id, counted_at, counted_by, counted, expected, operation_key)
values (pg_temp.id(301), pg_temp.id(1), (pg_temp.medio('cash')).account_id, now(), pg_temp.id(91), 100000, 180000, 'prueba:conteo');
select is(pg_temp.dice(pg_temp.paga('hoy:sueldos:semana-3', 3, pg_temp.todos(3, 'Tres'))), 'partial 1 80000 0 190000', 'el efectivo se entregó antes de contar la caja');
select is((select expected::bigint || ' ' || (items->-1->>'title') || ' ' || (items->-1->>'late') from public.cash_counts where id = pg_temp.id(301)), '100000 Sueldo de Tres Prueba true', 'y el faltante del conteo queda explicado');
select is(pg_temp.deshace('hoy:sueldos:semana-3'), '1 confirmed', 'al deshacerlo');
select is((select expected::bigint || ' ' || (items->-1->>'title') from public.cash_counts where id = pg_temp.id(301)), '180000 Sueldo de Tres Prueba · deshecho', 'vuelve a faltar');

-- 7b. Cómo salió esta vez, si lo dice un comprobante --------------------------------------------------------------------

create temp table antes_de_transferir on commit drop as select pg_temp.libro() as libro;
create function pg_temp.con(p_people jsonb, p_more jsonb) returns jsonb language sql immutable as $$ select jsonb_agg(person || p_more) from jsonb_array_elements(p_people) person $$;
select is(pg_temp.dice(pg_temp.paga('hoy:sueldos:transferido', 3, pg_temp.con(pg_temp.todos(3, 'Tres'), '{"how": "transfer", "ref": " TRX-1 "}'))), 'partial 1 80000 0 190000', 'a quien se le paga en efectivo también se le puede transferir');
select is((select concat_ws(' ', method.code, payment.reference, payment.payment_account_id = (pg_temp.medio('transfer')).account_id)
             from public.payroll_money_operations operation cross join lateral jsonb_array_elements(operation.receipt->'expense_payments') paid
             join public.expense_payments payment on payment.id = coalesce(paid->>'payment_id', paid->>'id', paid->>'expense_payment_id')::uuid join public.payment_methods method on method.id = payment.payment_method_id
            where operation.tenant_id = pg_temp.id(1) and operation.operation_key = 'hoy:sueldos:transferido'), 'transfer TRX-1 t', 'sale del banco, con el número de la transferencia');
select is((select split_part(pg_temp.libro(), ' ', 4)::bigint - split_part(libro, ' ', 4)::bigint from antes_de_transferir), 0::bigint, 'y la caja no se mueve');
select is((select split_part(pg_temp.libro(), ' ', 2)::bigint - split_part(libro, ' ', 2)::bigint from antes_de_transferir), -80000::bigint, 'baja el banco');
select is(pg_temp.deshace('hoy:sueldos:transferido'), '1 confirmed', 'y se deshace igual');
select is(pg_temp.libro(), (select libro from antes_de_transferir), 'sin dejar nada');
select is(pg_temp.dice(pg_temp.paga('hoy:sueldos:sin-medio-dicho', 3, pg_temp.con(pg_temp.todos(3, 'Dos'), '{"how": "transfer"}'))), 'partial 1 90000 0 180000', 'quien no tenía cómo se le paga, con el comprobante sí');
select is(pg_temp.deshace('hoy:sueldos:sin-medio-dicho'), '1 confirmed', 'también se deshace');
select throws_ok(format('select pg_temp.paga(%L, 3, %L)', 'hoy:sueldos:cheque', pg_temp.con(pg_temp.todos(3, 'Tres'), '{"how": "cheque"}')), '22023', 'wages_invalid', 'un medio que no es ninguno de los dos');
select throws_ok(format('select pg_temp.paga(%L, 3, %L)', 'hoy:sueldos:ref-larga', pg_temp.con(pg_temp.todos(3, 'Tres'), jsonb_build_object('ref', repeat('9', 81)))), '22023', 'wages_invalid', 'ni un número sin fin');

-- 8. De dónde sale una cuenta -------------------------------------------------------------------------------------

create function pg_temp.asiento(p_day date, p_module text, p_debit text, p_credit text, p_amount numeric) returns void language plpgsql as $$
declare v uuid := gen_random_uuid();
begin
  insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, source_module, status, total_debit, total_credit)
  values (v, pg_temp.id(1), 'PAG-' || left(v::text, 8), p_day, 'Prueba', 'adjustment', p_module, 'posted', p_amount, p_amount);
  insert into public.journal_lines (tenant_id, entry_id, account_id, account_code, account_name, description, debit_amount, credit_amount)
  values (pg_temp.id(1), v, pg_temp.cuenta(p_debit), p_debit, p_debit, 'Prueba', p_amount, 0), (pg_temp.id(1), v, pg_temp.cuenta(p_credit), p_credit, p_credit, 'Prueba', 0, p_amount);
end $$;
create function pg_temp.mes(p_n integer) returns date language sql stable as $$ select (date_trunc('month', pg_temp.hoy()::timestamp) - make_interval(months => p_n))::date $$;
set local session_replication_role = replica;
-- Hace dos meses sobró a favor; el mes pasado se vendió más. Y en ese mes se pagó el anterior.
select pg_temp.asiento(pg_temp.mes(2) + 10, 'sales_invoices', '1130', '2150', 30000), pg_temp.asiento(pg_temp.mes(2) + 10, 'purchase_invoices', '2120', '2101', 45000),
       pg_temp.asiento(pg_temp.mes(1) + 10, 'sales_invoices', '1130', '2150', 120000), pg_temp.asiento(pg_temp.mes(1) + 12, 'purchase_invoices', '2120', '2101', 20000),
       pg_temp.asiento(pg_temp.mes(1) + 19, 'tax_payment', '2150', '1110', 7000);
insert into public.planned_bills (id, tenant_id, label, amount, first_on, every_months, account_id) values (pg_temp.id(401), pg_temp.id(1), 'Contador', 60000, pg_temp.mes(3) + 19, 1, pg_temp.cuenta('6801'));
insert into public.expenses (id, tenant_id, expense_number, supplier_name, issue_date, posting_status, payment_status, total_amount, subtotal)
values (pg_temp.id(402), pg_temp.id(1), 'GTO-PAG-1', 'Contador', (pg_temp.mes(1) + 18 + time '12:00') at time zone 'America/Santiago', 'posted', 'paid', 58000, 58000);
insert into public.expense_lines (tenant_id, expense_id, account_id, account_code, account_name, description, total)
values (pg_temp.id(1), pg_temp.id(402), pg_temp.cuenta('6801'), '6801', 'Contador', 'Contador', 58000);
set local session_replication_role = origin;
create function pg_temp.cuenta_de(p_key text) returns jsonb language plpgsql as $$
declare v jsonb; begin perform pg_temp.soy(1); v := public.bill_sheet_v1(p_key); perform pg_temp.soy(0); return v; end $$;
create temp table iva on commit drop as
  select bill.bill_key, bill.amount from public.bills_ahead_internal(pg_temp.id(1), pg_temp.hoy() + 70, now()) bill where bill.kind = 'vat' and bill.month = pg_temp.mes(1);
select is((select concat_ws(' ', f#>>'{vat,sales}', f#>>'{vat,purchases}', f#>>'{vat,carried}', f#>>'{last,amount}', (f#>>'{last,on}')::date - pg_temp.mes(1))
             from (select pg_temp.cuenta_de((select bill_key from iva)) f) x), '120000 20000 15000 7000 19', 'el IVA: ventas, compras, lo que venía a favor y cuánto fue el último');
select is((select ((f#>>'{vat,sales}')::integer - (f#>>'{vat,purchases}')::integer - (f#>>'{vat,carried}')::integer)::numeric from (select pg_temp.cuenta_de((select bill_key from iva)) f) x), (select amount from iva), 'y esas tres dan la cifra de la fila');
select is((select concat_ws(' ', f#>>'{last,amount}', (f#>>'{last,on}')::date - pg_temp.mes(1), f ? 'vat') from (select pg_temp.cuenta_de((select bill_key from public.bills_ahead_internal(pg_temp.id(1), pg_temp.hoy() + 70, now())
             where kind = 'planned' order by due_on desc limit 1)) f) x), '58000 18 f', 'lo que se anotó a mano muestra su último gasto');
select is(pg_temp.cuenta_de('vat:1999-01'), '{}'::jsonb, 'una que ya no está por pagar no trae nada');

select * from finish();
rollback;
