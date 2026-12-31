begin;
select no_plan();

-- Un chat se contesta desde su aviso (20261231480000). Necesita la forma de producción: scripts/db/test_production_shape.sh.
-- Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('4f580000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.am(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_n is null then '{}' else jsonb_build_object('sub', pg_temp.id(p_n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', case when p_n is null then '' else pg_temp.id(p_n)::text end, true) $$;
select pg_temp.am(null);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Respuestas', 'duenio-respuestas@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Otro Taller', 'duenio-otro-respuestas@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-respuestas@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(11, 15) n;
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(11, 15) n);
insert into public.employees (id, tenant_id, first_name, last_name, status, hire_date)
select pg_temp.id(100 + n), pg_temp.id(1), (array['Aurora', 'Benito', 'Camila'])[n - 10], 'Inventada', 'active', current_date - 200 from generate_series(11, 13) n;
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
  (pg_temp.id(31), pg_temp.id(1), 'respuestas-prueba', 'Inventado', true);
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, status, is_group, title, created_by) values
  (pg_temp.id(21), pg_temp.id(1), 'support', 'whatsapp', 'customer', 'active', false, 'Cliente Inventado', null),
  (pg_temp.id(22), pg_temp.id(1), 'support', 'whatsapp', 'customer', 'active', false, 'Hace dos días', null),
  (pg_temp.id(23), pg_temp.id(1), 'internal', 'internal', 'internal', 'active', false, null, pg_temp.id(11)),
  (pg_temp.id(24), pg_temp.id(1), 'support', 'whatsapp', 'customer', 'active', false, 'Se cerró', null),
  (pg_temp.id(25), pg_temp.id(1), 'support', 'website_portal', 'customer', 'active', false, null, pg_temp.id(14));
insert into public.conversation_participants (conversation_id, user_id, tenant_id, role, last_read_at) values
  (pg_temp.id(23), pg_temp.id(11), pg_temp.id(1), 'admin', now() - interval '1 day'), (pg_temp.id(23), pg_temp.id(12), pg_temp.id(1), 'member', now() - interval '1 day'),
  (pg_temp.id(25), pg_temp.id(14), pg_temp.id(1), 'member', now() - interval '1 day');
insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id, external_wa_id, contact_name) values
  (pg_temp.id(1), pg_temp.id(21), pg_temp.id(31), '56900000021', 'Cliente'), (pg_temp.id(1), pg_temp.id(22), pg_temp.id(31), '56900000022', 'Otra'),
  (pg_temp.id(1), pg_temp.id(24), pg_temp.id(31), '56900000024', 'La que se cerró')
  on conflict do nothing;
update public.whatsapp_outbox_runtime set enabled = false;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'team_chat_mode', 'on');

create function pg_temp.says(p_n integer, p_chat integer, p_from integer, p_text text, p_at timestamptz default now()) returns void language sql as $$
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, external_provider, created_at)
  select pg_temp.id(p_n), chat.id, pg_temp.id(p_from), chat.tenant_id, p_text, 'text',
         case when chat.channel = 'whatsapp' then case when p_from is null then 'inbound' else 'outbound' end end,
         case when chat.channel = 'whatsapp' then 'whatsapp' end, p_at
    from public.conversations chat where chat.id = pg_temp.id(p_chat) $$;
create function pg_temp.sequence(p_n integer) returns bigint language sql as $$ select message_sequence from public.messages where id = pg_temp.id(p_n) $$;
-- La clave de una persona para el aviso de un mensaje, como la hace la función.
create function pg_temp.key(p_message integer, p_person integer) returns text language sql immutable as $$
  select encode(sha256(convert_to('clave ' || p_message || ' de ' || p_person, 'UTF8')), 'hex') $$;
create function pg_temp.given(p_message integer, p_person integer) returns boolean language sql as $$
  select public.chat_notice_key_v1(pg_temp.id(p_message), pg_temp.id(p_person), encode(sha256(convert_to(pg_temp.key(p_message, p_person), 'UTF8')), 'hex')) $$;
-- La función llama sin persona: cada llamada es una transacción aparte.
create function pg_temp.replies(p_message integer, p_person integer, p_reply integer, p_text text) returns text language plpgsql as $$
declare v jsonb;
begin
  perform pg_temp.am(null);
  v := public.chat_notice_reply_v1(pg_temp.key(p_message, p_person), pg_temp.id(p_reply), p_text);
  perform pg_temp.am(null);
  return concat_ws(' · ', v->>'state', v->>'words');
