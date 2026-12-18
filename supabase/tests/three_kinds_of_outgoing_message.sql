begin;

select plan(14);

-- Tres clases de mensaje saliente (R-128, 2026-12-18): escrito por una persona en
-- el chat, enviado solo por el ERP, o enviado por una persona desde otra pantalla.
-- Cada regla pide la suya. Todo es sintético y se deshace al final.

select is(
  (select array_agg(public.chat_message_class_internal(m) order by n)
     from (values
       (1, jsonb_build_object('client_message_id', 'temp-1734550000000')),
       (2, jsonb_build_object('client_message_id', 'temp-wa-1734550000000', 'source', 'flutter_erp')),
       (3, jsonb_build_object('client_message_id', 'temp-meta-1734550000000')),
       (4, jsonb_build_object('client_message_id', 'workshop-notice:5c1e')),
       (5, jsonb_build_object('client_message_id', 'review-request:5c1e')),
       (6, jsonb_build_object('client_message_id', 'card-reply:wamid.x')),
       (7, jsonb_build_object('client_message_id', 'quote-review:wamid.x')),
       (8, jsonb_build_object('client_message_id', 'quote-adjust:5c1e')),
       (9, jsonb_build_object('client_message_id', 'quote-text:5c1e')),
       (10, jsonb_build_object('client_message_id', 'after-hours:5c1e')),
       (11, jsonb_build_object('client_message_id', 'supplier-order:5c1e')),
       (12, jsonb_build_object('workshop_notice_id', '5c1e')),
       (13, jsonb_build_object('source', 'workshop_quote_adjusted')),
       (14, jsonb_build_object('source', 'flutter_erp', 'invoiceId', '5c1e')),
       (15, jsonb_build_object('client_message_id', 'algo-nuevo-sin-registrar')),
       (16, '{}'::jsonb),
       (17, null::jsonb)) as t(n, m)),
  array['chat', 'chat', 'chat', 'automatic', 'automatic', 'automatic', 'automatic', 'automatic',
        'automatic', 'automatic', 'automatic', 'automatic', 'automatic', 'elsewhere',
        'automatic', 'automatic', 'automatic'],
  'each outgoing message has one class, and the unknown counts as automatic');

select is(
  (select count(*)::integer
     from (values
       (jsonb_build_object('client_message_id', 'temp-wa-1')),
       (jsonb_build_object('client_message_id', 'workshop-notice:1')),
       (jsonb_build_object('source', 'flutter_erp')),
       ('{}'::jsonb)) as t(m)
    where public.chat_after_hours_is_automatic_internal(m) <> (public.chat_message_class_internal(m) = 'automatic')
       or public.chat_message_written_by_a_person_internal(m) <> (public.chat_message_class_internal(m) = 'chat')),
  0, 'the two older questions answer from the class');

select is(
  (select public.chat_message_class_internal(jsonb_build_object('client_message_id', 'workshop-notice:1',
                                                                'channel', 'whatsapp', 'status', 'queued'))),
  (select public.chat_message_class_internal(jsonb_build_object('client_message_id', 'workshop-notice:1',
                                                                'source', 'workshop_notice', 'workshop_notice_id', '1',
                                                                'status', 'delivered'))),
  'the class of the outbox''s first row is the class of the finished row');

select is((select count(*)::integer
     from (values ('anon'), ('authenticated')) as r(role_name)
    where has_function_privilege(r.role_name, 'public.chat_message_class_internal(jsonb)', 'execute')),
  0, 'the class is out of the app''s reach');

-- Cada regla pide la suya.
select ok(position($l$public.chat_message_class_internal(answer.metadata) = 'chat'$l$ in
            pg_get_functiondef('public.chat_after_hours_pending_internal(timestamptz)'::regprocedure)) > 0
      and position($l$answer.message_sequence >= inbound.first_sequence$l$ in
            pg_get_functiondef('public.chat_after_hours_pending_internal(timestamptz)'::regprocedure)) > 0
      and position($l$inbound.first_sequence - 1,$l$ in
            pg_get_functiondef('public.chat_after_hours_pending_internal(timestamptz)'::regprocedure)) > 0,
  'after hours, Claude does not answer over a reply written in the chat, counted by message number');
select ok(position($l$answer.message_sequence > v_row.from_sequence$l$ in
            pg_get_functiondef('public.chat_after_hours_run_internal(timestamptz)'::regprocedure)) > 0
      and position($l$answer.message_sequence > v_reply.from_sequence$l$ in
            pg_get_functiondef('public.chat_after_hours_finish_internal(uuid,jsonb,jsonb,text,numeric,text,timestamptz)'::regprocedure)) > 0,
  'after hours, retrying and finishing look from the customer''s first message, as detecting does');
select ok(position($l$public.chat_message_class_internal(m.metadata) = 'chat'$l$ in
            pg_get_functiondef('public.chat_review_other_task_done_internal(public.chat_review_actions)'::regprocedure)) > 0
      and (length(pg_get_functiondef('public.chat_review_other_task_done_internal(public.chat_review_actions)'::regprocedure))
           - length(replace(pg_get_functiondef('public.chat_review_other_task_done_internal(public.chat_review_actions)'::regprocedure),
                            'm.external_message_id is not null', ''))) / length('m.external_message_id is not null') = 2,
  'a reply task closes with a reply written in the chat, and nothing closes with a message only queued');
select ok(position($l$public.chat_message_class_internal(m.metadata) = 'chat'$l$ in
          pg_get_functiondef('public.agent_today_chats_internal(uuid,timestamptz)'::regprocedure)) > 0,
  'Today waits for a reply until someone writes it in the chat');
