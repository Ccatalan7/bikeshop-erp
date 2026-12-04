-- Lo que WhatsApp nos avisa siempre queda guardado (20261204013000).
--
-- Dos avisos de Meta rebotaban con un 400 y Meta los repetía durante días:
-- el «leído» de una conversación ligada a un trabajo, y el mensaje entrante
-- de un número que está en dos fichas de cliente.
-- Números y nombres inventados; todo se deshace al final.
begin;
select plan(17);

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name) values
  ('5f730000-0000-4000-8000-000000000001', 'Avisos de WhatsApp');
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active)
values (
  '5f730000-0000-4000-8000-000000000031',
  '5f730000-0000-4000-8000-000000000001',
  'avisos-wa-test', 'Sintético', true
);
insert into public.customers (id, tenant_id, name, phone, is_active, created_at, updated_at) values
  ('5f730000-0000-4000-8000-000000000201', '5f730000-0000-4000-8000-000000000001',
   'Persona Guardada Primero', '+56 9 4000 0001', true,
   now() - interval '30 days', now() - interval '30 days');

-- Insertar el tenant deja su id en `request.jwt.claim.sub`; el webhook corre
-- como service_role sin usuario.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select set_config('request.jwt.claim.sub', '', true);

create temporary table land_ids (name text primary key, id uuid);

-- 1. El primer mensaje del número abre el chat del cliente que lo tiene.
insert into land_ids
select 'thread', (public.ingest_whatsapp_inbound_message(
  'avisos-wa-test', 'wamid.avisos.in.1', '56940000001', '56940000001',
  'Persona', 'text', 'Hola, ¿está lista mi bici?', '{}'::jsonb
)->>'conversation_id')::uuid;
select is(
  (select customer_id from public.whatsapp_conversation_bindings
    where channel_id = '5f730000-0000-4000-8000-000000000031'
      and external_wa_id = '56940000001'),
  '5f730000-0000-4000-8000-000000000201'::uuid,
  'the contact is tied to the customer that has the number'
);

-- 2. La misma persona queda guardada otra vez, con el mismo número: ahora la
--    ficha más recién editada es la segunda.
insert into public.customers (id, tenant_id, name, phone, is_active, created_at, updated_at) values
  ('5f730000-0000-4000-8000-000000000202', '5f730000-0000-4000-8000-000000000001',
   'Persona Guardada Después', '+56940000001', true,
   now() + interval '1 hour', now() + interval '1 hour');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select set_config('request.jwt.claim.sub', '', true);
select is(
  (select id from public.customers
    where tenant_id = '5f730000-0000-4000-8000-000000000001'
      and public.normalize_whatsapp_phone(phone) = '56940000001'
    order by updated_at desc nulls last, created_at desc
    limit 1),
  '5f730000-0000-4000-8000-000000000202'::uuid,
  'the number now points first to the second customer sheet'
);

select lives_ok(
  $$select public.ingest_whatsapp_inbound_message(
      'avisos-wa-test', 'wamid.avisos.in.2', '56940000001', '56940000001',
      'Persona', 'text', '¿Me pueden responder?', '{}'::jsonb)$$,
  'a message from a number filed under two customers is not rejected'
);
select is(
  (select conversation_id from public.messages
    where tenant_id = '5f730000-0000-4000-8000-000000000001'
      and external_message_id = 'wamid.avisos.in.2'),
  (select id from land_ids where name = 'thread'),
  'it lands in the chat that contact already had'
);
select is(
  (select customer_id from public.whatsapp_conversation_bindings
    where channel_id = '5f730000-0000-4000-8000-000000000031'
      and external_wa_id = '56940000001'),
  '5f730000-0000-4000-8000-000000000201'::uuid,
  'and the contact stays with its first customer'
);
select is(
  (select count(*) from public.messages
    where conversation_id = (select id from land_ids where name = 'thread')
      and message_direction = 'inbound'),
  2::bigint,
  'both messages are in the chat'
);

-- 3. La regla del vínculo no cambió: nadie pasa ese número a otro cliente.
select throws_ok(
  $$select public.ensure_whatsapp_conversation_binding(
      '5f730000-0000-4000-8000-000000000001',
      '5f730000-0000-4000-8000-000000000031',
      '56940000001', '56940000001', 'Persona',
      '5f730000-0000-4000-8000-000000000202', null, null, null)$$,
  '23514',
  'WhatsApp customer binding is immutable',
  'the contact still cannot be moved to another customer'
);

