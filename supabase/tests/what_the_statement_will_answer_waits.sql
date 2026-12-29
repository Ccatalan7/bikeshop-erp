begin;
select no_plan();

-- Lo que la próxima cartola va a contestar no se pregunta (20261231020000). Necesita la forma de producción. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as $$ select ('5e850000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.a_las(p_day text, p_time text default '12:00') returns timestamptz language sql immutable as $$
  select (p_day || ' ' || p_time)::timestamp at time zone 'America/Santiago' $$;

-- Lo que decide, sin datos: vence el 20, la cartola llega hasta un día y se leyó otro.
create function pg_temp.dice(p_today text, p_through text default null, p_read text default null, p_late boolean default false) returns text language sql as $$
  select public.bill_statement_says_internal(p_today::date, '2026-12-20', p_late, p_through::date, p_read::date) $$;
select is(pg_temp.dice('2026-12-23', '2026-12-16', '2026-12-17'), 'ask', 'hasta tres días después de vencer se recuerda como siempre');
select is(pg_temp.dice('2026-12-24', '2026-12-16', '2026-12-17'), 'waits', 'desde el cuarto espera la cartola');
select is(pg_temp.dice('2026-12-29', '2026-12-24', '2026-12-28'), 'waits', 'una que llega antes del quinto día no contesta: pudo salir después');
select is(pg_temp.dice('2026-12-29', '2026-12-25', '2026-12-28'), 'missing', 'una que cubre los cinco días y no lo trae, sí: falta pagarlo');
select is(pg_temp.dice('2027-01-20', '2026-12-25', '2026-12-28'), 'missing', 'y se dice hasta que alguien conteste');
select is(pg_temp.dice('2026-12-29', '2026-12-28', '2026-12-29', true), 'waits', 'el IVA y lo anotado se pagan más tarde: se miran doce días');
select is(pg_temp.dice('2027-01-05', '2027-01-01', '2027-01-02', true), 'missing', 'y si no están se preguntan tres días');
select is(pg_temp.dice('2027-01-06', '2027-01-01', '2027-01-02', true), 'waits', 'después esperan la que sigue');
select is(pg_temp.dice('2027-01-20', '2026-12-16', '2026-12-17'), 'waits', 'a los 35 días sin cartola todavía espera');
select is(pg_temp.dice('2027-01-21', '2026-12-16', '2026-12-17'), 'ask', 'con uno más se pregunta igual: un correo que dejó de llegar no esconde un sueldo');
select is(pg_temp.dice('2026-12-29'), 'ask', 'sin ninguna cartola no hay qué esperar');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Cartola', 'cartola@example.invalid', 'America/Santiago', true), (pg_temp.id(2), 'Taller Vecino', 'vecino-cartola@example.invalid', 'America/Santiago', true),
  (pg_temp.id(3), 'Taller En Vivo', 'vivo-cartola@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(v.n), 'authenticated', 'authenticated', v.mail, '', now(), '{"account_type":"erp_staff"}', '{}', now(), now()
  from (values (91, 'duena-cartola@example.invalid'), (92, 'meson-cartola@example.invalid')) v(n, mail);
delete from public.user_profiles where user_id in (pg_temp.id(91), pg_temp.id(92));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(91), pg_temp.id(3), 'admin', '{"access_accounting":true}', true), (pg_temp.id(92), pg_temp.id(3), 'mechanic', '{}', true);
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(3), 'agent_today_owner', pg_temp.id(91)::text);

set local session_replication_role = replica;
delete from public.payment_methods where tenant_id in (pg_temp.id(1), pg_temp.id(2), pg_temp.id(3));
insert into public.payment_methods (id, tenant_id, code, name, account_id)
select pg_temp.id(10 + t), pg_temp.id(t), 'transfer', 'Transferencia', pg_temp.id(20 + t) from generate_series(1, 3) t;
-- La cartola de un taller hasta un día, leída otro. La cuenta es la de las transferencias, salvo que se diga otra.
create function pg_temp.cartola(p_n integer, p_tenant integer, p_through date, p_read timestamptz, p_account integer default null) returns void language sql as $$
  insert into public.bank_statement_imports (id, tenant_id, erp_account_id, file_sha256, created_by, created_at)
  values (pg_temp.id(p_n), pg_temp.id(p_tenant), pg_temp.id(coalesce(p_account, 20 + p_tenant)), lpad(p_n::text, 64, '0'), pg_temp.id(91), p_read);
  insert into public.bank_statement_rows (tenant_id, import_id, source_row_id, ordinal, direction, description, normalized_description, amount, balance, booking_date,
    source_page, source_line_start, source_line_end, fingerprint)
  select pg_temp.id(p_tenant), pg_temp.id(p_n), 'f' || d, d, 'credit', 'ABONO', 'abono', 1000, 1000, p_through - 2 + d, 1, d, d, lpad((p_n * 10 + d)::text, 64, '0') from generate_series(1, 2) d;
