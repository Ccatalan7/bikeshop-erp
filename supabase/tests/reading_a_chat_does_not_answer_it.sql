begin;
select no_plan();

-- Que Claude lea un chat no es haberle contestado al cliente (20261231460000). Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('1ee00000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

select is((select string_agg(t, ' | ' order by n) from unnest(array['Hola, cuéntame', 'Hola, dime?', 'Si, dígame', 'cuentame noma']) with ordinality x(t, n)
    where public.agent_today_asks_internal(t) <> 1), null, 'quien le devuelve la palabra al taller espera que le hablen');
select is((select string_agg(public.agent_today_asks_internal(t)::text, ' ' order by n)
    from unnest(array['Muchas gracias', 'Voy en camino', 'Lo veo altiro', 'Ahí te mando la foto']) with ordinality x(t, n)), '0 0.2 0.6 0.6', 'lo demás pesa igual que antes');
select is((select string_agg(public.agent_today_asks_internal(t)::text, ' ' order by n)
    from unnest(array['dale, espero sus novedades', 'Quedo atenta a novedades', 'Todavía espero novedades', 'Sigo esperando novedades', '¿Hay novedades?', 'Espero sus novedades, y cuánto sale la cadena']) with ordinality x(t, n)),
  '0.6 0.6 1 1 1 1', 'esperar el aviso que el taller quedó de dar no es preguntar; reclamarlo sí (20261231540000)');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Leído', 'leido@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.id(11), 'authenticated', 'authenticated', 'cuenta-leido@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.id(11);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true);

set local session_replication_role = replica;
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values (pg_temp.id(3), pg_temp.id(1), 'leido-telefono', 'Taller', true);
insert into public.customers (id, tenant_id, name, is_active) select pg_temp.id(20 + n), pg_temp.id(1), 'Persona ' || n, true from generate_series(1, 9) n;
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type, last_message_at)
select pg_temp.id(400 + n), pg_temp.id(1), 'support', 'whatsapp', 'Chat ' || n, 'active', pg_temp.id(11), 'customer', now() from generate_series(1, 9) n;
insert into public.whatsapp_conversation_bindings (tenant_id, channel_id, conversation_id, external_wa_id, contact_name, customer_id)
select pg_temp.id(1), pg_temp.id(3), pg_temp.id(400 + n), '569000040' || n, 'Persona ' || n, pg_temp.id(20 + n) from generate_series(1, 9) n;
insert into public.messages (conversation_id, sender_id, tenant_id, content, type, message_direction, metadata, created_at)
select pg_temp.id(400 + d.chat), case when d.dir = 'outbound' then pg_temp.id(11) end, pg_temp.id(1), d.texto, 'text', d.dir,
       case when d.dir = 'outbound' then '{"source": "flutter_erp", "client_message_id": "temp-wa-1"}'::jsonb else '{}'::jsonb end, now() - d.hace
  from (values
    -- 1: el taller escribió y contestó «cuéntame».
    (1, 1, 'outbound', 'Te escribo por el servicio de tu bicicleta', interval '3 hours'),
    (2, 1, 'inbound', 'Hola, cuéntame', interval '2 hours'),
    -- 2: preguntó y mandó otras cosas encima.
    (3, 2, 'inbound', '¿Cuánto sale cambiar los neumáticos?', interval '2 hours'),
    (4, 2, 'inbound', 'Son aro 29', interval '115 minutes'),
    (5, 2, 'inbound', 'Imagen recibida', interval '110 minutes'),
    -- 3: no preguntó nada.
    (6, 3, 'inbound', 'Lo veo altiro', interval '2 hours'),
    -- 4: preguntó y después resolvió ir.
    (7, 4, 'inbound', '¿O ya cerraron?', interval '2 hours'),
    (8, 4, 'inbound', 'Si no, voy mañana en la mañana', interval '115 minutes'),
    -- 5: contestó lo que le preguntó el taller.
    (9, 5, 'inbound', '¿Cuándo la retiro?', interval '3 hours'),
    (10, 5, 'outbound', '¿Te sirve mañana?', interval '150 minutes'),
    (11, 5, 'inbound', 'Sí, gracias', interval '2 hours'),
    (12, 5, 'inbound', 'Ahí estaré entonces en la tarde', interval '115 minutes'),
    -- 6: preguntó y ya se llevó la bici. 7: se había llevado otra antes de preguntar.
    (13, 6, 'inbound', '¿Puedo retirarla hoy?', interval '2 hours'),
    (14, 7, 'inbound', '¿Cuánto sale un cambio de cadena?', interval '2 hours'),
    -- 8: preguntó y alguien cerró el chat. 9: le contestaron.
    (15, 8, 'inbound', '¿Tienen cámaras 29?', interval '2 hours'),
    (16, 9, 'inbound', '¿Tienen cámaras 26?', interval '2 hours'),
    (17, 9, 'outbound', 'Sí, a $5.000', interval '1 hour')
  ) d(n, chat, dir, texto, hace) order by d.n;
update public.conversations set resolved_at = now() - interval '1 hour' where id = pg_temp.id(408);
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, status, delivered_at) values
  (pg_temp.id(506), pg_temp.id(1), pg_temp.id(26), 'PG-LEIDO-6', 'ENTREGADO', now() - interval '1 hour'),
  (pg_temp.id(507), pg_temp.id(1), pg_temp.id(27), 'PG-LEIDO-7', 'ENTREGADO', now() - interval '1 day');

create function pg_temp.esperan() returns text language sql as $$
  select string_agg(right(c.conversation_id::text, 1), ' ' order by c.conversation_id) from public.agent_today_chats_internal(pg_temp.id(1), now()) c where c.waits_answer $$;
select is(pg_temp.esperan(), '1 2 3 4 5 6 7', 'antes de que Claude los lea, esperan todos los que no se contestaron');

insert into public.chat_reviews (tenant_id, conversation_id, state, to_sequence, finished_at)
select pg_temp.id(1), c.id, 'done', (select max(m.message_sequence) from public.messages m where m.conversation_id = c.id), now()
  from public.conversations c where c.tenant_id = pg_temp.id(1);
select is(pg_temp.esperan(), '1 2 7', 'leídos sin proponer nada, quedan sólo las preguntas que nadie contestó');

insert into public.chat_after_hours_replies (tenant_id, conversation_id, channel, mode, as_of, closed_from, from_sequence, to_sequence, state, kind, reply_text, sent_at)
select pg_temp.id(1), pg_temp.id(407), 'whatsapp', 'on', now(), now(), 0, max(m.message_sequence), 'sent', 'horario', 'Respuesta', now()
  from public.messages m where m.conversation_id = pg_temp.id(407);
select is(pg_temp.esperan(), '1 2', 'lo que contestó la respuesta de fuera de horario sigue contestado');

insert into public.messages (conversation_id, sender_id, tenant_id, content, type, message_direction, metadata, created_at)
values (pg_temp.id(401), pg_temp.id(11), pg_temp.id(1), 'No le encontramos nada', 'text', 'outbound', '{"source": "flutter_erp", "client_message_id": "temp-wa-2"}', now());
select is(pg_temp.esperan(), '2', 'y al contestarle, se va');

set local session_replication_role = origin;
select * from finish();
rollback;
