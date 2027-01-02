begin;
select no_plan();

-- Un mensaje del equipo que no pudo sonar espera (20261231044000). Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('4f4d0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Espera', 'duenio-espera@example.invalid', 'America/Santiago', true);
-- Un feriado de verdad cierra el taller (el 2027-01-01 cayeron aquí): esta prueba pone su propio horario.
delete from public.workshop_calendar_days where tenant_id = pg_temp.id(1);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-espera@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(11, 13) n;
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(11, 13) n);
insert into public.employees (id, tenant_id, first_name, last_name, status, hire_date)
select pg_temp.id(100 + n), pg_temp.id(1), (array['Aurora', 'Benito', 'Camila'])[n - 10], 'Inventada', 'active', current_date - 200 from generate_series(11, 13) n;
-- 11 manda desde lejos; 12 es mecánico; 13 atiende y no lleva la contabilidad.
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true, pg_temp.id(111)),
  (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(112)),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(113));
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, status, is_group, created_by) values
  (pg_temp.id(21), pg_temp.id(1), 'internal', 'internal', 'internal', 'active', false, pg_temp.id(11)),
  (pg_temp.id(22), pg_temp.id(1), 'internal', 'internal', 'internal', 'active', false, pg_temp.id(13)),
  (pg_temp.id(23), pg_temp.id(1), 'support', 'website_portal', 'customer', 'active', false, pg_temp.id(11));
insert into public.conversation_participants (conversation_id, user_id, tenant_id, role) values
  (pg_temp.id(21), pg_temp.id(11), pg_temp.id(1), 'admin'), (pg_temp.id(21), pg_temp.id(12), pg_temp.id(1), 'member'),
  (pg_temp.id(22), pg_temp.id(13), pg_temp.id(1), 'admin'), (pg_temp.id(22), pg_temp.id(12), pg_temp.id(1), 'member'),
  (pg_temp.id(23), pg_temp.id(11), pg_temp.id(1), 'admin'), (pg_temp.id(23), pg_temp.id(12), pg_temp.id(1), 'member');
insert into public.user_fcm_tokens (user_id, fcm_token, device_type, device_name, updated_at) values
  (pg_temp.id(11), 'espera-11', 'android', 'Galaxy', now()), (pg_temp.id(12), 'espera-12', 'android', 'Honor', now());

create function pg_temp.hours(p_open boolean) returns void language plpgsql as $$
begin
  delete from public.website_settings where tenant_id = pg_temp.id(1) and key = 'business_hours_json';
  insert into public.website_settings (tenant_id, key, value)
  select pg_temp.id(1), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
           'open', jsonb_build_object('day', day, 'time', '0000'),
           'close', jsonb_build_object('day', (day + 1) % 7, 'time', '0000'))))::text
    from generate_series(0, 6) day
   where p_open or day <> extract(dow from now() at time zone 'America/Santiago')::integer;
end $$;
create function pg_temp.says(p_n integer, p_from integer, p_chat integer, p_text text, p_type text default 'text', p_metadata jsonb default '{}') returns void language sql as $$
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata)
  values (pg_temp.id(p_n), pg_temp.id(p_chat), pg_temp.id(p_from), pg_temp.id(1), p_text, p_type, p_metadata) $$;
create function pg_temp.state(p_n integer) returns text language sql as $$
  select string_agg(right(user_id::text, 2) || case when seen_at is not null then ' visto' when rang_at is not null then ' avisado' when waits then ' espera' else ' sonando' end, ', ' order by user_id)
    from public.team_message_notices where message_id = pg_temp.id(p_n) $$;
-- [p_waits]: los que esperan, o los que van saliendo.
create function pg_temp.due(p_now timestamptz default clock_timestamp(), p_waits boolean default true) returns text language sql as $$
  select string_agg(right(user_id::text, 2) || ':' || cardinality(messages) || case when due_at <= p_now then ' ya' else ' después' end, ', ' order by user_id)
    from public.team_message_plan_internal(p_now) plan
   where plan.tenant_id = pg_temp.id(1)
     and exists (select from public.team_message_notices notice
                  where notice.message_id = plan.messages[1] and notice.user_id = plan.user_id and notice.waits = p_waits) $$;
