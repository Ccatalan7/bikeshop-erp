begin;
select no_plan();

-- El aviso de un chat dice todo lo que falta por leer (20261231430000). Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('4f540000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.am(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_n is null then '{}' else jsonb_build_object('sub', pg_temp.id(p_n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', case when p_n is null then '' else pg_temp.id(p_n)::text end, true) $$;
select pg_temp.am(null);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Avisos', 'duenio-avisos@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Otro Taller', 'duenio-otro@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-avisos@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(11, 15) n;
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(11, 15) n);
insert into public.employees (id, tenant_id, first_name, last_name, status, hire_date, photo_url)
select pg_temp.id(100 + n), pg_temp.id(1), (array['Aurora', 'Benito', 'Camila'])[n - 10], 'Inventada', 'active', current_date - 200,
       case n when 11 then 'https://fotos.example.invalid/aurora.jpg' end from generate_series(11, 13) n;
-- 11, 12 y 13 son del taller; 14 es un cliente con cuenta; 15 trabaja en otro taller.
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true, pg_temp.id(111)),
  (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(112)),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(113)),
  (pg_temp.id(15), pg_temp.id(2), 'admin', '{}', true, null);
select pg_temp.am(null);
insert into public.customers (id, tenant_id, name, auth_user_id, is_active) values
  (pg_temp.id(201), pg_temp.id(1), 'Cliente Inventado', pg_temp.id(14), true);
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  (pg_temp.id(31), pg_temp.id(1), 'avisos-prueba', 'Inventado', true);
insert into public.suppliers (id, tenant_id, name, image_url) values
  (pg_temp.id(301), pg_temp.id(1), 'Repuestos Inventados', 'https://fotos.example.invalid/repuestos.png');
insert into public.supplier_contacts (id, tenant_id, supplier_id, name, phone) values
  (pg_temp.id(311), pg_temp.id(1), pg_temp.id(301), 'Dora', '+56 9 0000 0311');
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, status, is_group, title, context_type, context_id, created_by) values
  (pg_temp.id(21), pg_temp.id(1), 'support', 'whatsapp', 'customer', 'active', false, 'Cliente Inventado', null, null, null),
  (pg_temp.id(22), pg_temp.id(1), 'support', 'whatsapp', 'supplier', 'active', false, 'Dora', 'supplier', pg_temp.id(301), null),
  (pg_temp.id(23), pg_temp.id(1), 'internal', 'internal', 'internal', 'active', false, null, null, null, pg_temp.id(11)),
  (pg_temp.id(24), pg_temp.id(1), 'internal', 'internal', 'internal', 'active', true, ' El taller ', null, null, pg_temp.id(11)),
  (pg_temp.id(25), pg_temp.id(1), 'support', 'website_portal', 'customer', 'active', false, null, null, null, pg_temp.id(14)),
  (pg_temp.id(26), pg_temp.id(1), 'support', 'whatsapp', 'customer', 'active', false, 'Nunca leído', null, null, null);
insert into public.conversation_participants (conversation_id, user_id, tenant_id, role, last_read_at)
select chat, person, shop, role, now() - interval '1 day' from (values
  (pg_temp.id(23), pg_temp.id(11), pg_temp.id(1), 'admin'), (pg_temp.id(23), pg_temp.id(12), pg_temp.id(1), 'member'),
  (pg_temp.id(24), pg_temp.id(11), pg_temp.id(1), 'admin'), (pg_temp.id(24), pg_temp.id(12), pg_temp.id(1), 'member'), (pg_temp.id(24), pg_temp.id(13), pg_temp.id(1), 'member'),
  (pg_temp.id(25), pg_temp.id(14), pg_temp.id(1), 'member')) as inside(chat, person, shop, role);
insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id, external_wa_id, contact_name, supplier_contact_id) values
  (pg_temp.id(1), pg_temp.id(22), pg_temp.id(31), '56900000311', 'Dorita', pg_temp.id(311))
  on conflict do nothing;
