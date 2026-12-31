begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- La tabla sigue al chat, y ningún trabajo se cae de «Hoy» (20261217040000). Todo
-- es sintético y se deshace.
update public.whatsapp_outbox_runtime set enabled = false;
delete from public.company_settings where key in ('chat_review_mode', 'agent_open_checks_mode', 'agent_today_owner');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e420000-0000-4000-8000-000000000001', 'Tabla A', 'tabla-a@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('5e420000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'equipo-tabla@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = '5e420000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e420000-0000-4000-8000-000000000091', '5e420000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.company_settings (tenant_id, key, value) values ('5e420000-0000-4000-8000-000000000001', 'chat_review_mode', 'act');
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  ('5e420000-0000-4000-8000-000000000021', '5e420000-0000-4000-8000-000000000001', 'tabla-telefono', 'Taller', true);
insert into public.website_settings (tenant_id, key, value)
select '5e420000-0000-4000-8000-000000000001', 'business_hours_json',
       jsonb_build_object('periods', jsonb_agg(jsonb_build_object('open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from generate_series(0, 6) d on conflict do nothing;
insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active)
select '5e420000-0000-4000-8000-000000000001', v.code, v.code, v.phase, v.n, false, true
  from (values ('COMENZAR', 'in_progress', 9), ('EN_PAUSA', 'in_progress', 11), ('ESPERANDO_APROBACION', 'in_progress', 12),
               ('ESPERANDO_REPUESTOS', 'in_progress', 13), ('RETIRO_SIN_SERVICIO', 'complete', 14)) v(code, phase, n)
on conflict (tenant_id, code) do nothing;

create function pg_temp.id(p_kind integer, p_n integer) returns uuid language sql immutable as $$
  select format('5e420000-0000-4000-8%s-%s', lpad(p_kind::text, 3, '0'), lpad(p_n::text, 12, '0'))::uuid
$$;
create function pg_temp.a() returns uuid language sql immutable as $$ select '5e420000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.status(p_code text) returns uuid language sql as $$
  select s.id from public.job_statuses s where s.tenant_id = pg_temp.a() and upper(s.code) = p_code limit 1 $$;

-- Cada persona con su bicicleta y su trabajo, en un punto distinto de la tabla.
create temporary table casos (n integer primary key, code text, kind text, total numeric) on commit drop;
insert into casos values (1, 'PENDIENTE', 'service', 12500), (2, 'ESPERANDO_APROBACION', 'quotation', 110000), (3, 'EN_CURSO', 'service', 0),
  (4, 'EN_CURSO', 'service', 20000), (5, 'FINALIZADO', 'service', 12000), (6, 'EN_PAUSA', 'service', 9000), (7, 'EN_CURSO', 'service', 8000),
  (8, 'ENTREGADO', 'service', 5000), (9, 'ESPERANDO_APROBACION', 'quotation', 50000);
insert into public.customers (id, tenant_id, name, phone, is_active)
select pg_temp.id(1, n), pg_temp.a(), 'Persona' || n || ' Apellido', '+56 9 2000 000' || n, true from casos;
insert into public.bikes (id, tenant_id, customer_id, brand, model) select pg_temp.id(6, n), pg_temp.a(), pg_temp.id(1, n), 'Marca', 'Modelo ' || n from casos;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status, quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
select pg_temp.id(2, n), pg_temp.a(), 'PG-T-' || n, pg_temp.id(1, n), pg_temp.id(6, n), kind, case when kind = 'quotation' then 'pending' end,
       case when kind = 'quotation' then now() + interval '10 days' end, code, pg_temp.status(code), 'NORMAL', 'Mantención', total, '5e420000-0000-4000-8000-000000000091'
  from casos;
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity, unit_price, total_price, location_key)
select pg_temp.id(7, n), pg_temp.a(), pg_temp.id(2, n), 'CENTRADO RUEDA', 'service', 1, 3000, 3000, 'none' from casos where n in (1, 4);
set local session_replication_role = replica;
update public.mechanic_jobs set status_updated_at = now() - interval '5 hours', created_at = now() - interval '2 days', updated_at = now() - interval '5 hours' where tenant_id = pg_temp.a();
update public.mechanic_job_items set created_at = now() - interval '5 hours', updated_at = now() - interval '5 hours' where tenant_id = pg_temp.a();
delete from public.mechanic_job_status_transitions where tenant_id = pg_temp.a();
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type, last_message_at)
select pg_temp.id(3, n), pg_temp.a(), 'support', 'whatsapp', 'Chat ' || n, 'active', '5e420000-0000-4000-8000-000000000091', 'customer', now() from casos;
insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id, customer_id, external_wa_id, external_phone_number, contact_name, last_inbound_at)
select pg_temp.a(), pg_temp.id(3, n), '5e420000-0000-4000-8000-000000000021', pg_temp.id(1, n), '5692000' || n, '5692000' || n, 'Chat ' || n, now() from casos;
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, metadata, created_at)
select pg_temp.id(5, v.n * 10 + v.k), pg_temp.id(3, v.n), case when v.dir = 'outbound' then '5e420000-0000-4000-8000-000000000091'::uuid end, pg_temp.a(), v.texto, 'text', v.dir, '{"source": "flutter_erp"}', now() - v.hace
  from (values
    (1, 1, 'outbound', 'terminé, el centrado sube a $8.000', interval '3 hours'), (1, 2, 'inbound', 'Ok', interval '175 minutes'),
    (2, 1, 'inbound', 'no lo voy a hacer, hoy paso a buscarla', interval '3 hours'), (2, 2, 'outbound', 'lo esperamos', interval '170 minutes'),
    (3, 1, 'outbound', 'me falta una llave, le aviso', interval '3 hours'), (3, 2, 'inbound', 'dale, espero sus novedades', interval '2 hours'),
    (4, 1, 'outbound', 'ya está lista', interval '3 hours'), (4, 2, 'inbound', 'gracias', interval '170 minutes'),
    (5, 1, 'inbound', '¿cuánto sale el caliper?', interval '3 hours'), (6, 1, 'inbound', 'paso hoy en la tarde', interval '3 hours'),
    (7, 1, 'inbound', 'quedó sonando, es la segunda vez que reclamo', interval '3 hours'), (8, 1, 'inbound', 'gracias', interval '3 hours'),
    (9, 1, 'inbound', 'sí, háganlo', interval '3 hours')) v(n, k, dir, texto, hace) order by v.n, v.k;
