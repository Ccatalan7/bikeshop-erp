begin;
select no_plan();

-- Cuántas bicis alcanzan a quedar listas en lo que queda del día (20261231222000). Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado, en diciembre de 2026 (Chile, -03).
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['public.workshop_day_fit_internal(uuid, timestamptz)', 'public.workshop_day_fit_v1()']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, f::regprocedure, 'execute')), 'public.workshop_day_fit_v1(): authenticated', 'sólo el equipo, y sólo la suya');

set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('0d1a0000-0000-4000-8000-000000000001', 'Taller del Día', 'dia@example.invalid', 'America/Santiago', true),
  ('0d1a0000-0000-4000-8000-000000000002', 'Taller Ajeno', 'dia-ajeno@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id::uuid, 'authenticated', 'authenticated', v.mail, '', now(), '{}', '{}', now(), now()
  from (values ('0d1a0000-0000-4000-8000-000000000091', 'equipo-dia@example.invalid'), ('0d1a0000-0000-4000-8000-000000000092', 'ajeno-dia@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id::text like '0d1a0000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('0d1a0000-0000-4000-8000-000000000091', '0d1a0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('0d1a0000-0000-4000-8000-000000000092', '0d1a0000-0000-4000-8000-000000000002', 'admin', '{}', true);
insert into public.website_settings (tenant_id, key, value)
select '0d1a0000-0000-4000-8000-000000000001'::uuid, 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text from generate_series(1, 5) d;
delete from public.job_statuses where tenant_id = '0d1a0000-0000-4000-8000-000000000001';
insert into public.job_statuses (id, tenant_id, name, code, phase, sort_order, is_system, is_active) values
  ('0d1a0000-0000-4000-8000-000000000501', '0d1a0000-0000-4000-8000-000000000001', 'En Curso', 'EN_CURSO', 'in_progress', 1, false, true),
  ('0d1a0000-0000-4000-8000-000000000502', '0d1a0000-0000-4000-8000-000000000001', 'Terminado', 'FINALIZADO', 'complete', 2, false, true);
insert into public.customers (id, tenant_id, name, is_active) values
  ('0d1a0000-0000-4000-8000-000000000011', '0d1a0000-0000-4000-8000-000000000001', 'Clienta Inventada', true);
insert into public.employees (id, tenant_id, first_name, last_name, status) values
  ('0d1a0000-0000-4000-8000-000000000021', '0d1a0000-0000-4000-8000-000000000001', 'Uno', 'Inventado', 'active'),
  ('0d1a0000-0000-4000-8000-000000000022', '0d1a0000-0000-4000-8000-000000000001', 'Dos', 'Inventado', 'active');

-- Los últimos 20 días abiertos, con una persona: en 12 quedó una lista después de las 15:30, en 4 de ésos otra más, y en los
-- demás sólo antes. Los 15 anteriores, con dos personas y tres listas cada tarde.
create temp table dias on commit drop as
select p.opens_at, p.closes_at, row_number() over (order by p.open_day desc)::integer as n
  from public.workshop_open_periods_internal('0d1a0000-0000-4000-8000-000000000001', '2026-10-01', '2026-12-15') p;
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status)
select '0d1a0000-0000-4000-8000-000000000001'::uuid, '0d1a0000-0000-4000-8000-000000000021'::uuid, opens_at, closes_at, 'completed' from dias where n <= 35
union all select '0d1a0000-0000-4000-8000-000000000001'::uuid, '0d1a0000-0000-4000-8000-000000000022'::uuid, opens_at, closes_at, 'completed' from dias where n between 21 and 35;
create temp table listas on commit drop as
select gen_random_uuid() as id, t.at from (
  select closes_at - interval '2 hours' as at from dias where n <= 12
  union all select closes_at - interval '1 hour' from dias where n <= 4
  union all select opens_at + interval '1 hour' from dias where n between 13 and 20
  union all select closes_at - s.h * interval '1 hour' from dias cross join generate_series(1, 3) s(h) where n between 21 and 35
  -- El taller cerrado: nadie marcó, y no cuenta.
  union all select closes_at - interval '1 hour' from dias where n = 36) t;
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type, workflow_kind, intake_kind, status, status_id, approved_by_customer, quotation_status, client_request, total_cost, arrival_date, completed_at)
select id, '0d1a0000-0000-4000-8000-000000000001', '0d1a0000-0000-4000-8000-000000000011', 'PG-D' || row_number() over (), 'service', 'service', 'bike', 'FINALIZADO', '0d1a0000-0000-4000-8000-000000000502',
       false, 'pending', 'Mantención', 10000, at - interval '2 days', at from listas;
insert into public.mechanic_job_items (job_id, tenant_id, product_name, item_type, quantity, unit_price, total_price)
select id, '0d1a0000-0000-4000-8000-000000000001', 'Mantención', 'service', 1, 10000, 10000 from listas;
insert into public.mechanic_job_status_transitions (tenant_id, job_id, occurred_at, to_status, to_status_id, to_phase, to_triggers_start, to_triggers_completion, to_triggers_delivery)
select '0d1a0000-0000-4000-8000-000000000001'::uuid, id, at, 'FINALIZADO', '0d1a0000-0000-4000-8000-000000000502'::uuid, 'complete', false, true, false from listas;
-- Tres por terminar: una grande, una como todas y una con muchas líneas.
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type, workflow_kind, intake_kind, status, status_id, approved_by_customer, quotation_status, client_request, total_cost, arrival_date)
select ('0d1a0000-0000-4000-8000-00000000060' || n)::uuid, '0d1a0000-0000-4000-8000-000000000001', '0d1a0000-0000-4000-8000-000000000011', 'PG-A' || n, 'service', 'service', 'bike', 'EN_CURSO',
       '0d1a0000-0000-4000-8000-000000000501', false, 'pending', 'Mantención', 10000, '2026-12-15 12:00-03' from generate_series(1, 3) n;
insert into public.mechanic_job_items (job_id, tenant_id, product_name, item_type, quantity, unit_price, total_price)
select '0d1a0000-0000-4000-8000-000000000601'::uuid, '0d1a0000-0000-4000-8000-000000000001'::uuid, 'Mantención completa', 'service', 1, 60000, 60000
union all select '0d1a0000-0000-4000-8000-000000000602'::uuid, '0d1a0000-0000-4000-8000-000000000001'::uuid, 'Mantención', 'service', 1, 10000, 10000
union all select '0d1a0000-0000-4000-8000-000000000603'::uuid, '0d1a0000-0000-4000-8000-000000000001'::uuid, 'Pieza', 'product', 1, 500, 500 from generate_series(1, 8);
insert into public.attendances (tenant_id, employee_id, check_in, status) values
  ('0d1a0000-0000-4000-8000-000000000001', '0d1a0000-0000-4000-8000-000000000021', '2026-12-16 10:30-03', 'ongoing');
set local session_replication_role = origin;
create function pg_temp.cabe(p_at text) returns jsonb language sql as $$ select public.workshop_day_fit_internal('0d1a0000-0000-4000-8000-000000000001', p_at::timestamptz) $$;

select is(pg_temp.cabe('2026-12-16 15:30-03') - 'heavy' - 'closes_at' - 'next_day', '{"minutes": 210, "people": 1, "days": 20, "chances": [60, 20, 0, 0, 0, 0]}'::jsonb,
  'con una persona y tres horas y media: los días así');
select is(pg_temp.cabe('2026-12-16 15:30-03')->'heavy', '["0d1a0000-0000-4000-8000-000000000601", "0d1a0000-0000-4000-8000-000000000603"]'::jsonb, 'la grande y la de muchas líneas no salen hoy');
select is(pg_temp.cabe('2026-12-16 17:45-03')->'chances', '[20, 0, 0, 0, 0, 0]'::jsonb, 'a las 17:45, sólo lo que quedó listo después de esa hora');
select is(pg_temp.cabe('2026-12-16 10:35-03')->'heavy', null, 'con el día por delante, el tamaño no la descarta');
select is(pg_temp.cabe('2026-12-16 09:00-03') - 'heavy' - 'closes_at' - 'next_day' - 'chances', '{"minutes": 510, "people": 0, "days": 35}'::jsonb, 'antes de abrir, el día entero y todos los días');
select is((select string_agg(pg_temp.cabe(d || ' 15:30-03')->>'next_day', ' ' order by d) from unnest(array['2026-12-16', '2026-12-18']) d), '2026-12-17 2026-12-21', 'el próximo día abierto: del viernes, el lunes');
select is(pg_temp.cabe('2026-12-16 19:01-03'), null, 'cerrado, nada');
select is(pg_temp.cabe('2026-12-20 12:00-03'), null, 'un domingo, tampoco');
set local session_replication_role = replica;
insert into public.attendances (tenant_id, employee_id, check_in, status) values
  ('0d1a0000-0000-4000-8000-000000000001', '0d1a0000-0000-4000-8000-000000000022', '2026-12-16 14:00-03', 'ongoing');
set local session_replication_role = origin;
select is(pg_temp.cabe('2026-12-16 15:30-03') - 'heavy' - 'closes_at' - 'next_day' - 'minutes', '{"people": 2, "days": 15, "chances": [100, 100, 100, 0, 0, 0]}'::jsonb, 'con dos, los días con dos');
select is(pg_temp.cabe('2026-12-16 18:30-03') - 'heavy' - 'closes_at' - 'next_day' - 'minutes', '{"people": 2, "days": 15, "chances": [0, 0, 0, 0, 0, 0]}'::jsonb, 'en la última hora se sigue sabiendo cuántos había');
set local session_replication_role = replica;
delete from public.attendances where tenant_id = '0d1a0000-0000-4000-8000-000000000001' and check_in < (select closes_at from dias where n = 30);
set local session_replication_role = origin;
select is((pg_temp.cabe('2026-12-16 15:30-03')->>'days')::integer, 29, 'con pocos días así, todos');

-- Quién la lee.
create function pg_temp.soy(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', p_user, true) $$;
select throws_ok('select public.workshop_day_fit_v1()', '42501', 'workshop_day_fit_forbidden', 'sin sesión, no');
select pg_temp.soy('0d1a0000-0000-4000-8000-000000000091');
select is(public.workshop_day_fit_v1(), null, 'apagada no dice nada');
insert into public.company_settings (tenant_id, key, value) values ('0d1a0000-0000-4000-8000-000000000001', 'today_day_fit_mode', 'on');
select is(public.workshop_day_fit_v1(), public.workshop_day_fit_internal('0d1a0000-0000-4000-8000-000000000001', clock_timestamp()), 'prendida, lo de su taller');
select pg_temp.soy('0d1a0000-0000-4000-8000-000000000092');
select is(public.workshop_day_fit_v1(), null, 'el ajuste de un taller no la prende en otro');

select * from finish();