update public.whatsapp_conversation_bindings set supplier_contact_id = pg_temp.id(311) where conversation_id = pg_temp.id(22);

-- [p_from] nulo: lo escribe el cliente o el proveedor desde su canal.
create function pg_temp.says(p_n integer, p_chat integer, p_from integer, p_text text, p_type text default 'text', p_metadata jsonb default '{}') returns void language sql as $$
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata, message_direction, external_provider)
  select pg_temp.id(p_n), chat.id, pg_temp.id(p_from), chat.tenant_id, p_text, p_type, p_metadata,
         case when chat.channel = 'whatsapp' then case when p_from is null then 'inbound' else 'outbound' end end,
         case when chat.channel = 'whatsapp' then chat.channel end
    from public.conversations chat where chat.id = pg_temp.id(p_chat) $$;
create function pg_temp.sequence(p_n integer) returns bigint language sql as $$ select message_sequence from public.messages where id = pg_temp.id(p_n) $$;
create function pg_temp.notice(p_n integer, variadic p_people integer[]) returns jsonb language sql as $$
  select public.chat_notice_v1(pg_temp.id(p_n), (select array_agg(pg_temp.id(n)) from unnest(p_people) n)) $$;
-- «12: 2 · uno / dos»: a quién, cuántos le faltan y qué dicen, en orden.
create function pg_temp.told(p_n integer, variadic p_people integer[]) returns text language sql as $$
  select string_agg(right(person->>'user_id', 2) || ': ' || (person->>'unread') || ' · '
           || (select string_agg(one->>'content', ' / ' order by at) from jsonb_array_elements(person->'messages') with ordinality m(one, at)), ' | ' order by person->>'user_id')
    from jsonb_array_elements(pg_temp.notice(p_n, variadic p_people)->'people') person $$;
-- Lo que cuenta la bandeja de esa persona en ese chat.
create function pg_temp.counted(p_person integer, p_chat integer) returns integer language plpgsql as $$
declare n integer;
begin
  perform pg_temp.am(p_person);
  select unread_count into n from public.inbox_unread_counts_by_ids_v1(array[pg_temp.id(p_chat)]) where conversation_id = pg_temp.id(p_chat);
  perform pg_temp.am(null);
  return n;
end $$;

-- Un cliente: lo leído es de todo el taller.
select pg_temp.says(1001, 21, null, 'Hola');
select pg_temp.says(1002, 21, null, '¿Tienen cámaras 29?');
select is(pg_temp.told(1002, 11, 12), '11: 2 · Hola / ¿Tienen cámaras 29? | 12: 2 · Hola / ¿Tienen cámaras 29?', 'los dos que faltan, del más antiguo al último, a cada uno');
select is(pg_temp.told(1001, 11), '11: 1 · Hola', 'el aviso del primero no trae el segundo, aunque ya haya llegado');
select is(pg_temp.notice(1002, 11)->>'title', '', 'cómo se llama un cliente lo dice quien escribe');
select is(pg_temp.notice(1002, 11)->>'group', 'false', 'y no es un grupo');
update public.conversations set staff_last_read_message_sequence = pg_temp.sequence(1001), staff_last_read_at = now() where id = pg_temp.id(21);
select is(pg_temp.told(1002, 11, 12), '11: 1 · ¿Tienen cámaras 29? | 12: 1 · ¿Tienen cámaras 29?', 'lo que leyó uno ya no le falta a ninguno');
select pg_temp.says(1003, 21, 12, 'Sí, a $5.990');
select pg_temp.says(1004, 21, null, 'Paso a las cinco');
select is(pg_temp.told(1004, 11), '11: 2 · ¿Tienen cámaras 29? / Paso a las cinco', 'lo que contestó el taller no es un mensaje nuevo');
select is(pg_temp.counted(11, 21), 2, 'y la bandeja cuenta los mismos');
update public.conversations set staff_last_read_message_sequence = pg_temp.sequence(1004) where id = pg_temp.id(21);
select is(pg_temp.told(1004, 11), '11: 1 · Paso a las cinco', 'el que se avisa va siempre: alguien pudo leerlo recién');

