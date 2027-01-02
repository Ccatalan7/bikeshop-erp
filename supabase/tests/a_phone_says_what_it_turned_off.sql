begin;
select no_plan();

-- Lo que alguien apaga en Configuración vale también con la app cerrada (20261231510000). Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('4f570000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Apagado', 'duenio-apagado@example.invalid', 'America/Santiago', true);
-- Un feriado de verdad cierra el taller (el 2027-01-01 cayeron aquí): esta prueba pone su propio horario.
delete from public.workshop_calendar_days where tenant_id = pg_temp.id(1);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-apagado@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(11, 12) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.employees (id, tenant_id, first_name, last_name, status, hire_date)
select pg_temp.id(100 + n), pg_temp.id(1), (array['Aurora', 'Benito'])[n - 10], 'Inventada', 'active', current_date - 200 from generate_series(11, 12) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true, pg_temp.id(111)),
  (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(112));
insert into public.website_settings (tenant_id, key, value)
select pg_temp.id(1), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', day, 'time', '0000'), 'close', jsonb_build_object('day', (day + 1) % 7, 'time', '0000'))))::text
  from generate_series(0, 6) day;
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, status, is_group, created_by) values
  (pg_temp.id(21), pg_temp.id(1), 'internal', 'internal', 'internal', 'active', false, pg_temp.id(11));
insert into public.conversation_participants (conversation_id, user_id, tenant_id, role) values
  (pg_temp.id(21), pg_temp.id(11), pg_temp.id(1), 'admin'), (pg_temp.id(21), pg_temp.id(12), pg_temp.id(1), 'member');
insert into public.user_fcm_tokens (user_id, fcm_token, device_type, device_name, updated_at) values
  (pg_temp.id(11), 'apagado-11', 'android', 'Galaxy', now()), (pg_temp.id(12), 'apagado-12', 'android', 'Honor', now());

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
-- Lo que manda la app al anotar el teléfono, como lo manda.
create function pg_temp.turns_off(p_who integer, p_off text[] default '{}') returns text language sql as $$
  select pg_temp.as_person(p_who, format('insert into public.user_fcm_tokens (user_id, fcm_token, device_type, device_name, turned_off, updated_at)
    values (%L, %L, ''android'', %L, %L, now()) on conflict (user_id, fcm_token) do update
       set turned_off = excluded.turned_off, updated_at = excluded.updated_at returning array_to_string(turned_off, '','')',
    pg_temp.id(p_who), 'apagado-' || p_who, case p_who when 11 then 'Galaxy' else 'Honor' end, p_off)) $$;
-- A quién le suena: un chat con un cliente, uno del equipo, un pedido, algo sin pantalla y el correo.
create function pg_temp.hears() returns text language sql as $$
  select string_agg(about || ':' || coalesce(who, 'nadie'), ' ' order by n) from (
    select n, about, (select string_agg(right(device.user_id::text, 2), '+' order by device.user_id)
                        from public.notice_devices_internal(pg_temp.id(1), array[pg_temp.id(11), pg_temp.id(12)], route, now(), direct) device) as who
      from (values (1, 'cliente', '/chat', false), (2, 'equipo', null, true), (3, 'pedido', '/website/orders?order=x', false), (4, 'aviso', null, false),
                   (5, 'correo', '/mail', false)) asked(n, about, route, direct)) told $$;
create function pg_temp.rings(p_name text) returns text language sql as $$
  select concat_ws('/', p ->> 'rings', p ->> 'why', p ->> 'phone')
    from jsonb_array_elements(pg_temp.as_person(11, 'select public.team_people_v1()')::jsonb -> 'people') p where p ->> 'name' = p_name $$;
create function pg_temp.says(p_n integer, p_text text) returns void language sql as $$
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata)
  values (pg_temp.id(p_n), pg_temp.id(21), pg_temp.id(11), pg_temp.id(1), p_text, 'text', '{}') $$;
create function pg_temp.waits(p_n integer) returns boolean language sql as $$
  select waits from public.team_message_notices where message_id = pg_temp.id(p_n) and user_id = pg_temp.id(12) $$;
