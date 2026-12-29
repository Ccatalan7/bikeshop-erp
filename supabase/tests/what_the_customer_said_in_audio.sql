begin;
select no_plan();
set local client_min_messages = error;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Lo que el cliente dijo en un audio (20261218187000): cuándo se pide, el boleto, los
-- tres intentos y quién lo lee. Todo es sintético y se deshace al final.
update public.whatsapp_outbox_runtime set enabled = false;
delete from net.http_request_queue;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('c1080000-0000-4000-8000-000000000001', 'Audio A', 'audio-a@example.invalid', 'America/Santiago', true),
  ('c1080000-0000-4000-8000-000000000002', 'Audio B', 'audio-b@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('c1080000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'equipo-audio@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = 'c1080000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c1080000-0000-4000-8000-000000000091', 'c1080000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.company_settings (tenant_id, key, value) values
  ('c1080000-0000-4000-8000-000000000001', 'audio_transcripts_mode', 'on'),
  ('c1080000-0000-4000-8000-000000000001', 'agent_open_checks_mode', 'on'),
  ('c1080000-0000-4000-8000-000000000002', 'audio_transcripts_mode', 'off');
insert into public.message_transcript_runtime (singleton, enabled, endpoint)
values (true, true, 'https://example.supabase.co/functions/v1/message-transcribe')
on conflict (singleton) do update set enabled = true, endpoint = excluded.endpoint;

create function pg_temp.id(p_kind integer, p_n integer) returns uuid language sql immutable as $$
  select format('c1080000-0000-4000-8%s-%s', lpad(p_kind::text, 3, '0'), lpad(p_n::text, 12, '0'))::uuid
$$;
create function pg_temp.a() returns uuid language sql immutable as $$ select 'c1080000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.b() returns uuid language sql immutable as $$ select 'c1080000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.heard(p_message integer) returns public.message_transcripts language sql as $$
  select * from public.message_transcripts where message_id = pg_temp.id(5, p_message)
$$;
create function pg_temp.ticket(p_message integer, p_token text) returns void language sql as $$
  update public.message_transcripts set token_hash = encode(extensions.digest(p_token, 'sha256'), 'hex')
   where message_id = pg_temp.id(5, p_message)
$$;
-- Unas columnas de la transcripción de un mensaje, en una línea; lo vacío es «-».
create function pg_temp.show(p_message integer, p_columns text) returns text language plpgsql as $$
declare
  v_row jsonb := to_jsonb(pg_temp.heard(p_message));
begin
  return (select string_agg(coalesce(v_row->>btrim(col), '-'), '|' order by ord)
            from unnest(string_to_array(p_columns, ',')) with ordinality as c(col, ord));
end;
$$;
create function pg_temp.as_service() returns void language sql as $$
  select set_config('request.jwt.claims', '{"role":"service_role"}', true)
$$;
create function pg_temp.as_staff() returns void language sql as $$
  select set_config('request.jwt.claims', '{"role":"authenticated","sub":"c1080000-0000-4000-8000-000000000091"}', true)
$$;

-- ---------------------------------------------------------------------------
-- 0. Nada de esto queda al alcance de la app
-- ---------------------------------------------------------------------------

select is((select count(*)::integer
     from (values
       ('public.audio_transcripts_mode_internal(uuid)'),
       ('public.dispatch_message_transcripts(uuid, uuid[])'),
       ('public.message_said_internal(text, jsonb)'),
       ('public.messaging_project_transcript_v1()'),
       ('public.message_transcript_reaches_the_message_internal()'),
       ('public.message_transcript_on_attachment_internal()')) as f(signature)
    cross join (values ('anon'), ('authenticated'), ('service_role')) as r(role_name)
    where has_function_privilege(r.role_name, f.signature, 'execute')), 0,
  'el interruptor, el despacho y el disparador no se llaman desde afuera');
select is((select count(*)::integer
     from (values
       ('public.redeem_message_transcript(uuid, text)'),
       ('public.finish_message_transcript(uuid, integer, text, numeric, text, text, text, boolean)')) as f(signature)
    cross join (values ('anon'), ('authenticated')) as r(role_name)
    where has_function_privilege(r.role_name, f.signature, 'execute')), 0,
  'canjear y entregar son de la función, no de la app');
select is((select count(*)::integer
     from unnest(array['anon', 'authenticated']) r
    cross join unnest(array['public.message_transcripts', 'public.message_transcript_runtime']) t
    cross join unnest(array['select', 'insert', 'update', 'delete']) a
    where has_table_privilege(r, t, a)), 0, 'ni las tablas');
select is((select count(*)::integer from cron.job where jobname = 'vinabike_message_transcripts'), 1,
  'el barrido de cada dos minutos quedó programado');

-- ---------------------------------------------------------------------------
-- 1. Cuándo se pide
-- ---------------------------------------------------------------------------

insert into public.conversations (id, tenant_id, type, channel, title, status, created_by) values
  (pg_temp.id(4, 1), pg_temp.a(), 'support', 'whatsapp', 'Cliente del audio', 'active', 'c1080000-0000-4000-8000-000000000091'),
  (pg_temp.id(4, 2), pg_temp.b(), 'support', 'whatsapp', 'Otro taller', 'active', null);
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, created_at)
values
  (pg_temp.id(5, 1), pg_temp.id(4, 1), null, pg_temp.a(), 'Audio recibido', 'file', 'inbound', now() - interval '20 minutes'),
  (pg_temp.id(5, 2), pg_temp.id(4, 1), 'c1080000-0000-4000-8000-000000000091', pg_temp.a(), 'Audio recibido', 'file', 'outbound', now() - interval '19 minutes'),
  (pg_temp.id(5, 3), pg_temp.id(4, 1), null, pg_temp.a(), 'Audio recibido', 'file', 'inbound', now() - interval '18 minutes'),
  (pg_temp.id(5, 4), pg_temp.id(4, 1), null, pg_temp.a(), '[imagen]', 'image', 'inbound', now() - interval '17 minutes'),
  (pg_temp.id(5, 5), pg_temp.id(4, 2), null, pg_temp.b(), 'Audio recibido', 'file', 'inbound', now() - interval '16 minutes'),
  (pg_temp.id(5, 6), pg_temp.id(4, 1), null, pg_temp.a(), 'Audio recibido', 'file', 'inbound', now() - interval '15 minutes');