-- Los que no son mensajes.
insert into public.messages (id, conversation_id, tenant_id, content, type) values (pg_temp.id(1005), pg_temp.id(21), pg_temp.id(1), 'Se cerró el chat', 'system');
select pg_temp.says(1006, 21, null, 'Una más');
select is(pg_temp.told(1006, 11), '11: 1 · Una más', 'lo que anota el sistema no se avisa');

-- Un chat que nadie ha abierto.
select pg_temp.says(1101 + n, 26, null, 'Mensaje ' || n) from generate_series(1, 25) n;
select is((pg_temp.notice(1126, 11)->'people'->0->>'unread'), '25', 'dice cuántos son');
select is(jsonb_array_length(pg_temp.notice(1126, 11)->'people'->0->'messages'), 20, 'y manda los últimos');
select is(pg_temp.notice(1126, 11)->'people'->0->'messages'->19->>'content', 'Mensaje 25', 'con el que suena al final');
select is(pg_temp.counted(11, 26), 25, 'la bandeja cuenta los mismos');

-- Un proveedor: su nombre, la persona y su logo.
select pg_temp.says(1201, 22, null, 'Ya salió su pedido', 'text', '{"contact_name": "Dorita"}');
select is(pg_temp.notice(1201, 11)->>'title', 'Repuestos Inventados · Dora', 'se llama como en la bandeja');
select is(pg_temp.notice(1201, 11)->>'photo', 'https://fotos.example.invalid/repuestos.png', 'con su logo');
update public.supplier_contacts set is_active = false, deactivated_at = now() where id = pg_temp.id(311);
select is(pg_temp.notice(1201, 11)->>'title', 'Repuestos Inventados · Dora (anterior)', 'quien ya no está se dice');

-- Un chat del equipo: lo leído es de cada uno.
select pg_temp.says(1301, 23, 11, '¿Quedó lista?');
select pg_temp.says(1302, 23, 11, 'Pásala al mesón');
select is(pg_temp.told(1302, 12), '12: 2 · ¿Quedó lista? / Pásala al mesón', 'los de su compañero');
select is(pg_temp.told(1302, 11), null, 'lo que uno mismo escribió no se le avisa');
select is(pg_temp.notice(1302, 12)->'people'->0->'messages'->0->>'who', 'Aurora Inventada', 'con el nombre de quien escribe');
select is(pg_temp.notice(1302, 12)->>'photo', 'https://fotos.example.invalid/aurora.jpg', 'y su foto');
select is(pg_temp.notice(1302, 12)->>'title', 'Aurora Inventada', 'y se titula con él');
-- La cuenta del computador: sin ficha de trabajo, con una de cliente, y con el nombre que se puso en el ERP (20261231500000).
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.id(16), 'authenticated', 'authenticated', 'persona16-avisos@example.invalid', '', now(), '{"account_type": "erp_staff"}',
   '{"full_name": "Nombre De Google", "display_name": "El Mesón"}', now(), now());
delete from public.user_profiles where user_id = pg_temp.id(16);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.id(16), pg_temp.id(1), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, auth_user_id, is_active) values (pg_temp.id(202), pg_temp.id(1), 'Usuario', pg_temp.id(16), true);
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, status, is_group, created_by) values
  (pg_temp.id(27), pg_temp.id(1), 'internal', 'internal', 'internal', 'active', false, pg_temp.id(16));
insert into public.conversation_participants (conversation_id, user_id, tenant_id, role, last_read_at) values
  (pg_temp.id(27), pg_temp.id(11), pg_temp.id(1), 'member', now() - interval '1 day'), (pg_temp.id(27), pg_temp.id(16), pg_temp.id(1), 'admin', now() - interval '1 day');
