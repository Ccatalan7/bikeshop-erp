-- La salida que se olvidó marcar (20261231350000). Datos sintéticos, con rollback.
--
-- Las horas se cuentan desde el día del taller que corre ahora (parte a las cuatro de la mañana): sirve a cualquier hora.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('f0400000-0000-4000-8000-000000000001', 'Taller Olvido', 'olvido@example.invalid', 'America/Santiago', true),
  ('f0400000-0000-4000-8000-000000000002', 'Otro Taller', 'otro-olvido@example.invalid', 'America/Santiago', true);
-- Un feriado de verdad cierra el taller (el 2027-01-01 cayeron aquí): esta prueba pone su propio horario.
delete from public.workshop_calendar_days where tenant_id = 'f0400000-0000-4000-8000-000000000001';
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('f0400000-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated', 'olvido' || n || '@example.invalid', '', now(),
       '{"account_type": "erp_staff"}'::jsonb, '{}', now(), now()
  from unnest(array['91', '92', '93', '94']) n;
delete from public.user_profiles where user_id::text like 'f0400000-%';

create function pg_temp.t(n text default '1') returns uuid language sql immutable as $$ select ('f0400000-0000-4000-8000-00000000000' || n)::uuid $$;
create function pg_temp.u(n text) returns uuid language sql immutable as $$ select ('f0400000-0000-4000-8000-0000000000' || n)::uuid $$;
create function pg_temp.e(n text) returns uuid language sql immutable as $$ select ('f0400000-0000-4000-8000-0000000002' || n)::uuid $$;
create function pg_temp.k() returns uuid language sql immutable as $$ select 'f0400000-0000-4000-8000-000000000401'::uuid $$;
create function pg_temp.entra(p_user text, p_info text default 'supabase-flutter/2.18.3; platform=macOS') returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{"role": "anon"}' else jsonb_build_object('sub', pg_temp.u(p_user), 'role', 'authenticated',
           'exp', floor(extract(epoch from now()) + 3600), 'session_id', pg_temp.u(p_user))::text end, true),
         set_config('request.jwt.claim.sub', coalesce(pg_temp.u(p_user)::text, ''), true),
         set_config('request.headers', jsonb_build_object('x-client-info', p_info)::text, true);
$$;
-- Hace [p_days] días del taller, a esa hora.
create function pg_temp.dia(p_days integer) returns date language sql stable as $$ select ((now() at time zone 'America/Santiago') - interval '4 hours')::date - p_days $$;
create function pg_temp.hace(p_days integer, p_hour time) returns timestamptz language sql stable as $$ select (pg_temp.dia(p_days) + p_hour) at time zone 'America/Santiago' $$;

set local session_replication_role = replica;
insert into public.employees (id, tenant_id, user_id, employee_number, first_name, last_name, job_title, status, hire_date) values
  (pg_temp.e('01'), pg_temp.t(), pg_temp.u('91'), 'O1', 'Encargada', 'Ejemplo', 'Administración', 'active', now()::date - 400),
  (pg_temp.e('02'), pg_temp.t(), pg_temp.u('92'), 'O2', 'Mecánica', 'Ejemplo', 'Mecánica', 'active', now()::date - 400),
  (pg_temp.e('03'), pg_temp.t(), null, 'O3', 'Sincuenta', 'Ejemplo', 'Ayudante', 'active', now()::date - 400),
  (pg_temp.e('04'), pg_temp.t(), pg_temp.u('94'), 'O4', 'Compañera', 'Ejemplo', 'Mecánica', 'active', now()::date - 400),
  (pg_temp.e('05'), pg_temp.t('2'), pg_temp.u('93'), 'O5', 'Ajena', 'Ejemplo', 'Administración', 'active', now()::date - 400);
insert into public.user_profiles (user_id, tenant_id, employee_id, role, permissions, is_active) values
  (pg_temp.u('91'), pg_temp.t(), pg_temp.e('01'), 'admin', '{}', true),
  (pg_temp.u('92'), pg_temp.t(), pg_temp.e('02'), 'mechanic', '{}', true),
  (pg_temp.u('94'), pg_temp.t(), pg_temp.e('04'), 'mechanic', '{}', true),
  (pg_temp.u('93'), pg_temp.t('2'), pg_temp.e('05'), 'admin', '{}', true);
