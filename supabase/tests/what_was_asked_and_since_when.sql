begin;
select no_plan();

-- Qué preguntó y desde cuándo, hasta qué hora se puede empezar, lo que lleva días y lo que tiene otra persona (20261231012000).
-- Necesita la forma de producción. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as $$ select ('5e830000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

-- 1. «¿Están abiertos?» vence con el día por el que pregunta; lo demás no vence.
create function pg_temp.vence(p_text text, p_now text, p_said text default '2026-12-17 17:00') returns boolean language sql as $$
  select public.agent_today_asks_past_internal(p_text, p_said::timestamp at time zone 'America/Santiago', 'America/Santiago', p_now::date) $$;
select is(array[pg_temp.vence('¿Están abiertos hoy?', '2026-12-17'), pg_temp.vence('¿Están abiertos hoy?', '2026-12-18'), pg_temp.vence('hasta qué hora atienden?', '2026-12-18'),
                pg_temp.vence('a que hora cierra?', '2026-12-18'), pg_temp.vence('Tiene horario de corrido hasta las 7?', '2026-12-18')],
  array[false, true, true, true, true], 'el horario de ayer ya no le sirve a nadie');
select is(array[pg_temp.vence('Sábado hasta que hora atienden?', '2026-12-18'), pg_temp.vence('Sábado hasta que hora atienden?', '2026-12-19'), pg_temp.vence('Sábado hasta que hora atienden?', '2026-12-20'),
                pg_temp.vence('Hola, mañana abren?', '2026-12-18'), pg_temp.vence('Hola, mañana abren?', '2026-12-19'), pg_temp.vence('estarán abiertos el lunes? podría ir', '2026-12-21'),
                pg_temp.vence('hasta qué hora está abierto en la mañana?', '2026-12-18')],
  array[false, false, true, false, true, false, true], 'preguntó por el sábado: sirve hasta el sábado (y «en la mañana» no es mañana)');
select is((select string_agg(t.texto, ' | ' order by t.n) from unnest(array['a q hora voy por la bici', 'creen que puedan conseguirla hoy?', 'no he podido descargar la cotización, me interesa arreglarla hoy',
      'si va a estar para hoy día', '¿cuánto sale abrir la maza?', 'voy a pasar el lunes a primera hora', 'hasta que hora puedo ir a buscarla?']) with ordinality t(texto, n)
    where pg_temp.vence(t.texto, '2026-12-18')), null, 'nada de esto habla de si el local está abierto: sigue esperando');

-- 2. El chat, como llega.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values (pg_temp.id(1), 'Taller Tramo', 'tramo@example.invalid', 'America/Santiago', true);
delete from public.workshop_calendar_days where tenant_id = pg_temp.id(1);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(v.n), 'authenticated', 'authenticated', v.mail, '', now(), '{}', '{}', now(), now()
  from (values (91, 'marta-tramo@example.invalid'), (92, 'dora-tramo@example.invalid'), (93, 'beto-tramo@example.invalid'), (96, 'ana-tramo@example.invalid'), (97, 'iris-tramo@example.invalid')) v(n, mail);
delete from public.user_profiles where user_id::text like '5e830000-0000-4000-8000-%';
set local session_replication_role = replica;
insert into public.employees (id, tenant_id, first_name, last_name) values
  (pg_temp.id(81), pg_temp.id(1), 'Marta', 'Mesón'), (pg_temp.id(82), pg_temp.id(1), 'Dora', 'Dueña'), (pg_temp.id(83), pg_temp.id(1), 'Beto', 'Banco');
set local session_replication_role = origin;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.id(91), pg_temp.id(1), 'cashier', '{}', true, pg_temp.id(81)), (pg_temp.id(92), pg_temp.id(1), 'admin', '{}', true, pg_temp.id(82)),
  (pg_temp.id(93), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(83));
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.id(1), 'stock_count_daily', 'off'), (pg_temp.id(1), 'agent_today_weight_mode', 'on'), (pg_temp.id(1), 'agent_today_owner', pg_temp.id(92)::text), (pg_temp.id(1), 'job_move_mode', 'on');
insert into public.website_settings (tenant_id, key, value)
select pg_temp.id(1), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '0000'), 'close', jsonb_build_object('day', d, 'time', '2359'))))::text from generate_series(0, 6) d on conflict do nothing;
insert into public.customers (id, tenant_id, name, phone, is_active, auth_user_id) values
  (pg_temp.id(101), pg_temp.id(1), 'Ana Tramo', '+56 9 1000 0201', true, pg_temp.id(96)), (pg_temp.id(102), pg_temp.id(1), 'Iris Tramo', '+56 9 1000 0202', true, pg_temp.id(97));
insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.id(301), pg_temp.id(1), pg_temp.id(101), 'Marca', 'Uno');
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, status, status_id, priority, client_request, total_cost, created_by)
select pg_temp.id(201), pg_temp.id(1), 'PG-T-1', pg_temp.id(101), pg_temp.id(301), 'service', 'FINALIZADO',
       (select id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and upper(s.code) = 'FINALIZADO' limit 1), 'NORMAL', 'Mantención', 20000, pg_temp.id(91);
insert into public.conversations (id, tenant_id, type, channel, status, created_by, counterparty_type, last_message_at)
select pg_temp.id(400 + v.n), pg_temp.id(1), 'support', 'website_portal', 'active', pg_temp.id(95 + v.n), 'customer', now() from generate_series(1, 2) v(n);
insert into public.conversation_participants (conversation_id, user_id, tenant_id, role) values
  (pg_temp.id(401), pg_temp.id(96), pg_temp.id(1), 'member'), (pg_temp.id(402), pg_temp.id(97), pg_temp.id(1), 'member');
create function pg_temp.escribe(p_chat integer, p_who integer, p_text text, p_ago interval) returns void language sql as $$
  insert into public.messages (conversation_id, sender_id, tenant_id, content, type, message_direction, created_at, metadata)
  values (pg_temp.id(400 + p_chat), pg_temp.id(p_who), pg_temp.id(1), p_text, 'text', case when p_who < 95 then 'outbound' else 'inbound' end, now() - p_ago,
          case when p_who < 95 then jsonb_build_object('client_message_id', 'temp-' || md5(p_text)) else '{}'::jsonb end) $$;
create function pg_temp.fila(p_kind text) returns text language sql as $$
  select string_agg(coalesce(r.value#>>'{data,chat,text}', '—') || ' · ' || round(extract(epoch from now() - (r.value#>>'{data,chat,at}')::timestamptz) / 60) || ' min'
                    || case when (r.value->>'later_until')::timestamptz > now() then ' · para después' else '' end, ' | ')
    from jsonb_array_elements(public.agent_today_rows_internal(pg_temp.id(1), pg_temp.id(91), now())) r where r.value->>'kind' = p_kind $$;

select pg_temp.escribe(1, 96, 'Buen día, ¿estará lista mi bicicleta?', interval '300 minutes');
select pg_temp.escribe(1, 96, 'Imagen recibida', interval '299 minutes');
select is(pg_temp.fila('job_reply'), 'Buen día, ¿estará lista mi bicicleta? · 300 min', 'una foto de después no tapa la pregunta');
select pg_temp.escribe(1, 96, 'voy más tarde', interval '200 minutes');
select is(pg_temp.fila('job_reply'), 'Buen día, ¿estará lista mi bicicleta? · 300 min', '«voy» tampoco');
select is((select (r.value#>>'{weight,score}')::integer from jsonb_array_elements(public.agent_today_weights_internal(pg_temp.id(1), pg_temp.id(91), now(),
      public.agent_today_rows_internal(pg_temp.id(1), pg_temp.id(91), now()))->'rows') r where r.value->>'kind' = 'job_reply'), 56, 'y pesa como una pregunta de cinco horas de quien tiene su bici aquí');
insert into public.agent_today_marks (tenant_id, item_key, kind, decision, until, actor, created_at)
select pg_temp.id(1), r.value->>'item_key', 'job_reply', 'later', now() + interval '1 day', pg_temp.id(91), now() - interval '90 minutes'
  from jsonb_array_elements(public.agent_today_rows_internal(pg_temp.id(1), pg_temp.id(91), now())) r where r.value->>'kind' = 'job_reply';