insert into public.messaging_attachments (id, tenant_id, conversation_id, storage_bucket, storage_path,
  original_filename, extension, declared_mime_type, size_bytes, status)
select pg_temp.id(6, v.n), v.tenant, v.conversation, 'chat-attachments',
       v.tenant::text || '/' || v.conversation::text || '/' || pg_temp.id(6, v.n)::text || '.' || v.ext,
       'archivo.' || v.ext, v.ext, v.mime, 26000, 'reserved'
  from (values
    (1, pg_temp.a(), pg_temp.id(4, 1), 'ogg', 'audio/ogg'),
    (2, pg_temp.a(), pg_temp.id(4, 1), 'ogg', 'audio/ogg'),
    (3, pg_temp.a(), pg_temp.id(4, 1), 'aac', 'audio/aac'),
    (4, pg_temp.a(), pg_temp.id(4, 1), 'jpg', 'image/jpeg'),
    (5, pg_temp.b(), pg_temp.id(4, 2), 'ogg', 'audio/ogg'),
    (6, pg_temp.a(), pg_temp.id(4, 1), 'mp3', 'audio/mpeg')) as v(n, tenant, conversation, ext, mime);

select is((select count(*)::integer from public.message_transcripts where tenant_id in (pg_temp.a(), pg_temp.b())), 0,
  'reservar el archivo no pide nada: el audio todavía no está');

