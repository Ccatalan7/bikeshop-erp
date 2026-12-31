begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Un «sí» o un «ya está lista» se leen al minuto (20261231810000). Todo es sintético y se deshace.
update public.whatsapp_outbox_runtime set enabled = false;
delete from public.company_settings where key in ('chat_review_mode', 'agent_open_checks_mode', 'agent_today_owner');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e810000-0000-4000-8000-000000000001', 'Taller del sí', 'taller-si@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('5e810000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'equipo-si@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = '5e810000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e810000-0000-4000-8000-000000000091', '5e810000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.company_settings (tenant_id, key, value) values ('5e810000-0000-4000-8000-000000000001', 'chat_review_mode', 'act');
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  ('5e810000-0000-4000-8000-000000000021', '5e810000-0000-4000-8000-000000000001', 'si-telefono', 'Taller', true);
insert into public.website_settings (tenant_id, key, value)
select '5e810000-0000-4000-8000-000000000001', 'business_hours_json',
       jsonb_build_object('periods', jsonb_agg(jsonb_build_object('open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from generate_series(0, 6) d on conflict do nothing;
insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active)
select '5e810000-0000-4000-8000-000000000001', v.code, v.code, v.phase, v.n, false, true
  from (values ('COMENZAR', 'in_progress', 9), ('EN_PAUSA', 'in_progress', 11), ('ESPERANDO_APROBACION', 'in_progress', 12),
               ('ESPERANDO_REPUESTOS', 'in_progress', 13), ('RETIRO_SIN_SERVICIO', 'complete', 14)) v(code, phase, n)
on conflict (tenant_id, code) do nothing;

create function pg_temp.id(p_kind integer, p_n integer) returns uuid language sql immutable as $$
  select format('5e810000-0000-4000-8%s-%s', lpad(p_kind::text, 3, '0'), lpad(p_n::text, 12, '0'))::uuid
$$;
create function pg_temp.a() returns uuid language sql immutable as $$ select '5e810000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.status(p_code text) returns uuid language sql as $$
  select s.id from public.job_statuses s where s.tenant_id = pg_temp.a() and upper(s.code) = p_code limit 1 $$;

-- Cada persona con su bicicleta, su trabajo y su chat.
create temporary table casos (n integer primary key, code text, kind text, dir text, texto text, hace interval, origen text) on commit drop;
insert into casos values
  (1, 'ESPERANDO_APROBACION', 'service', 'inbound', 'Sí, dale nomás', '70 seconds', null),
  (2, 'EN_CURSO', 'service', 'inbound', 'sí, dale', '70 seconds', null),
  (3, 'EN_CURSO', 'service', 'outbound', 'Hola, ya está lista tu bici', '70 seconds', 'flutter_erp'),
  (4, 'EN_CURSO', 'service', 'outbound', 'Hola, tu bici está lista', '70 seconds', 'workshop_notice'),
  (5, 'ESPERANDO_APROBACION', 'service', 'inbound', '¿cuánto demora?', '70 seconds', null),
  (6, 'ESPERANDO_APROBACION', 'service', 'inbound', 'aprobado', '20 seconds', null),
  (7, 'FINALIZADO', 'service', 'outbound', 'sí, está lista', '70 seconds', 'flutter_erp'),
  (8, 'ESPERANDO_APROBACION', 'service', 'inbound', 'dale', '40 minutes', null),
  (9, 'ESPERANDO_APROBACION', 'service', 'inbound', 'Hágale 👍', '70 seconds', null);
insert into public.customers (id, tenant_id, name, phone, is_active)
select pg_temp.id(1, n), pg_temp.a(), 'Persona' || n || ' Apellido', '+56 9 2000 010' || n, true from casos;
insert into public.bikes (id, tenant_id, customer_id, brand, model) select pg_temp.id(6, n), pg_temp.a(), pg_temp.id(1, n), 'Marca', 'Modelo ' || n from casos;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, status, status_id, priority, client_request, created_by)
select pg_temp.id(2, n), pg_temp.a(), 'PG-S-' || n, pg_temp.id(1, n), pg_temp.id(6, n), kind, code, pg_temp.status(code), 'NORMAL', 'Mantención', '5e810000-0000-4000-8000-000000000091' from casos;
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type, last_message_at)
select pg_temp.id(3, n), pg_temp.a(), 'support', 'whatsapp', 'Chat ' || n, 'active', '5e810000-0000-4000-8000-000000000091', 'customer', now() from casos;
insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id, customer_id, external_wa_id, external_phone_number, contact_name, last_inbound_at)
select pg_temp.a(), pg_temp.id(3, n), '5e810000-0000-4000-8000-000000000021', pg_temp.id(1, n), '5692001' || n, '5692001' || n, 'Chat ' || n, now() from casos;
insert into public.chat_review_runtime (singleton, enabled, endpoint) values (true, true, 'https://example.supabase.co/functions/v1/chat-review')
on conflict (singleton) do update set enabled = true, quiet_minutes = 10;
delete from public.work_wakeups;
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, metadata, created_at)
select pg_temp.id(5, n), pg_temp.id(3, n), case when dir = 'outbound' then '5e810000-0000-4000-8000-000000000091'::uuid end, pg_temp.a(), texto, 'text', dir,
       jsonb_strip_nulls(jsonb_build_object('source', origen)), clock_timestamp() - hace from casos;