insert into auth.sessions (id, user_id, created_at, updated_at, aal) values
  (pg_temp.u('91'), pg_temp.u('91'), now(), now(), 'aal1'), (pg_temp.u('92'), pg_temp.u('92'), now(), now(), 'aal1');
delete from public.website_settings where tenant_id = pg_temp.t() and key = 'business_hours_json';
-- Todos los días, de 10:30 a 19:00.
insert into public.website_settings (tenant_id, key, value)
select pg_temp.t(), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', day, 'time', '1030'), 'close', jsonb_build_object('day', day, 'time', '1900'))))::text
  from generate_series(0, 6) day
on conflict (tenant_id, key) do update set value = excluded.value;
set local session_replication_role = origin;

create function pg_temp.persona(n text) returns jsonb language sql stable as $$
  select p from jsonb_array_elements(public.staff_clock_v1() -> 'people') p where p ->> 'employee_id' = pg_temp.e(n)::text $$;
create function pg_temp.marca(n text, p_way text, p_left timestamptz default null) returns jsonb language sql as $$
  select public.staff_clock_mark_v1(pg_temp.e(n), p_way, p_left) $$;
-- Lo que se ve de una sugerencia: «19:00 close».
create function pg_temp.sugiere(n text) returns text language sql stable as $$
  select concat_ws(' ', to_char((f ->> 'out')::timestamptz at time zone 'America/Santiago', 'HH24:MI'), coalesce(f ->> 'why', 'nada'))
    from (select pg_temp.persona(n) -> 'forgot' as f) x $$;
-- La jornada de ese día, con todo lo suyo: «completed 18:30 8.47 Tienda».
create function pg_temp.jornada(n text, p_days integer) returns text language sql stable security definer as $$
  select string_agg(concat_ws(' ', a.status, coalesce(to_char(a.check_out at time zone 'America/Santiago', 'HH24:MI'), 'sin-salida'),
           coalesce(a.worked_hours::text, 'sin-horas'), a.location_check_out), ', ' order by a.check_in)
    from public.attendances a where a.employee_id = pg_temp.e(n) and ((a.check_in at time zone 'America/Santiago') - interval '4 hours')::date = pg_temp.dia(p_days) $$;
create function pg_temp.adentro(n text) returns integer language sql stable security definer as $$
  select count(*)::integer from public.attendances a where a.employee_id = pg_temp.e(n) and a.status = 'ongoing' and a.check_out is null $$;
create function pg_temp.firmas(n text) returns text language sql stable security definer as $$
  select string_agg(concat_ws(' ', coalesce(to_char(c.before::timestamptz at time zone 'America/Santiago', 'HH24:MI'), 'sin-hora') || '→' ||
           coalesce(to_char(c.after::timestamptz at time zone 'America/Santiago', 'HH24:MI'), 'sin-hora'), c.change_actor ->> 'kind',
           right(c.change_actor ->> 'user_id', 2), c.change_actor ->> 'on'), ', ' order by c.id)
    from public.record_changes c join public.attendances a on a.id::text = c.record_id
   where c.record_kind = 'attendance' and a.employee_id = pg_temp.e(n) $$;