select pg_temp.says(1390, 27, 16, 'Llegó la caja');
select is(pg_temp.notice(1390, 11)->>'title', 'El Mesón', 'se llama como en el chat, no como su ficha de cliente ni su cuenta de Google');
select is(pg_temp.notice(1390, 11)->'people'->0->'messages'->0->>'who', 'El Mesón', 'también dentro del aviso');
select is(public.team_member_name_internal(pg_temp.id(15), pg_temp.id(1)), null, 'alguien de otro taller no tiene nombre en éste');
select is(pg_temp.told(1302, 13), null, 'quien no está en ese chat no recibe nada');
select is(pg_temp.told(1302, 15), null, 'ni alguien de otro taller');
select is(pg_temp.told(1004, 15), null, 'tampoco de un chat con un cliente');
select pg_temp.says(1401, 24, 12, 'Llegó la caja');
select pg_temp.says(1402, 24, 13, 'Faltan dos cámaras');
select is(pg_temp.told(1402, 11, 12), '11: 2 · Llegó la caja / Faltan dos cámaras | 12: 1 · Faltan dos cámaras', 'en un grupo, a cada uno lo de los demás');
select is((pg_temp.notice(1402, 11)->>'title') || ' ' || (pg_temp.notice(1402, 11)->>'group'), 'El taller true', 'con el nombre del grupo');
select is(pg_temp.notice(1402, 11)->'photo', 'null'::jsonb, 'y sin la foto de uno');

-- Un cliente con cuenta: lo que le contestó el taller.
select pg_temp.says(1501, 25, 14, '¿Cuándo está?');
select pg_temp.says(1502, 25, 12, 'Mañana');
select is(pg_temp.told(1502, 14), '14: 1 · Mañana', 'al cliente, lo del taller');
select is(pg_temp.told(1501, 11), '11: 1 · ¿Cuándo está?', 'al taller, lo del cliente');

-- Qué viaja de cada mensaje.
select pg_temp.says(1601, 21, null, repeat('a', 3000));
select is(length(pg_temp.notice(1601, 11)->'people'->0->'messages'->-1->>'content'), 1000, 'uno largo va recortado');
select pg_temp.says(1602, 21, null, 'Audio recibido', 'file',
  '{"message_type": "audio", "content_type": "audio/ogg", "transcript": {"text": "que quería saber si está lista", "state": "done"}, "wa_id": "56900000000", "raw_payload": {"message": {"type": "audio", "audio": {"id": "x"}}}}');
select is(pg_temp.notice(1602, 11)->'people'->0->'messages'->-1->'metadata',
  '{"message_type": "audio", "content_type": "audio/ogg", "transcript": {"text": "que quería saber si está lista"}, "raw_payload": {"message": {"type": "audio"}}}'::jsonb,
  'de un audio, qué es y lo que se oye; ni el teléfono ni lo que mandó el canal');

-- Sólo la función que manda los avisos.
select ok(not has_function_privilege('authenticated', 'public.chat_notice_v1(uuid, uuid[])', 'execute')
  and not has_function_privilege('anon', 'public.chat_notice_v1(uuid, uuid[])', 'execute')
  and has_function_privilege('service_role', 'public.chat_notice_v1(uuid, uuid[])', 'execute'), 'nadie más la puede leer');

-- Qué versión tiene cada teléfono.
delete from public.website_settings where tenant_id = pg_temp.id(1) and key = 'business_hours_json';
insert into public.user_fcm_tokens (user_id, fcm_token, device_type, device_name, app_build, updated_at) values
  (pg_temp.id(11), 'avisos-nuevo', 'android', 'Galaxy', 2300, now()), (pg_temp.id(11), 'avisos-antes', 'android', 'Honor', null, now());
insert into public.web_push_devices (user_id, tenant_id, endpoint, p256dh, auth, origin) values
  (pg_temp.id(11), pg_temp.id(1), 'https://web.push.apple.com/avisos-inventado', repeat('B', 87), repeat('A', 22), 'https://app.example.invalid');