create function pg_temp.due() returns integer language sql as $$
  select cardinality(messages) from public.team_message_plan_internal(clock_timestamp()) plan where plan.user_id = pg_temp.id(12) $$;

-- Un teléfono que no ha dicho nada, como los de la app anterior.
select is((select string_agg(cardinality(turned_off)::text, ' ') from public.user_fcm_tokens where fcm_token like 'apagado-%'), '0 0', 'nada apagado');
select is(pg_temp.hears(), 'cliente:11+12 equipo:11+12 pedido:11+12 aviso:11+12 correo:11', 'le suena todo, como antes');
select is(pg_temp.rings('Benito'), 'now/Honor', 'y quien le escribe lo sabe');

-- Los mensajes.
select is(pg_temp.turns_off(12, '{messages}'), 'messages', 'la app lo dice con la sesión de la persona');
select is(pg_temp.hears(), 'cliente:11 equipo:11 pedido:11+12 aviso:11+12 correo:11', 'los chats no le suenan, y un pedido sí');
select is(pg_temp.rings('Benito'), 'no/off/Honor', 'quien le escribe ve que no le suena, y en qué teléfono');
select is((select count(*) from public.staff_phones_internal(pg_temp.id(1))), 2::bigint, 'se le puede mandar una tarea al teléfono');
select pg_temp.says(31, '¿Quedó lista la bici?');
select ok(pg_temp.waits(31), 'el mensaje le espera');
select is(pg_temp.due(), null, 'sin hora: no se intenta cada mañana');
delete from public.work_wakeups;
select pg_temp.turns_off(12);
select ok(exists (select from public.work_wakeups where worker = 'team_messages'), 'al encenderlos se despierta la pasada');
select is(pg_temp.due(), 1, 'y le toca lo que esperaba');
delete from public.work_wakeups;
select pg_temp.turns_off(12);
select ok(not exists (select from public.work_wakeups where worker = 'team_messages'), 'abrir la app sin cambiar nada no despierta nada');

-- El correo.
select pg_temp.turns_off(11, '{email}');
select is(pg_temp.hears(), 'cliente:11+12 equipo:11+12 pedido:11+12 aviso:11+12 correo:nadie', 'sólo el correo');
select is(pg_temp.rings('Aurora'), 'now/Galaxy', 'los mensajes le suenan igual');

-- Todo.
select pg_temp.turns_off(11, '{all,email}');
select is(pg_temp.hears(), 'cliente:12 equipo:12 pedido:12 aviso:12 correo:nadie', 'nada');
select is(pg_temp.rings('Aurora'), 'no/off/Galaxy', 'y se ve');
select is((select string_agg(name, ' ') from public.staff_phones_internal(pg_temp.id(1))), 'Honor', 'tampoco se le manda una tarea');

-- Con otro aparato encendido, le suena en ése.
insert into public.web_push_devices (endpoint, p256dh, auth, origin, user_id, tenant_id, device_key, phone_name, updated_at)
values ('https://web.push.apple.com/apagado', 'B' || repeat('A', 86), repeat('A', 22), 'https://project-vinabike.web.app', pg_temp.id(11), pg_temp.id(1), pg_temp.id(71), 'iPhone', now());
select is(pg_temp.rings('Aurora'), 'now/iPhone', 'apagado en uno, le suena en el otro');
select is(pg_temp.hears(), 'cliente:11+12 equipo:11+12 pedido:11+12 aviso:11+12 correo:11', 'cada aparato tiene lo suyo');

-- Lo que no puede pasar.
select throws_ok($$ select pg_temp.turns_off(12, '{cualquiera}') $$, '23514', null, 'sólo lo que se puede apagar');
reset role;
select set_config('request.jwt.claims', '', true), set_config('request.jwt.claim.sub', '', true);
select is(pg_temp.as_person(12, format('with touched as (update public.user_fcm_tokens set turned_off = ''{all}'' where user_id = %L returning 1) select count(*)::text from touched', pg_temp.id(11))),
          '0', 'nadie apaga el teléfono de otro');

select * from finish();
rollback;
