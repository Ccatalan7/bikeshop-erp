begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Cuando el presupuesto le parece caro al cliente (20261217200000): Claude recibe el motivo de
-- cada línea, deja el ajuste con lo que esperaría, «Hoy» lo pone con «Ajustar», la hoja abre
-- con eso apagado y todo se cierra solo cuando alguien lo resuelve. Sintético; se deshace.
update public.whatsapp_outbox_runtime set enabled = false;
delete from public.company_settings where key in ('chat_review_mode', 'agent_open_checks_mode', 'agent_today_owner');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e500000-0000-4000-8000-000000000001', 'Caro A', 'caro-a@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('5e500000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'equipo-caro@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = '5e500000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e500000-0000-4000-8000-000000000091', '5e500000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.company_settings (tenant_id, key, value) values ('5e500000-0000-4000-8000-000000000001', 'chat_review_mode', 'act');
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  ('5e500000-0000-4000-8000-000000000021', '5e500000-0000-4000-8000-000000000001', 'caro-telefono', 'Taller', true);
insert into public.website_settings (tenant_id, key, value)
select '5e500000-0000-4000-8000-000000000001', 'business_hours_json',
       jsonb_build_object('periods', jsonb_agg(jsonb_build_object('open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from generate_series(0, 6) d on conflict do nothing;
insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active)
select '5e500000-0000-4000-8000-000000000001', v.code, v.code, v.phase, v.n, false, true
  from (values ('COMENZAR', 'in_progress', 9), ('ESPERANDO_APROBACION', 'in_progress', 12), ('RETIRO_SIN_SERVICIO', 'complete', 14)) v(code, phase, n)
on conflict (tenant_id, code) do nothing;

create function pg_temp.id(p_kind integer, p_n integer) returns uuid language sql immutable as $$
  select format('5e500000-0000-4000-8%s-%s', lpad(p_kind::text, 3, '0'), lpad(p_n::text, 12, '0'))::uuid
$$;
create function pg_temp.a() returns uuid language sql immutable as $$ select '5e500000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.status(p_code text) returns uuid language sql as $$
  select s.id from public.job_statuses s where s.tenant_id = pg_temp.a() and upper(s.code) = p_code limit 1 $$;

-- Seis personas con su presupuesto enviado; a la quinta ya se lo aprobaron y la sexta retiró.
create temporary table casos (n integer primary key, code text, quote text, total numeric) on commit drop;
insert into casos values (1, 'ESPERANDO_APROBACION', 'pending', 60000), (2, 'ESPERANDO_APROBACION', 'pending', 60000), (3, 'ESPERANDO_APROBACION', 'pending', 60000),
  (4, 'ESPERANDO_APROBACION', 'pending', 60000), (5, 'COMENZAR', 'approved', 60000), (6, 'RETIRO_SIN_SERVICIO', 'pending', 60000);
insert into public.customers (id, tenant_id, name, phone, is_active)
select pg_temp.id(1, n), pg_temp.a(), 'Persona' || n || ' Apellido', '+56 9 3000 000' || n, true from casos;
insert into public.bikes (id, tenant_id, customer_id, brand, model) select pg_temp.id(6, n), pg_temp.a(), pg_temp.id(1, n), 'Marca', 'Modelo' || n from casos;
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, workflow_kind, intake_kind, quotation_status, quotation_valid_until, status, status_id,
  client_request, total_cost, created_at, updated_at, status_updated_at)
select pg_temp.id(2, n), pg_temp.a(), 'PG-C-' || n, pg_temp.id(1, n), pg_temp.id(6, n), 'quotation', 'quotation', 'bike', quote, now() + interval '10 days', code, pg_temp.status(code),
       'Revisión', total, now() - interval '2 days', now() - interval '5 hours', now() - interval '5 hours' from casos;
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, order_index, diagnosis_sheet_data)
select pg_temp.id(8, n), pg_temp.a(), pg_temp.id(2, n), pg_temp.id(6, n), 0,
       '{"chain": {"overall_status": "replace_soon", "wear_level": "worn"}, "front_brake": {"overall_status": "needs_service", "pad_condition": "worn"}}' from casos;
insert into public.mechanic_job_items (id, tenant_id, job_id, job_bike_id, product_name, item_type, quantity, unit_price, total_price, location_key, created_at, updated_at)
select pg_temp.id(7, n * 10 + v.k), pg_temp.a(), pg_temp.id(2, n), pg_temp.id(8, n), v.name, v.kind, v.q, v.price, v.q * v.price, 'none', now() - interval '5 hours' + make_interval(secs => v.k), now() - interval '5 hours'
  from casos cross join (values (1, 'Mantención de freno', 'service', 1, 10000), (2, 'CADENA 8V TRATADA', 'product', 1, 15000), (3, 'Mantención de motor', 'service', 1, 15000),
                                (4, 'Centrado de rueda', 'service', 2, 10000)) v(k, name, kind, q, price);
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type, last_message_at)
select pg_temp.id(3, n), pg_temp.a(), 'support', 'whatsapp', 'Chat ' || n, 'active', '5e500000-0000-4000-8000-000000000091', 'customer', now() from casos;
insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id, customer_id, external_wa_id, external_phone_number, contact_name, last_inbound_at)
select pg_temp.a(), pg_temp.id(3, n), '5e500000-0000-4000-8000-000000000021', pg_temp.id(1, n), '5693000000' || n, '5693000000' || n, 'Chat ' || n, now() - interval '20 minutes' from casos;
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, metadata, created_at)
select pg_temp.id(5, v.n * 10 + v.k), pg_temp.id(3, v.n), null, pg_temp.a(), v.texto, 'text', 'inbound', '{}', now() - v.hace
  from (values (1, 1, '¿se puede prescindir de algo? es mucho', interval '40 minutes'), (1, 2, 'la cadena puede esperar', interval '30 minutes'),
               (2, 1, 'dale, pero sin la cadena', interval '30 minutes'), (3, 1, 'lo encuentro caro', interval '40 minutes'), (3, 2, 'no lo voy a hacer, la retiro', interval '10 minutes'),
               (4, 1, 'muy caro', interval '30 minutes'), (5, 1, 'mejor sin la cadena', interval '30 minutes'), (6, 1, 'muy caro', interval '30 minutes')) v(n, k, texto, hace);