-- De nuevo: sólo la jornada abierta de ese día, y las que ya tenía cerradas antes.
create function pg_temp.olvida(n text, p_since timestamptz) returns void language plpgsql security definer as $$
begin
  delete from public.attendances where employee_id = pg_temp.e(n) and (check_out is null or check_in >= p_since);
  -- Marcada en el momento.
  insert into public.attendances (tenant_id, employee_id, check_in, location_check_in, status, created_at)
  select tenant_id, id, p_since, 'Tienda', 'ongoing', p_since from public.employees where id = pg_temp.e(n);
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- ---------------------------------------------------------------- Apagado: como siempre
select pg_temp.olvida('02', pg_temp.hace(1, '10:02'));
select pg_temp.entra('91');
set local role authenticated;
select is((pg_temp.persona('02') ->> 'since')::timestamptz, pg_temp.hace(1, '10:02'), 'apagado, la de ayer sigue adentro');
select ok(not pg_temp.persona('02') ? 'forgot', 'y nada dice que se olvidó');
select is(pg_temp.marca('02', 'in', pg_temp.hace(1, '18:30')) - 'attendance_id' - 'at', jsonb_build_object('employee_id', pg_temp.e('02'), 'way', 'in', 'new', false),
          'marcar la entrada contesta la que hay, aunque venga una hora');
select is(pg_temp.jornada('02', 1), 'ongoing sin-salida sin-horas', 'sin tocarla');
select is((pg_temp.marca('02', 'out') ->> 'new')::boolean, true, 'y la salida se marca ahora, como hoy');
reset role;
select ok((select check_out >= now() and status = 'completed' from public.attendances where employee_id = pg_temp.e('02')), 'con la hora de ahora');
select is(pg_temp.firmas('02'), null::text, 'sin dejar nada en la historia');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'forgotten_exit_mode', 'on')
on conflict (tenant_id, key) do update set value = excluded.value;

