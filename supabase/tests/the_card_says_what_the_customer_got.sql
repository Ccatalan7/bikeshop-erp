begin;
select no_plan();
set local client_min_messages = error;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- La ficha que lee Claude dice qué presupuestos le llegaron al cliente (20261220060000).
-- Uno que falló o sigue en la cola no le llegó. Un pendiente ya contestado sin ver ese
-- dato se mira otra vez, una sola. Todo es sintético y se deshace al final.
update public.whatsapp_outbox_runtime set enabled = false;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e510000-0000-4000-8000-000000000001', 'Recibo A', 'recibo-a@example.invalid', 'America/Santiago', true),
  ('5e510000-0000-4000-8000-000000000002', 'Recibo B', 'recibo-b@example.invalid', 'America/Santiago', true);
insert into public.company_settings (tenant_id, key, value) values
  ('5e510000-0000-4000-8000-000000000001', 'chat_review_mode', 'shadow'),
  ('5e510000-0000-4000-8000-000000000001', 'agent_open_checks_mode', 'on');

create function pg_temp.id(p_kind integer, p_n integer) returns uuid language sql immutable as $$
  select format('5e510000-0000-4000-8%s-%s', lpad(p_kind::text, 3, '0'), lpad(p_n::text, 12, '0'))::uuid
$$;
create function pg_temp.a() returns uuid language sql immutable as $$ select '5e510000-0000-4000-8000-000000000001'::uuid $$;

select is((select count(*)::integer
     from (values ('public.quote_version_sends_internal(public.mechanic_job_quote_versions)'),
                  ('public.quote_document_works_internal(jsonb)')) as f(signature)
    cross join (values ('anon'), ('authenticated'), ('service_role')) as r(role_name)
    where has_function_privilege(r.role_name, f.signature, 'execute')), 0, 'ninguna pieza nueva se llama desde afuera');

-- ---------------------------------------------------------------------------
-- Un cliente con cuatro trabajos y los mensajes que llevaron cada presupuesto
-- ---------------------------------------------------------------------------

set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, phone) values (pg_temp.id(1, 1), pg_temp.a(), 'Persona Uno', '+56 9 1111 2222');
insert into public.bikes (id, tenant_id, customer_id, brand, model, created_at, updated_at)
values (pg_temp.id(9, 1), pg_temp.a(), pg_temp.id(1, 1), 'Marca', 'Modelo', now() - interval '9 days', now() - interval '9 days');
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, job_type, workflow_kind, intake_kind, status,
  quotation_status, created_at, updated_at, status_updated_at)
select pg_temp.id(2, n), pg_temp.a(), pg_temp.id(1, 1), pg_temp.id(9, 1), 'PG-R' || n, 'quotation', 'quotation', 'bike', 'ESPERANDO_APROBACION', 'pending',
       now() - interval '5 days', now() - interval '5 days', now() - interval '5 days'
  from generate_series(1, 4) n;
insert into public.conversations (id, tenant_id, type, channel, title, context_type, context_id, status, counterparty_type)
values (pg_temp.id(4, 1), pg_temp.a(), 'support', 'whatsapp', 'Persona Uno', 'job', pg_temp.id(2, 1), 'active', 'customer');
insert into public.messages (id, conversation_id, tenant_id, content, type, message_direction, external_provider, external_message_id,
  external_status, metadata, created_at)
select pg_temp.id(5, n), pg_temp.id(4, 1), pg_temp.a(), 'presupuesto', 'text', 'outbound', 'whatsapp', wamid, status, meta::jsonb, now() - interval '3 days'
  from (values
    (1, 'wamid.1', 'delivered', '{}'),
    (2, 'wamid.2', 'read', '{}'),
    (3, 'wamid.3', 'failed', '{}'),
    (4, null, 'queued', '{}'),
    (5, 'wamid.5', 'sent', '{"whatsapp_status": "failed"}')) v(n, wamid, status, meta);
insert into public.mechanic_job_quote_versions (tenant_id, job_id, version, total, document, content_hash, first_sent_at, last_sent_at,
  sends, first_message_id, last_message_id, source)