$$;
select pg_temp.cartola(101, 1, '2026-12-16', pg_temp.a_las('2026-12-17'));
-- Ni la del vecino ni la de otra cuenta dicen nada de estos pagos.
select pg_temp.cartola(102, 2, '2026-12-29', pg_temp.a_las('2026-12-29', '09:00')), pg_temp.cartola(103, 1, '2026-12-29', pg_temp.a_las('2026-12-29', '09:00'), 29);

insert into public.planned_bills (id, tenant_id, label, amount, first_on, every_months) values (pg_temp.id(31), pg_temp.id(1), 'Contador', 60000, '2026-12-20', 1);
insert into public.payroll_vouchers (id, tenant_id, voucher_number, period_start, period_end, total_amount, status) values
  (pg_temp.id(41), pg_temp.id(1), 'NOM-1', '2026-12-14', '2026-12-20', 200000, 'draft'), (pg_temp.id(42), pg_temp.id(1), 'NOM-2', '2026-12-21', '2026-12-27', 150000, 'draft');
insert into public.payroll_voucher_lines (id, tenant_id, voucher_id, employee_id, employee_name, worked_hours, hourly_rate, regular_amount, total_amount, payment_method, is_included) values
  (pg_temp.id(43), pg_temp.id(1), pg_temp.id(41), pg_temp.id(51), 'Uno', 50, 4000, 200000, 200000, 'transfer', true),
  (pg_temp.id(44), pg_temp.id(1), pg_temp.id(42), pg_temp.id(51), 'Uno', 50, 3000, 150000, 150000, 'transfer', true);
-- El arriendo, el 16 de cada mes; el de diciembre no aparece.
insert into public.expenses (id, tenant_id, expense_number, supplier_name, issue_date, posting_status, payment_status, total_amount, subtotal)
select pg_temp.id(60 + m), pg_temp.id(1), 'GTO-AR-' || m, 'Arriendo Prueba', pg_temp.a_las('2026-' || lpad(m::text, 2, '0') || '-16'), 'posted', 'paid', 400000, 400000 from generate_series(7, 11) m;
set local session_replication_role = origin;

