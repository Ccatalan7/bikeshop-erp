-- Lo que Claude lee en un chat es repetido sólo si es lo mismo y no lo sostiene ningún mensaje nuevo (20261231127000).
--
-- El 29-dic-2026 un cliente aceptó un adicional y la base lo botó por «repetido»: citaba la misma oferta que una
-- pregunta anterior ya contestada. «Hoy» seguía proponiendo terminar la bici sin ese trabajo. En 45 días pasó cinco
-- veces en 258 lecturas, y las cinco eran algo nuevo; aquí están las cinco formas.
-- Necesita la forma de producción: scripts/db/test_production_shape.sh. Datos sintéticos, con rollback.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(37);

-- ── El taller ──────────────────────────────────────────────────────────────
create function pg_temp.id(p_kind text, p_n integer) returns uuid language sql immutable as
  $$ select ('d5127000-0000-4000-8000-0000000' || p_kind || lpad(p_n::text, 4, '0'))::uuid $$;
create function pg_temp.t() returns uuid language sql immutable as $$ select 'd5127000-0000-4000-8000-000000000001'::uuid $$;

insert into public.chat_review_runtime (singleton, endpoint) values (true, 'https://example.invalid/functions/v1/chat-review')
on conflict (singleton) do nothing;
insert into public.tenants (id, shop_name, owner_email, timezone) values
  (pg_temp.t(), 'Un sí nuevo', 'si-nuevo@example.invalid', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values (pg_temp.id('f', 1), 'authenticated', 'authenticated', 'si-nuevo-1@example.invalid', '', now(), '{}', '{}', now(), now());
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id = pg_temp.id('f', 1);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.id('f', 1), pg_temp.t(), 'admin', '{}', true);
insert into public.job_statuses (tenant_id, name, code, phase, stage, sort_order) values
  (pg_temp.t(), 'Esperando Aprobación', 'ESPERANDO_APROBACION', 'in_progress', 'con_cliente', 0),
  (pg_temp.t(), 'COMENZAR', 'COMENZAR', 'in_progress', 'taller', 4)
on conflict (tenant_id, code) do nothing;
create temp table st on commit drop as select upper(code) as code, id from public.job_statuses where tenant_id = pg_temp.t();
insert into public.company_settings (tenant_id, key, value, updated_at)
select pg_temp.t(), key, value, now() - interval '1 day' from (values
  ('chat_review_mode', 'act'), ('chat_review_approved_status', 'COMENZAR'), ('chat_review_waiting_statuses', 'ESPERANDO_APROBACION'),
  ('job_accounting_gates_mode', 'on'), ('job_next_step_mode', 'on'), ('claude_act_approval', 'on')) s(key, value)
on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active)
values (pg_temp.id('8', 1), pg_temp.t(), 'si-nuevo-phone', 'Sintético', true);

create function pg_temp.soy(p_n integer) returns text language sql as $$
  select set_config('request.jwt.claims', case when p_n = 0 then '{}' else jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id('f', p_n))::text end, true) $$;
-- Una clienta con su bici, su chat y su trabajo: $9.000 en dos servicios.
create function pg_temp.caso(p_n integer, p_status text) returns void language plpgsql as $$
begin
  insert into public.customers (id, tenant_id, name, phone, is_active) values (pg_temp.id('c', p_n), pg_temp.t(), 'Camila ' || p_n, null, true);
  insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.id('b', p_n), pg_temp.t(), pg_temp.id('c', p_n), 'Oxford', 'Beast');
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status, quotation_valid_until, status, status_id, priority, created_by, arrival_date, created_at, status_updated_at)
  values (pg_temp.id('a', p_n), pg_temp.t(), 'SI-' || p_n, pg_temp.id('c', p_n), pg_temp.id('b', p_n), 'quotation', 'pending', now() + interval '10 days',
          p_status, (select id from st where code = p_status), 'NORMAL', pg_temp.id('f', 1), now() - interval '2 days', now() - interval '2 days', now() - interval '2 days');
  insert into public.mechanic_job_bikes (tenant_id, job_id, bike_id) values (pg_temp.t(), pg_temp.id('a', p_n), pg_temp.id('b', p_n));
  insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity, unit_price, total_price, location_key, created_at, updated_at) values
    (pg_temp.t(), pg_temp.id('a', p_n), 'Ajuste de maza', 'service', 1, 5000, 5000, 'none', now() - interval '2 days', now() - interval '2 days'),
    (pg_temp.t(), pg_temp.id('a', p_n), 'Cambio de eje', 'service', 1, 4000, 4000, 'none', now() - interval '2 days', now() - interval '2 days');
  insert into public.conversations (id, tenant_id, type, channel, title, context_type, context_id, status, created_by, counterparty_type, last_message_at)
  values (pg_temp.id('e', p_n), pg_temp.t(), 'support', 'whatsapp', 'Camila ' || p_n, 'job', pg_temp.id('a', p_n), 'active', pg_temp.id('f', 1), 'customer', now());
  insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id, customer_id, external_wa_id, external_phone_number, contact_name)
  values (pg_temp.t(), pg_temp.id('e', p_n), pg_temp.id('8', 1), pg_temp.id('c', p_n), '5690001' || lpad(p_n::text, 4, '0'), '5690001' || lpad(p_n::text, 4, '0'), 'Camila ' || p_n);