select pg_temp.a(), pg_temp.id(2, job), version, total, doc::jsonb, hash, first_at, last_at, sends,
       case when first_m > 0 then pg_temp.id(5, first_m) end, case when last_m > 0 then pg_temp.id(5, last_m) end, source
  from (values
    -- El trabajo 1: uno de la historia, sin sus líneas; dos que llegaron, uno dos veces.
    (1, 1, 9000, null, null, timestamptz '2026-03-01 10:00-03', timestamptz '2026-03-01 10:00-03', 1, 0, 0, 'historia'),
    (1, 2, 15000, '{"item": "Marca Azul", "lines": [{"name": "Mantención de maza", "detail": "Rueda trasera", "reason": "Con juego"}], "later": []}',
      'h2', '2026-03-02 15:28-03', '2026-03-02 15:28-03', 1, 1, 1, 'envio'),
    (1, 3, 70000, '{"item": "Marca Gris", "lines": [{"name": "Cadena", "reason": "Gastada"}, {"name": " ", "catalog_name": "CALIPER MANT"}, {"name": "Pedales", "detail": " "}],
       "later": [{"name": "Centrado", "detail": "Rueda delantera", "amount": 5000}]}',
      'h3', '2026-03-04 11:56-03', '2026-03-05 09:10-03', 2, 1, 2, 'envio'),
    -- El 2: falló. El 3: sigue en la cola. El 4: llegó, y el reenvío falló.
    (2, 1, 20000, '{"lines": [{"name": "No llegó"}]}', 'h4', '2026-03-04 12:00-03', '2026-03-04 12:00-03', 1, 3, 3, 'envio'),
    (3, 1, 30000, '{"lines": [{"name": "En la cola"}]}', 'h5', '2026-03-04 12:00-03', '2026-03-04 12:00-03', 1, 4, 4, 'envio'),
    (4, 1, 40000, '{"lines": [{"name": "Llegó"}]}', 'h6', '2026-03-04 12:00-03', '2026-03-05 12:00-03', 2, 1, 5, 'envio')
  ) v(job, version, total, doc, hash, first_at, last_at, sends, first_m, last_m, source);
-- El mismo trabajo, escrito por otro taller.
insert into public.mechanic_job_quote_versions (tenant_id, job_id, version, total, document, content_hash, first_sent_at, last_sent_at, sends, source)
values ('5e510000-0000-4000-8000-000000000002', pg_temp.id(2, 2), 9, 99000, '{"lines": [{"name": "De otro taller"}]}', 'hx', now(), now(), 1, 'envio');
set local session_replication_role = origin;

create function pg_temp.sent(p_n integer) returns jsonb language sql stable as $$
  select public.chat_review_job_card_internal(job)->'presupuesto'->'enviados' from public.mechanic_jobs job where job.id = pg_temp.id(2, p_n)
$$;

select is(pg_temp.sent(1), '[
    {"cuando": "2026-03-01 10:00", "total": 9000},
    {"cuando": "2026-03-02 15:28", "bici": "Marca Azul", "total": 15000, "trae": ["Mantención de maza (Rueda trasera): Con juego"]},
    {"cuando": "2026-03-04 11:56", "otra_vez": "2026-03-05 09:10", "bici": "Marca Gris", "total": 70000,
     "trae": ["Cadena: Gastada", "CALIPER MANT", "Pedales"], "para_despues": ["Centrado (Rueda delantera)"]}]'::jsonb,
  'cada presupuesto que llegó: cuándo, de qué bici, cuánto y qué decía');
select is(pg_temp.sent(2), null, 'uno que falló no le llegó, y el de otro taller no aparece');
select is(pg_temp.sent(3), null, 'uno en la cola todavía no le llega');
select is(pg_temp.sent(4), '[{"cuando": "2026-03-04 12:00", "total": 40000, "trae": ["Llegó"]}]'::jsonb, 'si falló el reenvío, vale el primero');
select is((select public.chat_review_job_card_internal(job)->'presupuesto'->>'estado' from public.mechanic_jobs job where job.id = pg_temp.id(2, 2)),
  'pending', 'lo demás de la ficha queda igual');

-- ---------------------------------------------------------------------------
-- Lo ya contestado se mira otra vez cuando lo que llegó cambia lo que se ve
-- ---------------------------------------------------------------------------

