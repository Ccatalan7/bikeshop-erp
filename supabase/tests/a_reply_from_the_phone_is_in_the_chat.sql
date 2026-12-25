-- Lo que el taller contesta desde la app de Instagram queda en el chat (20261225120000).
begin;
select plan(17);
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name) values ('9f225120-0000-4000-8000-000000000001', 'Eco A');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('9f225120-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'eco-a@example.invalid', '', now(), '{}'::jsonb,
  jsonb_build_object('tenant_id', '9f225120-0000-4000-8000-000000000001'), now(), now());
delete from public.user_profiles where user_id = '9f225120-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
values ('9f225120-0000-4000-8000-000000000091', '9f225120-0000-4000-8000-000000000001', 'admin', '{}'::jsonb, true);
insert into public.meta_channels (id, tenant_id, provider, external_account_id, display_name, is_active)
values ('9f225120-0001-4000-8000-000000000001', '9f225120-0000-4000-8000-000000000001', 'instagram', 'ig-eco', 'Instagram Eco', true);

create temporary table chat as
select (public.ingest_meta_message('instagram', 'ig-eco', 'message:1', 'm-1', 'cliente-1', null, null, 'text', 'Hola', now() - interval '2 hours') ->> 'conversation_id')::uuid as id;

select ok((select staff_last_read_message_sequence is null or staff_last_read_message_sequence < (select max(message_sequence) from public.messages where conversation_id = chat.id)
  from public.conversations c, chat where c.id = chat.id), 'el mensaje del cliente está sin leer');

-- ── Contestado desde el celular ────────────────────────────────────────────
create temporary table eco as
select public.record_meta_echo_event('instagram', 'ig-eco', 'echo:2', 'm-2', 'cliente-1', now() - interval '1 hour',
  '{"message_id":"m-2","message_type":"text","text":"Sí, abrimos hasta las 19:00"}') as r;
select ok((select r ->> 'message_id' from eco) is not null, 'el eco crea el mensaje');
select is((select content || '|' || message_direction || '|' || external_status || '|' || coalesce(sender_id::text, 'sin persona')
  from public.messages where id = (select (r ->> 'message_id')::uuid from eco)),
  'Sí, abrimos hasta las 19:00|outbound|sent|sin persona', 'con su texto y del lado del taller');
select is((select conversation_id from public.messages where id = (select (r ->> 'message_id')::uuid from eco)), (select id from chat), 'en el mismo chat');
select is((select c.staff_last_read_message_sequence from public.conversations c, chat where c.id = chat.id),
  (select max(message_sequence) from public.messages where conversation_id = (select id from chat)), 'y el chat queda leído');
select is(public.chat_message_class_internal((select metadata from public.messages where id = (select (r ->> 'message_id')::uuid from eco))), 'chat', 'lo escribió una persona');
select is((public.record_meta_echo_event('instagram', 'ig-eco', 'echo:2', 'm-2', 'cliente-1', now(), '{"message_type":"text","text":"Sí, abrimos hasta las 19:00"}') ->> 'duplicate'),
  'true', 'el mismo eco otra vez no hace nada');
select is((select count(*)::integer from public.messages where conversation_id = (select id from chat)), 2, 'y no se repite');
create temporary table foto as
select (public.record_meta_echo_event('instagram', 'ig-eco', 'echo:3', 'm-3', 'cliente-1', now(),
  '{"message_type":"image","text":"Imagen recibida"}') ->> 'message_id')::uuid as id;
select is((select content from public.messages where id = (select id from foto)), 'Imagen enviada', 'una foto dice que se envió');

-- ── Mandado desde el ERP ───────────────────────────────────────────────────
create temporary table envio as
select (public.begin_meta_outbound_send('9f225120-0000-4000-8000-000000000091', (select id from chat), 'temp-eco-1', encode(extensions.digest(convert_to((select id from chat)::text || E'\nTe esperamos', 'UTF8'), 'sha256'), 'hex'), 'Te esperamos') ->> 'attempt_id')::uuid as id;
select is(public.record_meta_echo_event('instagram', 'ig-eco', 'echo:4', 'm-4', 'cliente-1', now(), '{"message_type":"text","text":"Te esperamos"}') ->> 'message_id',
  null, 'si el envío del ERP no ha terminado, el eco lo espera');
select ok((public.finalize_meta_outbound_send((select id from envio), 'm-4') ->> 'message_id') is not null, 'el envío termina');
select is((select sender_id::text from public.messages where external_message_id = '9f225120-0001-4000-8000-000000000001:m-4'),
  '9f225120-0000-4000-8000-000000000091', 'y el mensaje es de quien lo mandó');
select is((select count(*)::integer from public.messages where external_message_id = '9f225120-0001-4000-8000-000000000001:m-4'), 1, 'uno solo');

-- ── Lo que no puede pasar ──────────────────────────────────────────────────
select throws_ok($$insert into public.messages (conversation_id, tenant_id, content, type, metadata, external_provider, external_message_id, message_direction)
  select id, '9f225120-0000-4000-8000-000000000001', 'inventado', 'text', '{"source":"meta_app"}', 'instagram', '9f225120-0001-4000-8000-000000000001:m-99', 'outbound' from chat$$,
  '42501', null, 'sin el eco de Meta no entra una respuesta');
select is(public.record_meta_echo_event('instagram', 'ig-otra', 'echo:5', 'm-5', 'cliente-1', now(), '{"message_type":"text","text":"x"}') ->> 'reason',
  'channel_not_found', 'ni la de otra cuenta');

-- ── El taller escribe primero ──────────────────────────────────────────────
create temporary table primero as
select public.record_meta_echo_event('instagram', 'ig-eco', 'echo:6', 'm-6', 'cliente-2', now(), '{"message_type":"text","text":"Su bici está lista"}') as r;
select is((select c.status || '|' || c.channel from public.conversations c where c.id = (select (r ->> 'conversation_id')::uuid from primero)), 'active|instagram', 'abre su chat');
select ok(not has_function_privilege('service_role', 'public.store_meta_app_reply_internal(uuid)', 'execute'), 'sólo la base guarda un eco');

select * from finish();
rollback;