update public.messaging_attachments
   set status = 'attached', message_id = pg_temp.id(5, (split_part(id::text, '-', 5))::integer), attached_at = now()
 where id in (pg_temp.id(6, 1), pg_temp.id(6, 2), pg_temp.id(6, 3), pg_temp.id(6, 4), pg_temp.id(6, 5), pg_temp.id(6, 6));

select is((pg_temp.heard(1)).state, 'dispatched', 'el audio del cliente, guardado, se manda a transcribir al tiro');
select is((pg_temp.heard(1)).attempts, 1, 'primer intento');
select ok((pg_temp.heard(1)).token_hash ~ '^[0-9a-f]{64}$', 'la base guarda sólo la huella del boleto');
select ok((pg_temp.heard(1)).lease_until between now() + interval '2 minutes' and now() + interval '4 minutes',
  'con tres minutos de plazo');
select is((pg_temp.heard(1)).conversation_id, pg_temp.id(4, 1), 'sabe de qué conversación es');
select is((select count(*)::integer from net.http_request_queue request
            where request.url = 'https://example.supabase.co/functions/v1/message-transcribe'
              and request.body::jsonb->>'transcript_id' = (pg_temp.heard(1)).id::text
              and request.body::jsonb->>'token' ~ '^[0-9a-f]{64}$'), 1,
  'el boleto viaja sólo en el pedido a la función');
select is((pg_temp.heard(2)).id, null, 'un audio del taller no se transcribe');
select is(pg_temp.show(3, 'state,error_code'), 'skipped|unsupported_format',
  'AAC no lo lee el proveedor: queda anotado y no se manda');
select is((pg_temp.heard(4)).id, null, 'una foto no se transcribe');
select is((pg_temp.heard(5)).id, null, 'en un taller con el interruptor apagado no pasa nada');
select is((pg_temp.heard(6)).state, 'dispatched', 'un mp3 también');

update public.messaging_attachments set sha256 = repeat('a', 64) where id = pg_temp.id(6, 1);
update public.messaging_attachments set status = 'attached' where id = pg_temp.id(6, 1);
select is(concat_ws('|', (pg_temp.heard(1)).attempts, (select count(*)::integer from net.http_request_queue request
            where request.body::jsonb->>'transcript_id' = (pg_temp.heard(1)).id::text)), '1|1',
  'volver a guardar el mismo adjunto no lo pide otra vez');

-- ---------------------------------------------------------------------------
-- 2. El boleto
-- ---------------------------------------------------------------------------

select pg_temp.ticket(1, 'boleto-uno');
select pg_temp.as_staff();
select throws_ok($$select public.redeem_message_transcript((pg_temp.heard(1)).id, 'boleto-uno')$$,
  '42501', null, 'el equipo no canjea un boleto');
select pg_temp.as_service();
select is(public.redeem_message_transcript((pg_temp.heard(1)).id, 'otro-boleto'), null, 'un boleto falso no canjea nada');
select is((pg_temp.heard(1)).state, 'dispatched', 'y no la mueve');

create temp table redeemed as select public.redeem_message_transcript((pg_temp.heard(1)).id, 'boleto-uno') as job;
select is((select job->>'bucket' from redeemed), 'chat-attachments', 'canjeado, dice dónde está el archivo');
select is((select job->>'path' from redeemed),
  pg_temp.a()::text || '/' || pg_temp.id(4, 1)::text || '/' || pg_temp.id(6, 1)::text || '.ogg', 'cuál');
select is((select (job->>'attempt')::integer from redeemed), 1, 'qué intento es');
select is((select job->>'content_type' from redeemed), 'audio/ogg', 'y su formato');
select ok((select job->'keywords' ? 'pata de cambio' and jsonb_array_length(job->'keywords') > 20 from redeemed),
  'con las palabras del taller');
select is((select job ? 'conversation_id' or job ? 'tenant_id' or job ? 'content' from redeemed), false,
  'y nada del cliente ni de la conversación');
select is(pg_temp.show(1, 'state,token_hash'), 'running|-',
  'queda corriendo y el boleto se gastó');
