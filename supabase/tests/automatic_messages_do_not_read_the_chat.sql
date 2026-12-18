begin;

select plan(21);

-- Un mensaje automático no marca el chat como leído (R-127, 2026-12-18).
--
-- La regla de mayo (20260518135000): si alguien del equipo le contesta al
-- cliente, lo anterior deja de contar como no leído para todos. Desde
-- noviembre los avisos del taller, la petición de reseña, la respuesta al
-- tocar un botón, la confirmación del presupuesto y la IA fuera de horario
-- salen a nombre de quien atiende el trabajo, y el disparador los tomaba por
-- una respuesta: escondía lo que el cliente había escrito y borraba la
-- notificación de todos los teléfonos. Ahora sólo lo que escribe una persona
-- en el chat (la llave `temp-…` del compositor) mueve el cursor del equipo.
--
-- Los mensajes se escriben como los escribe la bandeja de salida: con la llave
-- y sin `source`, que llega después con un UPDATE. Una prueba que inserta el
-- mensaje con `source` ya puesto pasaba mientras producción seguía fallando.
-- Todo es sintético y se deshace al final.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name) values
  ('a1270000-0000-4000-8000-000000000001', 'Taller de prueba de lectura');

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  'a1270000-0000-4000-8000-000000000091',
  'authenticated', 'authenticated', 'lectura-equipo@example.invalid', '', now(),
  '{}'::jsonb,
  jsonb_build_object('tenant_id', 'a1270000-0000-4000-8000-000000000001'),
  now(), now()
);

-- Una copia con los disparadores de alta de cuentas puede dejar filas propias.
delete from public.user_profiles where user_id = 'a1270000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('a1270000-0000-4000-8000-000000000091', 'a1270000-0000-4000-8000-000000000001',
   'admin', '{}'::jsonb, true);

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.customers (id, tenant_id, name, phone) values
  ('a1270000-0000-4000-8000-000000000111', 'a1270000-0000-4000-8000-000000000001',
   'Cliente de Prueba', '+56 9 1270 0127');

insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  ('a1270000-0000-4000-8000-000000000131', 'a1270000-0000-4000-8000-000000000001',
   'lectura-test', 'Sintético', true);

insert into public.conversations (id, tenant_id, type, channel, title, status, created_by) values
  ('a1270000-0000-4000-8000-000000000311', 'a1270000-0000-4000-8000-000000000001', 'support',
   'whatsapp', 'Cliente de Prueba', 'active', 'a1270000-0000-4000-8000-000000000091');
insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id,
  customer_id, external_wa_id, external_phone_number) values
  ('a1270000-0000-4000-8000-000000000001', 'a1270000-0000-4000-8000-000000000311',
   'a1270000-0000-4000-8000-000000000131', 'a1270000-0000-4000-8000-000000000111',
   '56912700127', '56912700127');

create or replace function pg_temp.r127_say(p_id text, p_sender uuid, p_direction text,
                                            p_metadata jsonb, p_seconds int, p_type text default 'text')
returns void language sql as $$
  insert into public.messages (
    id, conversation_id, sender_id, tenant_id, content, type, metadata,
    message_direction, created_at
  ) values (
    ('a1270000-0000-4000-8000-' || lpad(p_id, 12, '0'))::uuid,
    'a1270000-0000-4000-8000-000000000311', p_sender,
    'a1270000-0000-4000-8000-000000000001', 'mensaje ' || p_id, p_type, p_metadata,
    p_direction, now() + make_interval(secs => p_seconds)
  );
$$;

create or replace function pg_temp.r127_cursor()
returns bigint language sql as $$
  select staff_last_read_message_sequence from public.conversations
   where id = 'a1270000-0000-4000-8000-000000000311';
$$;

create or replace function pg_temp.r127_seq(p_id text)
returns bigint language sql as $$
  select message_sequence from public.messages
   where id = ('a1270000-0000-4000-8000-' || lpad(p_id, 12, '0'))::uuid;
$$;

create or replace function pg_temp.r127_as_staff()
returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object(
    'sub', 'a1270000-0000-4000-8000-000000000091', 'role', 'authenticated')::text, true);
  select set_config('request.jwt.claim.sub', 'a1270000-0000-4000-8000-000000000091', true);
$$;

create or replace function pg_temp.r127_as_nobody()
returns void language sql as $$
  select set_config('request.jwt.claims', '{}', true);
  select set_config('request.jwt.claim.sub', '', true);
$$;

create or replace function pg_temp.r127_unread()
returns integer language plpgsql as $$
declare
  v_count integer;