end $$;
create function pg_temp.reads(p_message integer, p_person integer) returns text language plpgsql as $$
declare v jsonb;
begin
  perform pg_temp.am(null);
  v := public.chat_notice_read_v1(pg_temp.key(p_message, p_person));
  perform pg_temp.am(null);
  return concat_ws(' · ', v->>'state', v->>'words');
end $$;
-- «12: Sí»: quién lo escribió y qué dice, lo que salió del taller en ese chat.
create function pg_temp.sent(p_chat integer) returns text language sql as $$
  select coalesce(string_agg(right(message.sender_id::text, 2) || ': ' || message.content, ' / ' order by message.message_sequence), 'nada')
    from public.messages message
   where message.conversation_id = pg_temp.id(p_chat) and message.metadata->>'client_message_id' like 'temp-%' $$;

-- A quién se le da.
select pg_temp.says(1001, 21, null, '¿Está lista?');
select pg_temp.says(1301, 23, 11, '¿Quedó lista?');
select is(pg_temp.given(1001, 11), true, 'a alguien del taller, para un chat con un cliente');
select is(pg_temp.given(1301, 12), true, 'a quien está en un chat del equipo');
select is(pg_temp.given(1301, 13), false, 'a quien no está en ese chat, no');
select is(pg_temp.given(1001, 14), false, 'a un cliente, no');
select is(pg_temp.given(1001, 15), false, 'a alguien de otro taller, no');
select is(public.chat_notice_key_v1(pg_temp.id(1001), pg_temp.id(11), 'corta'), false, 'sólo se guarda una huella');
select is((select count(*)::integer from public.chat_notice_keys kept where kept.key_hash = pg_temp.key(1001, 11)), 0, 'y nunca la clave');