select is(public.redeem_message_transcript((pg_temp.heard(1)).id, 'boleto-uno'), null, 'el mismo boleto no sirve dos veces');

-- ---------------------------------------------------------------------------
-- 3. La entrega
-- ---------------------------------------------------------------------------

select pg_temp.as_staff();
select throws_ok($$select public.finish_message_transcript((pg_temp.heard(1)).id, 1, 'hola', 3, 'usable', 'gpt-transcribe')$$,
  '42501', null, 'el equipo no entrega una transcripción');
select pg_temp.as_service();
select is(public.finish_message_transcript((pg_temp.heard(1)).id, 2, 'hola', 3, 'usable', 'gpt-transcribe')->>'error',
  'not_running', 'un intento que no es el vigente no cuenta');
select is(public.finish_message_transcript((pg_temp.heard(1)).id, 1, '  Hola, la maza de atrás suena.  ', 11.5, 'usable',
  'gpt-transcribe')->>'state', 'done', 'el texto llega');
select is(pg_temp.show(1, 'text,quality,provider,language,seconds,model'),
  'Hola, la maza de atrás suena.|usable|openai|es|11.50|gpt-transcribe',
  'se guarda limpio, con su proveedor, idioma y duración');
select is(public.finish_message_transcript((pg_temp.heard(1)).id, 1, 'otra cosa', 3, 'usable', 'gpt-transcribe')->>'error',
  'not_running', 'una entrega tardía no pisa la que ya llegó');

-- ---------------------------------------------------------------------------
-- 4. Quién lo lee
-- ---------------------------------------------------------------------------

select is(public.chat_review_message_json_internal(m)->'transcripcion',
  '{"texto": "Hola, la maza de atrás suena.", "automatica": true}'::jsonb,
  'quien lee el chat ve lo que dijo el audio, marcado como automático')
  from public.messages m where m.id = pg_temp.id(5, 1);
select is(public.chat_review_message_json_internal(m) ? 'transcripcion', false, 'lo que todavía no se oye no aparece')
  from public.messages m where m.id = pg_temp.id(5, 6);
update public.message_transcripts set quality = 'uncertain' where message_id = pg_temp.id(5, 1);
select is(public.chat_review_message_json_internal(m)->'transcripcion'->>'calidad', 'uncertain',
  'si el proveedor dudó, se dice') from public.messages m where m.id = pg_temp.id(5, 1);

-- Y quien atiende: el texto queda en el mensaje, que es lo que muestran el chat y la lista.
select is((select metadata->'transcript' from public.messages where id = pg_temp.id(5, 1)),
  '{"text": "Hola, la maza de atrás suena.", "quality": "uncertain"}'::jsonb, 'el mensaje lleva lo que dijo y su duda');
update public.message_transcripts set quality = 'usable' where message_id = pg_temp.id(5, 1);
select is((select metadata->'transcript' from public.messages where id = pg_temp.id(5, 1)),
  '{"text": "Hola, la maza de atrás suena."}'::jsonb, 'sin duda, sólo el texto');
update public.messages set metadata = '{"content_type": "audio/ogg", "playback_storage_path": "a/b.ogg.wav"}'
 where id = pg_temp.id(5, 1);