select is((select string_agg(address || '=' || coalesce(app_build::text, 'no'), ', ' order by address) from public.notice_devices_v1(pg_temp.id(1), array[pg_temp.id(11)])),
  'avisos-antes=no, avisos-nuevo=2300, https://web.push.apple.com/avisos-inventado=no', 'la dice el teléfono que la sabe');
select is((select string_agg(address || '=' || coalesce(app_build::text, 'no'), ', ' order by address) from public.team_message_devices_v1(pg_temp.id(1), array[pg_temp.id(11)])),
  'avisos-antes=no, avisos-nuevo=2300, https://web.push.apple.com/avisos-inventado=no', 'también para un mensaje del equipo');
select ok(not has_function_privilege('authenticated', 'public.notice_devices_v1(uuid, uuid[], text)', 'execute')
  and not has_function_privilege('authenticated', 'public.team_message_devices_v1(uuid, uuid[])', 'execute')
  and not has_function_privilege('service_role', 'public.notice_devices_internal(uuid, uuid[], text, timestamptz, boolean)', 'execute')
  and has_function_privilege('service_role', 'public.notice_devices_v1(uuid, uuid[], text)', 'execute')
  and has_function_privilege('service_role', 'public.team_message_devices_v1(uuid, uuid[])', 'execute'), 'y siguen siendo de quien eran');

-- Leído en el computador, se va del teléfono.
delete from vault.secrets where name = 'push_notification_webhook_secret';
select vault.create_secret('pgtap-avisos', 'push_notification_webhook_secret');
insert into public.message_transcript_runtime (singleton, enabled, endpoint)
values (true, false, 'https://avisos.example.invalid/functions/v1/message-transcribe')
on conflict (singleton) do update set endpoint = excluded.endpoint;
create function pg_temp.signals() returns text language sql as $$
  select coalesce(string_agg(right(request.body #>> '{record,conversation_id}', 2) || '→' || right(request.body #>> '{record,user_id}', 2)
           || ' hasta ' || (request.body #>> '{record,last_read_message_sequence}'), ', '), 'ninguna')
    from net.http_request_queue request
   where request.body ->> 'type' = 'READ' and request.body ->> 'table' = 'conversation_participants' $$;
select pg_temp.am(12);
select public.mark_conversation_read(pg_temp.id(23), pg_temp.id(1302));
select pg_temp.am(null);
select is(pg_temp.signals(), 'ninguna', 'a quien no tiene un teléfono con la app no se le manda nada');
select pg_temp.says(1303, 23, 12, 'Lista');
select pg_temp.am(11);
select public.mark_conversation_read(pg_temp.id(23), pg_temp.id(1303));
select public.mark_conversation_read(pg_temp.id(23), pg_temp.id(1303));
select pg_temp.am(null);
select is(pg_temp.signals(), '23→11 hasta ' || pg_temp.sequence(1303), 'una señal, para esa persona y una sola vez');
select pg_temp.am(11);
select public.mark_conversation_read(pg_temp.id(21), pg_temp.id(1602));
select pg_temp.am(null);
select is(pg_temp.signals(), '23→11 hasta ' || pg_temp.sequence(1303), 'un chat con un cliente ya avisa a todo el taller por su lado');

-- Lo que vuelve a sonar.
select public.team_message_post_internal(pg_temp.id(1), pg_temp.id(12), array[pg_temp.id(1301)], ' · espera respuesta');
select public.team_message_post_internal(pg_temp.id(1), pg_temp.id(12), array[pg_temp.id(1302)]);
select is((select string_agg((sent.body #>> '{record,title}') || ' [' || coalesce(sent.body #>> '{record,note}', '') || ']', ', ' order by sent.id)
             from net.http_request_queue sent where sent.body ->> 'type' = 'TEAM_MESSAGES'),
  'Aurora · espera respuesta [espera respuesta], Aurora []', 'dice que espera respuesta en su propio campo');

select * from finish();
rollback;
