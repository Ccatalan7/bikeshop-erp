begin;
select no_plan();

-- El sueldo por pagar descuenta el anticipo vigente, con el reparto de `PayrollAdvanceProjection`
-- (lo que Nóminas muestra en «A pagar»), y la hora vale lo que dice la nómina de su semana.
-- Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('ad7a0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Anticipo', 'anticipo@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-anticipo@example.invalid', 'America/Santiago', true);
set local session_replication_role = replica;
insert into public.employees (id, tenant_id, first_name, last_name, hourly_rate, status) values
  (pg_temp.id(11), pg_temp.id(1), 'Uno', 'Prueba', 3000, 'active'),
  (pg_temp.id(12), pg_temp.id(1), 'Dos', 'Prueba', 5000, 'active');

create function pg_temp.semana(p_n integer, p_monday date, p_status text, p_uno numeric, p_dos numeric) returns void language sql as $$
  insert into public.payroll_vouchers (id, tenant_id, voucher_number, period_start, period_end, total_amount, status)
  values (pg_temp.id(p_n), pg_temp.id(1), 'ANT-' || p_n, p_monday, p_monday + 6, p_uno + p_dos, p_status);
  insert into public.payroll_voucher_lines (id, tenant_id, voucher_id, employee_id, employee_name, worked_hours, hourly_rate, regular_amount, total_amount, payment_method, is_included) values
    (pg_temp.id(p_n * 10 + 1), pg_temp.id(1), pg_temp.id(p_n), pg_temp.id(11), 'Uno', 10, p_uno / 10, p_uno, p_uno, 'transfer', true),
    (pg_temp.id(p_n * 10 + 2), pg_temp.id(1), pg_temp.id(p_n), pg_temp.id(12), 'Dos', 10, p_dos / 10, p_dos, p_dos, 'transfer', true);
$$;
create function pg_temp.anticipo(p_tenant integer, p_person integer, p_amount numeric, p_applied numeric, p_status text, p_at timestamptz) returns void language sql as $$
  insert into public.employee_advances (tenant_id, employee_id, amount, amount_applied, status, paid_at)
  values (pg_temp.id(p_tenant), pg_temp.id(p_person), p_amount, p_applied, p_status, p_at) $$;
create function pg_temp.debe(p_at text) returns text language sql as $$
  select coalesce(string_agg(to_char(week, 'DD-MM') || ' ' || round(amount) || case when estimated then ' estimado' else '' end, ' / ' order by week), 'nada')
    from public.wages_owed_internal(pg_temp.id(1), p_at::timestamp at time zone 'America/Santiago') $$;

-- 1. Una semana guardada y un anticipo.
select pg_temp.semana(21, '2026-11-02', 'draft', 40000, 50000);
select is(pg_temp.debe('2026-11-09 10:00'), '02-11 90000', 'sin anticipos se debe la semana completa');
select pg_temp.anticipo(1, 11, 15000, 0, 'open', '2026-11-06 00:00-03');
select is(pg_temp.debe('2026-11-09 10:00'), '02-11 75000', 'el anticipo vigente ya salió de la caja');
select is(pg_temp.debe('2026-11-05 10:00'), '02-11 90000', 'mirada desde antes de entregarlo, no descuenta');
select pg_temp.anticipo(1, 12, 9000, 0, 'open', '2026-11-09 09:00-03');
select is(pg_temp.debe('2026-11-09 10:00'), '02-11 75000', 'el que se entregó después del cierre no es de esa semana');
select pg_temp.anticipo(1, 11, 8000, 8000, 'applied', '2026-11-04 12:00-03');
select pg_temp.anticipo(1, 11, 8000, 0, 'voided', '2026-11-04 12:00-03');
select pg_temp.anticipo(2, 11, 8000, 0, 'open', '2026-11-04 12:00-03');
select is(pg_temp.debe('2026-11-09 10:00'), '02-11 75000', 'ni el aplicado, ni el anulado, ni el de otro taller');

-- 2. Lo que sobra pasa a la semana siguiente, y cada peso cuenta una vez.
select pg_temp.semana(22, '2026-11-09', 'confirmed', 20000, 30000);
select is(pg_temp.debe('2026-11-16 10:00'), '02-11 75000 / 09-11 41000', 'el del lunes descuenta la semana que sigue');
select pg_temp.anticipo(1, 11, 32000, 0, 'open', '2026-11-08 12:00-03');
select is(pg_temp.debe('2026-11-16 10:00'), '02-11 50000 / 09-11 34000', 'uno grande cubre su semana y el resto baja la otra');
select pg_temp.anticipo(1, 11, 100000, 60000, 'partially_applied', '2026-11-15 12:00-03');
select is(pg_temp.debe('2026-11-16 10:00'), '02-11 50000 / 09-11 21000', 'de uno a medio aplicar cuenta sólo el saldo, y nadie queda bajo cero');

-- 3. Pagada vale cero, y sin guardar valen las horas menos el anticipo.
update public.payroll_vouchers set status = 'paid', paid_at = '2026-11-16 09:00-03' where tenant_id = pg_temp.id(1);
update public.employee_advances set status = 'applied', amount_applied = amount where status <> 'voided' and tenant_id = pg_temp.id(1);
select is(pg_temp.debe('2026-11-16 10:00'), '09-11 0', 'pagada, no se debe nada');
insert into public.attendances (id, tenant_id, employee_id, check_in, check_out, worked_hours, status) values
  (pg_temp.id(31), pg_temp.id(1), pg_temp.id(11), '2026-11-17 10:00-03', '2026-11-17 20:00-03', 10, 'completed'),
  (pg_temp.id(32), pg_temp.id(1), pg_temp.id(12), '2026-11-18 10:00-03', '2026-11-18 14:00-03', 4, 'completed');
select is(pg_temp.debe('2026-11-23 10:00'), '16-11 50000 estimado', 'sin guardar, las horas marcadas');
select pg_temp.anticipo(1, 12, 25000, 0, 'open', '2026-11-20 12:00-03');
select is(pg_temp.debe('2026-11-23 10:00'), '16-11 30000 estimado', 'y el anticipo no pasa a otra persona');
select pg_temp.anticipo(1, 11, 30000, 0, 'open', '2026-11-20 12:00-03');
select is(pg_temp.debe('2026-11-23 10:00'), '16-11 0 estimado', 'todo adelantado vale cero, no el promedio');

-- 4. La hora vale lo que se pagó esa semana.
select is(public.worked_hour_rate_internal(pg_temp.id(1), pg_temp.id(11), '2026-11-10'), 2000::numeric, 'la semana guardada manda');
select is(public.worked_hour_rate_internal(pg_temp.id(1), pg_temp.id(11), '2026-11-17'), 3000::numeric, 'sin guardar, la ficha');
select is(public.worked_hour_rate_internal(pg_temp.id(2), pg_temp.id(11), '2026-11-10'), 0::numeric, 'nada de otro taller');
update public.payroll_vouchers set status = 'voided' where id = pg_temp.id(22);
select is(public.worked_hour_rate_internal(pg_temp.id(1), pg_temp.id(11), '2026-11-10'), 3000::numeric, 'una anulada no cuenta');
select ok(not has_function_privilege('authenticated', 'public.worked_hour_rate_internal(uuid,uuid,date)', 'execute')
  and not has_function_privilege('anon', 'public.worked_hour_rate_internal(uuid,uuid,date)', 'execute'), 'una sesión no pregunta cuánto gana otra persona');

select * from finish();
rollback;