create function pg_temp.lista(p_at timestamptz) returns text language sql as $$
  select coalesce(string_agg(concat_ws(' ', data#>>'{bill,title}', to_char((data#>>'{bill,on}')::date, 'DD-MM'), kind, grp, 'falta en la del ' || to_char((data#>>'{bill,missing}')::date, 'DD-MM')), ' / '
           order by (data#>>'{bill,on}')::date, data#>>'{bill,title}'), 'nada')
    from public.agent_today_bills_internal(pg_temp.id(1), null, p_at) $$;
create function pg_temp.espera(p_at timestamptz) returns text language sql as $$
  select coalesce((select concat_ws(' ', w->>'n', w->>'total', w->>'through') || ': ' || string_agg(item#>>'{bill,title}', ', ' order by n)
                     from jsonb_array_elements(w->'items') with ordinality x(item, n) group by w), 'nada')
    from (select public.agent_today_waiting_internal(pg_temp.id(1), p_at) as w) z $$;

-- Apagado, como siempre.
create temp table apagado on commit drop as select pg_temp.lista(pg_temp.a_las('2026-12-29')) as dice;
select is((select dice from apagado), 'Arriendo Prueba 16-12 bill_unclear calm / Contador 20-12 bill_unclear calm / Sueldos de la semana 21-12 bill_due first / Sueldos de la semana 28-12 bill_due first', 'sin el ajuste se pregunta todo, como antes');
select is(pg_temp.espera(pg_temp.a_las('2026-12-29')), 'nada', 'y nada espera');

insert into public.company_settings (tenant_id, key, value) select pg_temp.id(t), 'agent_today_statement_mode', 'on' from generate_series(1, 3) t;

select is(pg_temp.lista(pg_temp.a_las('2026-12-23')), 'Contador 20-12 bill_due first / Sueldos de la semana 21-12 bill_due first / Sueldos de la semana 28-12 bill_due calm', 'tres días después de vencer siguen a la vista, y lo que viene también');
select is(pg_temp.espera(pg_temp.a_las('2026-12-23')), '1 400000 2026-12-16: Arriendo Prueba', 'y el arriendo ya espera');
select is(pg_temp.lista(pg_temp.a_las('2026-12-29')), 'Sueldos de la semana 28-12 bill_due first', 'el 29 queda sólo la semana que venció ayer');
select is(pg_temp.espera(pg_temp.a_las('2026-12-29')), '3 660000 2026-12-16: Arriendo Prueba, Contador, Sueldos de la semana', 'lo demás espera la cartola, con su suma y hasta dónde llega la última');
select is((select item from jsonb_array_elements(public.agent_today_waiting_internal(pg_temp.id(1), pg_temp.a_las('2026-12-29'))->'items') item where item#>>'{bill,title}' = 'Contador'),
  jsonb_build_object('key', 'bill:planned:' || pg_temp.id(31) || ':2026-12-20', 'kind', 'bill_unclear', 'group', 'calm', 'audience', 'owner',
    'bill', jsonb_build_object('key', 'planned:' || pg_temp.id(31) || ':2026-12-20', 'kind', 'planned', 'title', 'Contador', 'amount', 60000, 'on', '2026-12-20')),
  'cada uno con la misma forma que en la lista: se contesta igual');
select is(pg_temp.lista(pg_temp.a_las('2027-01-03')), 'nada', 'el domingo no queda ninguno');
select is(pg_temp.espera(pg_temp.a_las('2027-01-03')), '3 810000 2026-12-16: Arriendo Prueba, Contador, Sueldos de 2 semanas', 'y dos semanas de sueldos son una sola fila; el arriendo de diciembre sigue aunque sea enero');

-- Llega la cartola hasta el 30, leída el 31: ninguno está.
set local session_replication_role = replica;
select pg_temp.cartola(104, 1, '2026-12-30', pg_temp.a_las('2026-12-31', '08:00'));
set local session_replication_role = origin;
select is(pg_temp.lista(pg_temp.a_las('2026-12-31')), 'Arriendo Prueba 16-12 bill_due first falta en la del 30-12 / Sueldos de la semana 21-12 bill_due first falta en la del 30-12 / Sueldos de la semana 28-12 bill_due first',
  'lo que la cartola ya cubre y no trae vuelve arriba');
select is(pg_temp.espera(pg_temp.a_las('2026-12-31')), '1 60000 2026-12-30: Contador', 'el contador sigue esperando: se paga hasta doce días después');
select is(pg_temp.lista(pg_temp.a_las('2027-01-10')), 'Arriendo Prueba 16-12 bill_due first falta en la del 30-12 / Sueldos de la semana 21-12 bill_due first falta en la del 30-12', 'un sueldo que falta se dice hasta que alguien conteste');

-- La nómina se paga: no queda en ninguna parte.
set local session_replication_role = replica;
update public.payroll_vouchers set status = 'paid', paid_at = pg_temp.a_las('2026-12-28') where id = pg_temp.id(41);
select pg_temp.cartola(105, 1, '2027-01-13', pg_temp.a_las('2027-01-14', '08:00'));
set local session_replication_role = origin;
select is(pg_temp.lista(pg_temp.a_las('2027-01-14')), 'Arriendo Prueba 16-12 bill_due first falta en la del 13-01 / Contador 20-12 bill_due first falta en la del 13-01 / Sueldos de la semana 28-12 bill_due first falta en la del 13-01 / Arriendo Prueba 16-01 bill_due calm',
  'la que sigue ya contesta por el contador');
select is(pg_temp.lista(pg_temp.a_las('2027-01-18')), 'Sueldos de la semana 28-12 bill_due first falta en la del 13-01 / Contador 20-01 bill_due calm',
  'a los tres días el contador vuelve a esperar, y el de enero se recuerda');
select ok(pg_temp.espera(pg_temp.a_las('2027-01-18')) like '1 60000 2027-01-13: Contador', 'en la línea cerrada');

-- Sin cartola por más de un mes, nada queda escondido.
select is(pg_temp.espera(pg_temp.a_las('2027-02-18')), 'nada', 'a los 36 días no espera nada');
select ok(pg_temp.lista(pg_temp.a_las('2027-02-18')) like '%Contador 20-12 bill_unclear calm%', 'y se pregunta como antes');

-- Una semana que nadie guardó no tiene con qué calzar: se sigue preguntando.
insert into public.employees (id, tenant_id, first_name, last_name, hourly_rate, hire_date) values (pg_temp.id(52), pg_temp.id(2), 'Dos', 'Prueba', 4000, '2026-01-01');
set local session_replication_role = replica;
insert into public.attendances (id, tenant_id, employee_id, check_in, check_out, worked_hours) values
  (pg_temp.id(53), pg_temp.id(2), pg_temp.id(52), pg_temp.a_las('2026-12-16', '10:30'), pg_temp.a_las('2026-12-16', '18:30'), 8);
set local session_replication_role = origin;
select is((select string_agg(concat_ws(' ', data#>>'{bill,title}', data#>>'{bill,amount}', grp), ' / ') from public.agent_today_bills_internal(pg_temp.id(2), null, pg_temp.a_las('2026-12-25')) where data#>>'{bill,kind}' = 'wages'),
  'Sueldos de la semana 32000 first', 'las horas marcadas de una semana sin nómina no se esconden');

-- En «Hoy», con el reloj de verdad.
create function pg_temp.hoy() returns date language sql as $$ select (now() at time zone 'America/Santiago')::date $$;
create function pg_temp.entra(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(p_n))::text, true), set_config('request.jwt.claim.sub', pg_temp.id(p_n)::text, true) $$;
insert into public.planned_bills (id, tenant_id, label, amount, first_on) values (pg_temp.id(32), pg_temp.id(3), 'Contador', 60000, pg_temp.hoy() - 6), (pg_temp.id(33), pg_temp.id(3), 'Seguro', 30000, pg_temp.hoy() - 5);
select pg_temp.entra(91);
create temp table antes on commit drop as select public.agent_today_v1() as hoy;
select is((select hoy->'waiting' from antes), 'null'::jsonb, 'sin cartolas no espera nada');
select is((select count(*) from antes, jsonb_array_elements(hoy->'items') item where item->>'kind' = 'bill_unclear'), 2::bigint, 'y los dos se preguntan');
set local session_replication_role = replica;
select pg_temp.cartola(106, 3, pg_temp.hoy() - 9, now() - interval '8 days');
set local session_replication_role = origin;
create temp table despues on commit drop as select public.agent_today_v1() as hoy;
select is((select concat_ws(' ', hoy#>>'{waiting,n}', hoy#>>'{waiting,total}', hoy#>>'{waiting,through}') from despues), '2 90000 ' || (pg_temp.hoy() - 9), 'con una, la dueña los ve en la línea cerrada');
select is((select count(*) from despues, jsonb_array_elements(hoy->'items') item where item->>'kind' like 'bill%'), 0::bigint, 'y no en la lista');
select is((select string_agg(distinct coalesce(i.outcome, 'abierta'), ' ') from public.agent_today_items i where i.tenant_id = pg_temp.id(3) and i.kind = 'bill_unclear'), 'moved', 'dejaron de ser de hoy: nadie las hizo');
select is((select count(*) from despues, jsonb_array_elements(hoy->'done') item), 0::bigint, 'así que no salen en «Hecho hoy»');
select is((public.settle_bill_v1('planned:' || pg_temp.id(32) || ':' || (pg_temp.hoy() - 6), 50000, pg_temp.hoy() - 6, 'bank')->>'replayed')::boolean, false, 'se contesta a mano igual que antes');
select is((select concat_ws(' ', w->>'n', w->>'total') from (select public.agent_today_v1()->'waiting' as w) z), '1 30000', 'y sale de la línea');
insert into public.agent_today_marks (tenant_id, item_key, kind, decision, actor) select pg_temp.id(3), 'bill:planned:' || pg_temp.id(33) || ':' || (pg_temp.hoy() - 5), 'bill_unclear', 'dismissed', pg_temp.id(91);
select is((select public.agent_today_v1()->'waiting'), 'null'::jsonb, '«No corresponde» también');
select pg_temp.entra(92);
select is((select public.agent_today_v1()->'waiting'), 'null'::jsonb, 'a quien no ve los pagos no le llega');

select ok(not exists (select 1 from unnest(array['anon', 'authenticated', 'service_role']) r
                        cross join unnest(array['agent_today_statement_mode_internal(uuid)', 'bank_statement_through_internal(uuid, timestamptz)', 'agent_today_waiting_internal(uuid, timestamptz)',
                                                'agent_today_bills_all_internal(uuid, timestamptz)', 'bill_statement_says_internal(date, date, boolean, date, date)', 'agent_today_bills_internal(uuid, uuid, timestamptz)']) f
                       where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')), 'ninguna sesión llama a las piezas de adentro');

select * from finish();
rollback;