-- WhatsApp: por su cola, a nombre de esa persona.
select is(pg_temp.replies(1001, 11, 501, '  Sí, a las cinco  '), 'sent', 'sale');
select is(pg_temp.sent(21), '11: Sí, a las cinco', 'como un mensaje de quien contestó');
select is((select right(queued.actor_id::text, 2) || ' ' || (queued.request->>'phoneNumber') || ' ' || (queued.request #>> '{metadata,client_message_id}')
             from public.whatsapp_outbox queued where queued.tenant_id = pg_temp.id(1)),
  '11 56900000021 temp-wa-' || pg_temp.id(501), 'en la cola de siempre, con la llave de un mensaje escrito por una persona');
select ok((select chat.staff_last_read_message_sequence >= pg_temp.sequence(1001) from public.conversations chat where chat.id = pg_temp.id(21)), 'y el chat queda leído');
select is(pg_temp.replies(1001, 11, 501, '  Sí, a las cinco  '), 'sent', 'tocarlo dos veces contesta lo mismo');
select is(pg_temp.sent(21), '11: Sí, a las cinco', 'y es un solo mensaje');
select is(pg_temp.given(1001, 12), true, 'otra persona tiene la suya');
select is(pg_temp.replies(1001, 12, 502, 'Yo se la entrego'), 'sent', 'y contesta con ella');
select is(pg_temp.sent(21), '11: Sí, a las cinco / 12: Yo se la entrego', 'a su nombre');

-- Lo que no sale, se dice.
select pg_temp.says(1201, 22, null, 'Hola', now() - interval '25 hours');
select ok(pg_temp.given(1201, 11), 'un aviso de ayer');
select is(pg_temp.replies(1201, 11, 511, 'Hola'), 'closed · Pasaron 24 horas: contéstale desde el chat', 'pasadas las 24 horas WhatsApp no lo recibe');
select is(pg_temp.sent(22), 'nada', 'y no se manda');
select is((select chat.staff_last_read_message_sequence from public.conversations chat where chat.id = pg_temp.id(22)), null, 'ni queda leído');
select is(pg_temp.replies(1001, 11, 503, '   '), 'failed · No se envió', 'sin nada escrito');
select is(pg_temp.replies(1001, 13, 504, 'Hola'), 'gone · El aviso venció: contéstale desde el chat', 'con una clave que nadie dio');
select pg_temp.says(1251, 24, null, 'Gracias por todo');
select ok(pg_temp.given(1251, 11), 'el último de un chat');
select pg_temp.am(11);
update public.conversations set status = 'resolved' where id = pg_temp.id(24);
select is(pg_temp.replies(1251, 11, 505, 'Hola'), 'closed · Este chat está cerrado', 'que después se cerró');
update public.whatsapp_channels set is_active = false where id = pg_temp.id(31);
select is(pg_temp.replies(1001, 12, 506, 'Hola'), 'failed · No se envió', 'si la cola no lo recibe');
update public.whatsapp_channels set is_active = true where id = pg_temp.id(31);
select is(pg_temp.sent(21), '11: Sí, a las cinco / 12: Yo se la entrego', 'ninguno de ésos salió');

-- Lo que dura, y de quién es.
select pg_temp.says(1002, 21, null, 'Gracias');
select ok(pg_temp.given(1002, 11) and pg_temp.given(1002, 12), 'llegó otro');
select is((select string_agg(pg_temp.replies(1002, 11, 520 + n, 'Mensaje ' || n), ', ' order by n) from generate_series(1, 6) n),
  'sent, sent, sent, sent, sent, gone · El aviso venció: contéstale desde el chat', 'con una clave se escribe hasta cinco veces');
update public.user_profiles set is_active = false where user_id = pg_temp.id(12);
select is(pg_temp.replies(1002, 12, 530, 'Hola'), 'gone · El aviso venció: contéstale desde el chat', 'a quien ya no trabaja acá no le sirve');
select is(pg_temp.reads(1002, 12), 'gone · El aviso venció', 'tampoco para marcar leído');
update public.user_profiles set is_active = true where user_id = pg_temp.id(12);
update public.chat_notice_keys set created_at = now() - interval '6 days' where message_id = pg_temp.id(1002) and user_id = pg_temp.id(12);
select is(pg_temp.replies(1002, 12, 531, 'Hola'), 'gone · El aviso venció: contéstale desde el chat', 'vence a los cinco días');
select ok(pg_temp.given(1001, 13), 'llega otra');
select is((select count(*)::integer from public.chat_notice_keys kept where kept.created_at < now() - interval '5 days'), 0, 'y se van las vencidas');

-- Marcar como leído.
select pg_temp.says(1003, 21, null, '¿Y la otra?');
select pg_temp.says(1004, 21, null, '¿Aló?');
select ok(pg_temp.given(1003, 12), 'el aviso del primero');
select is(pg_temp.reads(1003, 12), 'read', 'se marca');
select is((select chat.staff_last_read_message_sequence from public.conversations chat where chat.id = pg_temp.id(21)), pg_temp.sequence(1003), 'hasta el que se avisó: el que entró después sigue sin leer');

-- Un chat del equipo.
select is(pg_temp.replies(1301, 12, 541, 'Sí, quedó lista'), 'sent', 'se contesta igual');
select is(pg_temp.replies(1301, 12, 541, 'Sí, quedó lista'), 'sent', 'aunque se toque dos veces');
select is(pg_temp.sent(23), '12: Sí, quedó lista', 'un solo mensaje, de quien contestó');
select is((select right(question.asked_to::text, 2) || ' ' || (question.answer_id = (select message.id from public.messages message
                    where message.conversation_id = pg_temp.id(23) and message.metadata->>'client_message_id' like 'temp-%'))::text
             from public.team_questions question where question.message_id = pg_temp.id(1301)), '12 true', 'y la pregunta deja de esperar');
select is((select member.last_read_message_sequence from public.conversation_participants member
             where member.conversation_id = pg_temp.id(23) and member.user_id = pg_temp.id(12)), pg_temp.sequence(1301), 'leído por esa persona');

-- El chat de la página.
select pg_temp.says(1501, 25, 14, '¿Cuándo está?');
select ok(pg_temp.given(1501, 11), 'también se contesta');
select is(pg_temp.replies(1501, 11, 551, 'Mañana'), 'sent', 'sale');
select is(pg_temp.sent(25), '11: Mañana', 'como un mensaje más');

-- Nadie más que la función.
select ok(not has_function_privilege('anon', 'public.chat_notice_reply_v1(text, uuid, text)', 'execute')
  and not has_function_privilege('authenticated', 'public.chat_notice_reply_v1(text, uuid, text)', 'execute')
  and not has_function_privilege('anon', 'public.chat_notice_read_v1(text)', 'execute')
  and not has_function_privilege('authenticated', 'public.chat_notice_read_v1(text)', 'execute')
  and not has_function_privilege('authenticated', 'public.chat_notice_key_v1(uuid, uuid, text)', 'execute')
  and not has_function_privilege('service_role', 'public.chat_notice_use_internal(text, boolean)', 'execute')
  and not has_table_privilege('service_role', 'public.chat_notice_keys', 'select')
  and has_function_privilege('service_role', 'public.chat_notice_reply_v1(text, uuid, text)', 'execute'), 'ni la app ni la página las pueden llamar');

select * from finish();
rollback;