create function pg_temp.opening() returns timestamptz language sql as $$
  select min(period.opens_at) from public.workshop_open_periods_internal(pg_temp.id(1), current_date - 1, current_date + 3) period where period.opens_at > clock_timestamp() $$;

-- Abierto: suena como siempre.
select pg_temp.hours(true);
delete from public.work_wakeups where worker = 'team_messages';
select pg_temp.says(31, 11, 21, '¿Quedó lista la bici?');
select is(pg_temp.state(31), '12 sonando', 'con el taller abierto lo avisa el mensaje mismo');

select is(pg_temp.due(), null, 'y no queda esperando');

-- Si ese aviso no contesta, a los dos minutos se pide otra vez (20261231840000).
select is(pg_temp.due(clock_timestamp() + interval '119 seconds', false), '12:1 después', 'mientras sale no se pide otro');
select is(pg_temp.due(clock_timestamp() + interval '121 seconds', false), '12:1 ya', 'si no dijo que sonó, se pide');
select is((select string_agg(source || ' ' || (due_at between clock_timestamp() + interval '110 seconds' and clock_timestamp() + interval '2 minutes')::text, ', ')
             from public.work_wakeups where worker = 'team_messages'), 'rearm true', 'y queda puesto ese reloj');
select pg_temp.says(30, 11, 21, 'La roja');
select is((select count(*) from public.work_wakeups where worker = 'team_messages'), 1::bigint, 'uno para los que se escriben juntos');
select is(pg_temp.due(clock_timestamp() + interval '121 seconds', false), '12:2 ya', 'que se piden juntos');
select is((public.team_message_run_internal(clock_timestamp()) ->> 'asked')::integer, 0, 'antes de eso la pasada no hace nada');

select public.team_message_rang_v1(array[pg_temp.id(30), pg_temp.id(31)], array[pg_temp.id(12)]);
select is(pg_temp.state(31), '12 avisado', 'queda cuándo se le avisó');
select is(pg_temp.due(clock_timestamp() + interval '121 seconds', false), null, 'y el que sonó no se pide de nuevo');

-- Cerrado.
select pg_temp.hours(false);
select pg_temp.says(32, 11, 21, 'Mañana llega una caja');
select pg_temp.says(33, 11, 21, 'Revísala apenas llegue');
select is(pg_temp.state(32) || ' / ' || pg_temp.state(33), '12 espera / 12 espera', 'cerrado, espera');
select is(pg_temp.due(), '12:2 después', 'juntos, y no todavía');
select is((select due_at from public.team_message_plan_internal(clock_timestamp()) where tenant_id = pg_temp.id(1)), pg_temp.opening(), 'suena al abrir');
select is(public.team_message_next_due_internal(clock_timestamp()) <= pg_temp.opening(), true, 'la pasada sabe a qué hora');
select ok(exists (select from public.work_wakeups where worker = 'team_messages'), 'y quedó despierta');
select is(pg_temp.due(pg_temp.opening() + interval '1 minute'), '12:2 ya', 'al abrir le toca');

-- Al dueño le suena a toda hora.
select pg_temp.says(34, 12, 21, 'Quedó lista');
select is(pg_temp.state(34), '11 sonando', 'a quien lleva la contabilidad, siempre');