insert into public.chat_reviews (id, tenant_id, conversation_id, mode, state, from_sequence, to_sequence, dispatched_at, started_at, finished_at)
values (pg_temp.id(6, 1), pg_temp.a(), pg_temp.id(4, 1), 'act', 'done', 0, 1, now() - interval '4 days', now() - interval '4 days', now() - interval '4 days');
insert into public.chat_review_actions (id, tenant_id, review_id, conversation_id, job_id, kind, confidence, quote, reason,
  evidence_message_ids, payload, state, created_at)
select pg_temp.id(7, job), pg_temp.a(), pg_temp.id(6, 1), pg_temp.id(4, 1), pg_temp.id(2, job), 'task', 'media', 'mañana se lo envío', 'motivo',
       array[pg_temp.id(5, 1)], '{"tarea_titulo": "Enviar el diagnóstico de la bici", "tarea_tipo": "otra"}'::jsonb, 'proposed', now() - interval '4 days'
  from (values (1), (3)) v(job);
set local session_replication_role = replica;
update public.mechanic_job_quote_versions set last_sent_at = now() - interval '2 days'
 where tenant_id = pg_temp.a() and ((job_id = pg_temp.id(2, 1) and version = 3) or job_id = pg_temp.id(2, 3));
set local session_replication_role = origin;

create function pg_temp.hash(p_n integer) returns text language sql stable as $$
  select seen.hash from public.agent_open_evidence_hash_internal(pg_temp.a(), null) seen where seen.item_id = pg_temp.id(7, p_n)
$$;
create function pg_temp.due() returns uuid[] language sql stable as $$
  select array_agg(due.item_id order by due.item_id) from public.agent_open_items_due_internal(pg_temp.a(), null, false) due
$$;
create function pg_temp.answer(p_hashes text[]) returns void language plpgsql as $$
declare v_check uuid;
begin
  insert into public.agent_open_checks (tenant_id, subject, mode, state, moved_at, started_at, finished_at)
  values (pg_temp.a(), 'customer:' || pg_temp.id(1, 1), 'on', 'done', clock_timestamp(), clock_timestamp(), clock_timestamp()) returning id into v_check;
  insert into public.agent_open_check_items (check_id, tenant_id, item_kind, item_id, evidence_hash, answered)
  values (v_check, pg_temp.a(), 'action', pg_temp.id(7, 1), p_hashes[1], true), (v_check, pg_temp.a(), 'action', pg_temp.id(7, 3), p_hashes[2], true);
end $$;

select pg_temp.answer(array['la huella de antes', pg_temp.hash(3)]);
select is(pg_temp.due(), array[pg_temp.id(7, 1)], 'el que se contestó sin ver lo que llegó se mira otra vez; el otro, no');
select pg_temp.answer(array[pg_temp.hash(1), pg_temp.hash(3)]);
select is(pg_temp.due(), null, 'y una sola vez');

set local session_replication_role = replica;
update public.messages set external_message_id = 'wamid.4', external_status = 'sent' where id = pg_temp.id(5, 4);
set local session_replication_role = origin;
select is(pg_temp.due(), array[pg_temp.id(7, 3)], 'cuando sale el que estaba en la cola, se vuelve a mirar');
select is(pg_temp.sent(3)->0->'trae', '["En la cola"]'::jsonb, 'y la ficha ya lo muestra');

set local session_replication_role = replica;
update public.mechanic_job_quote_versions set content_hash = 'h3b' where job_id = pg_temp.id(2, 1) and version = 3 and tenant_id = pg_temp.a();
set local session_replication_role = origin;
select is(pg_temp.due(), array[pg_temp.id(7, 1), pg_temp.id(7, 3)], 'lo que decía el presupuesto también cuenta');

-- El examen acepta una variante armada de un caso real.
select lives_ok($$insert into public.agent_open_cases (tenant_id, facts, expected, source, note)
  values ('5e510000-0000-4000-8000-000000000001', '{"pendientes": []}', '{"x": "open"}', 'variant', 'armado')$$, 'el examen acepta una variante');
select throws_ok($$insert into public.agent_open_cases (tenant_id, facts, expected, source, note)
  values ('5e510000-0000-4000-8000-000000000001', '{"pendientes": []}', '{"x": "open"}', 'otro', 'armado')$$, '23514', null, 'y nada más');

select * from finish();
rollback;