-- 4. Un contacto que todavía no tiene cliente sí lo toma de su teléfono.
select lives_ok(
  $$select public.ensure_whatsapp_conversation_binding(
      '5f730000-0000-4000-8000-000000000001',
      '5f730000-0000-4000-8000-000000000031',
      '56940000002', '56940000002', 'Sin ficha', null, null, null, null)$$,
  'a contact without a customer can exist'
);
insert into public.customers (id, tenant_id, name, phone, is_active) values
  ('5f730000-0000-4000-8000-000000000203', '5f730000-0000-4000-8000-000000000001',
   'Persona Nueva', '+56 9 4000 0002', true);
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select set_config('request.jwt.claim.sub', '', true);
select is(
  public.ingest_whatsapp_inbound_message(
    'avisos-wa-test', 'wamid.avisos.in.3', '56940000002', '56940000002',
    'Sin ficha', 'text', 'Hola', '{}'::jsonb
  )->>'customer_id',
  '5f730000-0000-4000-8000-000000000203',
  'a contact with no customer yet takes the one its number names'
);
select is(
  (select customer_id from public.whatsapp_conversation_bindings
    where channel_id = '5f730000-0000-4000-8000-000000000031'
      and external_wa_id = '56940000002'),
  '5f730000-0000-4000-8000-000000000203'::uuid,
  'and keeps it'
);

-- 5. «Leído» de un mensaje en una conversación ligada a un trabajo.
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type,
  quotation_status, quotation_valid_until, status)
values ('5f730000-0000-4000-8000-000000000215',
  '5f730000-0000-4000-8000-000000000001', '5f730000-0000-4000-8000-000000000201',
  'AVISO-LEIDO', 'quotation', 'pending', now() + interval '7 days', 'PRESUPUESTO');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.conversation_contexts (conversation_id, context_type, context_id, is_primary, tenant_id)
select id, 'job', '5f730000-0000-4000-8000-000000000215', true,
       '5f730000-0000-4000-8000-000000000001'
  from land_ids where name = 'thread';
insert into public.messages (
  id, conversation_id, tenant_id, content, type, metadata,
  external_provider, external_message_id, message_direction, external_status, created_at
)
select '5f730000-0000-4000-8000-000000000301', id,
       '5f730000-0000-4000-8000-000000000001', 'Su presupuesto', 'text',
       '{"provider":"whatsapp","channel":"whatsapp"}'::jsonb,
       'whatsapp', 'wamid.avisos.out.1', 'outbound', 'accepted', now()
  from land_ids where name = 'thread';

create temporary table land_counts as
select count(*) as history
  from public.mechanic_job_timeline
 where job_id = '5f730000-0000-4000-8000-000000000215';

select lives_ok(
  $$select public.record_whatsapp_message_status(
      'avisos-wa-test', 'wamid.avisos.out.1', 'delivered',
      '{"status":"delivered","timestamp":"200"}'::jsonb)$$,
  'delivered is recorded for a chat tied to a job'
);
select lives_ok(
  $$select public.record_whatsapp_message_status(
      'avisos-wa-test', 'wamid.avisos.out.1', 'read',
      '{"status":"read","timestamp":"201"}'::jsonb)$$,
  'read is recorded for a chat tied to a job'
);
select is(
  (select external_status from public.messages
    where id = '5f730000-0000-4000-8000-000000000301'),
  'read',
  'the message shows as read'
);
select is(
  (select count(*) from public.whatsapp_webhook_events
    where channel_id = '5f730000-0000-4000-8000-000000000031'
      and event_type = 'status'),
  2::bigint,
  'both notices from Meta are kept'
);
select is(
  (select count(*) from public.mechanic_job_timeline
    where job_id = '5f730000-0000-4000-8000-000000000215'),
  (select history from land_counts),
  'the job history gets no row for a read message'
);
select is(
  public.record_whatsapp_message_status(
    'avisos-wa-test', 'wamid.avisos.out.1', 'read',
    '{"status":"read","timestamp":"201"}'::jsonb
  )->>'duplicate',
  'true',
  'the same notice again is a duplicate, not an error'
);

-- 6. Ninguna función escribe en la historia del trabajo un tipo de evento que
--    la tabla no tiene. Las dos que quedan son las marcas de «presupuesto
--    enviado» de marzo: nadie las llama, nunca han terminado bien y son para
--    borrar. Una tercera es un error nuevo.
select is(
  (
    with allowed as (
      select (regexp_matches(pg_get_constraintdef(c.oid), '''([a-z_]+)''::text', 'g'))[1] as event_type
        from pg_constraint c
       where c.conrelid = 'public.mechanic_job_timeline'::regclass
         and c.conname = 'mechanic_job_timeline_event_type_check'
    ), written as (
      select p.proname,
             (regexp_matches(p.prosrc, 'log_mechanic_job_timeline\(\s*[^,]+,\s*''([a-z_]+)''', 'g'))[1] as event_type
        from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
       where n.nspname in ('public', 'private')
         and p.proname <> 'log_mechanic_job_timeline'
    )
    select coalesce(string_agg(distinct written.proname || ' → ' || written.event_type, ', '), '')
      from written
     where written.event_type not in (select event_type from allowed)
       and written.proname not in (
         'mark_whatsapp_job_quote_sent', 'mark_whatsapp_conversation_quote_sent'
       )
  ),
  '',
  'no function writes a job history event the table does not have'
);

select * from finish();
rollback;