-- Quien acaba de escribir está ahí (20261231860000): lo que le contestan le suena, y lo que le esperaba también.
select is(pg_temp.due(), '12:2 ya', 'escribió recién: le toca lo que esperaba');
select ok(exists (select from public.work_wakeups where worker = 'team_messages' and due_at <= clock_timestamp()), 'y la pasada parte al tiro');
select is((select count(*) from public.notice_devices_v1(pg_temp.id(1), array[pg_temp.id(12)])), 0::bigint, 'sólo los mensajes del equipo');
select pg_temp.says(43, 11, 21, 'Gracias');
select is(pg_temp.state(43), '12 sonando', 'y la respuesta le suena aunque esté cerrado');
delete from public.team_message_notices where message_id = pg_temp.id(43);
select is(pg_temp.due(clock_timestamp() + interval '61 minutes'), '12:2 después', 'una hora después ya no está');
update public.messages set created_at = now() - interval '61 minutes' where id = pg_temp.id(34);
select is(pg_temp.due(), '12:2 después', 'lo que escribió hace más de una hora no cuenta');
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type) values (pg_temp.id(44), pg_temp.id(21), pg_temp.id(12), pg_temp.id(1), 'Tarea', 'system');
select pg_temp.says(45, 12, 23, 'A un cliente de la web');
select is(pg_temp.due(), '12:2 después', 'ni lo del sistema, ni lo que contestó a un cliente');

-- Quien le escribe lo lee igual, y «Avisar ahora» (20261231870000).
create function pg_temp.as_person(p_who integer, p_sql text) returns jsonb language plpgsql as $$
declare answer jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', pg_temp.id(p_who), 'role', 'authenticated')::text, true),
          set_config('request.jwt.claim.sub', pg_temp.id(p_who)::text, true);
  set local role authenticated;
  execute p_sql into answer;
  reset role;
  perform set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
  return answer;
end $$;
create function pg_temp.rings() returns text language sql as $$
  select p ->> 'rings' from jsonb_array_elements(pg_temp.as_person(11, 'select public.team_people_v1()') -> 'people') p
   where p ->> 'user_id' = pg_temp.id(12)::text $$;
create function pg_temp.may_say_now() returns text language sql as $$
  select case when public.bike_portrait_host_internal() is null
                or not exists (select from vault.decrypted_secrets where name = 'push_notification_webhook_secret' and nullif(decrypted_secret, '') is not null)
              then '0' else '1' end $$;