create temp view leidos as
  select right(pending.conversation_id::text, 2)::integer as n, pending.due_at from public.chat_moves_pending_internal(clock_timestamp()) pending
   where pending.conversation_id in (select pg_temp.id(3, n) from casos);
create function pg_temp.en_horario() returns boolean language sql as $$ select extract(hour from clock_timestamp() at time zone 'America/Santiago') between 9 and 20 $$;

-- ---------------------------------------------------------------------------
-- 1. Qué se lee al minuto
-- ---------------------------------------------------------------------------
select is((select array_agg(n order by n) from leidos), array[1, 3, 6, 9], 'el sí a un presupuesto que espera, y «ya está lista» del taller; ni un sí a otra cosa, ni un aviso automático, ni una pregunta, ni lo de una bici ya terminada, ni lo viejo');
select is((select array_agg(n order by n) from leidos where due_at <= clock_timestamp()), array[1, 3, 9], 'al que acaba de escribir se le espera un minuto: puede seguir escribiendo');
select ok(public.chat_moves_next_due_internal(clock_timestamp()) <= clock_timestamp() or not pg_temp.en_horario(), 'la pasada sabe que ya toca');
select ok((select count(*) from public.work_wakeups where worker = 'chat_moves') = 9, 'cada mensaje corto despierta al trabajador');
select ok('chat_moves' = any (public.work_workers_internal()), 'que es uno más de la pasada');

-- ---------------------------------------------------------------------------
-- 2. Se leen, y una sola vez
-- ---------------------------------------------------------------------------
select is((public.chat_moves_run_internal(clock_timestamp()) ->> 'read')::integer, case when pg_temp.en_horario() then 3 else 0 end, 'lee los tres que tocan');
select is((select array_agg(right(conversation_id::text, 2)::integer order by right(conversation_id::text, 2)::integer) from public.chat_reviews where tenant_id = pg_temp.a() and state = 'dispatched'),
          case when pg_temp.en_horario() then array[1, 3, 9] end, 'y son ésos: la pregunta espera su calma de siempre');
select is((public.chat_moves_run_internal(clock_timestamp()) ->> 'read')::integer, 0, 'mientras los lee no los pide de nuevo');
delete from public.chat_reviews where tenant_id = pg_temp.a();
insert into public.chat_reviews (tenant_id, conversation_id, mode, state, from_sequence, to_sequence, finished_at)
select pg_temp.a(), pg_temp.id(3, n), 'act', 'done', 0, (select max(m.message_sequence) from public.messages m where m.conversation_id = pg_temp.id(3, n)), now() from unnest(array[1, 3]) n;
select is((select array_agg(n order by n) from leidos), array[6, 9], 'lo ya leído no vuelve');
insert into public.chat_reviews (tenant_id, conversation_id, mode, state, from_sequence, to_sequence, finished_at, error_code)
values (pg_temp.a(), pg_temp.id(3, 9), 'act', 'failed', 0, 1, now(), 'sin_saldo');
select is((select array_agg(n order by n) from leidos), array[6], 'el que falló espera su media hora');

-- ---------------------------------------------------------------------------
-- 3. Con «Sólo propone» no hay apuro
-- ---------------------------------------------------------------------------
delete from public.chat_reviews where tenant_id = pg_temp.a();
update public.company_settings set value = 'shadow' where tenant_id = pg_temp.a() and key = 'chat_review_mode';
select is((select count(*)::integer from leidos), 0, 'si Claude no mueve nada, se lee con la calma de siempre');

select * from finish();
rollback;
