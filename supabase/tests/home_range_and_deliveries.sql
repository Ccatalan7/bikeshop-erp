-- El tramo por defecto del Inicio y las entregas por día (20261218090000), y la base
-- contable por defecto (20261219053719). Datos sintéticos, con rollback.
--   * Cada persona guarda su tramo en su taller; nadie más lo lee.
--   * Sólo el tramo a elección lleva fechas.
--   * La base tiene su propia estrella: marcar una no toca la otra.
--   * Las entregas se cuentan por día del taller, sin trabajos de prueba ni de otro taller.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('ba5e0000-0000-4000-8000-000000000101', 'Taller Tramo', 'tramo@example.invalid', 'America/Santiago', true),
  ('ba5e0000-0000-4000-8000-000000000102', 'Otro Tramo', 'otro-tramo@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('ba5e0000-0000-4000-8000-000000000191', 'authenticated', 'authenticated', 'admin-tramo@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('ba5e0000-0000-4000-8000-000000000192', 'authenticated', 'authenticated', 'meca-tramo@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('ba5e0000-0000-4000-8000-000000000193', 'authenticated', 'authenticated', 'otro-tramo@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id::text like 'ba5e0000-0000-4000-8000-0000000001%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('ba5e0000-0000-4000-8000-000000000191', 'ba5e0000-0000-4000-8000-000000000101', 'admin', '{}', true),
  ('ba5e0000-0000-4000-8000-000000000192', 'ba5e0000-0000-4000-8000-000000000101', 'mechanic', '{}', true),
  ('ba5e0000-0000-4000-8000-000000000193', 'ba5e0000-0000-4000-8000-000000000102', 'admin', '{}', true);

create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', 'ba5e0000-0000-4000-8000-000000000' || p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce('ba5e0000-0000-4000-8000-000000000' || p_user, ''), true);
$$;
create function pg_temp.t(n text default '1') returns uuid language sql immutable as $$ select ('ba5e0000-0000-4000-8000-00000000010' || n)::uuid $$;
create function pg_temp.hoy() returns date language sql stable as $$ select (now() at time zone 'America/Santiago')::date $$;
-- Las once de la mañana de un día del taller.
create function pg_temp.a_las_once(p_day date) returns timestamptz language sql stable as $$
  select (p_day + time '11:00') at time zone 'America/Santiago' $$;

set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, is_active) values
  ('ba5e0000-0000-4000-8000-000000000151', pg_temp.t(), 'Ana Ejemplo', true),
  ('ba5e0000-0000-4000-8000-000000000152', pg_temp.t(), 'Test Uno', true),
  ('ba5e0000-0000-4000-8000-000000000153', pg_temp.t('2'), 'Beto Ejemplo', true);
-- Dos entregas hace dos días, una ayer, una de prueba ayer y una del otro taller ayer.
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, workflow_kind, intake_kind,
  status, priority, total_cost, is_paid, created_at, status_updated_at, completed_at, delivered_at)
select v.id::uuid, v.tenant, 'PG-T-' || right(v.id, 2), v.customer::uuid, 'service', 'service', 'bike',
       'ENTREGADO', 'NORMAL', 9000, true, v.delivered - interval '3 days', v.delivered, v.delivered, v.delivered
  from (values
    ('ba5e0000-0000-4000-8000-000000000141', pg_temp.t(), 'ba5e0000-0000-4000-8000-000000000151', pg_temp.a_las_once(pg_temp.hoy() - 2)),
    ('ba5e0000-0000-4000-8000-000000000142', pg_temp.t(), 'ba5e0000-0000-4000-8000-000000000151', pg_temp.a_las_once(pg_temp.hoy() - 2)),
    ('ba5e0000-0000-4000-8000-000000000143', pg_temp.t(), 'ba5e0000-0000-4000-8000-000000000151', pg_temp.a_las_once(pg_temp.hoy() - 1)),
    ('ba5e0000-0000-4000-8000-000000000144', pg_temp.t(), 'ba5e0000-0000-4000-8000-000000000152', pg_temp.a_las_once(pg_temp.hoy() - 1)),
    ('ba5e0000-0000-4000-8000-000000000145', pg_temp.t('2'), 'ba5e0000-0000-4000-8000-000000000153', pg_temp.a_las_once(pg_temp.hoy() - 1))
  ) v(id, tenant, customer, delivered);
set local session_replication_role = origin;

-- 1. Quién puede -------------------------------------------------------------------

select ok(has_function_privilege('authenticated', 'public.home_preferences_v1()', 'execute'), 'una sesión lee su Inicio');
select ok(has_function_privilege('authenticated', 'public.home_chart_range_set_v1(text, date, date)', 'execute'), 'una sesión guarda su tramo');
select ok(has_function_privilege('authenticated', 'public.home_money_basis_set_v1(text)', 'execute'), 'una sesión guarda su base');
select ok(has_function_privilege('authenticated', 'public.home_deliveries_v1(date, date)', 'execute'), 'una sesión lee las entregas');
select ok(not has_function_privilege('anon', 'public.home_chart_range_set_v1(text, date, date)', 'execute'), 'anon no guarda nada');
select ok(not has_function_privilege('anon', 'public.home_money_basis_set_v1(text)', 'execute'), 'tampoco la base');
select ok(not has_function_privilege('authenticated', 'public.home_deliveries_internal(uuid, date, date)', 'execute'),
  'la lectura interna no se llama desde afuera');
select ok(not has_table_privilege('authenticated', 'public.home_preferences', 'select'), 'la tabla no se lee directo');
select throws_ok($$ select public.home_preferences_v1() $$, '42501', 'home_preferences_forbidden', 'sin sesión no se lee el tramo');
select throws_ok($$ select public.home_money_basis_set_v1('cash') $$, '42501', 'home_preferences_forbidden', 'sin sesión no se guarda la base');
select throws_ok($$ select public.home_deliveries_v1(current_date - 1, current_date) $$, '42501', 'home_deliveries_forbidden',
  'sin sesión no se leen las entregas');

