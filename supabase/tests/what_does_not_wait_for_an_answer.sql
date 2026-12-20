begin;
select no_plan();

-- Lo que no espera a nadie no sale en «Hoy» (20261220083311): una despedida, un adjunto que no
-- se puede ver seguido de una despedida, y la cotización web que pidió el propio taller.
-- Necesita la forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('d1e50000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

-- 1. Qué mensaje espera respuesta.
select is((select string_agg(t, ' | ') from unnest(array['slds 👋', 'Nos vemos, un abrazo', 'Chao, gracias', 'Hasta luego!', 'Dale, saludos',
    'Buenas tardes', 'Voy a reclamar', 'No me llego el correo', 'Ya estoy aquí', 'Chao, ¿y la cadena?', 'Perfecto atienden el viernes?']) t
    where public.agent_today_is_question_internal(t)),
  'Buenas tardes | Voy a reclamar | No me llego el correo | Ya estoy aquí | Chao, ¿y la cadena? | Perfecto atienden el viernes?',
  'sólo una despedida entera no espera a nadie');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Despedidas', 'despedidas@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'cuenta' || n || '-despedidas@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12, 13]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12), pg_temp.id(13));
-- 11 trabaja en el taller; 12 es un cliente; 13 ya no trabaja ahí.
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(13), pg_temp.id(1), 'admin', '{}', false);

-- 2. Los chats de Instagram, que Claude no lee.
set local session_replication_role = replica;
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type, last_message_at)
select pg_temp.id(400 + n), pg_temp.id(1), 'support', 'instagram', 'Chat ' || n, 'active', pg_temp.id(11), 'customer', now()
  from generate_series(1, 5) n;
insert into public.messages (conversation_id, sender_id, tenant_id, content, type, message_direction, metadata, created_at)
select pg_temp.id(400 + d.chat), case when d.dir = 'outbound' then pg_temp.id(11) end, pg_temp.id(1), d.texto, 'text', d.dir, d.meta::jsonb, now() - d.hace
  from (values
    -- 1: mandó algo que no se ve, el contestador prometió y se despidió.
    (1, 1, 'inbound', 'Contenido adjunto recibido', interval '10 hours', '{"provider": "instagram", "message_type": "unsupported"}'),
    (2, 1, 'outbound', 'El equipo lo revisa', interval '9 hours', '{"source": "claude_after_hours"}'),
    (3, 1, 'inbound', 'slds 👋', interval '2 hours', '{"provider": "instagram", "message_type": "text"}'),
    -- 2: mandó algo que no se ve, y nada más.
    (4, 2, 'inbound', 'Contenido adjunto recibido', interval '10 hours', '{"provider": "instagram", "message_type": "unsupported"}'),
    -- 3: preguntó y se despidió: la pregunta sigue.
    (5, 3, 'inbound', '¿Hacen mantención de horquilla?', interval '10 hours', '{"provider": "instagram", "message_type": "text"}'),
    (6, 3, 'inbound', 'slds', interval '2 hours', '{"provider": "instagram", "message_type": "text"}'),
    -- 4: una foto y una despedida: la foto se puede ver, y alguien la mira.
    (7, 4, 'inbound', 'Imagen recibida', interval '10 hours', '{"provider": "instagram", "message_type": "image"}'),
    (8, 4, 'inbound', 'Gracias!', interval '2 hours', '{"provider": "instagram", "message_type": "text"}'),
    -- 5: lo que no se ve y otra cosa que tampoco.
    (9, 5, 'inbound', 'Contenido adjunto recibido', interval '10 hours', '{"provider": "instagram", "message_type": "unsupported"}'),
    (10, 5, 'inbound', 'Contenido adjunto recibido', interval '9 hours', '{"provider": "instagram", "message_type": "unsupported"}')
  ) d(n, chat, dir, texto, hace, meta)
 order by d.n;
insert into public.chat_after_hours_replies (tenant_id, conversation_id, channel, mode, as_of, closed_from, from_sequence,
  to_sequence, state, kind, reply_text, sent_at)
select pg_temp.id(1), pg_temp.id(401), 'instagram', 'on', now(), now(), 0,
       (select min(m.message_sequence) from public.messages m where m.conversation_id = pg_temp.id(401) and m.message_direction = 'inbound'),
       'sent', 'persona', 'El equipo lo revisa', now() - interval '9 hours';
select is((select string_agg(right(c.conversation_id::text, 1) || ': ' || c.asked_text, ', ' order by c.conversation_id)
             from public.agent_today_chats_internal(pg_temp.id(1), now()) c where c.waits_answer),
  '2: Contenido adjunto recibido, 3: ¿Hacen mantención de horquilla?, 4: Imagen recibida, 5: Contenido adjunto recibido',
  'una despedida no borra una pregunta ni una foto; sí lo que el canal no deja ver');

set local session_replication_role = origin;

-- 3. Las cotizaciones web.
insert into public.customers (id, tenant_id, name, is_active, auth_user_id) values
  (pg_temp.id(21), pg_temp.id(1), 'Cuenta Del Taller', true, pg_temp.id(11)),
  (pg_temp.id(22), pg_temp.id(1), 'Persona Cliente', true, pg_temp.id(12)),
  (pg_temp.id(23), pg_temp.id(1), 'Persona Que Trabajaba', true, pg_temp.id(13));
insert into public.customer_quotes (id, tenant_id, quote_number, status, source, customer_id, customer_name, customer_email, requested_at, notify_email, notify_whatsapp)
select pg_temp.id(800 + n), pg_temp.id(1), 'COT-D-' || n, 'confirming', 'web', case when n < 4 then pg_temp.id(20 + n) end, 'Quien ' || n, 'q' || n || '@example.invalid',
       now() - interval '1 day', true, false
  from generate_series(1, 4) n;
select is((select string_agg(r.data#>>'{web,number}', ', ' order by r.data#>>'{web,number}')
             from public.agent_today_orders_internal(pg_temp.id(1), pg_temp.id(11), now()) r where r.kind = 'web_quote'),
  'COT-D-2, COT-D-3, COT-D-4', 'la que pidió alguien del taller no; la de un cliente, la de quien ya no trabaja y la de una visita, sí');

select * from finish();
rollback;