set local session_replication_role = origin;

-- ---------------------------------------------------------------------------
-- 1. Qué falta en la tabla
-- ---------------------------------------------------------------------------

select is((select string_agg(step || ':' || (select string_agg(c.n::text, '' order by c.n) from casos c join public.mechanic_jobs j on j.id = pg_temp.id(2, c.n)
                                              where public.chat_review_step_pending_internal(j, step)), ' ' order by step)
             from unnest(array['finish', 'decline', 'deliver', 'start', 'missing_part', 'pause', 'approve', 'otro']) step),
  'approve:29 decline:12345679 deliver:12345679 finish:1234679 missing_part:1234679 pause:123479 start:1269',
  'cada paso falta sólo donde la tabla no lo muestra');

-- ---------------------------------------------------------------------------
-- 2. Lo que trae la lectura
-- ---------------------------------------------------------------------------

create function pg_temp.read_chat(p_n integer, p_actions jsonb, p_mode text default 'shadow') returns jsonb language plpgsql as $$
declare v_id uuid := gen_random_uuid(); v_out jsonb;
begin
  insert into public.chat_reviews (id, tenant_id, conversation_id, mode, state, from_sequence, to_sequence, dispatched_at, started_at, lease_until)
  values (v_id, pg_temp.a(), pg_temp.id(3, p_n), p_mode, 'running', 0,
          (select max(m.message_sequence) from public.messages m where m.conversation_id = pg_temp.id(3, p_n)), now() - interval '1 hour', now() - interval '1 hour', now() + interval '5 minutes');
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  v_out := public.finish_chat_review(v_id, jsonb_build_object('resumen', 'x', 'acciones', p_actions), '{}', 'claude-opus-5-5', 0.05, null);
  perform set_config('request.jwt.claims', '{}', true);
  return v_out;
end $$;
create function pg_temp.act(p_job integer, p_message integer, p_kind text, p_step text, p_title text, p_lines jsonb default '[]', p_also integer[] default '{}') returns jsonb language sql as $$
  select jsonb_build_object('tipo', case when p_kind = 'aprobacion' then 'aprobacion_presupuesto' else 'tarea' end, 'trabajo', 'PG-T-' || p_job,
    'mensajes_evidencia', jsonb_build_array(pg_temp.id(5, p_message)) || coalesce((select jsonb_agg(pg_temp.id(5, also)) from unnest(p_also) also), '[]'), 'cita', (select m.content from public.messages m where m.id = pg_temp.id(5, p_message)),
    'seguridad', 'alta', 'motivo', 'm', 'en_el_erp', 'e', 'plazo', '', 'plazo_acordado', '', 'tarea_tipo', p_kind, 'paso', p_step,
    'tarea_titulo', p_title, 'tarea_detalle', '', 'tarea_vence', '', 'monto', 0, 'lineas', p_lines) $$;