insert into public.mechanic_job_quote_versions (tenant_id, job_id, version, total, document, content_hash, first_sent_at, last_sent_at, sends, source)
select pg_temp.a(), pg_temp.id(2, n), 1, 60000, '{}', 'h' || n, now() - interval '3 hours', now() - interval '3 hours', 1, 'envio' from casos;
delete from public.mechanic_job_status_transitions where tenant_id = pg_temp.a();
set local session_replication_role = origin;

-- Qué recibe Claude
create temporary table ficha on commit drop as
  select j.job_number, public.chat_review_job_card_internal(j) as c from public.mechanic_jobs j where j.tenant_id = pg_temp.a();
select is((select c #>> '{presupuesto,por_decidir}' from ficha where job_number = 'PG-C-1'), 'true', 'el presupuesto por decidir se dice');
select is((select string_agg(concat_ws('/', split_part(l->>'nombre', ' ', 1) || ' ' || split_part(l->>'nombre', ' ', 3), l->>'motivo', l->>'seguridad'), ', ' order by l->>'agregada')
             from ficha, jsonb_array_elements(c->'lineas') l where job_number = 'PG-C-1'
              and l->>'nombre' ~ 'freno|CADENA'), (select string_agg(concat_ws('/', split_part(i.product_name, ' ', 1) || ' ' || split_part(i.product_name, ' ', 3), l.reason, case when l.safety then 'true' end), ', ' order by l.ord)
             from public.job_quote_lines_internal(pg_temp.a(), pg_temp.id(2, 1)) l join public.mechanic_job_items i on i.id = l.item_id where i.product_name ~ 'freno|CADENA'), 'cada línea trae lo que anotó el diagnóstico');
select is((select count(*)::integer from ficha, jsonb_array_elements(c->'lineas') l where job_number in ('PG-C-5', 'PG-C-6') and (l ? 'motivo' or l ? 'seguridad')), 0, 'el aprobado y el retirado, no');
select is((select count(*)::integer from ficha where job_number in ('PG-C-5', 'PG-C-6') and c->'presupuesto' ? 'por_decidir'), 0, 'ni están por decidir');
select ok((select public.job_quote_open_internal(j) from public.mechanic_jobs j where j.id = pg_temp.id(2, 1)) and not (select public.job_quote_open_internal(null::public.mechanic_jobs)), 'sin trabajo no hay qué ajustar');

-- La línea que nombra
select is((select line.id from public.chat_review_named_line_internal(pg_temp.a(), pg_temp.id(2, 1), 'Mantención de motor') line), pg_temp.id(7, 13), 'la que se llama igual gana a la que se parece');
select is((select line.id from public.chat_review_named_line_internal(pg_temp.a(), pg_temp.id(2, 1), 'cadena') line), pg_temp.id(7, 12), 'y la que se parece sirve si no hay otra');

-- Lo que deja
create function pg_temp.read(p_n integer, p_actions jsonb) returns jsonb language plpgsql as $$
declare v_review uuid; v_out jsonb;
begin
  insert into public.chat_reviews (tenant_id, conversation_id, mode, state, from_sequence, to_sequence, started_at, lease_until)
  select pg_temp.a(), pg_temp.id(3, p_n), 'act', 'running', 0, max(m.message_sequence), clock_timestamp(), clock_timestamp() + interval '5 minutes'
    from public.messages m where m.conversation_id = pg_temp.id(3, p_n) returning id into v_review;
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  v_out := public.finish_chat_review(v_review, jsonb_build_object('resumen', 'x', 'acciones', p_actions), '{}', 'claude-opus-5-5', 0.01, null);
  perform set_config('request.jwt.claims', '{}', true);
  return v_out;
end $$;
create function pg_temp.act(p_n integer, p_k integer, p_kind text, p_step text, p_title text, p_lines text[]) returns jsonb language sql as $$
  select jsonb_build_object('tipo', 'tarea', 'trabajo', 'PG-C-' || p_n, 'mensajes_evidencia', jsonb_build_array(pg_temp.id(5, p_n * 10 + p_k)), 'cita', (select m.content from public.messages m where m.id = pg_temp.id(5, p_n * 10 + p_k)),
    'seguridad', 'media', 'motivo', 'm', 'en_el_erp', 'e', 'plazo', '', 'plazo_acordado', '', 'tarea_tipo', p_kind, 'paso', p_step, 'tarea_titulo', p_title, 'tarea_detalle', 'Queda el freno.', 'tarea_vence', '', 'monto', 0,
    'lineas', coalesce((select jsonb_agg(jsonb_build_object('nombre', name, 'sku', '', 'cantidad', 1, 'precio', 15000)) from unnest(p_lines) name), '[]'))
$$;
select is(pg_temp.read(1, jsonb_build_array(pg_temp.act(1, 1, 'ajustar', 'no_aplica', 'Bajar el presupuesto de Persona1', array['Mantención de motor', 'Algo que no está'])))->>'saved', '1', 'lo guarda');
select is((select concat_ws(' ', a.state, a.payload->>'tarea_tipo', a.payload->>'paso', jsonb_array_length(a.payload->'dejar'), a.payload #>> '{dejar,0,linea}', a.payload->>'acepta', a.payload->>'lineas')
             from public.chat_review_actions a where a.job_id = pg_temp.id(2, 1)), 'proposed ajustar adjust_quote 1 ' || pg_temp.id(7, 13), 'como un paso del trabajo, con la línea que reconoció; nunca como un adicional, y aun en «actúa solo» espera a una persona');
select is((select count(*)::integer from public.smart_tasks where tenant_id = pg_temp.a()), 0, 'sin crear una tarea aparte');
select is(pg_temp.read(1, jsonb_build_array(pg_temp.act(1, 2, 'ajustar', 'no_aplica', 'Dejar el presupuesto de Persona1 sin la cadena', array['CADENA 8V TRATADA', 'Centrado de rueda'])))->>'saved', '1', 'nombró la cadena');
select results_eq($$ select a.payload->>'tarea_titulo', a.state, a.result->>'skip_reason' from public.chat_review_actions a where a.job_id = pg_temp.id(2, 1) order by a.created_at $$,
  $$ values ('Bajar el presupuesto de Persona1', 'skipped', 'superseded'), ('Dejar el presupuesto de Persona1 sin la cadena', 'proposed', null) $$, 'lo nuevo reemplaza a lo anterior');
select is(pg_temp.read(2, jsonb_build_array(pg_temp.act(2, 1, 'ajustar', 'aprueba_el_resto', 'Dejar el presupuesto de Persona2 sin la cadena', array['Cadena'])))->>'saved', '1', 'dijo que sí a lo demás');
select is(pg_temp.read(3, jsonb_build_array(pg_temp.act(3, 1, 'ajustar', 'no_aplica', 'Bajar el presupuesto de Persona3', array['Mantención de motor'])))->>'saved', '1', 'al tercero le pareció caro');
select is(pg_temp.read(5, jsonb_build_array(pg_temp.act(5, 1, 'ajustar', 'no_aplica', 'Dejar el presupuesto de Persona5 sin la cadena', array['Cadena'])))->>'saved', '1', 'el ya aprobado');
select is((select concat_ws(' ', a.state, a.payload->>'tarea_tipo', a.payload->>'paso', a.payload->>'dejar', a.payload->>'lineas') from public.chat_review_actions a where a.job_id = pg_temp.id(2, 5)), 'proposed otra',
  'queda como una tarea cualquiera, sin ofrecer sumar esa línea');
select is(public.chat_review_leaves_internal(pg_temp.a(), pg_temp.id(2, 1), (select a.payload from public.chat_review_actions a where a.job_id = pg_temp.id(2, 1) and a.state = 'proposed')) - 'leaves', '{"total_after": 25000}', 'en cuánto quedaría');

-- «Hoy»
create function pg_temp.hoy() returns table (n integer, key text, kind text, grp text, data jsonb) language sql as $$
  select right(w.data #>> '{job,number}', 1)::integer, w.item_key, w.kind, w.grp, w.data from public.agent_today_work_internal(pg_temp.a(), '5e500000-0000-4000-8000-000000000091', clock_timestamp()) w where w.data ? 'job' $$;
select results_eq($$ select n, kind, grp, data #>> '{said,step}', data #>> '{ask,total_after}', (select string_agg(l->>'name', ', ') from jsonb_array_elements(data #> '{ask,leaves}') l), data #>> '{ask,agreed}' from pg_temp.hoy() where n in (1, 2) order by n $$,
  $$ values (1, 'job_reply', 'first', 'adjust_quote', '25000', 'Cadena 8v tratada, Centrado de rueda', null), (2, 'job_reply', 'first', 'adjust_quote', '45000', 'Cadena 8v tratada', 'true') $$, 'va con lo urgente, una vez por trabajo, con lo que quedaría');
select is((select count(*)::integer from pg_temp.hoy() where n = 1), 1, 'una sola fila');
select is((select key from pg_temp.hoy() where n = 1), 'ask:' || (select a.id from public.chat_review_actions a where a.job_id = pg_temp.id(2, 1) and a.state = 'proposed'), '«No corresponde» cierra la propuesta');
select is((select public.agent_today_line_internal(kind, data, clock_timestamp(), 'America/Santiago') from pg_temp.hoy() where n = 2) ~ '^Ajustar el presupuesto de Persona2 · Marca Modelo2 · PG-C-2 .*quedaría en \$45\.000 sin cadena', true, 'el asistente lo dice igual');
select is(pg_temp.read(3, jsonb_build_array(pg_temp.act(3, 2, 'estado', 'no_acepto', 'Marcar que Persona3 no aceptó', '{}')))->>'saved', '1', 'y después no lo hace');
select is((select string_agg(data #>> '{said,step}', ',') from pg_temp.hoy() where n = 3), 'decline', 'manda lo último que dijo');

-- La hoja
select set_config('request.jwt.claims', '{"sub":"5e500000-0000-4000-8000-000000000091","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e500000-0000-4000-8000-000000000091', true);
create temporary table hoja on commit drop as select n, public.job_quote_adjust_v1(pg_temp.id(2, n)) as h from generate_series(1, 4) n;
select is((select string_agg(l->>'id', ',' order by l->>'id') from hoja, jsonb_array_elements(h #> '{proposal,leaves}') l where n = 1), pg_temp.id(7, 12) || ',' || pg_temp.id(7, 14), 'la hoja trae qué dejar');
select is((select h #>> '{proposal,message,total}' from hoja where n = 1), '25000', 'con su mensaje ya escrito');
select is((select h #>> '{proposal,message,text}' from hoja where n = 1), public.job_quote_text_internal((select j from public.mechanic_jobs j where j.id = pg_temp.id(2, 1)), 'Persona1',
  jsonb_build_array(jsonb_build_object('id', pg_temp.id(7, 12)), jsonb_build_object('id', pg_temp.id(7, 14))))->>'text', 'el mismo que escribiría al tocarla');
select is((select h #>> '{proposal,message,seen}' from hoja where n = 1), (select h->>'seen' from hoja where n = 1), 'y sobre las mismas líneas');
select is((select h #>> '{proposal,agreed}' from hoja where n = 2), 'true', 'quien ya dijo que sí a lo demás viene dicho');
select ok((select h->>'proposal' is null and h->>'ok' = 'true' from hoja where n = 4), 'sin lectura, la hoja abre como siempre');

-- Se cierra por el camino que sea
select is(public.adjust_job_quote_v1(pg_temp.id(2, 1), jsonb_build_array(jsonb_build_object('id', pg_temp.id(7, 12))), (select h->>'seen' from hoja where n = 1), 'save', null, null, 'llave-1')->>'ok', 'true', 'se ajusta, aunque con otra línea');
select is((select a.state || ' ' || (a.result->>'skip_reason') from public.chat_review_actions a where a.job_id = pg_temp.id(2, 1) order by a.created_at desc limit 1), 'skipped quote_adjusted', 'y la propuesta se cierra ahí mismo');
select is(public.job_quote_adjust_v1(pg_temp.id(2, 1))->>'proposal', null, 'ya no vuelve a proponer');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
create function pg_temp.done(p_n integer) returns text language sql as $$
  select public.chat_review_task_done_reason_internal(a) from public.chat_review_actions a where a.job_id = pg_temp.id(2, p_n) and a.payload->>'paso' = 'adjust_quote' order by a.created_at desc limit 1 $$;
select is(pg_temp.done(2), null, 'el segundo sigue');
set local session_replication_role = replica;
update public.mechanic_jobs set status_updated_at = clock_timestamp() where id = pg_temp.id(2, 2);
insert into public.mechanic_job_status_transitions (tenant_id, job_id, from_status, to_status, occurred_at) values (pg_temp.a(), pg_temp.id(2, 2), 'DIAGNOSTICO', 'ESPERANDO_APROBACION', clock_timestamp());
set local session_replication_role = origin;
select is(pg_temp.done(2), null, 'mover el trabajo no es ajustarlo');
select is((select data #>> '{said,step}' from pg_temp.hoy() where n = 2), 'adjust_quote', 'y sigue en «Hoy»');
savepoint antes;
set local session_replication_role = replica;
delete from public.mechanic_job_items where id = pg_temp.id(7, 22);
set local session_replication_role = origin;
select is(pg_temp.done(2), 'quote_adjusted', 'alguien ya sacó la cadena en la ficha');
rollback to savepoint antes;
set local session_replication_role = replica;
update public.mechanic_job_quote_versions set last_sent_at = clock_timestamp() where job_id = pg_temp.id(2, 2);
set local session_replication_role = origin;
select is(pg_temp.done(2), 'quote_sent', 'o se lo mandaron de nuevo');
rollback to savepoint antes;
set local session_replication_role = replica;
update public.mechanic_jobs set quotation_status = 'approved' where id = pg_temp.id(2, 2);
set local session_replication_role = origin;
select is(pg_temp.done(2), 'quote_closed', 'o ya se decidió');
rollback to savepoint antes;

select is((select string_agg(p.proname || ':' || r, ', ') from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
            where p.pronamespace = 'public'::regnamespace and p.proname in ('job_quote_open_internal', 'chat_review_adjust_done_internal', 'chat_review_leaves_internal')
              and has_function_privilege(r, p.oid, 'execute')), null, 'las piezas de adentro no se llaman desde afuera');

select * from finish();
rollback;