select is((select concat_ws('|', metadata #>> '{transcript,text}', metadata->>'playback_storage_path')
             from public.messages where id = pg_temp.id(5, 1)), 'Hola, la maza de atrás suena.|a/b.ogg.wav',
  'quien escribe el archivo con una copia vieja no borra lo que dijo');
update public.messages set metadata = '{"transcript": {"text": "algo que nadie dijo"}}' where id = pg_temp.id(5, 6);
select is((select metadata ? 'transcript' from public.messages where id = pg_temp.id(5, 6)), false,
  'y sólo la transcripción pone palabras en un audio');

-- Lo que pregunta un audio espera respuesta; un «gracias» en audio, no.
insert into public.conversations (id, tenant_id, type, channel, title, status, counterparty_type) values
  (pg_temp.id(4, 3), pg_temp.a(), 'support', 'whatsapp', 'Pregunta en audio', 'active', 'customer'),
  (pg_temp.id(4, 4), pg_temp.a(), 'support', 'whatsapp', 'Agradece en audio', 'active', 'customer');
insert into public.messages (id, conversation_id, tenant_id, content, type, message_direction, metadata, created_at) values
  (pg_temp.id(5, 11), pg_temp.id(4, 3), pg_temp.a(), 'Audio recibido', 'file', 'inbound', '{"content_type": "audio/ogg"}', now() - interval '9 minutes'),
  (pg_temp.id(5, 12), pg_temp.id(4, 4), pg_temp.a(), 'Audio recibido', 'file', 'inbound', '{"content_type": "audio/ogg"}', now() - interval '9 minutes');
insert into public.message_transcripts (tenant_id, message_id, conversation_id, state, text, quality) values
  (pg_temp.a(), pg_temp.id(5, 11), pg_temp.id(4, 3), 'done', '¿Hasta qué hora atienden hoy?', 'usable'),
  (pg_temp.a(), pg_temp.id(5, 12), pg_temp.id(4, 4), 'done', 'Ya, muchas gracias', 'usable');
select is((select string_agg(w.asks::text, '|' order by c.id)
             from public.conversations c cross join lateral public.chat_waiting_internal(pg_temp.a(), c.id, now()) w
            where c.id in (pg_temp.id(4, 3), pg_temp.id(4, 4))), 'true|false', 'se mira lo que dijo, no que fue un audio');
select is((select string_agg(concat_ws(':', t.last_text, t.asked_text, t.waits_answer), '|' order by t.conversation_id)
             from public.agent_today_chats_internal(pg_temp.a(), now()) t
            where t.conversation_id in (pg_temp.id(4, 3), pg_temp.id(4, 4))),
  '¿Hasta qué hora atienden hoy?:¿Hasta qué hora atienden hoy?:t|Ya, muchas gracias:f',
  '«Hoy» dice la pregunta y no pide contestar un «gracias»');

-- El contestador recibe lo que dijo, marcado como automático.
insert into public.chat_after_hours_replies (id, tenant_id, conversation_id, channel, mode, as_of, closed_from, opens_at,
  from_sequence, to_sequence, trigger_message_id, state)
select pg_temp.id(9, 1), pg_temp.a(), m.conversation_id, 'whatsapp', 'shadow', now(), now() - interval '1 hour',
       now() + interval '1 day', m.message_sequence - 1, m.message_sequence, m.id, 'drafted'
  from public.messages m where m.id = pg_temp.id(5, 11);
select is((select public.chat_after_hours_context_internal(pg_temp.id(9, 1))->'mensajes'->0->'transcripcion'),
  '{"texto": "¿Hasta qué hora atienden hoy?", "automatica": true}'::jsonb, 'el contestador lee lo que preguntó');

-- La cita de un acuerdo y la respuesta a un audio dicen sus palabras.
select is(public.chat_review_evidence_internal(pg_temp.a(), array[pg_temp.id(5, 11), pg_temp.id(5, 12)], 'hasta qué hora')->0->>'text',
  '¿Hasta qué hora atienden hoy?', 'lo que prueba un acuerdo se lee, aunque se haya dicho hablando');
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, metadata)
values (pg_temp.id(5, 13), pg_temp.id(4, 3), 'c1080000-0000-4000-8000-000000000091', pg_temp.a(), 'Hasta las 19:00', 'text', 'outbound',
        jsonb_build_object('reply_to', jsonb_build_object('message_id', pg_temp.id(5, 11))));