create function pg_temp.actions(p_n integer) returns table (title text, type text, step text, state text, lines integer, changes integer) language sql as $$
  select a.payload->>'tarea_titulo', a.payload->>'tarea_tipo', a.payload->>'paso', a.state, jsonb_array_length(coalesce(a.payload->'lineas', '[]')), jsonb_array_length(coalesce(a.payload->'cambios', '[]'))
    from public.chat_review_actions a where a.conversation_id = pg_temp.id(3, p_n) order by a.payload->>'tarea_titulo' $$;

select is(pg_temp.read_chat(1, jsonb_build_array(
    pg_temp.act(1, 11, 'cambio', 'no_aplica', 'Subir a $8.000 el centrado', '[{"nombre": "CENTRADO RUEDA", "sku": "", "cantidad": 1, "precio": 8000}]'),
    pg_temp.act(1, 11, 'estado', 'terminar', 'Marcar terminada la rueda', '[]', array[12])), 'act')->>'saved', '2', 'un mismo mensaje dice dos cosas y se guardan las dos');
select results_eq($$ select * from pg_temp.actions(1) $$,
  $$ values ('Marcar terminada la rueda', 'estado', 'finish', 'proposed', 0, 0), ('Subir a $8.000 el centrado', 'cambio', null, 'proposed', 0, 1) $$,
  'aunque el taller deje que Claude actúe solo, mover la tabla y cambiar un precio esperan a una persona; y un precio nuevo nunca es otra línea');
