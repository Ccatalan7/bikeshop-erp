begin;
select no_plan();

-- A quién le suena un mensaje del equipo y por qué no (20261231043000). Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('4f4c0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Mensajes', 'duenio-mensajes@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Otro Taller', 'otro-mensajes@example.invalid', 'America/Santiago', true);
-- Un feriado de verdad cierra el taller (el 2027-01-01 cayeron aquí): esta prueba pone su propio horario.
delete from public.workshop_calendar_days where tenant_id = pg_temp.id(1);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-mensajes@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(11, 17) n;
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(11, 17) n);
insert into public.employees (id, tenant_id, first_name, last_name, status, hire_date)
select pg_temp.id(100 + n), pg_temp.id(case when n = 16 then 2 else 1 end),
       (array['Aurora', 'Benito', 'Camila', 'Dario', 'Elisa', 'Fabio'])[n - 10], 'Inventada', case when n = 14 then 'inactive' else 'active' end, current_date - 200
  from generate_series(11, 16) n;
-- 11 lleva la contabilidad y trabaja a distancia; 12 es mecánico; 13 también, con iPhone; 14 se fue; 15 no tiene
-- teléfono; 16 es de otro taller; 17 es la cuenta del taller, que no es una persona.
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true, pg_temp.id(111)),
  (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(112)),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(113)),
  (pg_temp.id(14), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(114)),
  (pg_temp.id(15), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(115)),
  (pg_temp.id(16), pg_temp.id(2), 'mechanic', '{}', true, pg_temp.id(116)),
  (pg_temp.id(17), pg_temp.id(1), 'admin', '{}', true, null);

create function pg_temp.hours(p_open boolean) returns void language plpgsql as $$
begin
  delete from public.website_settings where tenant_id = pg_temp.id(1) and key = 'business_hours_json';
  insert into public.website_settings (tenant_id, key, value)
  select pg_temp.id(1), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
           'open', jsonb_build_object('day', day, 'time', '0000'),
           'close', jsonb_build_object('day', (day + 1) % 7, 'time', '0000'))))::text
    from generate_series(0, 6) day
   -- Cerrado hoy, abierto los demás días.
   where p_open or day <> extract(dow from now() at time zone 'America/Santiago')::integer;
end $$;
create function pg_temp.as_person(p_who integer, p_sql text) returns text language plpgsql as $$
declare answer text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', pg_temp.id(p_who), 'role', 'authenticated')::text, true),
          set_config('request.jwt.claim.sub', pg_temp.id(p_who)::text, true);
  set local role authenticated;
  execute p_sql into answer;
  reset role;
  perform set_config('request.jwt.claims', '', true), set_config('request.jwt.claim.sub', '', true);
  return answer;
end $$;
create function pg_temp.team(p_who integer default 11) returns text language sql as $$
  select string_agg(p ->> 'name' || ':' || (p ->> 'rings') || coalesce('/' || (p ->> 'why'), '') || coalesce('/' || (p ->> 'phone'), '')
           || case when p ? 'me' then '*' else '' end, ' ' order by p ->> 'name')
    from jsonb_array_elements(pg_temp.as_person(p_who, 'select public.team_people_v1()')::jsonb -> 'people') p
$$;
create function pg_temp.of(p_name text, p_key text) returns text language sql as $$
  select p ->> p_key from jsonb_array_elements(pg_temp.as_person(11, 'select public.team_people_v1()')::jsonb -> 'people') p where p ->> 'name' = p_name
$$;
create function pg_temp.tells(p_who integer, p_device integer, p_state text) returns text language sql as $$
  select pg_temp.as_person(p_who, format('select public.tell_browser_notices_v1(%L, %L, %L)', pg_temp.id(p_device), p_state, 'iPhone'))
$$;

select pg_temp.hours(true);
select is(pg_temp.team(), 'Aurora:no* Benito:no Camila:no Elisa:no', 'el equipo, sin la cuenta del taller, sin quien se fue y sin el otro taller');

insert into public.user_fcm_tokens (user_id, fcm_token, device_type, device_name, updated_at) values
  (pg_temp.id(11), 'mensajes-11', 'android', 'Galaxy', now()), (pg_temp.id(12), 'mensajes-12', 'android', 'Honor', now());
select is(pg_temp.team(), 'Aurora:now/Galaxy* Benito:now/Honor Camila:no Elisa:no', 'abierto, le suena a quien tiene su teléfono');
select pg_temp.hours(false);
select is(pg_temp.team(), 'Aurora:now/Galaxy* Benito:opening/Honor Camila:no Elisa:no', 'cerrado, al mecánico le suena al abrir');
select ok((pg_temp.of('Benito', 'rings_at'))::timestamptz > now(), 'y se sabe cuándo abre');
select is(pg_temp.of('Aurora', 'rings_at'), null, 'a quien le suena siempre, no');
select pg_temp.hours(true);
select is(pg_temp.of('Benito', 'rings_at'), null, 'y con el taller abierto tampoco');