-- ---------------------------------------------------------------- Qué hora se sugiere
delete from public.attendances where employee_id = pg_temp.e('02');
select pg_temp.olvida('02', pg_temp.hace(1, '10:02'));
select pg_temp.entra('91');
set local role authenticated;
select ok(not pg_temp.persona('02') ? 'since', 'encendido, quien se olvidó ayer no está adentro');
select is((pg_temp.persona('02') #>> '{forgot,since}')::timestamptz, pg_temp.hace(1, '10:02'), 'y dice desde cuándo quedó abierta');
select is(pg_temp.sugiere('02'), '19:00 close', 'sin marcas suyas, la hora de cierre');
reset role;
-- El mismo día de la semana, hacia atrás.
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status)
select pg_temp.t(), pg_temp.e('02'), pg_temp.hace(1 + 7 * w, '10:00'), pg_temp.hace(1 + 7 * w, case w when 1 then '17:10' else '17:20' end::time), 'completed'
  from generate_series(1, 2) w;
set local role authenticated;
select is(pg_temp.sugiere('02'), '19:00 close', 'con dos marcas todavía no se sabe');
reset role;
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  (pg_temp.t(), pg_temp.e('02'), pg_temp.hace(22, '10:00'), pg_temp.hace(22, '13:00'), 'completed'),
  -- Otro día de la semana no cuenta.
  (pg_temp.t(), pg_temp.e('02'), pg_temp.hace(3, '10:00'), pg_temp.hace(3, '12:00'), 'completed'),
  (pg_temp.t(), pg_temp.e('02'), pg_temp.hace(4, '10:00'), pg_temp.hace(4, '12:00'), 'completed');
set local role authenticated;
select is(pg_temp.sugiere('02'), '17:15 usual', 'con tres, la que suele marcar ese día, al cuarto de hora');
reset role;
update public.attendances set check_out = check_out + interval '1 hour 40 minutes' where employee_id = pg_temp.e('02') and check_in < pg_temp.hace(6, '10:00');
set local role authenticated;
select is(pg_temp.sugiere('02'), '19:00 close', 'a un cuarto de hora del cierre, es la de cierre');
reset role;
select pg_temp.olvida('02', pg_temp.hace(1, '19:40'));
set local role authenticated;
select is(pg_temp.sugiere('02'), 'nada', 'si entró después de las dos, no se inventa una');
select is((pg_temp.persona('02') #>> '{forgot,since}')::timestamptz, pg_temp.hace(1, '19:40'), 'pero se pregunta igual');
reset role;
select pg_temp.olvida('02', now());
set local role authenticated;
select ok(pg_temp.persona('02') ? 'since' and not pg_temp.persona('02') ? 'forgot', 'la de hoy es estar adentro');
reset role;

-- ---------------------------------------------------------------- Con la hora: cierra la de ayer y marca la de hoy
select pg_temp.olvida('02', pg_temp.hace(1, '10:02'));
select pg_temp.entra('92');
set local role authenticated;
create temp table marcada on commit drop as select pg_temp.marca('02', 'in', pg_temp.hace(1, '18:30')) as r;
select is((select (r ->> 'new')::boolean from marcada), true, 'marca su entrada con su cuenta');
select ok((select (r ->> 'at')::timestamptz between now() - interval '1 minute' and clock_timestamp() from marcada), 'con la hora de ahora');
select is((select (r #>> '{left,at}')::timestamptz from marcada), pg_temp.hace(1, '18:30'), 'y contesta la salida que quedó');
select ok(pg_temp.persona('02') ? 'since' and not pg_temp.persona('02') ? 'forgot', 'ya está adentro y no falta nada');
reset role;
select is(pg_temp.jornada('02', 1), 'completed 18:30 8.47 Tienda', 'la de ayer queda completa, con sus horas');
select is(pg_temp.jornada('02', 0), 'ongoing sin-salida sin-horas', 'la de hoy, abierta');
select is(pg_temp.firmas('02'), 'sin-hora→18:30 person 92 macos', 'la hora queda firmada: quién la puso y desde dónde');
select ok((select c.at >= a.check_in from public.record_changes c, public.attendances a where c.record_kind = 'attendance' and a.employee_id = pg_temp.e('02') and a.check_out is null),
          'con quien la puso ya adentro: la firma puede decir que era ella');
set local role authenticated;
select is(pg_temp.marca('02', 'in', pg_temp.hace(1, '18:30')) ->> 'new', 'false', 'apretar de nuevo no marca otra entrada');
reset role;
select is(pg_temp.firmas('02'), 'sin-hora→18:30 person 92 macos', 'ni firma otra vez');
set local role authenticated;
select is(pg_temp.marca('02', 'out') ->> 'new', 'true', 'la salida de hoy se marca como siempre');
reset role;
select is(pg_temp.firmas('02'), 'sin-hora→18:30 person 92 macos', 'y una marcada en el momento no deja nada');

-- ---------------------------------------------------------------- Sin la hora: entra igual y queda por revisar
select pg_temp.olvida('03', pg_temp.hace(2, '10:10'));
select pg_temp.entra('92', 'supabase-flutter/2.18.3; platform=android');
set local role authenticated;
select is(pg_temp.marca('03', 'in') #> '{left,at}', 'null'::jsonb, 'marca a quien no tiene cuenta, sin saber a qué hora se fue');
select ok(pg_temp.persona('03') ? 'since' and not pg_temp.persona('03') ? 'forgot', 'entró');
select throws_ok($$ select pg_temp.marca('04', 'in', pg_temp.hace(1, '18:30')) $$, '42501', 'staff_clock_forbidden', 'a una compañera con su cuenta, no');
reset role;
select is(pg_temp.jornada('03', 2), 'review sin-salida sin-horas', 'la otra queda por revisar, sin inventarle una hora');
select is(pg_temp.adentro('03'), 1, 'adentro una sola vez');
select is(pg_temp.firmas('03'), null::text, 'nadie puso nada');
select pg_temp.entra('91');
set local role authenticated;
select is((select row(total_hours, total_days)::text from public.get_payroll_attendance_summary_for_period_v2(
             date_trunc('week', pg_temp.dia(2))::date, date_trunc('week', pg_temp.dia(2))::date + 6) where employee_id = pg_temp.e('03')),
          (select row(coalesce(sum(a.worked_hours), 0)::numeric(10,2), count(distinct (a.check_in at time zone 'America/Santiago')::date)::integer)::text
             from public.attendances a where a.employee_id = pg_temp.e('03') and a.status = 'completed'
              and date_trunc('week', a.check_in at time zone 'America/Santiago') = date_trunc('week', pg_temp.dia(2))),
          'la nómina no la cuenta mientras no tenga su hora');
-- Quien maneja personal la completa en Asistencias.
update public.attendances set check_out = pg_temp.hace(2, '15:10') where employee_id = pg_temp.e('03') and status = 'review';
reset role;
select is(pg_temp.jornada('03', 2), 'completed 15:10 5.00', 'con su hora queda completa');
select is(pg_temp.firmas('03'), 'sin-hora→15:10 person 91 macos', 'firmada por quien la puso');
set local role authenticated;
update public.attendances set check_out = pg_temp.hace(2, '15:40') where employee_id = pg_temp.e('03') and status = 'completed';
update public.attendances set check_out = check_out + interval '5 minutes' where employee_id = pg_temp.e('02') and check_in = pg_temp.hace(8, '10:00');
reset role;
select is(pg_temp.firmas('03'), 'sin-hora→15:10 person 91 macos, 15:10→15:40 person 91 macos', 'si la corrige, también queda');
select is(pg_temp.firmas('02'), 'sin-hora→18:30 person 92 macos', 'corregir una jornada cualquiera no cambia: no deja nada nuevo');

-- Y quien la completa a mano antes de que la persona llegue, también.
delete from public.attendances where employee_id = pg_temp.e('03');
select pg_temp.olvida('03', pg_temp.hace(1, '10:10'));
set local role authenticated;
update public.attendances set check_out = pg_temp.hace(1, '18:10') where employee_id = pg_temp.e('03') and status = 'ongoing';
select ok(not pg_temp.persona('03') ?| array['since', 'forgot'], 'completada a mano, el reloj ya no pregunta');
reset role;
select is(pg_temp.firmas('03'), 'sin-hora→18:10 person 91 macos', 'y queda firmada igual');

-- ---------------------------------------------------------------- Una hora que no puede ser no detiene la entrada
create function pg_temp.prueba(p_left timestamptz) returns text language plpgsql security definer as $$
declare answer jsonb;
begin
  perform pg_temp.olvida('03', pg_temp.hace(1, '10:10'));
  answer := public.staff_clock_mark_internal(pg_temp.t(), pg_temp.e('03'), 'in', 'Tienda', p_left);
  return concat_ws(' ', case when (answer ->> 'new')::boolean then 'entró' end, '·', pg_temp.jornada('03', 1));
end $$;
select is(pg_temp.prueba(pg_temp.hace(1, '09:00')), 'entró · review sin-salida sin-horas', 'antes de su entrada');
select is(pg_temp.prueba(now() + interval '1 hour'), 'entró · review sin-salida sin-horas', 'después de ahora');
select is(pg_temp.prueba(pg_temp.hace(0, '04:30')), 'entró · review sin-salida sin-horas', 'del día siguiente');
select is(pg_temp.prueba(pg_temp.hace(0, '01:15')), 'entró · completed 01:15 15.08 Tienda', 'pasada la medianoche todavía es de esa jornada');

-- ---------------------------------------------------------------- La entrada y la salida juntas al cierre, o escritas otro día: nadie se olvidó de nada
delete from public.attendances where employee_id = pg_temp.e('04');
select pg_temp.entra('91');
set local role authenticated;
select is(pg_temp.marca('04', 'in') - 'attendance_id' - 'at', jsonb_build_object('employee_id', pg_temp.e('04'), 'way', 'in', 'new', true),
          'marcó recién al cerrar: la entrada es la de siempre');
select is(pg_temp.marca('04', 'out') ->> 'new', 'true', 'y la salida, enseguida');
-- La hora en que de verdad llegó, y a la que se fue.
update public.attendances set check_in = pg_temp.hace(0, '04:00') where employee_id = pg_temp.e('04');
update public.attendances set check_out = check_out - interval '1 second' where employee_id = pg_temp.e('04');
select ok(not pg_temp.persona('04') ?| array['since', 'forgot'], 'el reloj no dice nada');
reset role;
select is(pg_temp.firmas('04'), null::text, 'ni queda como puesta después');
-- La de ayer, marcada entera al cierre.
update public.attendances set check_in = pg_temp.hace(1, '10:30'), check_out = pg_temp.hace(1, '19:05'), created_at = pg_temp.hace(1, '19:04')
 where employee_id = pg_temp.e('04');
set local role authenticated;
select ok(not pg_temp.persona('04') ? 'forgot' and not pg_temp.marca('04', 'in') ? 'left', 'al otro día se entra como siempre');
-- Se marcó hoy la que era de anteayer, y se le ponen sus horas: de una vez, y después otra en dos pasos.
update public.attendances set check_in = pg_temp.hace(2, '10:30'), check_out = pg_temp.hace(2, '19:00') where employee_id = pg_temp.e('04') and check_out is null;
select is(pg_temp.marca('04', 'in') ->> 'new', 'true', 'con la de anteayer ya escrita, la de hoy se marca');
update public.attendances set check_in = pg_temp.hace(3, '10:30') where employee_id = pg_temp.e('04') and check_out is null;
select is((pg_temp.persona('04') #>> '{forgot,since}')::timestamptz, pg_temp.hace(3, '10:30'), 'a medio escribir le falta la salida, y se pregunta');
update public.attendances set check_out = pg_temp.hace(3, '18:50') where employee_id = pg_temp.e('04') and check_out is null;
reset role;
select is(pg_temp.jornada('04', 3), 'completed 18:50 8.33', 'queda completa');
select is(pg_temp.firmas('04'), null::text, 'y escribirla otro día no la hace olvidada');

-- ---------------------------------------------------------------- «Salida» con sólo la de otro día: una pantalla que quedó vieja
select pg_temp.olvida('02', pg_temp.hace(1, '10:02'));
select pg_temp.entra('92');
set local role authenticated;
select is(pg_temp.marca('02', 'out') -> 'at', 'null'::jsonb, 'no cierra la de ayer con la hora de ahora');
reset role;
select is(pg_temp.jornada('02', 1), 'ongoing sin-salida sin-horas', 'sigue abierta, para preguntarla al entrar');

-- ---------------------------------------------------------------- El computador del taller, con el cambio de turno
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'shift_session_mode', 'on')
on conflict (tenant_id, key) do update set value = excluded.value;
select pg_temp.entra('91');
set local role authenticated;
select public.shop_computer_add_v1(pg_temp.k(), 'Computador del taller', encode(sha256(convert_to('uno', 'utf8')), 'hex'));
reset role;
create function pg_temp.en_el_equipo(n text) returns jsonb language sql stable as $$
  select p from jsonb_array_elements(public.shop_computer_v1(pg_temp.k(), 'uno') -> 'crew') p where p ->> 'employee_id' = pg_temp.e(n)::text $$;
grant execute on function pg_temp.en_el_equipo(text) to authenticated, anon;
-- Entró hoy con su teléfono; después tomó el equipo otra persona.
insert into public.shop_computer_people (tenant_id, computer_id, user_id, session_id, until)
select pg_temp.t(), c.id, pg_temp.u('92'), pg_temp.u('92'), now() + interval '8 hours' from public.shop_computers c where c.computer_key = pg_temp.k();
update public.shop_computers set user_id = pg_temp.u('91'), user_since = now(), user_how = 'phone', closed_at = null where computer_key = pg_temp.k();
select pg_temp.entra(null);
set local role anon;
select ok(not pg_temp.en_el_equipo('02') ? 'since' and pg_temp.en_el_equipo('02') #>> '{forgot,why}' = 'close', 'la pantalla de entrada también dice que falta la de ayer');
select is(public.shop_clock_v1(pg_temp.k(), 'uno', pg_temp.e('02'), 'in', pg_temp.hace(1, '18:45')) #>> '{left,at}' is not null, true, 'y se cierra desde ahí');
select ok(pg_temp.en_el_equipo('02') ? 'since' and not pg_temp.en_el_equipo('02') ? 'forgot', 'queda adentro');
reset role;
select is(pg_temp.jornada('02', 1), 'completed 18:45 8.72 Tienda', 'con su salida de ayer');
select is((select ended_at from public.shop_computer_people where user_id = pg_temp.u('92')), null::timestamptz, 'sin sacarla del equipo donde ya entró hoy');
set local role anon;
select is((public.shop_clock_v1(pg_temp.k(), 'uno', pg_temp.e('02'), 'out') ->> 'new')::boolean, true, 'al irse de verdad');
reset role;
select ok((select ended_at is not null from public.shop_computer_people where user_id = pg_temp.u('92')), 'deja de estar a un toque, como siempre');

-- ---------------------------------------------------------------- Quién puso la hora, para quien la puede ver
create function pg_temp.id_de(n text, p_days integer) returns uuid language sql stable security definer as $$
  select id from public.attendances where employee_id = pg_temp.e(n) and check_in between pg_temp.hace(p_days, '05:00') and pg_temp.hace(p_days, '23:00') order by check_in limit 1 $$;
create function pg_temp.marcas(n text, p_days integer) returns jsonb language sql stable as $$
  select public.change_marks_v1('attendance', array[pg_temp.id_de(n, p_days)::text], array['check_out']) -> pg_temp.id_de(n, p_days)::text -> 'check_out' $$;
grant execute on function pg_temp.marcas(text, integer), pg_temp.id_de(text, integer) to authenticated, anon;
select pg_temp.olvida('02', pg_temp.hace(1, '10:02'));
select pg_temp.entra('92', 'supabase-flutter/2.18.3; platform=iOS');
set local role authenticated;
select pg_temp.marca('02', 'in', pg_temp.hace(1, '18:30'));
select is(pg_temp.marcas('02', 1) ->> 'after', to_jsonb(pg_temp.hace(1, '18:30')) #>> '{}', 'ella ve la salida que puso');
select is(pg_temp.marcas('02', 1) #>> '{actor,mine}', 'true', 'como suya');
reset role;
select pg_temp.entra('91');
set local role authenticated;
select is(pg_temp.marcas('02', 1) #>> '{actor,name}', 'Mecánica Ejemplo', 'quien maneja personal ve quién la puso');
select ok(not pg_temp.marcas('02', 1) ? 'before', 'y que no había ninguna');
reset role;
select pg_temp.entra('94');
set local role authenticated;
select is(pg_temp.marcas('02', 1), null::jsonb, 'una compañera no la ve');
reset role;
select pg_temp.entra('93');
set local role authenticated;
select is(pg_temp.marcas('02', 1), null::jsonb, 'otro taller tampoco');
select ok(not (public.staff_clock_v1() -> 'people')::text ~ 'forgot', 'ni se le pregunta nada: allá está apagado');
reset role;

-- ---------------------------------------------------------------- «Hoy» aprende la hora de irse sólo de las salidas
delete from public.attendances where employee_id = pg_temp.e('04');
insert into public.attendances (tenant_id, employee_id, check_in, status)
select pg_temp.t(), pg_temp.e('04'), pg_temp.hace(7 * w, '10:30'), 'review' from generate_series(1, 4) w;
select is((select to_char((d ->> 'until')::timestamptz at time zone 'America/Santiago', 'HH24:MI')
             from jsonb_array_elements(public.agent_today_team_internal(pg_temp.t(), pg_temp.u('91'), pg_temp.hace(0, '08:00')) -> 'people') p,
                  jsonb_array_elements(p -> 'days') d
            where p ->> 'employee_id' = pg_temp.e('04')::text and (d ->> 'day')::date = pg_temp.dia(0)), '19:00',
          'sin ninguna salida ese día de la semana, se la espera hasta el cierre');

select ok(not has_function_privilege('anon', 'public.staff_clock_mark_v1(uuid, text, timestamptz)', 'execute')
          and not has_function_privilege('authenticated', 'public.staff_clock_mark_internal(uuid, uuid, text, text, timestamptz)', 'execute')
          and not has_function_privilege('authenticated', 'public.staff_clock_forgotten_internal(uuid, uuid)', 'execute')
          and not has_function_privilege('authenticated', 'public.forgotten_exit_on_internal(uuid)', 'execute'), 'cada una con sus permisos');

select * from finish();
rollback;