select is((select string_agg(public.chat_review_action_json_internal(a)#>>'{evidence,from}', ' ') from public.chat_review_actions a where a.payload->>'paso' = 'finish'),
  'taller', 'la cita la firma quien la escribió, no quien contestó «ok» después');
select is(pg_temp.read_chat(1, jsonb_build_array(pg_temp.act(1, 11, 'estado', 'terminar', 'Marcar terminada la rueda')))->>'saved', '0', 'lo mismo del mismo mensaje no se repite');
select is(pg_temp.read_chat(8, jsonb_build_array(pg_temp.act(8, 81, 'estado', 'terminar', 'Marcar terminada')))->>'already_done', '1', 'si la tabla ya lo muestra, se descarta sola');
select pg_temp.read_chat(3, jsonb_build_array(pg_temp.act(3, 31, 'estado', 'cualquiera', 'Avisar cuando llegue la llave')));
select results_eq($$ select type, step from pg_temp.actions(3) $$, $$ values ('otra', null::text) $$, 'un paso que no existe queda como una tarea');
select is((select payload#>>'{cambios,0,linea}' || ':' || (payload#>>'{cambios,0,antes}') from public.chat_review_actions where payload->>'tarea_tipo' = 'cambio'),
  pg_temp.id(7, 1)::text || ':3000', 'el cambio sabe qué línea es y cuánto costaba');
select is(pg_temp.read_chat(4, jsonb_build_array(
    pg_temp.act(4, 41, 'cambio', 'no_aplica', 'Dejar en $3.000 el centrado', '[{"nombre": "Centrado rueda", "sku": "", "cantidad": 1, "precio": 3000}]')))->>'already_done', '1',
  'la línea ya tiene ese precio, aunque nadie la haya tocado desde entonces: no hay nada que hacer');

-- ---------------------------------------------------------------------------
-- 3. «Hoy»
-- ---------------------------------------------------------------------------

select pg_temp.read_chat(2, jsonb_build_array(pg_temp.act(2, 21, 'estado', 'no_acepto', 'Pasar a retiro sin servicio')));
select pg_temp.read_chat(4, jsonb_build_array(pg_temp.act(4, 41, 'estado', 'terminar', 'Marcar terminada')));
select pg_temp.read_chat(5, jsonb_build_array(pg_temp.act(5, 51, 'adicional', 'no_aplica', 'Agregar el caliper', '[{"nombre": "Caliper", "sku": "", "cantidad": 1, "precio": 9000}]')));
select pg_temp.read_chat(6, '[]');
select pg_temp.read_chat(9, '[]');
-- El reclamo, y el sí escrito que alguien tiene que registrar: propuestos.
insert into public.chat_review_actions (tenant_id, review_id, conversation_id, job_id, kind, confidence, quote, reason, evidence_message_ids, payload, state, created_at)
select pg_temp.a(), (select id from public.chat_reviews where conversation_id = pg_temp.id(3, 9) limit 1), pg_temp.id(3, v.n), pg_temp.id(2, v.n), v.kind, 'media', v.quote, 'm', array[pg_temp.id(5, v.n * 10 + 1)], v.payload::jsonb, 'proposed', now() - interval '50 minutes'
  from (values (7, 'task', 'es la segunda vez que reclamo', '{"tarea_titulo": "Revisar el ruido de la bicicleta", "tarea_tipo": "otra"}'), (9, 'quote_approval', 'sí, háganlo', '{}')) v(n, kind, quote, payload);
insert into public.customer_visits (id, tenant_id, conversation_id, customer_id, job_id, purpose, expected_from, expected_to, said, said_at)
-- De 10 a 19, estirado hasta ahora: pasada su hora una visita deja de mandar
-- (20261217080000) y esta prueba se corre a cualquier hora.
select pg_temp.id(8, n), pg_temp.a(), pg_temp.id(3, n), pg_temp.id(1, n), pg_temp.id(2, n), 'pickup',
       least(now(), date_trunc('day', now() at time zone 'America/Santiago') at time zone 'America/Santiago' + interval '10 hours'),
       greatest(now(), date_trunc('day', now() at time zone 'America/Santiago') at time zone 'America/Santiago' + interval '19 hours'), 'paso hoy', now() - interval '3 hours'
  from unnest(array[1, 2, 6]) n;

create temp view lista as
select l.item->>'item_key' as k, l.item->>'kind' as kind, l.item->>'grp' as grp, l.item#>>'{data,job,number}' as job, l.item#>>'{data,said,step}' as said, l.item->'data' as data
  from jsonb_array_elements(public.agent_today_list_internal(pg_temp.a(), '5e420000-0000-4000-8000-000000000091', clock_timestamp())) l(item)
 where l.item->>'kind' not in ('questions', 'stock_check', 'stock_short', 'stock_buy', 'cash_count');

select results_eq($$ select grp, kind, job, said from lista order by grp, job nulls last, kind $$,
  $$ values ('calm', 'ask', 'PG-T-3', null::text),
            ('first', 'job_lines', 'PG-T-1', 'finish'),
            ('first', 'job_workshop', 'PG-T-4', 'finish'),
            ('first', 'job_lines', 'PG-T-5', null),
            ('first', 'job_reply', 'PG-T-7', null),
            ('first', 'ask', 'PG-T-9', 'approve'),
            ('pickup', 'visit', 'PG-T-2', 'decline'),
            ('pickup', 'visit', 'PG-T-6', null),
            ('workshop', 'job_workshop', 'PG-T-3', null) $$,
  'cada trabajo activo sale, con lo que le toca; quien viene hoy, entre los que vienen; y lo que Claude leyó aparte, en su fila');
select is((select data#>>'{ask,title}' from lista where kind = 'ask' and grp = 'calm'), 'Avisar cuando llegue la llave', 'lo pendiente con ese cliente no se pierde');
select is((select count(*)::integer from lista where kind = 'job_reply' and job = 'PG-T-3'), 0, '«dale, espero sus novedades» no es un mensaje sin responder');
select is((select data#>>'{said,text}' from lista where job = 'PG-T-2'), 'no lo voy a hacer, hoy paso a buscarla', 'con las palabras que lo prueban');
select is((select count(*)::integer - count(distinct job)::integer from lista where data->'job' ? 'stage'), 0, 'y ningún trabajo sale dos veces');
select is((select jsonb_array_length(data#>'{ask,changes}') || ':' || (data#>'{ask}' ? 'lines') from lista where job = 'PG-T-1'), '1:false',
  'un cambio de precio no llega como línea por agregar: una versión vieja la sumaría');

-- Un trabajo, una tarjeta (20261217060000).
select is((select data->'asks' from lista where job = 'PG-T-3' and kind = 'job_workshop'),
  (select jsonb_build_array(jsonb_build_object('key', k, 'title', 'Avisar cuando llegue la llave')) from lista where job = 'PG-T-3' and kind = 'ask'),
  'la fila del trabajo trae lo demás que se leyó de él, con la llave de su propia fila');
select is((select count(*)::integer from lista where data ? 'asks'), 1, 'y ninguna otra trae lo que no es suyo');
insert into public.chat_review_actions (id, tenant_id, review_id, conversation_id, job_id, kind, confidence, quote, reason, evidence_message_ids, payload, state, created_at)
select pg_temp.id(10, 1), pg_temp.a(), (select id from public.chat_reviews where conversation_id = pg_temp.id(3, 3) limit 1), pg_temp.id(3, 3), pg_temp.id(2, 3), 'task', 'media',
       'es la segunda vez que reclamo', 'm', array[pg_temp.id(5, 32)], '{"tarea_titulo": "Revisar el ruido", "tarea_tipo": "otra"}', 'proposed', now() - interval '40 minutes';
select results_eq($$ select kind, grp, data#>>'{ask,title}', data#>>'{asks,0,title}' from lista where job = 'PG-T-3' and data->'job' ? 'stage' $$,
  $$ values ('job_reply', 'first', 'Revisar el ruido', 'Avisar cuando llegue la llave') $$, 'un reclamo sube el trabajo entero, con lo demás adentro');
set local session_replication_role = replica;
update public.conversations set status = 'resolved' where id = pg_temp.id(3, 3);
set local session_replication_role = origin;
select results_eq($$ select kind, grp, jsonb_array_length(data->'asks'), data->'asks' @> jsonb_build_array(jsonb_build_object('key', 'ask:' || pg_temp.id(10, 1))) from lista where job = 'PG-T-3' order by grp, kind $$,
  $$ values ('ask', 'calm', null::integer, null::boolean), ('ask', 'first', null, null), ('job_workshop', 'workshop', 1, false) $$,
  'con el chat cerrado va en su fila, arriba: no se esconde en un trabajo que apura menos');
set local session_replication_role = replica;
update public.conversations set status = 'active' where id = pg_temp.id(3, 3);
set local session_replication_role = origin;
delete from public.chat_review_actions where id = pg_temp.id(10, 1);

select results_eq($$ select m->>'text', m->>'from_customer' from lista, jsonb_array_elements(data#>'{ask,messages}') m where job = 'PG-T-5' $$,
  $$ values ('¿cuánto sale el caliper?', 'true') $$, 'lo leído trae el mensaje que lo prueba, con sus palabras');
select is((select string_agg(m->>'text', ' | ') from jsonb_array_elements(public.chat_review_evidence_internal(pg_temp.a(),
            array[pg_temp.id(5, 11), pg_temp.id(5, 12), pg_temp.id(5, 21), pg_temp.id(5, 22)], 'el centrado sube')) m),
  'terminé, el centrado sube a $8.000 | no lo voy a hacer, hoy paso a buscarla | lo esperamos', 'si son más de tres: el citado y los últimos, en el orden en que se escribieron');
select is(public.chat_review_evidence_internal(pg_temp.id(0, 99), array[pg_temp.id(5, 11)], 'el centrado sube'), null, 'nunca los de otro taller');

select results_eq($$ select public.chat_review_lines_delta_internal(p::jsonb)
    from unnest(array['{"lineas": [{"precio": 9000, "cantidad": 2}, {"precio": 500}]}', '{"cambios": [{"precio": 8000, "antes": 3000, "cantidad": 2}]}', '{"cambios": [{"precio": 8000}]}', '{"lineas": []}']) p $$,
  $$ values (18500::numeric), (10000), (null), (null) $$, 'cuánto sube: lo que se agrega, o la diferencia; sin el precio de antes no se inventa');
select is((select data#>'{ask,total_after}' from lista where job = 'PG-T-5'), null, 'si el total no es la suma de sus líneas, no dice en cuánto queda');
set local session_replication_role = replica;
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity, unit_price, total_price, location_key)
values (pg_temp.id(7, 5), pg_temp.a(), pg_temp.id(2, 5), 'FRENOS', 'service', 2, 6000, 12000, 'none');
set local session_replication_role = origin;
select is((select (data#>>'{ask,total_after}')::numeric from lista where job = 'PG-T-5'), 21000::numeric, 'y cuando lo es, sí');

-- Se resuelve el precio: ahora toca marcarla terminada, y viene hoy.
update public.mechanic_job_items set unit_price = 8000, total_price = 8000, updated_at = clock_timestamp() where id = pg_temp.id(7, 1);
select public.chat_review_settle_internal(pg_temp.a());
select is((select a.state || ':' || (a.result->>'skip_reason') from public.chat_review_actions a where a.payload->>'tarea_tipo' = 'cambio' and a.conversation_id = pg_temp.id(3, 1)), 'skipped:already_added', 'el precio cambió por otro lado: su aviso se va solo');
select results_eq($$ select kind, grp, said, data#>>'{said,from_customer}' from lista where job = 'PG-T-1' $$, $$ values ('job_workshop', 'pickup', 'finish', 'false') $$, 'queda marcarla terminada, entre los que vienen hoy, sin pedir otro diagnóstico');

-- Otro precio que el del chat: lo decidió una persona, y no se le vuelve a preguntar.
select pg_temp.read_chat(4, jsonb_build_array(pg_temp.act(4, 42, 'cambio', 'no_aplica', 'Dejar en $6.000 el centrado', '[{"nombre": "Centrado rueda", "sku": "", "cantidad": 1, "precio": 6000}]')));
create function pg_temp.price_4() returns text language sql as $$
  select a.state || ':' || coalesce(a.result->>'skip_reason', '') from public.chat_review_actions a where a.payload->>'tarea_titulo' = 'Dejar en $6.000 el centrado' $$;
select public.chat_review_settle_internal(pg_temp.a());
select is(pg_temp.price_4(), 'proposed:', 'mientras siga en el precio de antes, espera');
update public.mechanic_job_items set unit_price = 5000, total_price = 5000, updated_at = clock_timestamp() where id = pg_temp.id(7, 4);
select public.chat_review_settle_internal(pg_temp.a());
select is(pg_temp.price_4(), 'skipped:changed_since', 'con otro precio, ya está decidido');

-- Alguien la mueve en la tabla: el aviso desaparece al tiro, y después la propuesta.
update public.mechanic_jobs set status = 'EN_CURSO', status_id = pg_temp.status('EN_CURSO') where id = pg_temp.id(2, 1);
select is((select said from lista where job = 'PG-T-1'), null, 'apenas alguien la mueve, el chat deja de mandar');
select public.chat_review_settle_internal(pg_temp.a());
select is((select a.result->>'skip_reason' from public.chat_review_actions a where a.job_id = pg_temp.id(2, 1) and a.payload->>'paso' = 'finish'), 'already_moved', 'y la propuesta se cierra');

-- ---------------------------------------------------------------------------
-- 4. «No corresponde»
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims', '{"sub":"5e420000-0000-4000-8000-000000000091","role":"authenticated"}', true),
       set_config('request.jwt.claim.sub', '5e420000-0000-4000-8000-000000000091', true);
create temp view vista as select i->>'key' as k, i->>'kind' as kind, i#>>'{job,number}' as job from jsonb_array_elements(public.agent_today_v1()->'items') i;
create temp table clave on commit drop as select k from vista where job = 'PG-T-5';
select is((select kind from vista where job = 'PG-T-5'), 'job_lines', 'el adicional tapa el retiro mientras está pendiente');
select lives_ok($$ select public.agent_today_mark_v1((select k from clave), 'job_lines', 'dismissed') $$, 'se dice que no corresponde');
-- Preguntó cuánto sale y nadie le ha contestado: desde 20261231460000 eso va antes que el retiro.
select is((select kind from vista where job = 'PG-T-5'), 'job_reply', 'el trabajo sigue en la lista, con lo que le toca después');
select is((select state || ':' || (dismissed_by is not null) from public.chat_review_actions where job_id = pg_temp.id(2, 5)), 'skipped:true', 'y en la lista de los chats queda descartado por esa persona');
select lives_ok($$ select public.agent_today_mark_v1((select k from clave), 'job_lines', 'back') $$, 'se deshace');
select is((select kind from vista where job = 'PG-T-5'), 'job_lines', 'y vuelve');

-- Una tarea de un trabajo que está en la lista va justo antes que él.
insert into public.smart_tasks (id, tenant_id, title, task_kind, visibility, status, priority, due_date, linked_job_id, created_by) values
  (pg_temp.id(9, 1), pg_temp.a(), 'Agregar los patines antes de enviarlo', 'task', 'team', 'pending', 'normal', now() + interval '2 hours', pg_temp.id(2, 5), '5e420000-0000-4000-8000-000000000091'),
  (pg_temp.id(9, 2), pg_temp.a(), 'Llamar por la llave', 'task', 'team', 'pending', 'normal', now() + interval '2 hours', pg_temp.id(2, 3), '5e420000-0000-4000-8000-000000000091'),
  (pg_temp.id(9, 3), pg_temp.a(), 'Guardar la caja', 'task', 'team', 'pending', 'normal', null, pg_temp.id(2, 4), '5e420000-0000-4000-8000-000000000091');
create temp view orden as select n, i->>'key' as k, i->>'group' as grp, i#>>'{job,number}' as job, i->'tasks' as tasks from jsonb_array_elements(public.agent_today_v1()->'items') with ordinality t(i, n);
create temp table puestos on commit drop as select * from orden;
select is((select string_agg(t.k || ' ' || t.grp || ' ' || coalesce((j.n = t.n + 1)::text, ''), E'\n' order by t.k) from puestos t left join puestos j on j.job = t.job and j.k not like 'task:%' and (j.grp <> 'calm') where t.k like 'task:%'),
  format(E'task:%s first true\ntask:%s first false\ntask:%s first true', pg_temp.id(9, 1), pg_temp.id(9, 2), pg_temp.id(9, 3)),
  'la que apura más que su trabajo se queda arriba; las otras van con él');
select is((select string_agg(job || ':' || (tasks#>>'{0,title}') || ':' || jsonb_array_length(tasks), ' ' order by job) from puestos where tasks is not null),
  'PG-T-4:Guardar la caja:1 PG-T-5:Agregar los patines antes de enviarlo:1', 'y la fila del trabajo las trae');

-- ---------------------------------------------------------------------------
-- 5. Lo que se cerró solo, con su prueba
-- ---------------------------------------------------------------------------

reset role;
insert into public.agent_open_checks (id, tenant_id, subject, mode, state, moved_at) values (pg_temp.id(21, 1), pg_temp.a(), 'customer:' || pg_temp.id(1, 3), 'on', 'done', now());
insert into public.agent_open_verdicts (id, tenant_id, check_id, item_kind, item_id, title, by_claude, verdict, proof, proof_at, applied_at)
select pg_temp.id(22, 1), pg_temp.a(), pg_temp.id(21, 1), 'action', a.id, 'Avisar cuando llegue la llave', true, 'done', 'Se le avisó que llegó', now() - interval '10 minutes', clock_timestamp()
  from public.chat_review_actions a where a.conversation_id = pg_temp.id(3, 3);
update public.chat_review_actions set state = 'skipped' where conversation_id = pg_temp.id(3, 3);
select results_eq($$ select d->>'title', d->>'proof', d->>'reopen_id' from jsonb_array_elements(public.agent_today_v1()->'done') d where d ? 'proof' $$,
  $$ values ('Avisar cuando llegue la llave', 'Se le avisó que llegó', pg_temp.id(22, 1)::text) $$, '«Hecho hoy» dice por qué se cerró y cómo volver a abrirlo');
select is((select count(*)::integer from jsonb_array_elements(public.agent_today_v1()->'done') d where d->>'title' = 'Avisar cuando llegue la llave'), 1, 'una sola vez');
select lives_ok($$ select public.agent_open_reopen_v1(pg_temp.id(22, 1)) $$, 'alguien dice que no estaba hecho');
select is((select count(*)::integer from jsonb_array_elements(public.agent_today_v1()->'done') d where d ? 'proof'), 0, 'sale de lo hecho');
select is((select count(*)::integer from lista where data#>>'{ask,title}' = 'Avisar cuando llegue la llave'), 1, 'y vuelve a la lista');
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);

-- Una tarea que escribió una persona no la cierra Claude: la deja a un toque, con su dato.
insert into public.smart_tasks (id, tenant_id, title, task_kind, visibility, status, priority, created_by) values
  (pg_temp.id(9, 4), pg_temp.a(), 'Comprar cámaras', 'task', 'team', 'pending', 'normal', '5e420000-0000-4000-8000-000000000091'),
  (pg_temp.id(9, 5), pg_temp.a(), 'Ordenar la repisa', 'task', 'team', 'pending', 'normal', '5e420000-0000-4000-8000-000000000091');
set local session_replication_role = replica;
update public.smart_tasks set created_at = now() - interval '90 days' where id in (pg_temp.id(9, 4), pg_temp.id(9, 5));
set local session_replication_role = origin;
insert into public.agent_open_checks (id, tenant_id, subject, mode, state, moved_at) values
  (pg_temp.id(21, 2), pg_temp.a(), 'task:' || pg_temp.id(9, 4), 'on', 'done', now()), (pg_temp.id(21, 3), pg_temp.a(), 'task:' || pg_temp.id(9, 5), 'on', 'done', now());
insert into public.agent_open_verdicts (tenant_id, check_id, item_kind, item_id, title, by_claude, verdict, proof, proof_at) values
  (pg_temp.a(), pg_temp.id(21, 2), 'task', pg_temp.id(9, 4), 'Comprar cámaras', false, 'done', 'Se compraron tres', now() - interval '2 days'),
  (pg_temp.a(), pg_temp.id(21, 3), 'task', pg_temp.id(9, 5), 'Ordenar la repisa', false, 'unseen', null, null);
create temp view tareas as select l.item->>'kind' as kind, l.item->>'grp' as grp, l.item#>>'{data,task,title}' as title, l.item#>>'{data,task,seen,proof}' as proof, l.item#>>'{data,count}' as many, l.item->'data' as data
  from jsonb_array_elements(public.agent_today_list_internal(pg_temp.a(), '5e420000-0000-4000-8000-000000000091', clock_timestamp())) l(item) where l.item->>'kind' in ('task', 'tasks_old');
select results_eq($$ select title, grp, proof from tareas where proof is not null $$, $$ values ('Comprar cámaras', 'calm', 'Se compraron tres') $$, 'la antigua que parece hecha sale sola, con el dato');
select is((select many from tareas where kind = 'tasks_old'), '1', 'y las demás antiguas siguen juntas');
select is((select public.agent_today_line_internal('task', data, now(), 'America/Santiago') from tareas where proof is not null), 'Tarea: Comprar cámaras (parece hecha: Se compraron tres)', 'el asistente también lo dice');
insert into public.agent_open_checks (id, tenant_id, subject, mode, state, moved_at) values (pg_temp.id(21, 4), pg_temp.a(), 'task:' || pg_temp.id(9, 4), 'on', 'done', now());
insert into public.agent_open_verdicts (tenant_id, check_id, item_kind, item_id, title, by_claude, verdict, missing, created_at) values
  (pg_temp.a(), pg_temp.id(21, 4), 'task', pg_temp.id(9, 4), 'Comprar cámaras', false, 'open', 'Eran de otra medida', clock_timestamp() + interval '1 second');
select is((select count(*)::integer from tareas where proof is not null), 0, 'si después se ve que sigue, deja de parecer hecha');

-- ---------------------------------------------------------------------------
-- 6. También se lee lo que escribe el taller
-- ---------------------------------------------------------------------------

insert into public.chat_review_runtime (singleton, enabled, endpoint) values (true, true, 'https://example.supabase.co/functions/v1/chat-review')
on conflict (singleton) do update set enabled = true;
delete from public.chat_reviews where tenant_id = pg_temp.a();
insert into public.chat_reviews (tenant_id, conversation_id, mode, state, from_sequence, to_sequence, finished_at)
select pg_temp.a(), pg_temp.id(3, n), 'shadow', 'done', 0, (select max(m.message_sequence) from public.messages m where m.conversation_id = pg_temp.id(3, n)), now() from unnest(array[4, 6, 8]) n;
select is(public.dispatch_chat_reviews(array[pg_temp.id(3, 4), pg_temp.id(3, 6), pg_temp.id(3, 8)], true), 0, 'sin nada nuevo no se lee');
insert into public.messages (conversation_id, sender_id, tenant_id, content, type, message_direction, metadata, created_at) values
  (pg_temp.id(3, 4), '5e420000-0000-4000-8000-000000000091', pg_temp.a(), 'quedó lista', 'text', 'outbound', '{"source": "flutter_erp"}', now()),
  (pg_temp.id(3, 6), '5e420000-0000-4000-8000-000000000091', pg_temp.a(), 'Hola, tu bici está lista', 'text', 'outbound', '{"source": "workshop_notice"}', now()),
  (pg_temp.id(3, 8), '5e420000-0000-4000-8000-000000000091', pg_temp.a(), 'de nada', 'text', 'outbound', '{"source": "flutter_erp"}', now());
select is(public.dispatch_chat_reviews(array[pg_temp.id(3, 4), pg_temp.id(3, 6), pg_temp.id(3, 8)], true), 1, 'lo que escribió el taller se lee si ese cliente tiene un trabajo; un aviso automático no');
select is((select conversation_id from public.chat_reviews where tenant_id = pg_temp.a() and state = 'dispatched'), pg_temp.id(3, 4), 'y es el que corresponde');

select * from finish();
rollback;