-- 2. El tramo de cada persona -------------------------------------------------------

select pg_temp.entra('191');
select is(public.home_preferences_v1(), '{}'::jsonb, 'sin estrella, nada guardado: la app parte en seis meses');
select is(public.home_chart_range_set_v1('year')->>'chartRange', 'year', 'marca doce meses');
select is(public.home_preferences_v1(), '{"chartRange": "year"}'::jsonb, 'y lo lee de vuelta, sin fechas');
select is(public.home_chart_range_set_v1('custom', date '2026-11-01', date '2026-11-30'),
  '{"chartRange": "custom", "from": "2026-11-01", "to": "2026-11-30"}'::jsonb, 'un tramo a elección guarda sus fechas');
select is(public.home_chart_range_set_v1('week', date '2026-11-01', date '2026-11-30'), '{"chartRange": "week"}'::jsonb,
  'otro tramo no arrastra fechas');
select is(public.home_preferences_v1(), '{"chartRange": "week"}'::jsonb, 'queda el último');
select throws_ok($$ select public.home_chart_range_set_v1('decade') $$, '22023', 'Invalid home chart range', 'un tramo que no existe');
select throws_ok($$ select public.home_chart_range_set_v1('custom', date '2026-11-30', date '2026-11-01') $$, '22023',
  'Invalid home chart dates', 'fechas al revés');
select throws_ok($$ select public.home_chart_range_set_v1('custom') $$, '22023', 'Invalid home chart dates', 'a elección sin fechas');

select pg_temp.entra('192');
select is(public.home_preferences_v1(), '{}'::jsonb, 'otra persona del mismo taller no ve la estrella de la primera');
select is(public.home_chart_range_set_v1('today')->>'chartRange', 'today', 'y marca la suya');
select pg_temp.entra('191');
select is(public.home_preferences_v1(), '{"chartRange": "week"}'::jsonb, 'la de la primera sigue igual');

-- 3. La base de cada persona --------------------------------------------------------

select is(public.home_money_basis_set_v1('accrual'), '{"moneyBasis": "accrual"}'::jsonb, 'marca devengado');
select is(public.home_preferences_v1(), '{"chartRange": "week", "moneyBasis": "accrual"}'::jsonb, 'y su tramo sigue igual');
select is(public.home_chart_range_set_v1('year')->>'chartRange', 'year', 'marca otro tramo');
select is(public.home_preferences_v1(), '{"chartRange": "year", "moneyBasis": "accrual"}'::jsonb, 'y su base sigue igual');
select is(public.home_money_basis_set_v1('cash')->>'moneyBasis', 'cash', 'vuelve a efectivo');
select is(public.home_preferences_v1(), '{"chartRange": "year", "moneyBasis": "cash"}'::jsonb, 'queda la última');
select throws_ok($$ select public.home_money_basis_set_v1('devengado') $$, '22023', 'Invalid home money basis', 'una base que no existe');
select throws_ok($$ select public.home_money_basis_set_v1(null) $$, '22023', 'Invalid home money basis', 'sin base');
select is(public.home_preferences_v1(), '{"chartRange": "year", "moneyBasis": "cash"}'::jsonb, 'un error no cambia nada');

select pg_temp.entra('192');
select is(public.home_preferences_v1(), '{"chartRange": "today"}'::jsonb, 'otra persona del mismo taller no ve la base de la primera');
select pg_temp.entra('193');
select is(public.home_preferences_v1(), '{}'::jsonb, 'en el otro taller no hay nada guardado');
select is(public.home_money_basis_set_v1('accrual')->>'moneyBasis', 'accrual', 'quien parte por la base');
select is(public.home_preferences_v1(), '{"chartRange": "six", "moneyBasis": "accrual"}'::jsonb, 'queda con los seis meses de siempre');

-- 4. Entregas por día ---------------------------------------------------------------

select pg_temp.entra('191');
select is(jsonb_array_length(public.home_deliveries_v1(pg_temp.hoy() - 6, pg_temp.hoy())), 7, 'un día por fila, los dos extremos incluidos');
select is((select (day->>'count')::int from jsonb_array_elements(public.home_deliveries_v1(pg_temp.hoy() - 6, pg_temp.hoy())) day
            where (day->>'day')::date = pg_temp.hoy() - 2), 2, 'dos entregas hace dos días');
select is((select (day->>'count')::int from jsonb_array_elements(public.home_deliveries_v1(pg_temp.hoy() - 6, pg_temp.hoy())) day
            where (day->>'day')::date = pg_temp.hoy() - 1), 1, 'ayer, una: sin la de prueba ni la del otro taller');
select is((select sum((day->>'count')::int) from jsonb_array_elements(public.home_deliveries_v1(pg_temp.hoy() - 6, pg_temp.hoy())) day)::int,
  3, 'la semana suma tres');
select throws_ok($$ select public.home_deliveries_v1(current_date, current_date - 1) $$, '22023',
  'Invalid home deliveries range', 'fechas al revés');
select throws_ok($$ select public.home_deliveries_v1(current_date - 200, current_date) $$, '22023',
  'Invalid home deliveries range', 'más de tres meses no se pide');

select pg_temp.entra('193');
select is((select sum((day->>'count')::int) from jsonb_array_elements(public.home_deliveries_v1(pg_temp.hoy() - 6, pg_temp.hoy())) day)::int,
  1, 'el otro taller cuenta sólo la suya');

select * from finish();
rollback;