select is(pg_temp.fila('job_reply'), 'Buen día, ¿estará lista mi bicicleta? · 300 min · para después', 'alguien la dejó para mañana');
select pg_temp.escribe(1, 96, '¿Alguna novedad?', interval '60 minutes');
select is(pg_temp.fila('job_reply'), '¿Alguna novedad? · 300 min', 'insistió: vuelve a la lista, con lo último que preguntó y esperando desde la primera vez');
select pg_temp.escribe(1, 91, 'Está lista, puedes venir', interval '50 minutes');
select is(pg_temp.fila('job_reply'), null, 'se le contestó');
select pg_temp.escribe(1, 96, '¿Y hasta cuánto me sale?', interval '10 minutes');
select is(pg_temp.fila('job_reply'), '¿Y hasta cuánto me sale? · 10 min', 'desde que le contestó una persona empieza de nuevo');

-- Lo que Claude contestó de noche no sigue esperando; lo que dejó para el equipo, sí.
select pg_temp.escribe(2, 97, '¿Cuánto vale una cámara aro 29?', interval '400 minutes');
insert into public.chat_after_hours_replies (tenant_id, conversation_id, channel, mode, as_of, closed_from, from_sequence, to_sequence, state, kind, reply_text, sent_at)
select pg_temp.id(1), pg_temp.id(402), 'whatsapp', 'on', now(), now(), 0, max(m.message_sequence), 'sent', 'producto', 'Respuesta', now() - interval '390 minutes'
  from public.messages m where m.conversation_id = pg_temp.id(402);
select pg_temp.escribe(2, 97, '¿Y el parche?', interval '100 minutes');
select is(pg_temp.fila('chat_reply'), '¿Y el parche? · 100 min', 'espera desde lo que Claude no alcanzó a contestar');
update public.chat_after_hours_replies set kind = 'persona' where tenant_id = pg_temp.id(1);
select is(pg_temp.fila('chat_reply'), '¿Y el parche? · 400 min', 'le dijo que le contestaría una persona: espera desde entonces');
delete from public.chat_after_hours_replies where tenant_id = pg_temp.id(1);
update public.messages set created_at = now() - interval '2 days', content = '¿Están abiertos ahora?' where conversation_id = pg_temp.id(402) and content like '%aro 29%';
select is(pg_temp.fila('chat_reply'), '¿Y el parche? · 100 min', 'una pregunta vencida no alarga la espera de la otra');
delete from public.messages where conversation_id = pg_temp.id(402) and content = '¿Y el parche?';
select is((select (r.value#>>'{weight,score}') || ' ' || (r.value#>>'{weight,why,0,c}') from jsonb_array_elements(public.agent_today_weights_internal(pg_temp.id(1), pg_temp.id(91), now(),
      public.agent_today_rows_internal(pg_temp.id(1), pg_temp.id(91), now()))->'rows') r where r.value->>'kind' = 'chat_reply'), '0 expired', 'sola, sigue a la vista y no pesa');

-- 3. Pidió un precio y no dejó la bici.
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, workflow_kind, intake_kind, quotation_status, status, status_id, priority, client_request, total_cost, created_by, created_at)
select pg_temp.id(202), pg_temp.id(1), 'PG-T-2', pg_temp.id(102), 'quotation', 'quotation', 'unspecified', 'pending', 'PENDIENTE',
       (select id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and upper(s.code) = 'PENDIENTE' limit 1), 'NORMAL', 'Horquilla', 0, pg_temp.id(91), now() - interval '40 minutes';