select is((select metadata #>> '{reply_to,content}' from public.messages where id = pg_temp.id(5, 13)),
  '¿Hasta qué hora atienden hoy?', 'y responder a un audio cita lo que dijo');

-- ---------------------------------------------------------------------------
-- 5. Tres intentos: al tiro, a los 5 y a los 30 minutos
-- ---------------------------------------------------------------------------

select pg_temp.ticket(6, 'boleto-seis');
select pg_temp.as_service();
select ok(public.redeem_message_transcript((pg_temp.heard(6)).id, 'boleto-seis') is not null, 'el mp3 se canjea');
select is(public.finish_message_transcript((pg_temp.heard(6)).id, 1, null, null, null, 'gpt-transcribe', 'network', true)->>'state',
  'pending', 'la red se cayó: vuelve a la fila');
select ok((pg_temp.heard(6)).next_attempt_at > now() + interval '4 minutes'
          and (pg_temp.heard(6)).next_attempt_at < now() + interval '6 minutes', 'a los cinco minutos');
select is(pg_temp.show(6, 'error_code,finished_at'), 'network|-',
  'con su motivo, sin darla por terminada');
select pg_temp.as_staff();
select is(public.dispatch_message_transcripts(pg_temp.a()), 0, 'antes de su hora no se pide');
update public.message_transcripts set next_attempt_at = now() - interval '1 minute' where message_id = pg_temp.id(5, 6);
select is(public.dispatch_message_transcripts(pg_temp.a()), 1, 'a su hora se pide otra vez');
select is(pg_temp.show(6, 'state,attempts,error_code'), 'dispatched|2|-', 'segundo intento');

-- Nadie contestó: el plazo vence y vuelve, esta vez a los treinta minutos.
update public.message_transcripts set lease_until = now() - interval '1 minute' where message_id = pg_temp.id(5, 6);
select is(public.dispatch_message_transcripts(pg_temp.a()), 0, 'la que se colgó vuelve a la fila, no se pide al tiro');
select is(pg_temp.show(6, 'state,error_code'), 'pending|timeout', 'por plazo vencido');
select ok((pg_temp.heard(6)).next_attempt_at > now() + interval '29 minutes', 'a los treinta minutos');

update public.message_transcripts set next_attempt_at = now() - interval '1 minute' where message_id = pg_temp.id(5, 6);
select is(public.dispatch_message_transcripts(pg_temp.a()), 1, 'tercer intento');
select pg_temp.ticket(6, 'boleto-seis-c');
select pg_temp.as_service();
select ok(public.redeem_message_transcript((pg_temp.heard(6)).id, 'boleto-seis-c') is not null, 'se canjea');
select is(public.finish_message_transcript((pg_temp.heard(6)).id, 3, null, null, null, 'gpt-transcribe', 'http_503', true)->>'state',
  'failed', 'al tercero se da por fallida, aunque se pudiera reintentar');
select ok((pg_temp.heard(6)).finished_at is not null, 'y queda cerrada');

-- Lo que el proveedor rechaza no se reintenta.
insert into public.message_transcripts (tenant_id, message_id, attachment_id, conversation_id, state, attempts, token_hash, lease_until)
select pg_temp.a(), m.id, null, m.conversation_id, 'running', 1, null, now() + interval '2 minutes'
  from public.messages m where m.id = pg_temp.id(5, 2);
select is(public.finish_message_transcript((pg_temp.heard(2)).id, 1, null, null, null, 'gpt-transcribe', 'http_400', false)->>'state',
  'failed', 'un rechazo del proveedor no se reintenta');
update public.message_transcripts set state = 'running', attempts = 3, lease_until = now() - interval '1 minute',
       finished_at = null, error_code = null
 where message_id = pg_temp.id(5, 2);
select pg_temp.as_staff();
select is(public.dispatch_message_transcripts(pg_temp.a()), 0, 'una colgada en su tercer intento');
select is(pg_temp.show(2, 'state,error_code'), 'failed|timeout', 'se da por fallida');

-- Sin el archivo no hay nada que oír.
update public.message_transcripts set state = 'dispatched', attempts = 1, lease_until = now() + interval '2 minutes',
       token_hash = encode(extensions.digest('boleto-dos', 'sha256'), 'hex'), finished_at = null, error_code = null
 where message_id = pg_temp.id(5, 2);
select pg_temp.as_service();
select is(public.redeem_message_transcript((pg_temp.heard(2)).id, 'boleto-dos'), null, 'sin adjunto no hay archivo que bajar');
select is(pg_temp.show(2, 'state,error_code'), 'skipped|attachment_missing',
  'y queda anotado por qué');

-- El interruptor y el despacho.
insert into public.message_transcripts (tenant_id, message_id, conversation_id, state, next_attempt_at)
values (pg_temp.b(), pg_temp.id(5, 5), pg_temp.id(4, 2), 'pending', now() - interval '1 minute');
select pg_temp.as_staff();
select is(public.dispatch_message_transcripts(), 0, 'con el interruptor apagado, lo pendiente de ese taller no se pide');
update public.company_settings set value = 'on' where tenant_id = pg_temp.b() and key = 'audio_transcripts_mode';
update public.message_transcript_runtime set enabled = false;
select is(public.dispatch_message_transcripts(), 0, 'con el despacho apagado, nada');
update public.message_transcript_runtime set enabled = true;
select is(public.dispatch_message_transcripts(), 1, 'prendido, sí');

-- ---------------------------------------------------------------------------
-- 6. La lectura del chat espera al audio, y lo pendiente se mueve una sola vez
-- ---------------------------------------------------------------------------

select ok(pg_get_functiondef('public.dispatch_chat_reviews(uuid[],boolean,boolean)'::regprocedure)
            like '%listening.state in (''pending'', ''dispatched'', ''running'')%',
  'la lectura del chat espera un audio que se está transcribiendo');

insert into public.chat_reviews (id, tenant_id, conversation_id, mode, state, from_sequence, to_sequence, dispatched_at,
  started_at, finished_at)
values (pg_temp.id(7, 1), pg_temp.a(), pg_temp.id(4, 1), 'act', 'done', 0, 0,
        now() - interval '2 hours', now() - interval '2 hours', now() - interval '118 minutes');
insert into public.chat_review_actions (id, tenant_id, review_id, conversation_id, kind, confidence, quote, reason,
  evidence_message_ids, payload, state, created_at)
values (pg_temp.id(8, 1), pg_temp.a(), pg_temp.id(7, 1), pg_temp.id(4, 1), 'task', 'media', 'audio', 'motivo', array[pg_temp.id(5, 4)],
        '{"tarea_titulo": "Responder lo que preguntó", "tarea_tipo": "otra"}', 'proposed', now() - interval '1 hour');
create temp table before_text as
select rev from public.agent_open_evidence_internal(pg_temp.a(), null) where ref = 'm:' || pg_temp.id(5, 6);
select is((select rev from before_text), '/', 'un audio sin texto es un mensaje como cualquiera');
update public.message_transcripts set state = 'done', text = 'Quería saber si está lista', quality = 'usable',
       finished_at = now() where message_id = pg_temp.id(5, 6);
select is((select rev from public.agent_open_evidence_internal(pg_temp.a(), null) where ref = 'm:' || pg_temp.id(5, 6)), '//t',
  'cuando llega el texto, lo pendiente de esa conversación se vuelve a mirar');
select is((select rev from public.agent_open_evidence_internal(pg_temp.a(), null) where ref = 'm:' || pg_temp.id(5, 1)), '//t',
  'una vez por audio');

-- ---------------------------------------------------------------------------
-- 7. Se borra con el mensaje
-- ---------------------------------------------------------------------------

delete from public.messaging_attachments where id = pg_temp.id(6, 1);
select is((pg_temp.heard(1)).text, 'Hola, la maza de atrás suena.', 'sin el archivo, lo que dijo sigue con su mensaje');
delete from public.messages where id = pg_temp.id(5, 1);
select is((select count(*)::integer from public.message_transcripts where message_id = pg_temp.id(5, 1)), 0,
  'borrado el mensaje, no queda lo que dijo');

select * from finish();
rollback;
