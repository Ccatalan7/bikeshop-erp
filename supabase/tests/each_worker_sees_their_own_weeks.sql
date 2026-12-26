begin;
select no_plan();

-- Cada trabajador ve sus horas y su pago, y sólo los suyos (20261226190000 y 20261226233000). Necesita la forma de
-- producción: scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('3e3a0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.monday() returns date language sql stable as
$$ select date_trunc('week', now() at time zone 'America/Santiago')::date $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Semanas', 'duenio-semanas@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-semanas@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(11, 13) n;
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(11, 13) n);
insert into public.employees (id, tenant_id, employee_number, first_name, last_name, status, hire_date, hourly_rate, user_id) values
  (pg_temp.id(21), pg_temp.id(1), 'S-21', 'Persona', 'Uno', 'active', '2020-01-01', 1000, pg_temp.id(11)),
  (pg_temp.id(22), pg_temp.id(1), 'S-22', 'Persona', 'Dos', 'active', '2020-01-01', 9000, pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.id(11), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(21)),
  (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(22)),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{}', true, null);

create function pg_temp.shift(p_who integer, p_day date, p_hours numeric) returns void language sql as $$
  insert into public.attendances (tenant_id, employee_id, check_in, check_out, status)
  values (pg_temp.id(1), pg_temp.id(p_who), (p_day + time '10:00') at time zone 'America/Santiago',
          (p_day + time '10:00') at time zone 'America/Santiago' + make_interval(mins => (p_hours * 60)::integer), 'completed');
$$;
create function pg_temp.voucher(p_n integer, p_who integer, p_monday date, p_status text, p_hours numeric, p_rate numeric) returns void language plpgsql as $$
begin
  insert into public.payroll_vouchers (id, tenant_id, voucher_number, period_start, period_end, period_label, total_hours, total_amount, employee_count, status, paid_at)
  values (pg_temp.id(p_n), pg_temp.id(1), 'SEM-' || p_n, p_monday, p_monday + 6, 'x', p_hours, p_hours * p_rate, 1, 'draft', null);
  insert into public.payroll_voucher_lines (tenant_id, voucher_id, employee_id, employee_name, worked_hours, overtime_hours, hourly_rate, overtime_rate, regular_amount, overtime_amount, total_amount, is_included)
  values (pg_temp.id(1), pg_temp.id(p_n), pg_temp.id(p_who), 'Persona', p_hours, 0, p_rate, p_rate * 1.5, p_hours * p_rate, 0, p_hours * p_rate, true);
  if p_status <> 'draft' then
    update public.payroll_vouchers set status = p_status, paid_at = (p_monday + 7 + time '12:00') at time zone 'America/Santiago' where id = pg_temp.id(p_n);
  end if;
end $$;

-- Hace tres semanas: pagada, con otra cifra que la marcada. Hace dos: en borrador. La pasada: sin guardar.
select pg_temp.shift(21, pg_temp.monday() - 21, 8.12), pg_temp.shift(21, pg_temp.monday() - 19, 8.0);
select pg_temp.voucher(31, 21, pg_temp.monday() - 21, 'paid', 16.5, 1100);
select pg_temp.shift(21, pg_temp.monday() - 14, 10.0);
select pg_temp.voucher(32, 21, pg_temp.monday() - 14, 'draft', 7.0, 1000);
select pg_temp.shift(21, pg_temp.monday() - 7, 20.26);
select pg_temp.shift(21, pg_temp.monday(), 0.5);
-- Lo de otra persona.
select pg_temp.shift(22, pg_temp.monday() - 7, 40);

create function pg_temp.weeks(p_who integer, p_weeks integer default 13) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', pg_temp.id(p_who), 'role', 'authenticated')::text, true),
          set_config('request.jwt.claim.sub', pg_temp.id(p_who)::text, true);
  set local role authenticated;
  v := public.my_work_weeks_v1(p_weeks);
  reset role;
  perform set_config('request.jwt.claims', '', true), set_config('request.jwt.claim.sub', '', true);
  return v;
end $$;
create temp table mine as select pg_temp.weeks(11) as v;

select is(jsonb_array_length(v -> 'weeks'), 4, 'desde su primera semana, no trece vacías') from mine;
select is(v #>> '{weeks,0,state}', 'paid', 'la pagada') from mine;
select is((v #>> '{weeks,0,hours}')::numeric, 16.5, 'vale lo de su nómina, no lo marcado') from mine;
select is((v #>> '{weeks,0,amount}')::numeric, 18150::numeric, 'y su plata también') from mine;
select is((v #>> '{weeks,0,paidOn}')::date, pg_temp.monday() - 14, 'con el día en que se pagó') from mine;
select is((v #>> '{weeks,1,hours}')::numeric || ' ' || (v #>> '{weeks,1,amount}')::numeric || ' ' || (v #>> '{weeks,1,state}'),
  '7.0 7000.00 due', 'un borrador ya dice lo que se va a pagar, con sus ajustes') from mine;
select is((v #>> '{weeks,2,hours}')::numeric || ' ' || (v #>> '{weeks,2,amount}')::numeric, '20.3 20300', 'sin guardar, igual, con un decimal') from mine;
select is((v #>> '{weeks,3,state}'), 'running', 'la de ahora va en curso') from mine;
select is(jsonb_array_length(v -> 'days'), 7, 'los siete días de esta semana') from mine;
select is((v #>> '{days,0,hours}')::numeric, 0.5, 'con lo del lunes') from mine;
select is((v ->> 'usualHours')::numeric, 16.5, 'su semana habitual es la del medio') from mine;
select is(v ->> 'openSince', null, 'sin turno abierto') from mine;

-- La semana en curso no la fija un borrador: sigue sumando.
select pg_temp.voucher(33, 21, pg_temp.monday(), 'draft', 30.0, 1000);
select is((pg_temp.weeks(11) #>> '{weeks,3,hours}')::numeric, 0.5, 'la de ahora sale de las marcas');

-- Un turno abierto hoy.
insert into public.attendances (tenant_id, employee_id, check_in, status)
values (pg_temp.id(1), pg_temp.id(21), date_trunc('minute', now()), 'ongoing');
select is((pg_temp.weeks(11) ->> 'openSince')::timestamptz, date_trunc('minute', now()), 'el turno abierto dice desde cuándo');

-- Cada uno lo suyo.
select is((select sum((w ->> 'hours')::numeric) from jsonb_array_elements(pg_temp.weeks(12) -> 'weeks') w), 40.0, 'otra persona ve sólo lo de ella');
select is(pg_temp.weeks(13), null, 'una cuenta sin ficha no recibe nada');
update public.employees set status = 'inactive' where id = pg_temp.id(22);
select is(pg_temp.weeks(12), null, 'ni quien ya no trabaja aquí');
select throws_ok('select pg_temp.weeks(11, 0)', '22023', null, 'una cantidad de semanas imposible se rechaza');
select is(has_function_privilege('anon', 'public.my_work_weeks_v1(integer)', 'execute'), false, 'sin sesión no se llama');

select * from finish();
rollback;