begin
  perform pg_temp.r127_as_staff();
  select coalesce(sum(c.unread_count), 0)::integer into v_count
    from public.inbox_unread_counts_v1() c
   where c.conversation_id = 'a1270000-0000-4000-8000-000000000311';
  perform pg_temp.r127_as_nobody();
  return v_count;
end;
$$;

create or replace function pg_temp.r127_enqueue(p_key text, p_text text, p_metadata jsonb)
returns uuid language plpgsql as $$
declare
  v_result jsonb;
begin
  perform pg_temp.r127_as_staff();
  v_result := public.enqueue_whatsapp_message_v1(jsonb_build_object(
    'conversationId', 'a1270000-0000-4000-8000-000000000311',
    'phoneNumber', '+56912700127',
    'contactName', 'Cliente de Prueba',
    'customerId', 'a1270000-0000-4000-8000-000000000111',
    'type', 'text',
    'text', p_text,
    'metadata', p_metadata || jsonb_build_object('client_message_id', p_key)));
  perform pg_temp.r127_as_nobody();
  return (v_result->>'message_id')::uuid;
end;
$$;

-- ---------------------------------------------------------------------------
-- La regla
-- ---------------------------------------------------------------------------

select is(
  (select array_agg(public.chat_message_written_by_a_person_internal(m) order by n)
     from (values
       (1, jsonb_build_object('client_message_id', 'temp-1734550000000')),
       (2, jsonb_build_object('client_message_id', 'temp-wa-1734550000000', 'source', 'flutter_erp')),
       (3, jsonb_build_object('client_message_id', 'temp-wa-template-1734550000000')),
       (4, jsonb_build_object('client_message_id', 'temp-file-1734550000000-1')),
       (5, jsonb_build_object('client_message_id', 'temp-meta-1734550000000')),
       (6, jsonb_build_object('client_message_id', 'workshop-notice:5c1e')),
       (7, jsonb_build_object('client_message_id', 'review-request:5c1e')),
       (8, jsonb_build_object('client_message_id', 'card-reply:wamid.x')),
       (9, jsonb_build_object('client_message_id', 'quote-review:wamid.x')),
       (10, jsonb_build_object('client_message_id', 'after-hours:5c1e')),
       (11, jsonb_build_object('client_message_id', 'supplier-order:5c1e')),
       (12, jsonb_build_object('source', 'flutter_erp', 'invoiceId', '5c1e')),
       (13, '{}'::jsonb),
       (14, null::jsonb)) as t(n, m)),
  array[true, true, true, true, true, false, false, false, false, false, false, false, false, false],
  'only the chat composer''s key says a person wrote it');

select is((select count(*)::integer
     from (values ('anon'), ('authenticated')) as r(role_name)
    where has_function_privilege(r.role_name, 'public.chat_message_written_by_a_person_internal(jsonb)', 'execute')),
  0, 'the rule is out of the app''s reach');

-- ---------------------------------------------------------------------------
-- Lo que sale solo no lee el chat
-- ---------------------------------------------------------------------------

select pg_temp.r127_say('201', null, 'inbound', '{}'::jsonb, 1);
-- Así entra un aviso del taller por la bandeja de salida: llave, sin `source`.
select pg_temp.r127_say('202', 'a1270000-0000-4000-8000-000000000091', 'outbound',
  jsonb_build_object('client_message_id', 'workshop-notice:a127', 'channel', 'whatsapp',
                     'status', 'queued'), 2);

select is(pg_temp.r127_cursor(), null::bigint,
  'a workshop notice sent in a person''s name does not read the chat');
select is(pg_temp.r127_unread(), 1,
  'the customer''s message is still unread after the notice');

select pg_temp.r127_say('203', 'a1270000-0000-4000-8000-000000000091', 'outbound',
  jsonb_build_object('client_message_id', 'review-request:a127'), 3);
select pg_temp.r127_say('204', 'a1270000-0000-4000-8000-000000000091', 'outbound',
  jsonb_build_object('client_message_id', 'card-reply:wamid.a127'), 4);
select pg_temp.r127_say('205', 'a1270000-0000-4000-8000-000000000091', 'outbound',
  jsonb_build_object('client_message_id', 'quote-review:wamid.a127'), 5);
select pg_temp.r127_say('206', 'a1270000-0000-4000-8000-000000000091', 'outbound',
  jsonb_build_object('client_message_id', 'after-hours:a127'), 6);
-- Aunque la etiqueta viniera puesta desde el principio, no es una persona.
select pg_temp.r127_say('207', 'a1270000-0000-4000-8000-000000000091', 'outbound',
  jsonb_build_object('client_message_id', 'una-automatizacion-nueva:a127', 'source', 'flutter_erp'), 7);