end $$;
create function pg_temp.dice(p_n integer, p_who text, p_text text, p_minutes integer) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, metadata, created_at)
  values (v_id, pg_temp.id('e', p_n), case when p_who <> 'cliente' then pg_temp.id('f', 1) end, pg_temp.t(), p_text, 'text',
          case when p_who = 'cliente' then 'inbound' else 'outbound' end,
          case p_who when 'taller' then jsonb_build_object('client_message_id', 'temp-' || v_id, 'source', 'flutter_erp')
                     when 'erp' then jsonb_build_object('client_message_id', 'workshop-notice:' || v_id, 'source', 'workshop_notice') else '{}'::jsonb end,
          clock_timestamp() - make_interval(mins => p_minutes));
  return v_id;
end $$;
-- Una acción con los mensajes que cita, del más viejo al que más pesa.
create function pg_temp.accion(p_n integer, p_tipo text, p_cita text, p_prueba text[], p_mas jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('tipo', p_tipo, 'trabajo', 'SI-' || p_n,
           'mensajes_evidencia', (select jsonb_agg(m.id order by e.n) from unnest(p_prueba) with ordinality e(texto, n)
                                    cross join lateral (select id from public.messages where conversation_id = pg_temp.id('e', p_n) and content = e.texto order by message_sequence desc limit 1) m),
           'cita', p_cita, 'seguridad', 'alta', 'motivo', 'Lo dice el chat.', 'en_el_erp', 'La tabla no lo muestra.', 'plazo', '', 'plazo_acordado', '',
           'tarea_tipo', 'no_aplica', 'paso', 'no_aplica', 'tarea_titulo', '', 'tarea_detalle', '', 'tarea_vence', '', 'monto', 0, 'lineas', '[]'::jsonb) || p_mas $$;
create function pg_temp.tarea(p_n integer, p_tipo text, p_titulo text, p_cita text, p_prueba text[], p_mas jsonb default '{}') returns jsonb language sql as $$
  select pg_temp.accion(p_n, 'tarea', p_cita, p_prueba, jsonb_build_object('tarea_tipo', p_tipo, 'tarea_titulo', p_titulo) || p_mas) $$;
create function pg_temp.freno(p_n integer, p_cita text, p_prueba text[], p_mas jsonb default '{}') returns jsonb language sql as $$
  select pg_temp.tarea(p_n, 'adicional', 'Agregar pastillas y disco delantero', p_cita, p_prueba,
    '{"lineas":[{"nombre":"Pastillas de freno","sku":"","cantidad":1,"precio":8000},{"nombre":"Disco de freno","sku":"","cantidad":1,"precio":14000}]}'::jsonb || p_mas) $$;
create function pg_temp.lista(p_n integer, p_cita text, p_prueba text[], p_seguridad text default 'media') returns jsonb language sql as $$
  select pg_temp.tarea(p_n, 'estado', 'Marcar terminada la bici de Camila', p_cita, p_prueba, jsonb_build_object('paso', 'terminar', 'seguridad', p_seguridad)) $$;
-- Claude termina de leer desde donde quedó: lo mismo que hace la función Edge. Dice qué quedó de esta lectura.
create function pg_temp.lee(p_n integer, variadic p_actions jsonb[]) returns text language plpgsql as $$
declare v_review uuid;
begin
  insert into public.chat_reviews (tenant_id, conversation_id, mode, state, from_sequence, to_sequence, dispatched_at, started_at)
  select pg_temp.t(), pg_temp.id('e', p_n), 'act', 'running',
         coalesce((select max(to_sequence) from public.chat_reviews where conversation_id = pg_temp.id('e', p_n)), 0),
         (select max(message_sequence) from public.messages where conversation_id = pg_temp.id('e', p_n)), clock_timestamp(), clock_timestamp()
  returning id into v_review;
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  perform public.finish_chat_review(v_review, jsonb_build_object('resumen', 'x', 'visitas', '[]'::jsonb, 'acciones', to_jsonb(p_actions)), '{}'::jsonb, 'prueba', 0.01);
  perform set_config('request.jwt.claims', '{}', true);
  return (select coalesce(string_agg(coalesce(action.payload->>'paso', action.payload->>'tarea_tipo', action.kind) || ':' || action.state, ' ' order by action.created_at, action.id), 'nada')
            from public.chat_review_actions action where action.review_id = v_review);
end $$;
create function pg_temp.cuenta(p_n integer) returns jsonb language sql as
  $$ select usage from public.chat_reviews where conversation_id = pg_temp.id('e', p_n) order by to_sequence desc, finished_at desc limit 1 $$;
create function pg_temp.manda(p_n integer, p_what text, p_command text) returns text language plpgsql as $$
declare v_item jsonb;
begin
  perform pg_temp.soy(1);
  select public.chat_review_action_command_v1(pg_temp.t(), action.id, p_command)->'item' into v_item from public.chat_review_actions action
   where action.conversation_id = pg_temp.id('e', p_n) and coalesce(action.payload->>'paso', action.payload->>'tarea_tipo', action.kind) = p_what
   order by action.created_at desc limit 1;
  perform pg_temp.soy(0);
  return v_item->>'state';
end $$;
create function pg_temp.estan(p_n integer, p_what text) returns text language sql as $$
  select string_agg(action.state || coalesce(':' || (action.result->>'skip_reason'), ''), ' ' order by action.created_at) from public.chat_review_actions action
   where action.conversation_id = pg_temp.id('e', p_n) and coalesce(action.payload->>'paso', action.payload->>'tarea_tipo', action.kind) = p_what $$;
create function pg_temp.estado(p_n integer) returns text language sql as $$ select status from public.mechanic_jobs where id = pg_temp.id('a', p_n) $$;
create function pg_temp.frena(p_n integer) returns text language sql as $$
  select coalesce(result->>'would', 'nada') from public.chat_review_actions where conversation_id = pg_temp.id('e', p_n) order by created_at desc limit 1 $$;
create function pg_temp.hoy(p_n integer) returns table (kind text, data jsonb) language sql as $$
  select w.kind, w.data from public.agent_today_work_internal(pg_temp.t(), pg_temp.id('f', 1), clock_timestamp()) w where w.data#>>'{job,id}' = pg_temp.id('a', p_n)::text $$;

-- ── 1. El caso: el sí llega después de la pregunta que ya se había contestado ──
select pg_temp.caso(1, 'COMENZAR'),
       pg_temp.dice(1, 'taller', 'está listo el cambio de eje y el ajuste de maza', 60),
       pg_temp.dice(1, 'taller', 'el freno delantero está gastado: las pastillas salen 8 mil y el disco 14 mil', 55),
       pg_temp.dice(1, 'cliente', 'pero eso cuánto sale?', 50);
select is(pg_temp.lee(1, pg_temp.lista(1, 'está listo el cambio de eje y el ajuste de maza', array['está listo el cambio de eje y el ajuste de maza']),
    pg_temp.tarea(1, 'otra', 'Responder a Camila cuánto sale el freno', 'pero eso cuánto sale?',
      array['el freno delantero está gastado: las pastillas salen 8 mil y el disco 14 mil', 'pero eso cuánto sale?'])),
  'finish:proposed otra:proposed', 'la primera lectura deja el paso y la pregunta');
select is(pg_temp.manda(1, 'otra', 'apply') || ' ' || pg_temp.manda(1, 'otra', 'undo'), 'applied undone', 'alguien tomó la pregunta y la deshizo');
select pg_temp.dice(1, 'taller', 'serían 22 mil para recuperar el freno delantero', 20), pg_temp.dice(1, 'cliente', 'ya ok dale', 10);
select is(pg_temp.lee(1, pg_temp.freno(1, 'serían 22 mil para recuperar el freno delantero',
    array['el freno delantero está gastado: las pastillas salen 8 mil y el disco 14 mil', 'serían 22 mil para recuperar el freno delantero', 'ya ok dale'])),
  'adicional:proposed', 'el sí a los $22.000 queda propuesto, aunque cite la misma oferta que la pregunta');
select is((pg_temp.cuenta(1)->>'acciones_guardadas') || ' ' || (pg_temp.cuenta(1)->>'acciones_repetidas') || ' ' || (pg_temp.cuenta(1) ? 'botadas')::text, '1 0 false', 'y no cuenta como repetido');
select is(pg_temp.estan(1, 'finish'), 'skipped:superseded', '«Marcar terminada» queda reemplazada, no borrada: después se acordó algo más');
select is((select kind || ' ' || jsonb_array_length(data#>'{ask,lines}') || ' ' || (data#>>'{ask,total_after}')::numeric::bigint from pg_temp.hoy(1)), 'job_lines 2 31000',
  '«Hoy» ofrece agregar las dos cosas y en cuánto queda');
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity, unit_price, total_price, location_key) values
  (pg_temp.t(), pg_temp.id('a', 1), 'Pastillas de freno', 'service', 1, 8000, 8000, 'none'), (pg_temp.t(), pg_temp.id('a', 1), 'Disco de freno', 'service', 1, 14000, 14000, 'none');
select is(pg_temp.manda(1, 'adicional', 'lines_added'), 'applied', 'el mecánico agrega las líneas');
select is((select kind || ' ' || coalesce(data#>>'{said,step}', 'sin paso') from pg_temp.hoy(1)), 'job_workshop sin paso', 'y «Hoy» no vuelve a pedir que la terminen: falta hacer el freno');

-- ── 2. Lo que alguien deshizo no vuelve por un gracias; por otro sí, vuelve ──
select pg_temp.caso(2, 'COMENZAR'), pg_temp.dice(2, 'taller', 'serían 22 mil por el freno', 60), pg_temp.dice(2, 'cliente', 'ok dale', 55);
select is(pg_temp.lee(2, pg_temp.freno(2, 'serían 22 mil por el freno', array['serían 22 mil por el freno', 'ok dale'])), 'adicional:proposed', 'otro adicional acordado');
select is(pg_temp.manda(2, 'adicional', 'dismiss'), 'skipped', 'una persona lo saca');
select pg_temp.dice(2, 'cliente', 'Muchas gracias por todo', 40);
select is(pg_temp.lee(2, pg_temp.freno(2, 'serían 22 mil por el freno', array['serían 22 mil por el freno', 'ok dale', 'Muchas gracias por todo'])), 'nada', 'un gracias no lo trae de vuelta');
select is((select jsonb_build_array(b->>'por', b->>'tipo', b->>'trabajo', b->>'cita', b->>'repite_a' = (select id::text from public.chat_review_actions where conversation_id = pg_temp.id('e', 2)))
             from jsonb_array_elements(pg_temp.cuenta(2)->'botadas') b),
  '["repetida", "adicional", "SI-2", "serían 22 mil por el freno", true]'::jsonb, 'y lo que se bota queda escrito: qué era, qué citaba y a cuál repite');
select pg_temp.dice(2, 'cliente', 'ya, hágale nomás', 30);
select is(pg_temp.lee(2, pg_temp.freno(2, 'serían 22 mil por el freno', array['serían 22 mil por el freno', 'ya, hágale nomás'])), 'adicional:proposed', 'con otro sí, vuelve');
select is(pg_temp.manda(2, 'adicional', 'dismiss'), 'skipped', 'la persona lo saca otra vez');
select is(pg_temp.lee(2, pg_temp.freno(2, 'serían 22 mil por el freno', array['serían 22 mil por el freno', 'ya, hágale nomás'])), 'nada', 'leer de nuevo lo mismo no lo trae');
select is(pg_temp.lee(2, pg_temp.freno(2, 'serían 22 mil por el freno', array['serían 22 mil por el freno', 'ya, hágale nomás'],
    '{"lineas":[{"nombre":"Pastillas de freno","sku":"","cantidad":2,"precio":8000}]}')), 'adicional:proposed', 'otras líneas por ese mismo sí son otra cosa');

select is(pg_temp.lee(2, pg_temp.freno(2, 'serían 22 mil por el freno', array['serían 22 mil por el freno', 'ya, hágale nomás'],
    '{"lineas":[{"nombre":"Cadena nueva","sku":"","cantidad":1,"precio":22000}]}')), 'adicional:proposed', 'y otra cosa por el mismo precio, también');
select is(pg_temp.lee(2, pg_temp.freno(2, 'serían 22 mil por el freno', array['serían 22 mil por el freno', 'ya, hágale nomás'],
    '{"lineas":[{"nombre":"Pastillas y disco","sku":"","cantidad":1,"precio":22000}]}')), 'nada', 'lo mismo dicho en una sola línea no');

-- ── 3. Las otras cuatro que se botaron en diciembre ────────────────────────
select pg_temp.caso(3, 'COMENZAR'), pg_temp.dice(3, 'cliente', 'estará lista mi bici hoy?', 90);
select is(pg_temp.lee(3, pg_temp.tarea(3, 'otra', 'Responder a Camila si su bici estará lista hoy', 'estará lista mi bici hoy?', array['estará lista mi bici hoy?'])), 'otra:proposed', 'pregunta por su bici');
select pg_temp.dice(3, 'taller', 'hola Camila, ¿cómo estás?', 60), pg_temp.dice(3, 'cliente', 'está lista la bici?', 50);
select is(pg_temp.lee(3, pg_temp.tarea(3, 'otra', 'Responder a Camila si su bici está lista', 'está lista la bici?', array['estará lista mi bici hoy?', 'está lista la bici?'])), 'otra:proposed',
  'la saludaron y volvió a preguntar: sigue sin respuesta (16 y 19-dic)');

select pg_temp.caso(4, 'COMENZAR'), pg_temp.dice(4, 'cliente', 'me dijeron que para hoy estaba la limpieza', 90);
select is(pg_temp.lee(4, pg_temp.tarea(4, 'otra', 'Responder a Camila cuándo está su limpieza', 'me dijeron que para hoy estaba la limpieza', array['me dijeron que para hoy estaba la limpieza']),
    pg_temp.accion(4, 'plazo', 'para hoy estaba la limpieza', array['me dijeron que para hoy estaba la limpieza'], '{"plazo":"2031-03-08 18:00","plazo_acordado":"para hoy","seguridad":"baja"}')),
  'otra:proposed deadline:proposed', 'le habían prometido la limpieza');
select pg_temp.dice(4, 'taller', 'disculpa, hoy te aviso cómo avanzo', 60);
select is(pg_temp.lee(4, pg_temp.tarea(4, 'otra', 'Avisarle a Camila cómo avanza su bici', 'hoy te aviso cómo avanzo', array['me dijeron que para hoy estaba la limpieza', 'disculpa, hoy te aviso cómo avanzo']),
    pg_temp.accion(4, 'plazo', 'para hoy estaba la limpieza', array['me dijeron que para hoy estaba la limpieza'], '{"plazo":"2031-03-08 18:00","plazo_acordado":"para hoy","seguridad":"baja"}')),
  'otra:proposed', 'lo que el taller quedó de hacer es nuevo; la fecha, del mismo mensaje, no (21-dic en la mañana)');
select is(pg_temp.cuenta(4)->>'acciones_repetidas', '1', 'la fecha sí se cuenta repetida');

select pg_temp.caso(5, 'COMENZAR'), pg_temp.dice(5, 'cliente', 'te mandé el comprobante de 9 mil', 90);
select is(pg_temp.lee(5, pg_temp.tarea(5, 'pago', 'Registrar la transferencia de Camila', 'te mandé el comprobante de 9 mil', array['te mandé el comprobante de 9 mil'], '{"monto":9000}')), 'pago:proposed', 'avisó que transfirió');
select pg_temp.dice(5, 'cliente', 'le llegó?', 40);
select is(pg_temp.lee(5, pg_temp.tarea(5, 'otra', 'Confirmarle a Camila que llegó su transferencia', 'le llegó?', array['te mandé el comprobante de 9 mil', 'le llegó?'])), 'otra:proposed',
  'preguntar si llegó no es lo mismo que el pago (21-dic en la tarde)');
select is(pg_temp.estan(5, 'pago'), 'proposed', 'y el pago sigue esperando');

-- ── 4. Vale lo último que se dijo ──────────────────────────────────────────
select pg_temp.caso(6, 'EN_CURSO'), pg_temp.dice(6, 'taller', 'quedó lista, me falta ver el cambio', 90);
select is(pg_temp.lee(6, pg_temp.lista(6, 'quedó lista, me falta ver el cambio', array['quedó lista, me falta ver el cambio'])), 'finish:proposed', 'la dan por lista con un detalle');
select pg_temp.dice(6, 'taller', 'ahora sí está lista', 30);
select is(pg_temp.lee(6, pg_temp.lista(6, 'ahora sí está lista', array['quedó lista, me falta ver el cambio', 'ahora sí está lista'], 'alta')) || ' / ' || pg_temp.estan(6, 'finish'),
  'finish:proposed / skipped:superseded proposed', 'lo dice de nuevo: queda la última y una sola');
select is(pg_temp.lee(6, pg_temp.freno(6, 'ahora sí está lista', array['ahora sí está lista'], '{"seguridad":"baja"}')) || ' / ' || pg_temp.estan(6, 'finish'),
  'adicional:proposed / skipped:superseded proposed', 'una sospecha de adicional no la saca');

-- ── 5. Un sí deshecho por una persona vuelve preguntando ───────────────────
select pg_temp.caso(7, 'ESPERANDO_APROBACION'), pg_temp.dice(7, 'taller', 'todo te sale $9.000', 90), pg_temp.dice(7, 'cliente', 'ok', 80);
select is(pg_temp.lee(7, pg_temp.accion(7, 'aprobacion_presupuesto', 'ok', array['todo te sale $9.000', 'ok'])), 'quote_approval:applied', 'Claude registra el sí');
select is(pg_temp.manda(7, 'quote_approval', 'undo') || ' ' || pg_temp.estado(7), 'undone ESPERANDO_APROBACION', 'una persona lo deshace');
select pg_temp.dice(7, 'cliente', 'sí, hágale', 10);
select is(pg_temp.lee(7, pg_temp.accion(7, 'aprobacion_presupuesto', 'sí, hágale', array['todo te sale $9.000', 'sí, hágale'])) || ' '
    || pg_temp.frena(7) || ' ' || pg_temp.estado(7),
  'quote_approval:proposed ya_se_deshizo ESPERANDO_APROBACION', 'el sí nuevo no se pierde, y esta vez lo confirma una persona');

-- ── 6. Si el cliente escribió después, la fila lo muestra ──────────────────
select pg_temp.caso(8, 'COMENZAR'), pg_temp.dice(8, 'taller', 'está listo el eje', 60);
select is(pg_temp.lee(8, pg_temp.lista(8, 'está listo el eje', array['está listo el eje'])), 'finish:proposed', 'la dan por lista');
select pg_temp.dice(8, 'cliente', 'muchas gracias', 40);
select is((select coalesce(data#>>'{said,after,text}', 'nada') || ' ' || jsonb_array_length(data#>'{ask,messages}') from pg_temp.hoy(8)), 'nada 1', 'un gracias no cambia nada');
select pg_temp.dice(8, 'cliente', 'ya ok dale', 30);
select is((select concat_ws(' | ', data#>>'{said,after,text}', data#>>'{ask,messages,-1,text}', data#>>'{ask,messages,-1,from_customer}') from pg_temp.hoy(8)), 'ya ok dale | ya ok dale | true',
  'lo que escribió después de la lectura se ve en la fila');
select ok((select public.agent_today_line_internal(kind, data, clock_timestamp(), 'America/Santiago') like '%después escribió «ya ok dale»%' from pg_temp.hoy(8)), 'y el asistente lo dice igual');

-- ── 7. Por dentro ──────────────────────────────────────────────────────────
select ok(not exists (
  select 1 from unnest(array['chat_only_thanks_internal', 'chat_review_same_lines_internal', 'chat_review_repeats_internal', 'chat_review_supersedes_internal', 'chat_review_said_after_internal']) f(name)
    left join pg_proc p on p.proname = f.name and p.pronamespace = 'public'::regnamespace
   where p.oid is null or has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('service_role', p.oid, 'execute')),
  'las piezas nuevas no se le abren a nadie');

select * from finish();
rollback;