select is(pg_temp.rings(), 'opening', 'quien le escribe ve que le llega al abrir');
update public.messages set created_at = now() where id = pg_temp.id(34);
select is(pg_temp.rings(), 'now', 'y si acaba de escribir, que le suena');
update public.messages set created_at = now() - interval '61 minutes' where id = pg_temp.id(34);
select is(pg_temp.as_person(11, 'select public.team_chat_v1(''' || pg_temp.id(21) || ''')') ->> 'ring_now',
  case when public.team_chat_mode_internal(pg_temp.id(1)) = 'on' then 'true' end, 'quien lleva la contabilidad puede pedirlo');
select throws_ok(format('select pg_temp.as_person(12, %L)', 'select public.team_ring_now_v1(''' || pg_temp.id(34) || ''')'), '42501', null, 'un mecánico no');
reset role;
select throws_ok(format('select pg_temp.as_person(11, %L)', 'select public.team_ring_now_v1(''' || pg_temp.id(34) || ''')'), '42501', null, 'ni con lo que escribió otro');
reset role;
select throws_ok(format('select pg_temp.as_person(11, %L)', 'select public.team_ring_now_v1(''' || pg_temp.id(39) || ''')'), '42501', null, 'ni en un chat con un cliente');
reset role;
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
delete from public.work_wakeups where worker = 'team_messages';
select is(pg_temp.as_person(11, 'select public.team_ring_now_v1(''' || pg_temp.id(33) || ''')') ->> 'told', pg_temp.may_say_now(), 'sale al tiro, uno por persona');
select is((select string_agg(asked::text || ' ' || (now_at is not null)::text, ', ' order by message_sequence) from public.team_message_notices
            where message_id in (pg_temp.id(32), pg_temp.id(33))), '1 true, 1 true', 'con lo demás que le esperaba en ese chat');
select ok(exists (select from public.work_wakeups where worker = 'team_messages'), 'y la pasada queda mirando');
select is((select count(*) from public.team_message_devices_v1(pg_temp.id(1), array[pg_temp.id(12)])), 1::bigint, 'le suena aunque esté cerrado');
select is((select count(*) from public.notice_devices_v1(pg_temp.id(1), array[pg_temp.id(12)])), 0::bigint, 'los demás avisos no');
select is(pg_temp.as_person(11, 'select public.team_ring_now_v1(''' || pg_temp.id(33) || ''')') ->> 'told', '0', 'dos toques son un aviso');
select is(pg_temp.due(), '12:2 después', 'si no contesta, se insiste a los cinco minutos');
select pg_temp.says(46, 11, 21, 'Y otra cosa');
select is(pg_temp.state(46), '12 sonando', 'lo que se escribe detrás le suena también');
update public.team_message_notices set now_at = now() - interval '11 minutes' where message_id in (pg_temp.id(32), pg_temp.id(33));
select is((select count(*) from public.team_message_devices_v1(pg_temp.id(1), array[pg_temp.id(12)])), 0::bigint, 'diez minutos después vuelve a esperar');
delete from public.team_message_notices where message_id = pg_temp.id(46);
update public.team_message_notices set now_at = null, asked = 0, asked_at = null where message_id in (pg_temp.id(32), pg_temp.id(33));

-- Llega antes de que abra.
insert into public.attendances (tenant_id, employee_id, check_in, check_out) values (pg_temp.id(1), pg_temp.id(112), clock_timestamp() - interval '3 minutes', null);
select is(pg_temp.due(), '12:2 ya', 'al marcar su entrada le toca');
select is((select count(*) from public.team_message_devices_v1(pg_temp.id(1), array[pg_temp.id(12)])), 1::bigint, 'está trabajando: un mensaje para él suena');
select is((select count(*) from public.notice_devices_v1(pg_temp.id(1), array[pg_temp.id(12)])), 0::bigint, 'los demás avisos siguen esperando a que abra');
select pg_temp.says(35, 13, 22, 'Te dejé la llave en el mesón');
select is(pg_temp.state(35), '12 sonando', 'y lo que le escriben ahora suena al tiro');
select is(pg_temp.due(), '12:2 ya', 'sin atrasar lo que ya esperaba');

-- Las palabras.
select is((select title || ' | ' || body || ' | ' || route from public.team_message_words_internal(pg_temp.id(1), array[pg_temp.id(32)])),
  'Aurora | Mañana llega una caja | /chat?conversation=' || pg_temp.id(21), 'uno solo dice lo que dice');
select is((select title || ' | ' || body from public.team_message_words_internal(pg_temp.id(1), array[pg_temp.id(32), pg_temp.id(33)])),
  E'Aurora · 2 mensajes | Mañana llega una caja\nRevísala apenas llegue', 'dos, uno bajo el otro');
select is((select title || ' | ' || body from public.team_message_words_internal(pg_temp.id(1), array[pg_temp.id(31), pg_temp.id(32), pg_temp.id(33), pg_temp.id(35)])),
  E'Mensajes del equipo · 4 | Aurora: ¿Quedó lista la bici?\nAurora: Mañana llega una caja\nAurora: Revísala apenas llegue\ny 1 más', 'de dos personas, con su nombre');
select pg_temp.says(36, 11, 21, 'Archivo adjunto', 'file', '{"content_type": "audio/mp4", "transcript": {"text": "hay que pedir dos cámaras"}}');
select pg_temp.says(37, 11, 21, 'Imagen adjunta', 'image');
select is((select body from public.team_message_words_internal(pg_temp.id(1), array[pg_temp.id(36), pg_temp.id(37)])), E'hay que pedir dos cámaras\nFoto', 'una nota de voz dice lo que dijo');

-- La pasada avisa una vez.
select is(public.team_message_run_internal(clock_timestamp()) ->> 'asked', case when public.bike_portrait_host_internal() is null
    or not exists (select from vault.decrypted_secrets where name = 'push_notification_webhook_secret' and nullif(decrypted_secret, '') is not null) then '0' else '1' end, 'uno por persona');
select is((select string_agg(asked::text, ' ' order by message_sequence) from public.team_message_notices where message_id in (pg_temp.id(32), pg_temp.id(33))), '1 1', 'quedan pedidos');
select is(pg_temp.due(), '12:2 después', 'y no se repite al minuto siguiente');
select is(pg_temp.due(clock_timestamp() + interval '6 minutes'), '12:2 ya', 'si no llegó, a los cinco minutos');
update public.team_message_notices set asked = 3 where message_id in (pg_temp.id(32), pg_temp.id(33));
select is(pg_temp.due(clock_timestamp() + interval '6 minutes'), null, 'a la tercera se deja');
update public.team_message_notices set asked = 1 where message_id in (pg_temp.id(32), pg_temp.id(33));
select public.team_message_rang_v1(array[pg_temp.id(32), pg_temp.id(33)], array[pg_temp.id(12)]);
select is(pg_temp.due(clock_timestamp() + interval '6 minutes'), null, 'avisado, ya no espera');

-- Ninguno de sus aparatos lo recibió.
select public.team_message_rang_v1(array[pg_temp.id(35)], '{}', array[pg_temp.id(12)]);
select is(pg_temp.state(35), '12 espera', 'el que no llegó espera');
select is(pg_temp.due(), '12:1 después', 'y se intenta de nuevo a los cinco minutos');

-- Lo que ya esperaba no se atrasa porque la función haya contestado que no había dónde.
select pg_temp.says(41, 11, 21, 'Una más');
update public.team_message_notices set waits = true where message_id = pg_temp.id(41);
select public.team_message_rang_v1(array[pg_temp.id(41)], '{}', array[pg_temp.id(12)]);
select is((select asked_at from public.team_message_notices where message_id = pg_temp.id(41)), null, 'sigue listo para sonar');
delete from public.team_message_notices where message_id = pg_temp.id(41);

-- Lo que ya vio no suena.
select set_config('request.jwt.claims', json_build_object('sub', pg_temp.id(12), 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', pg_temp.id(12)::text, true);
set local role authenticated;
select lives_ok($$ select public.mark_conversation_read('4f4d0000-0000-4000-8000-000000000022', '4f4d0000-0000-4000-8000-000000000035') $$, 'lo abre');
select throws_ok($$ select count(*) from public.team_message_notices $$, '42501', null, 'la tabla no se lee');
reset role;
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
select is(pg_temp.state(35), '12 visto', 'queda visto');
select ok((select seen_at > created_at from public.team_message_notices where message_id = pg_temp.id(35)), 'con la hora en que lo vio');
select is(pg_temp.due(clock_timestamp() + interval '6 minutes'), null, 'y no suena');

-- Sin teléfono no hay hora; al activarlo, le toca.
delete from public.user_fcm_tokens where user_id = pg_temp.id(12);
select pg_temp.says(38, 11, 21, 'Otra cosa');
select is(pg_temp.state(38), '12 espera', 'sin teléfono, espera');
select is(pg_temp.due(), null, 'sin hora');
delete from public.work_wakeups where worker = 'team_messages';
insert into public.web_push_devices (endpoint, tenant_id, user_id, p256dh, auth, origin, device_key, phone_name)
values ('https://web.push.apple.com/espera', pg_temp.id(1), pg_temp.id(12), 'B' || rpad('llave', 86, 'x'), rpad('a', 22, 'a'), 'https://erp.example', pg_temp.id(71), 'iPhone');
select ok(exists (select from public.work_wakeups where worker = 'team_messages'), 'activar los avisos la despierta');
select is(pg_temp.due(), '12:1 ya', 'y le toca');
update public.team_message_notices set created_at = now() - interval '8 days' where message_id = pg_temp.id(38);
select is(pg_temp.due(), null, 'lo de hace una semana, no');

-- Lo que no es del equipo.
select pg_temp.says(39, 11, 23, 'A un cliente de la web');
select is(pg_temp.state(39), null, 'un chat de cliente no anota nada');
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type) values (pg_temp.id(40), pg_temp.id(21), pg_temp.id(11), pg_temp.id(1), 'Tarea', 'system');
select is(pg_temp.state(40), null, 'ni un mensaje del sistema');
select pg_temp.says(42, 11, 21, 'En silencio', 'text', '{"suppress_notification": true}');
select is(pg_temp.state(42), null, 'ni uno que se guarda en silencio');

select * from finish();
rollback;