select ok(position($l$', desde otra pantalla'$l$ in
          pg_get_functiondef('public.chat_after_hours_context_internal(uuid)'::regprocedure)) > 0,
  'the history Claude reads says who spoke and from where');

-- ---------------------------------------------------------------------------
-- De noche: una persona escribe antes de la consulta, el cliente pregunta, y
-- después llegan un aviso, una factura de la caja y una respuesta en el chat.
-- ---------------------------------------------------------------------------

insert into public.tenants (id, shop_name, timezone) values
  ('a1280000-0000-4000-8000-000000000001', 'Taller de prueba de noche', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('a1280000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'noche-equipo@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = 'a1280000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('a1280000-0000-4000-8000-000000000091', 'a1280000-0000-4000-8000-000000000001', 'admin', '{}', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.website_settings (tenant_id, key, value)
select 'a1280000-0000-4000-8000-000000000001', 'business_hours_json',
       jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'),
         'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from generate_series(0, 6) d;
insert into public.company_settings (tenant_id, key, value) values
  ('a1280000-0000-4000-8000-000000000001', 'chat_after_hours_mode', 'shadow');
-- La copia de producción no trae el interruptor de Claude fuera de horario.
insert into public.chat_after_hours_runtime (singleton, enabled, endpoint, quiet_minutes)
values (true, true, 'https://example.invalid/after-hours', 2)
on conflict (singleton) do update set enabled = true;
insert into public.customers (id, tenant_id, name, phone) values
  ('a1280000-0000-4000-8000-000000000111', 'a1280000-0000-4000-8000-000000000001',
   'Cliente de Noche', '+56 9 1280 0128');
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by) values
  ('a1280000-0000-4000-8000-000000000311', 'a1280000-0000-4000-8000-000000000001', 'support',
   'whatsapp', 'Cliente de Noche', 'active', 'a1280000-0000-4000-8000-000000000091');
update public.conversations set counterparty_type = 'customer'
 where id = 'a1280000-0000-4000-8000-000000000311';

create function pg_temp.noche(p_hours numeric) returns timestamptz language sql stable as $$
  select ((now() at time zone 'America/Santiago')::date::timestamp
          + make_interval(secs => p_hours * 3600)) at time zone 'America/Santiago'
$$;
create function pg_temp.dice(p_id text, p_sender uuid, p_direction text, p_metadata jsonb, p_hours numeric)
returns void language sql as $$
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata,
    message_direction, external_provider, external_message_id, created_at)
  values (('a1280000-0000-4000-8000-' || lpad(p_id, 12, '0'))::uuid,
          'a1280000-0000-4000-8000-000000000311', p_sender, 'a1280000-0000-4000-8000-000000000001',
          'mensaje ' || p_id, 'text', p_metadata, p_direction, 'whatsapp', 'wamid.noche.' || p_id,
          pg_temp.noche(p_hours))
$$;
create function pg_temp.pendiente() returns record language sql stable as $$
  select (p.staff_replied, p.from_sequence)
    from public.chat_after_hours_pending_internal(pg_temp.noche(22)) p
   where p.tenant_id = 'a1280000-0000-4000-8000-000000000001'
$$;

-- 19:30, cerrado: alguien del equipo escribe. 20:00: el cliente pregunta.
select pg_temp.dice('201', 'a1280000-0000-4000-8000-000000000091', 'outbound',
  '{"client_message_id": "temp-wa-201", "source": "flutter_erp"}', 19.5);
select pg_temp.dice('202', null, 'inbound', '{}', 20);
select is((select staff_replied from public.chat_after_hours_pending_internal(pg_temp.noche(22)) p
            where p.tenant_id = 'a1280000-0000-4000-8000-000000000001'), false,
  'at night, a reply written before the question does not silence Claude');
select is((select from_sequence from public.chat_after_hours_pending_internal(pg_temp.noche(22)) p
            where p.tenant_id = 'a1280000-0000-4000-8000-000000000001'),
          (select message_sequence - 1 from public.messages where id = 'a1280000-0000-4000-8000-000000000202'),
  'Claude answers from the customer''s first message, by number');

-- 20:30 un aviso automático y 20:40 una factura desde la caja: ninguno contesta.
select pg_temp.dice('203', 'a1280000-0000-4000-8000-000000000091', 'outbound',
  '{"client_message_id": "workshop-notice:203"}', 20.5);
select pg_temp.dice('204', 'a1280000-0000-4000-8000-000000000091', 'outbound',
  '{"source": "flutter_erp", "invoiceId": "204"}', 20.67);
select is((select staff_replied from public.chat_after_hours_pending_internal(pg_temp.noche(22)) p
            where p.tenant_id = 'a1280000-0000-4000-8000-000000000001'), false,
  'a notice or an invoice from the till is not an answer');

-- 20:50 alguien contesta en el chat: Claude no responde encima.
select pg_temp.dice('205', 'a1280000-0000-4000-8000-000000000091', 'outbound',
  '{"client_message_id": "temp-wa-205", "source": "flutter_erp"}', 20.83);
select is((select staff_replied from public.chat_after_hours_pending_internal(pg_temp.noche(22)) p
            where p.tenant_id = 'a1280000-0000-4000-8000-000000000001'), true,
  'a reply written in the chat after the question is an answer');

select is((select count(*)::integer from public.chat_after_hours_pending_internal(pg_temp.noche(22)) p
            where p.tenant_id = 'a1280000-0000-4000-8000-000000000001'), 1,
  'one pending conversation at night');

select * from finish();
rollback;
