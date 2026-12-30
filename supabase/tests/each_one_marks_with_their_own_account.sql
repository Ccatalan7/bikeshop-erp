-- Cada uno marca su entrada y su salida con su propia cuenta (20261231086000). Datos sintéticos, con rollback.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('c10c0000-0000-4000-8000-000000000001', 'Taller Reloj', 'reloj@example.invalid', 'America/Santiago', true),
  ('c10c0000-0000-4000-8000-000000000002', 'Otro Taller', 'otro-reloj@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('c10c0000-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated', 'reloj' || n || '@example.invalid', '', now(),
       '{"account_type": "erp_staff"}'::jsonb, '{}', now(), now()
  from unnest(array['91', '92', '93', '94', '95', '96']) n;
delete from public.user_profiles where user_id::text like 'c10c0000-%';

create function pg_temp.t(n text default '1') returns uuid language sql immutable as $$ select ('c10c0000-0000-4000-8000-00000000000' || n)::uuid $$;
create function pg_temp.u(n text) returns uuid language sql immutable as $$ select ('c10c0000-0000-4000-8000-0000000000' || n)::uuid $$;
create function pg_temp.e(n text) returns uuid language sql immutable as $$ select ('c10c0000-0000-4000-8000-0000000002' || n)::uuid $$;
create function pg_temp.entra(p_user text, p_info text default null, p_agent text default null) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', pg_temp.u(p_user), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.u(p_user)::text, ''), true),
         set_config('request.headers', jsonb_strip_nulls(jsonb_build_object('x-client-info', p_info, 'user-agent', p_agent))::text, true);
$$;

set local session_replication_role = replica;
insert into public.employees (id, tenant_id, user_id, employee_number, first_name, last_name, job_title, status) values
  (pg_temp.e('01'), pg_temp.t(), pg_temp.u('91'), 'R1', 'Encargada', 'Ejemplo', 'Administración', 'active'),
  (pg_temp.e('02'), pg_temp.t(), pg_temp.u('92'), 'R2', 'Mecánica', 'Ejemplo', 'Mecánica', 'active'),
  (pg_temp.e('03'), pg_temp.t(), null, 'R3', 'Sincuenta', 'Ejemplo', 'Ayudante', 'active'),
  (pg_temp.e('04'), pg_temp.t(), null, 'R4', 'Sefue', 'Ejemplo', 'Mecánico', 'inactive'),
  (pg_temp.e('05'), pg_temp.t('2'), pg_temp.u('93'), 'R5', 'Ajena', 'Ejemplo', 'Administración', 'active'),
  (pg_temp.e('06'), pg_temp.t('2'), null, 'R6', 'Ajeno', 'Ejemplo', 'Mecánico', 'active'),
  (pg_temp.e('07'), pg_temp.t(), pg_temp.u('96'), 'R7', 'Cuentacerrada', 'Ejemplo', 'Mecánico', 'active');
insert into public.user_profiles (user_id, tenant_id, employee_id, role, permissions, is_active) values
  (pg_temp.u('91'), pg_temp.t(), pg_temp.e('01'), 'admin', '{}', true),
  (pg_temp.u('92'), pg_temp.t(), pg_temp.e('02'), 'mechanic', '{}', true),
  (pg_temp.u('93'), pg_temp.t('2'), pg_temp.e('05'), 'admin', '{}', true),
  -- Una cuenta de contabilidad, sin ficha de trabajador.
  (pg_temp.u('94'), pg_temp.t(), null, 'accountant', '{}', true),
  (pg_temp.u('96'), pg_temp.t(), pg_temp.e('07'), 'mechanic', '{}', false);
set local session_replication_role = origin;

create function pg_temp.lista() returns text language sql stable as $$
  select coalesce(string_agg(p ->> 'first_name' || case when p ? 'since' then '*' else '' end, ',' order by p ->> 'first_name'), '-')
    from jsonb_array_elements(public.staff_clock_v1() -> 'people') p $$;
create function pg_temp.marca(n text, p_way text) returns jsonb language sql as $$ select public.staff_clock_mark_v1(pg_temp.e(n), p_way) $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- Quien maneja personal.
select pg_temp.entra('91', 'supabase-flutter/2.18.3; platform=macOS; platform-version=26');
set local role authenticated;
select is(pg_temp.lista(), 'Cuentacerrada,Encargada,Mecánica,Sincuenta', 'quien maneja personal ve a todo el taller, sin quien ya no trabaja ni otro taller');
select ok(position('salary' in public.staff_clock_v1()::text) = 0 and position('rut' in public.staff_clock_v1()::text) = 0,
          'la lista no lleva sueldo ni RUT');
select is((pg_temp.marca('02', 'in') ->> 'new')::boolean, true, 'marca la entrada de otra persona, como antes');
select is(pg_temp.lista(), 'Cuentacerrada,Encargada,Mecánica*,Sincuenta', 'y queda adentro');
reset role;
select is((select location_check_in from public.attendances where employee_id = pg_temp.e('02')), 'Tienda', 'desde el computador dice Tienda');

-- Un mecánico, con su propia cuenta.
select pg_temp.entra('92', 'supabase-flutter/2.18.3; platform=iOS');
set local role authenticated;
select is(pg_temp.lista(), 'Cuentacerrada,Mecánica*,Sincuenta', 'el mecánico se ve a sí mismo y a quien no tiene cuenta, no a sus compañeros con cuenta');
select throws_ok($$ insert into public.attendances (tenant_id, employee_id, check_in, check_out, status)
                    values (pg_temp.t(), pg_temp.e('02'), now() - interval '9 hours', now() - interval '1 hour', 'completed') $$, '42501', null,
                 'sigue sin poder escribir una hora a mano');
with changed as (update public.attendances set check_in = now() - interval '5 hours' where employee_id = pg_temp.e('02') returning 1)
select is((select count(*)::integer from changed), 0, 'ni correr la que marcó');
select is((pg_temp.marca('02', 'in') ->> 'new')::boolean, false, 'apretar «Entrar» de nuevo no hace otra marca');
create temp table salida on commit drop as select pg_temp.marca('02', 'out') as r;
select is((select r ->> 'way' from salida), 'out', 'marca su salida con su cuenta');
select ok((select (r ->> 'at')::timestamptz between now() - interval '1 minute' and clock_timestamp() from salida), 'con la hora de la base');
select is((pg_temp.marca('02', 'out') ->> 'at')::timestamptz, (select (r ->> 'at')::timestamptz from salida),
          'si la respuesta se perdió y aprieta de nuevo, contesta la misma salida');
select is((pg_temp.marca('02', 'in') ->> 'new')::boolean, true, 'y puede volver a entrar el mismo día');
select is((pg_temp.marca('03', 'in') ->> 'new')::boolean, true, 'marca a quien no tiene cuenta');
select throws_ok($$ select pg_temp.marca('01', 'in') $$, '42501', 'staff_clock_forbidden', 'no marca a un compañero que tiene su cuenta');
select throws_ok($$ select pg_temp.marca('04', 'in') $$, '42501', 'staff_clock_forbidden', 'ni a quien ya no trabaja');
select throws_ok($$ select pg_temp.marca('06', 'in') $$, '42501', 'staff_clock_forbidden', 'ni a nadie de otro taller');
select throws_ok($$ select pg_temp.marca('02', 'medio') $$, '22023', 'staff_clock_way', 'sólo entrada o salida');
select throws_ok($$ select public.staff_clock_mark_internal(pg_temp.t(), pg_temp.e('01'), 'in', 'Tienda') $$, '42501', null, 'la de adentro no se llama desde la app');
reset role;
select is((select count(*)::integer from public.attendances where employee_id = pg_temp.e('02')), 2, 'son dos marcas, no cinco');
select is((select status from public.attendances where employee_id = pg_temp.e('02') and check_out is not null), 'completed', 'la salida cierra el turno y calcula sus horas');
select is((select string_agg(distinct location_check_out, ',') from public.attendances where employee_id = pg_temp.e('02')), 'Teléfono', 'desde su teléfono dice Teléfono');

-- La página en el iPhone, y un navegador.
select pg_temp.entra('92', 'supabase-flutter/2.18.3', 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X)');
select is(public.staff_clock_place_internal(), 'Teléfono', 'la página en un iPhone también es un teléfono');
select pg_temp.entra('92', 'supabase-flutter/2.18.3', 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)');
select is(public.staff_clock_place_internal(), 'Navegador', 'un navegador en un computador');
select set_config('request.headers', 'esto no es json', true);
select is(public.staff_clock_place_internal(), 'Tienda', 'una cabecera rota no detiene la marca');

-- Una salida que nadie marcó hoy.
select pg_temp.entra('91');
set local role authenticated;
select is(pg_temp.marca('01', 'out') -> 'at', 'null'::jsonb, 'marcar la salida de quien no está adentro no inventa una hora');
reset role;
select is((select count(*)::integer from public.attendances where employee_id = pg_temp.e('01')), 0, 'ni deja una marca');

-- Quien no trabaja en el taller no usa el reloj.
select pg_temp.entra('94');
set local role authenticated;
select is(pg_temp.lista(), '-', 'una cuenta de contabilidad sin ficha no marca a nadie');
select throws_ok($$ select pg_temp.marca('03', 'out') $$, '42501', 'staff_clock_forbidden', 'ni a quien no tiene cuenta');
reset role;
select pg_temp.entra('93');
set local role authenticated;
select is(pg_temp.lista(), 'Ajena,Ajeno', 'otro taller sólo ve a su gente');
select throws_ok($$ select pg_temp.marca('03', 'out') $$, '42501', 'staff_clock_forbidden', 'y no marca a la de éste');
reset role;
select pg_temp.entra('96');
set local role authenticated;
select throws_ok($$ select public.staff_clock_v1() $$, '42501', 'staff_clock_forbidden', 'una cuenta cerrada no lo lee');
reset role;
select pg_temp.entra('95');
set local role authenticated;
select throws_ok($$ select public.staff_clock_v1() $$, '42501', 'staff_clock_forbidden', 'una cuenta sin perfil tampoco');
reset role;
select ok(not has_function_privilege('anon', 'public.staff_clock_v1()', 'execute')
          and not has_function_privilege('anon', 'public.staff_clock_mark_v1(uuid, text, timestamptz)', 'execute'), 'sin cuenta no hay reloj');

select * from finish();
rollback;