-- Una factura mandada desde la caja no es leer el chat.
select pg_temp.r127_say('208', 'a1270000-0000-4000-8000-000000000091', 'outbound',
  jsonb_build_object('source', 'flutter_erp', 'invoiceId', 'a127'), 8);

select is(pg_temp.r127_cursor(), null::bigint,
  'no automation and no document sent from another screen reads the chat');
select is(pg_temp.r127_unread(), 1,
  'the customer''s message survives every automatic message');
select is((select last_message_at from public.conversations
            where id = 'a1270000-0000-4000-8000-000000000311'),
          now() + make_interval(secs => 8),
  'an automatic message still moves the chat to the top of the list');

-- ---------------------------------------------------------------------------
-- Lo que escribe una persona en el chat sí lo lee
-- ---------------------------------------------------------------------------

select pg_temp.r127_say('209', 'a1270000-0000-4000-8000-000000000091', 'outbound',
  jsonb_build_object('client_message_id', 'temp-wa-1734550000009', 'channel', 'whatsapp'), 9);
select is(pg_temp.r127_cursor(), pg_temp.r127_seq('209'),
  'a reply written in the chat reads it');
select is(pg_temp.r127_unread(), 0, 'and nothing is left unread');
select is((select staff_last_read_at from public.conversations
            where id = 'a1270000-0000-4000-8000-000000000311'),
          now() + make_interval(secs => 9),
  'the team cursor carries the time of the reply');

select pg_temp.r127_say('210', null, 'inbound', '{}'::jsonb, 10);
select is(pg_temp.r127_unread(), 1, 'a new customer message is unread again');

select pg_temp.r127_say('211', 'a1270000-0000-4000-8000-000000000091', 'outbound',
  jsonb_build_object('client_message_id', 'temp-meta-1734550000011'), 11);
select is(pg_temp.r127_cursor(), pg_temp.r127_seq('211'),
  'an Instagram reply written in the chat reads it too');

select pg_temp.r127_say('212', null, 'inbound', '{}'::jsonb, 12);
select pg_temp.r127_say('213', 'a1270000-0000-4000-8000-000000000091', 'outbound',
  jsonb_build_object('client_message_id', 'temp-wa-1734550000013'), 13, 'system');
select is(pg_temp.r127_cursor(), pg_temp.r127_seq('211'),
  'a system message does not read the chat');
select is(pg_temp.r127_unread(), 1, 'so the last customer message stays unread');

-- ---------------------------------------------------------------------------
-- Por la bandeja de salida de verdad
-- ---------------------------------------------------------------------------

select ok(pg_temp.r127_enqueue('workshop-notice:a127-real', 'Hola, su bicicleta está lista.',
            jsonb_build_object('source', 'workshop_notice', 'workshop_notice_id', 'a127')) is not null,
  'the outbox accepts an automatic notice');
select is((select metadata ->> 'source' from public.messages
            where metadata ->> 'client_message_id' = 'workshop-notice:a127-real'), null,
  'the outbox writes the first row without the tag, as in production');
select is(pg_temp.r127_cursor(), pg_temp.r127_seq('211'),
  'a notice through the real outbox does not read the chat');
select is(pg_temp.r127_unread(), 1, 'and the customer message is still unread');

select ok(pg_temp.r127_enqueue('temp-wa-1734550000099', 'Sí, la tenemos lista.',
            jsonb_build_object('source', 'flutter_erp')) is not null,
  'the outbox accepts a reply written in the chat');
select is(pg_temp.r127_cursor(),
          (select message_sequence from public.messages
            where metadata ->> 'client_message_id' = 'temp-wa-1734550000099'),
  'a reply through the real outbox reads the chat');

-- ---------------------------------------------------------------------------
-- Las mediciones del mesón cuentan sólo lo que escribió una persona
-- ---------------------------------------------------------------------------

select ok(position('chat_message_written_by_a_person_internal(m.metadata)' in
            pg_get_functiondef('public.counter_work_share_internal(uuid,timestamptz,timestamptz)'::regprocedure)) > 0
      and position('chat_message_written_by_a_person_internal(o.metadata)' in
            pg_get_functiondef('public.counter_cover_waits_internal(uuid,timestamptz,timestamptz)'::regprocedure)) > 0
      and position('chat_message_written_by_a_person_internal(p.metadata)' in
            pg_get_functiondef('public.counter_cover_waits_internal(uuid,timestamptz,timestamptz)'::regprocedure)) > 0,
  'who does the counter work and what waits for the expert count only what a person wrote');

select * from finish();
rollback;
