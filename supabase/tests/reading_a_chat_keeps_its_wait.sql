begin;
select no_plan();

-- Que Claude lea un chat no le quita a la fila lo que el cliente lleva esperando (20261231024000). Necesita la forma de producción.
-- Todo inventado.

-- Son las 15:00 en el taller. Una visita típica vale 25.000.
create function pg_temp.pesa(p_kind text, p_data jsonb, p_key text default 'job:j:reply:7', p_shown integer default 0) returns jsonb language sql as $$
  select public.agent_today_points_internal(p_key, p_kind, 'first', 20, p_data, '2026-12-16 18:00+00', jsonb_build_object(
    'day', '2026-12-16', 'zone', 'America/Santiago', 'typical', 25000, 'shown', jsonb_build_object(p_key, p_shown, p_kind, p_shown))) $$;
create function pg_temp.dice(p_kind text, p_data jsonb, p_key text default 'job:j:reply:7') returns text language sql as $$
  select (j->>'score') || ' ' || (select string_agg(r.value->>'c', ' ' order by r.n) from jsonb_array_elements(j->'why') with ordinality r(value, n)) from (select pg_temp.pesa(p_kind, p_data, p_key) as j) x $$;
-- Su bici está desde ayer y preguntó algo hace [p_minutes]; [p_step] es lo que Claude leyó en ese chat.
create function pg_temp.chat(p_minutes integer, p_step text default null, p_text text default '¿Y cuánto saldría?', p_from_customer boolean default true) returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('job', jsonb_build_object('stage', 'taller', 'step', 'finish', 'total', 30000, 'balance', 9000, 'since', '2026-12-15T18:00:00Z'),
    'chat', jsonb_build_object('at', timestamptz '2026-12-16 18:00+00' - make_interval(mins => p_minutes), 'text', p_text, 'from_customer', p_from_customer),
    'said', case when p_step is not null then jsonb_build_object('step', p_step, 'at', '2026-12-16T17:50:00Z', 'ask_id', 'a1') end)) $$;

select is(pg_temp.dice('job_reply', pg_temp.chat(33)), '47 waits inside money', 'media hora esperando, con su bici aquí');
select is(pg_temp.dice('job_reply', pg_temp.chat(33, 'finish')), pg_temp.dice('job_reply', pg_temp.chat(33)), 'Claude lee el chat y propone terminarla: la pregunta pesa lo mismo, y por lo mismo');
select ok((pg_temp.pesa('job_reply', pg_temp.chat(300, 'finish'))->>'score')::integer > (pg_temp.pesa('job_reply', pg_temp.chat(33, 'finish'))->>'score')::integer + 5, 'y sigue subiendo mientras nadie contesta');
select is((pg_temp.pesa('job_reply', pg_temp.chat(33, 'finish'))->'why'->0->>'at')::timestamptz, timestamptz '2026-12-16 17:27+00', 'dice desde cuándo espera, no cuándo se leyó');

-- Si lo que escribió no pide nada, manda lo que se leyó.
select is(pg_temp.dice('job_reply', pg_temp.chat(33, 'finish', 'Audio recibido')), '40 said money', 'un mensaje que no se entiende pesa menos que el toque que falta en la tabla');
select is(pg_temp.dice('job_reply', pg_temp.chat(33, 'finish', 'gracias')), '40 said money', 'y un gracias, nada');

-- Le pareció caro: vale lo que dijo, o lo que lleva esperando si es más.
select is(pg_temp.dice('job_reply', pg_temp.chat(10, 'adjust_quote', 'Uf, está caro', false), 'ask:a1'), '45 hesitates money', 'el taller ya le contestó: pesa que dudó');
select is(pg_temp.dice('job_reply', pg_temp.chat(300, 'adjust_quote', '¿Me puede hacer un descuento?'), 'ask:a1'), '56 waits inside money', 'cinco horas sin respuesta pesan más');

-- Otra fila de ese trabajo tampoco baja porque Claude haya leído el chat.
select is(pg_temp.dice('job_quote', '{"job": {"stage": "recepcion", "step": "send_quote", "total": 30000, "since": "2026-12-13T18:00:00Z"}}', 'job:j:job_quote'), '51 inside money', 'un presupuesto que espera hace tres días');
select is(pg_temp.dice('job_quote', '{"job": {"stage": "recepcion", "step": "send_quote", "total": 30000, "since": "2026-12-13T18:00:00Z"}, "said": {"step": "start", "at": "2026-12-16T17:50:00Z", "ask_id": "a1"}}', 'job:j:job_quote'),
  '51 inside money', 'es lo mismo después de leerlo');

-- La fila que es lo que Claude leyó sigue diciendo eso, aunque la bici lleve días.
select is(pg_temp.dice('job_workshop', '{"job": {"stage": "taller", "step": "finish", "total": 30000, "balance": 30000, "since": "2026-12-01T18:00:00Z"}, "said": {"step": "finish", "at": "2026-12-16T17:50:00Z", "ask_id": "a1"}}', 'ask:a1'),
  '41 said money', '«ya está lista» en el chat y falta en la tabla');
select is(pg_temp.dice('ask', '{"job": {"stage": "con_cliente", "balance": 30000}, "said": {"step": "approve", "at": "2026-12-16T17:50:00Z", "ask_id": "a1"}}', 'ask:a1'), '41 said money', 'un sí escrito no pesa como un reclamo');
select ok((pg_temp.pesa('job_reply', pg_temp.chat(33, 'finish'), 'job:j:reply:7', 9)->>'score')::integer >= 40, 'y a quien tiene su bici aquí la espera no se le gasta con los días');

select * from finish();
rollback;