-- El iPhone.
select is(pg_temp.tells(13, 71, 'needs_icon'), 'false', 'entra por Safari: nada más le suena');
select is(pg_temp.team(), 'Aurora:now/Galaxy* Benito:now/Honor Camila:no/needs_icon/iPhone Elisa:no', 'y quien le escribe sabe por qué');
select pg_temp.tells(13, 72, 'off');
select pg_temp.tells(13, 71, 'needs_icon');
select is(pg_temp.of('Camila', 'why'), 'off', 'con el ícono puesto falta activarlos, aunque vuelva a entrar por Safari');
select pg_temp.tells(13, 72, 'blocked');
select is(pg_temp.of('Camila', 'why'), 'blocked', 'si los negó, eso');
select throws_ok($$ select pg_temp.tells(13, 72, 'cualquiera') $$, '23514', null, 'sólo los estados que existen');
reset role;

select pg_temp.as_person(13, format('select public.save_web_push_device_v1(%L, %L, %L, %L, %L, %L)', 'https://web.push.apple.com/mensajes',
  'B' || rpad('llave', 86, 'x'), rpad('a', 22, 'a'), 'https://erp.example', pg_temp.id(72), 'iPhone'));
select is(pg_temp.tells(13, 72, 'on'), 'true', 'activados');
select is(pg_temp.of('Camila', 'rings') || coalesce(pg_temp.of('Camila', 'why'), ''), 'now', 'le suena');
select is(pg_temp.tells(13, 71, 'needs_icon'), 'true', 'y en Safari ya no se le insiste');

select is(pg_temp.as_person(12, format('select public.prove_web_push_device_v1(%L)', pg_temp.id(72))), 'false', 'nadie prueba el de otra persona');
select is((select proved_at from public.web_push_devices where device_key = pg_temp.id(72)), null, 'ni lo toca');
select is(pg_temp.as_person(13, format('select public.prove_web_push_device_v1(%L)', pg_temp.id(72))), 'true', 'el suyo sí');
select isnt((select proved_at from public.web_push_devices where device_key = pg_temp.id(72)), null, 'y queda la hora');

select public.web_push_told_v1('https://web.push.apple.com/mensajes', 403);
select is(pg_temp.of('Camila', 'rings'), 'no', 'si Apple rechaza lo que se le manda, no le suena');
select public.web_push_told_v1('https://web.push.apple.com/mensajes', 503);
select is(pg_temp.of('Camila', 'rings'), 'now', 'una caída del servicio no es eso');
select public.web_push_told_v1('https://web.push.apple.com/mensajes', 201);

-- Quién está.
select is(pg_temp.of('Benito', 'here') || '', null, 'nadie ha marcado');
insert into public.attendances (tenant_id, employee_id, check_in, check_out) values
  (pg_temp.id(1), pg_temp.id(112), now() - interval '2 hours', null),
  (pg_temp.id(1), pg_temp.id(113), now() - interval '5 hours', now() - interval '1 hour');
select is(pg_temp.of('Benito', 'here'), 'true', 'marcó y está');
select pg_temp.hours(false);
select is(pg_temp.of('Benito', 'rings') || coalesce(pg_temp.of('Benito', 'rings_at'), '') || ' ' || pg_temp.of('Camila', 'rings'), 'now opening',
  'quien llegó antes de que abra está trabajando: le suena; a quien se fue, al abrir');
select pg_temp.hours(true);
select is(pg_temp.of('Camila', 'out'), 'true', 'marcó su salida');
select is(coalesce(pg_temp.of('Aurora', 'out'), '') || coalesce(pg_temp.of('Aurora', 'here'), ''), '', 'de quien trabaja a distancia no se dice nada');
select is(coalesce(pg_temp.of('Benito', 'since'), 'nada'), 'nada', 'la hora en que entró no sale');

select is(pg_temp.team(12), 'Aurora:now/Galaxy Benito:now/Honor* Camila:now/iPhone Elisa:no', 'un mecánico ve lo mismo');
select is(pg_temp.team(16), 'Fabio:no*', 'el otro taller, lo suyo');
select throws_ok($$ select public.team_people_v1() $$, '42501', null, 'sin sesión, nada');
select throws_ok($$ select pg_temp.as_person(13, 'select count(*) from public.staff_browser_notices') $$, '42501', null, 'la tabla no se lee');
reset role;

select * from finish();
rollback;
