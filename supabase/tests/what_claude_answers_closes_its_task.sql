begin;
select no_plan();
set local client_min_messages = error;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Lo que Claude contesta cierra la tarea de contestar que había dejado (20261231880000).
-- Siguen abiertas: si prometió que responde el equipo, si quedó algo para una persona, si
-- la respuesta rebotó, si el cliente preguntó otra cosa después, si fue un ensayo, si
-- contestó antes de dejar la tarea, un reclamo, y lo que no se cierra contestando.
-- Todo es sintético y se deshace al final.
update public.whatsapp_outbox_runtime set enabled = false;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('c1880000-0000-4000-8000-000000000001', 'Contesta A', 'contesta-a@example.invalid', 'America/Santiago', true),
  ('c1880000-0000-4000-8000-000000000002', 'Contesta B', 'contesta-b@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('c1880000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'equipo-contesta@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = 'c1880000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c1880000-0000-4000-8000-000000000091', 'c1880000-0000-4000-8000-000000000001', 'admin', '{}', true);

create temporary table casos (
  n integer primary key, que text, titulo text, tipo text, debe boolean, estado text, ensayo boolean,
  rebota boolean, otra boolean, salio interval, espera text) on commit drop;
insert into casos values
  (1, 'contestada: se cierra', 'Responder si el taller está abierto hoy', 'horario', false, 'sent', false, false, false, interval '30 minutes', 'skipped'),
  (2, 'prometió que responde el equipo', 'Responder cuánto queda por pagar', 'persona', true, 'sent', false, false, false, interval '30 minutes', 'proposed'),
  (3, 'contestó una parte y quedó otra', 'Responder el horario y la bici', 'bicicleta', true, 'sent', false, false, false, interval '30 minutes', 'proposed'),
  (4, 'la respuesta rebotó', 'Responder si el taller está abierto hoy', 'horario', false, 'sent', false, true, false, interval '30 minutes', 'proposed'),
  (5, 'la tarea nació de una pregunta posterior', 'Responder si arreglan llantas', 'horario', false, 'sent', false, false, true, interval '30 minutes', 'proposed'),
  (6, 'un ensayo no le llegó a nadie', 'Responder si el taller está abierto hoy', 'horario', false, 'drafted', true, false, false, interval '30 minutes', 'proposed'),
  (7, 'contestó antes de dejar la tarea', 'Responder si el taller está abierto hoy', 'horario', false, 'sent', false, false, false, interval '3 hours', 'proposed'),
  (8, 'un reclamo lo cierra una persona', 'Responder el reclamo por la cadena', 'horario', false, 'sent', false, false, false, interval '30 minutes', 'proposed'),
  (9, 'corregir no es contestar', 'Corregir la talla en el ERP', 'horario', false, 'sent', false, false, false, interval '30 minutes', 'proposed'),
  (10, 'la respuesta es de otro taller', 'Responder si el taller está abierto hoy', 'horario', false, 'sent', false, false, false, interval '30 minutes', 'proposed');

create function pg_temp.id(p_kind integer, p_n integer) returns uuid language sql immutable as $$
  select format('c1880000-0000-4000-8%s-%s', lpad(p_kind::text, 3, '0'), lpad(p_n::text, 12, '0'))::uuid
$$;

insert into public.conversations (id, tenant_id, type, channel, title, status, created_by)
select pg_temp.id(2, n), 'c1880000-0000-4000-8000-000000000001', 'support', 'whatsapp', 'Caso ' || n, 'active',
       'c1880000-0000-4000-8000-000000000091' from casos;
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, created_at)
select pg_temp.id(3, n), pg_temp.id(2, n), null, 'c1880000-0000-4000-8000-000000000001', '¿está abierto?', 'text', 'inbound',
       now() - interval '130 minutes' from casos;
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, created_at)
select pg_temp.id(8, n), pg_temp.id(2, n), null, 'c1880000-0000-4000-8000-000000000001', '¿y arreglan llantas?', 'text', 'inbound',
       now() - interval '125 minutes' from casos where otra;
insert into public.chat_reviews (id, tenant_id, conversation_id, mode, state, from_sequence, to_sequence, dispatched_at, started_at, finished_at)
select pg_temp.id(5, n), 'c1880000-0000-4000-8000-000000000001', pg_temp.id(2, n), 'act', 'done', 0,
       (select max(m.message_sequence) from public.messages m where m.conversation_id = pg_temp.id(2, n)),
       now() - interval '2 hours', now() - interval '2 hours', now() - interval '118 minutes' from casos;
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, external_status, metadata, created_at)
select pg_temp.id(4, n), pg_temp.id(2, n), 'c1880000-0000-4000-8000-000000000091', 'c1880000-0000-4000-8000-000000000001',
       'Hola, sí', 'text', 'outbound', case when rebota then 'failed' else 'delivered' end,
       jsonb_build_object('source', 'claude_after_hours', 'client_message_id', 'after-hours:' || n), now() - salio
  from casos where estado = 'sent';
insert into public.chat_after_hours_replies (tenant_id, conversation_id, channel, mode, as_of, closed_from, from_sequence,
  to_sequence, state, kind, owes, replay, reply_text, message_id, sent_at)
select case when n = 10 then 'c1880000-0000-4000-8000-000000000002'::uuid else 'c1880000-0000-4000-8000-000000000001'::uuid end,
       pg_temp.id(2, n), 'whatsapp', 'on', now() - salio, now() - salio, 0,
       (select m.message_sequence from public.messages m where m.id = pg_temp.id(3, n)),
       estado, tipo, debe, ensayo, 'Hola, sí', case when estado = 'sent' then pg_temp.id(4, n) end,
       case when estado = 'sent' then now() - salio end
  from casos;
insert into public.chat_review_actions (id, tenant_id, review_id, conversation_id, kind, confidence, quote, reason,
  evidence_message_ids, payload, state, created_at)
select pg_temp.id(7, n), 'c1880000-0000-4000-8000-000000000001', pg_temp.id(5, n), pg_temp.id(2, n), 'task', 'media',
       '¿está abierto?', 'Preguntó y nadie respondió.', array[pg_temp.id(3, n)],
       jsonb_build_object('tarea_titulo', titulo, 'tarea_tipo', 'otra'), 'proposed', now() - interval '118 minutes' from casos;

select is(public.chat_review_settle_action_internal(pg_temp.id(7, n)), espera, que) from casos order by n;
select is((select action.result->>'skip_reason' from public.chat_review_actions action where action.id = pg_temp.id(7, 1)),
          'answered', 'y dice que se contestó');
select ok(not has_function_privilege(r, 'public.chat_review_other_task_done_internal(public.chat_review_actions)', 'execute'),
          'la app no llama a la regla: ' || r) from (values ('anon'), ('authenticated')) t(r);
select * from finish();
rollback;