set local session_replication_role = origin;
delete from public.messages where conversation_id = pg_temp.id(402);
select is(pg_temp.fila('job_quote'), null, 'recién anotada, se está cotizando');
update public.mechanic_jobs set created_at = now() - interval '30 hours' where id = pg_temp.id(202);
select is((select concat_ws(' ', r.value->>'top', r.value#>>'{weight,why,0,c}', r.value#>>'{weight,score}', round(extract(epoch from now() - (r.value#>>'{weight,why,0,at}')::timestamptz) / 3600))
             from jsonb_array_elements(public.agent_today_weights_internal(pg_temp.id(1), pg_temp.id(91), now(), public.agent_today_rows_internal(pg_temp.id(1), pg_temp.id(91), now()))->'rows') r
            where r.value->>'kind' = 'job_quote'), 'true waits 48 30', 'al otro día está entre las cinco: espera un precio desde que lo pidió, y no dice que su bici esté aquí');

-- 4. Hasta qué hora se puede empezar.
create function pg_temp.hora(p_data jsonb, p_kind text default 'job_workshop', p_now text default '2026-12-16 15:00') returns text language sql as $$
  select concat_ws(' ', r.value->>'c', 'a las ' || to_char((r.value->>'at')::timestamptz at time zone 'America/Santiago', 'HH24:MI'), 'el ' || (r.value->>'on'),
                   'antes de las ' || to_char((r.value->>'by')::timestamptz at time zone 'America/Santiago', 'HH24:MI'))
    from jsonb_array_elements(public.agent_today_points_internal('llave', p_kind, 'workshop', 20, p_data, p_now::timestamp at time zone 'America/Santiago', jsonb_build_object(
      'zone', 'America/Santiago', 'day', '2026-12-16', 'typical', 28000, 'shown', '{}'::jsonb, 'opens', '2026-12-16 13:30+00', 'closes', '2026-12-16 22:00+00'))->'why') r
   where r.value->>'c' in ('late', 'clock') $$;
select is(array[
    pg_temp.hora('{"job": {"stage": "taller", "step": "finish", "total": 6000}, "visit": {"from": "2026-12-16 21:30+00", "to": "2026-12-16 21:30+00"}}'),
    pg_temp.hora('{"job": {"stage": "taller", "step": "start", "total": 45000}, "visit": {"from": "2026-12-16 21:30+00", "to": "2026-12-16 21:30+00"}}'),
    pg_temp.hora('{"job": {"stage": "taller", "step": "start", "total": 210000}, "visit": {"from": "2026-12-16 21:30+00", "to": "2026-12-16 21:30+00"}}'),
    pg_temp.hora('{"job": {"stage": "taller", "step": "start", "total": 210000}, "visit": {"from": "2026-12-16 20:30+00", "to": "2026-12-16 21:30+00"}}')],
  array['clock a las 18:30 antes de las 17:45', 'clock a las 18:30 antes de las 16:30', 'clock a las 18:30 antes de las 15:30', 'late a las 17:30'],
  'viene a las 18:30: la chica se puede empezar a las 17:45 y la grande a las 15:30; si ya no cabe, se dice la hora y nada más');
select is(array[
    pg_temp.hora('{"job": {"stage": "taller", "step": "finish", "total": 6000}, "visit": {"from": "2026-12-16 13:00+00", "to": "2026-12-16 22:00+00"}}', p_now => '2026-12-16 10:35'),
    pg_temp.hora('{"job": {"stage": "recepcion", "total": 6000}, "visit": {"from": "2026-12-16 13:00+00", "to": "2026-12-16 16:00+00"}}', 'job_diagnose', '2026-12-16 10:35'),
    pg_temp.hora('{"job": {"stage": "taller", "step": "finish", "total": 6000}, "visit": {"from": "2026-12-16 13:00+00", "to": "2026-12-16 22:00+00", "purpose": "dropoff"}}', p_now => '2026-12-16 10:35')],
  array['clock antes de las 11:45', 'clock antes de las 11:00', null], 'dijo «paso mañana»: no se le inventa una hora, y no parte atrasada al abrir');
select is(array[
    pg_temp.hora('{"job": {"stage": "taller", "step": "finish", "total": 6000, "deadline": "2026-12-16 03:00+00"}}'),
    pg_temp.hora('{"job": {"stage": "taller", "step": "finish", "total": 6000, "deadline": "2026-12-15 03:00+00"}}'),
    pg_temp.hora('{"job": {"stage": "taller", "step": "finish", "total": 6000, "deadline": "2026-12-17 03:00+00"}}'),
    pg_temp.hora('{"job": {"stage": "taller", "step": "finish", "total": 6000, "deadline": "2026-12-16 20:00+00"}}')],
  array['clock el 2026-12-16 antes de las 18:15', 'late el 2026-12-15', null, 'clock a las 17:00 antes de las 16:15'], 'para hoy es hasta que cierra; para ayer, ya pasó');
select ok((public.agent_today_points_internal('k', 'job_workshop', 'workshop', 20, '{"job": {"stage": "taller", "step": "finish", "total": 6000, "since": "2026-12-16 15:00+00"}, "visit": {"from": "2026-12-16 21:30+00", "to": "2026-12-16 21:30+00"}}',
              '2026-12-16 19:50+00', '{"zone": "America/Santiago", "day": "2026-12-16", "shown": {}}')->>'score')::integer
        > (public.agent_today_points_internal('k', 'job_workshop', 'workshop', 20, '{"job": {"stage": "taller", "step": "finish", "total": 210000, "since": "2026-12-14 15:00+00"}}',
              '2026-12-16 19:50+00', '{"zone": "America/Santiago", "day": "2026-12-16", "shown": {}}')->>'score')::integer, 'una de seis mil que vienen a buscar pesa más que una de doscientos mil sin apuro');
select is(public.agent_today_line_internal('job_workshop', '{"customer": {"name": "Ana Tramo"}, "job": {"step": "finish", "number": "PG-T-1", "total": 6000}, "weight": {"why": [{"c": "clock", "by": "2026-12-16 20:45+00"}]}}',
  '2026-12-16 18:00+00', 'America/Santiago'), 'Terminar la de Ana · PG-T-1 · empezarla antes de las 17:45 · $6.000', 'y el asistente lo dice igual');

-- 5. Lo que tiene otra persona, y lo que lleva días sin que nadie lo toque.
create function pg_temp.lista(p_actor integer, p_rows jsonb, p_now timestamptz default now()) returns text language sql as $$
  select string_agg(split_part(r.value->>'key', ':', 1) || case when (r.value->>'top')::boolean then '*' else '' end
                    || case when r.value#>>'{data,doubt,what}' is not null then '?' || (r.value#>>'{data,doubt,what}') || (r.value#>>'{data,doubt,days}') else '' end, ' ' order by (r.value->>'new')::integer)
    from jsonb_array_elements(public.agent_today_weights_internal(pg_temp.id(1), pg_temp.id(p_actor), p_now, p_rows)->'rows') r $$;
create function pg_temp.cosa(p_key text, p_kind text, p_data jsonb, p_rank numeric default 20) returns jsonb language sql as $$
  select jsonb_build_object('item_key', p_key || ':' || p_kind, 'kind', p_kind, 'grp', 'calm', 'audience', 'shop', 'rank', p_rank, 'data', p_data) $$;
create temp table cosas on commit drop as select jsonb_build_array(
  pg_temp.cosa('presupuesto', 'job_quote', jsonb_build_object('job', jsonb_build_object('since', now() - interval '3 days', 'total', 50000),
    'assignee', jsonb_build_object('employee_id', pg_temp.id(83), 'user_id', pg_temp.id(93), 'name', 'Beto'))),
  pg_temp.cosa('pregunta', 'chat_reply', jsonb_build_object('chat', jsonb_build_object('at', now() - interval '1 hour', 'text', '¿tienen cámaras?')))) as j;
select is(array[pg_temp.lista(91, (select j from cosas)), pg_temp.lista(93, (select j from cosas))], array['presupuesto* pregunta*', 'presupuesto* pregunta*'],
  'la tiene Beto y no ha llegado: sigue siendo de todos');
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values (pg_temp.id(1), pg_temp.id(83), now() - interval '2 hours', null, 'ongoing');
select is(array[pg_temp.lista(91, (select j from cosas)), pg_temp.lista(93, (select j from cosas))], array['pregunta* presupuesto', 'presupuesto* pregunta*'],
  'llegó Beto: a Marta no le ocupa un lugar, a él sí');
select is(pg_temp.lista(91, (select jsonb_build_array(j->0 #- '{data,assignee,user_id}', j->1) from cosas)), 'pregunta* presupuesto', 'también si quien la tiene no usa el programa');
select is(pg_temp.lista(91, (select jsonb_set(j, '{0,data,assignee,always}', 'true') from cosas)), 'presupuesto* pregunta*', 'el responsable de siempre no la saca de la lista de los demás');

create temp table viejas on commit drop as select jsonb_build_array(
  pg_temp.cosa('retiro', 'job_unclaimed', jsonb_build_object('job', jsonb_build_object('since', now() - interval '9 days', 'balance', 14000))),
  pg_temp.cosa('pausa', 'job_paused', jsonb_build_object('job', jsonb_build_object('since', now() - interval '12 days'))),
  pg_temp.cosa('precio', 'chat_reply', jsonb_build_object('chat', jsonb_build_object('at', now() - interval '5 days', 'text', '¿cuánto vale el neumático?'))),
  pg_temp.cosa('saludo', 'chat_reply', jsonb_build_object('chat', jsonb_build_object('at', now() - interval '5 days', 'text', 'era para una bici de niño'))),
  pg_temp.cosa('conteo', 'stock_count', '{}')) as j;
create function pg_temp.dias(p_key text, p_kind text, p_days integer) returns void language sql as $$
  insert into public.agent_today_items (tenant_id, day, item_key, kind, audience, first_seen_at)
  select pg_temp.id(1), public.tenant_business_date(pg_temp.id(1)) - d, p_key || ':' || p_kind, p_kind, 'shop', now() - make_interval(days => d) from generate_series(1, p_days) d
  on conflict do nothing $$;
select pg_temp.dias('retiro', 'job_unclaimed', 9), pg_temp.dias('pausa', 'job_paused', 12), pg_temp.dias('precio', 'chat_reply', 2), pg_temp.dias('saludo', 'chat_reply', 5), pg_temp.dias('conteo', 'stock_count', 15);
select ok(pg_temp.lista(91, (select j from viejas)) not like '%?%', 'dos días a la vista: todavía no se pregunta, y lo de más de una semana no se le pregunta al taller');
select pg_temp.dias('precio', 'chat_reply', 4);
select ok(pg_temp.lista(91, (select j from viejas)) like 'precio*?stale4 %', 'al quinto día sin que nadie le conteste se pregunta, y entra a las cinco');
select ok(pg_temp.lista(92, (select j from viejas)) not like '%precio*%', 'a quien manda todavía no');
create temp table turnos on commit drop as
  select d, (select r.value->>'key' from jsonb_array_elements(public.agent_today_weights_internal(pg_temp.id(1), pg_temp.id(92), now() + make_interval(days => d), (select j from viejas))->'rows') r
              where r.value#>>'{data,doubt,what}' = 'stale') as cual
    from generate_series(0, 1) d;
select is((select string_agg(cual, ' ' order by cual) from turnos), 'pausa:job_paused retiro:job_unclaimed', 'pasada la semana se le pregunta a quien manda, de a una por día');
insert into public.agent_today_marks (tenant_id, item_key, kind, decision, actor, created_at) values (pg_temp.id(1), 'precio:chat_reply', 'chat_reply', 'acted', pg_temp.id(91), now());
select ok(pg_temp.lista(91, (select j from viejas)) not like '%?%', 'alguien la tomó: se deja de preguntar');

-- 6. Se acabó no es lo mismo que urge comprarlo.
select is((select (public.agent_today_points_internal('stock:buy:x:y', 'stock_buy', 'calm', 40, jsonb_build_object('count', 8, 'turn', jsonb_build_object('gone', g)), now(),
             '{"zone": "America/Santiago", "day": "2026-12-16", "shown": {}}')->>'score')::integer from (values (5)) v(g)), 14, 'cinco cosas agotadas no suben la compra');

select * from finish();
rollback;
