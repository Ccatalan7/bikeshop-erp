-- El taller le contó al cliente que ya pidió la pieza: queda listo para confirmar en el repuesto que falta (20261231710000).
--
-- El 30-dic-2026 un cliente supo por el chat que sus neumáticos venían la semana siguiente, y el trabajo siguió diciendo
-- «por pedir». Aquí Claude contesta lo que se le inventa: lo que se prueba es qué hace la base con eso.
-- Necesita la forma de producción: scripts/db/test_production_shape.sh. Datos sintéticos, con rollback.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_kind text, p_n integer) returns uuid language sql immutable as
  $$ select ('d6710000-0000-4000-8000-0000000' || p_kind || lpad(p_n::text, 4, '0'))::uuid $$;
create function pg_temp.t() returns uuid language sql immutable as $$ select 'd6710000-0000-4000-8000-000000000001'::uuid $$;

select is((select string_agg(p.oid::regprocedure || ': ' || r, ', ') from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
            where p.pronamespace = 'public'::regnamespace and p.proname like 'chat\_part\_ordered\_%' and has_function_privilege(r, p.oid, 'execute')), null, 'todo esto es de adentro');

-- ── El taller: tres proveedores, y dos cosas que no hay ────────────────────
insert into public.chat_review_runtime (singleton, endpoint) values (true, 'https://example.invalid/functions/v1/chat-review') on conflict (singleton) do nothing;
insert into public.tenants (id, shop_name, owner_email, timezone) values
  (pg_temp.t(), 'Ya se pidió', 'ya-se-pidio@example.invalid', 'America/Santiago'), (pg_temp.id('9', 9), 'Taller Ajeno', 'ajeno-pidio@example.invalid', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id('f', n), 'authenticated', 'authenticated', 'ya-se-pidio-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now() from unnest(array[1, 9]) n;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id in (pg_temp.id('f', 1), pg_temp.id('f', 9));
insert into public.employees (id, tenant_id, first_name, last_name, employee_number, hire_date) values (pg_temp.id('6', 1), pg_temp.t(), 'Elena', 'Prueba', 'PID-1', current_date - 400);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.id('f', 1), pg_temp.t(), 'admin', '{}', true, pg_temp.id('6', 1)), (pg_temp.id('f', 9), pg_temp.id('9', 9), 'admin', '{}', true, null);
insert into public.job_statuses (tenant_id, name, code, phase, stage, sort_order) values
  (pg_temp.t(), 'COMENZAR', 'COMENZAR', 'in_progress', 'taller', 4), (pg_temp.t(), 'Entregado', 'ENTREGADO', 'complete', 'cerrado', 9)
on conflict (tenant_id, code) do nothing;
insert into public.company_settings (tenant_id, key, value, updated_at)
select pg_temp.t(), key, value, now() - interval '1 day' from (values
  ('chat_review_mode', 'act'), ('chat_review_approved_status', 'COMENZAR'), ('chat_review_waiting_statuses', 'ESPERANDO_APROBACION'), ('job_parts_wait_mode', 'shadow'),
  ('claude_act_finish', 'on'), ('claude_act_start', 'on'), ('claude_act_task', 'on')) s(key, value)
on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values (pg_temp.id('8', 1), pg_temp.t(), 'ya-se-pidio-phone', 'Sintético', true);
insert into public.suppliers (id, tenant_id, name, is_active) values
  (pg_temp.id('5', 1), pg_temp.t(), 'Distribuidora Norte', true), (pg_temp.id('5', 2), pg_temp.t(), 'Comercial Sur', true), (pg_temp.id('5', 3), pg_temp.t(), 'Bicicletas Chile', true);
set local session_replication_role = replica;
insert into public.products (id, tenant_id, name, sku, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, created_at)
select pg_temp.id('d', v.n), pg_temp.t(), v.name, 'PID' || v.n, 0, 0, 30000, 12000, true, false, pg_temp.id('5', 1), now() - interval '1 year'
  from (values (1, 'Neumático Andino 29x2.25'), (2, 'Cadena Andina 9 velocidades'), (3, 'Neumático Andino delantero 26x2.1'), (4, 'Neumático Boreal trasero 26x2.1')) v(n, name);
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, subtotal, total, status, date, created_at)
values (pg_temp.id('7', 1), pg_temp.t(), pg_temp.id('5', 1), 'PID-1', 48000, 57120, 'received', now() - interval '90 days', now() - interval '90 days');
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount)
select pg_temp.t(), pg_temp.id('7', 1), n, pg_temp.id('d', n), 'Línea', 1, 12000, 12000 from generate_series(1, 4) n;
set local session_replication_role = origin;

create function pg_temp.soy(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_n = 0 then '{}' else jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id('f', p_n))::text end, true),
         set_config('request.jwt.claim.sub', case when p_n = 0 then '' else pg_temp.id('f', p_n)::text end, true) $$;
create function pg_temp.regla(p_value text) returns void language sql as $$
  insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'chat_part_ordered_mode', p_value) on conflict (tenant_id, key) do update set value = excluded.value $$;
-- Un cliente con su bici, su chat y un trabajo que lleva esos productos.
create function pg_temp.caso(p_n integer, variadic p_products integer[]) returns void language plpgsql as $$
begin
  insert into public.customers (id, tenant_id, name, phone, is_active) values (pg_temp.id('c', p_n), pg_temp.t(), 'Camilo ' || p_n, null, true);
  insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.id('b', p_n), pg_temp.t(), pg_temp.id('c', p_n), 'Oxford', 'Beast');
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, status, status_id, priority, created_by, arrival_date, created_at, status_updated_at)
  values (pg_temp.id('a', p_n), pg_temp.t(), 'PID-' || p_n, pg_temp.id('c', p_n), pg_temp.id('b', p_n), 'COMENZAR', (select id from public.job_statuses where tenant_id = pg_temp.t() and code = 'COMENZAR'),
          'NORMAL', pg_temp.id('f', 1), now() - interval '2 days', now() - interval '2 days', now() - interval '2 days');
  insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type, quantity, unit_price, total_price, location_key)
  select pg_temp.t(), pg_temp.id('a', p_n), product.id, product.name, 'product', 1, 30000, 30000, 'none' from public.products product
   where product.id in (select pg_temp.id('d', n) from unnest(p_products) n);
  insert into public.conversations (id, tenant_id, type, channel, title, context_type, context_id, status, created_by, counterparty_type, last_message_at)
  values (pg_temp.id('e', p_n), pg_temp.t(), 'support', 'whatsapp', 'Camilo ' || p_n, 'job', pg_temp.id('a', p_n), 'active', pg_temp.id('f', 1), 'customer', now());
  insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id, customer_id, external_wa_id, external_phone_number, contact_name)
  values (pg_temp.t(), pg_temp.id('e', p_n), pg_temp.id('8', 1), pg_temp.id('c', p_n), '5690002' || lpad(p_n::text, 4, '0'), '5690002' || lpad(p_n::text, 4, '0'), 'Camilo ' || p_n);
  -- La base anota sola lo que falta. Quedó anotado ayer.
  perform pg_temp.soy(1);
  perform public.job_parts_v1(array[pg_temp.id('a', p_n)]);
  perform pg_temp.soy(0);
  update public.supply_needs set created_at = now() - interval '1 day' where mechanic_job_id = pg_temp.id('a', p_n);
end $$;
create function pg_temp.dice(p_n integer, p_who text, p_text text, p_minutes integer) returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, metadata, created_at)
  values (v_id, pg_temp.id('e', p_n), case when p_who <> 'cliente' then pg_temp.id('f', 1) end, pg_temp.t(), p_text, 'text', case when p_who = 'cliente' then 'inbound' else 'outbound' end,
          case p_who when 'taller' then jsonb_build_object('client_message_id', 'temp-' || v_id, 'source', 'flutter_erp')
                     when 'erp' then jsonb_build_object('client_message_id', 'workshop-notice:' || v_id, 'source', 'workshop_notice') else '{}'::jsonb end,
          clock_timestamp() - make_interval(mins => p_minutes));
  return v_id;
end $$;
-- «Ya se pidió», como lo contestaría Claude: la cita es el último mensaje de la prueba.
create function pg_temp.pidio(p_n integer, p_cita text, p_piezas text[], p_mas jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('tipo', 'tarea', 'trabajo', 'PID-' || p_n,
           'mensajes_evidencia', (select jsonb_agg(m.id) from public.messages m where m.conversation_id = pg_temp.id('e', p_n) and m.content = p_cita),
           'cita', p_cita, 'seguridad', 'alta', 'motivo', 'El taller dijo que ya lo pidió.', 'en_el_erp', 'Sigue en «falta pedirlo».', 'plazo', '', 'plazo_acordado', '',
           'tarea_tipo', 'estado', 'paso', 'ya_se_pidio', 'tarea_titulo', 'Anotar que ya se pidió lo de Camilo', 'tarea_detalle', '', 'tarea_vence', '', 'monto', 0, 'proveedor', '',
           'lineas', (select jsonb_agg(jsonb_build_object('nombre', name, 'sku', '', 'cantidad', 1, 'precio', 0)) from unnest(p_piezas) name)) || p_mas $$;
create function pg_temp.lee(p_n integer, variadic p_actions jsonb[]) returns text language plpgsql as $$
declare v_review uuid;
begin
  insert into public.chat_reviews (tenant_id, conversation_id, mode, state, from_sequence, to_sequence, dispatched_at, started_at)
  select pg_temp.t(), pg_temp.id('e', p_n), 'act', 'running', coalesce((select max(to_sequence) from public.chat_reviews where conversation_id = pg_temp.id('e', p_n)), 0),
         (select max(message_sequence) from public.messages where conversation_id = pg_temp.id('e', p_n)), clock_timestamp(), clock_timestamp()
  returning id into v_review;
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  perform public.finish_chat_review(v_review, jsonb_build_object('resumen', 'x', 'visitas', '[]'::jsonb, 'acciones', to_jsonb(p_actions)), '{}'::jsonb, 'prueba', 0);
  perform set_config('request.jwt.claims', '{}', true);
  return (select coalesce(string_agg(concat_ws(':', action.payload->>'paso', action.state, action.result->>'skip_reason'), ' ' order by action.created_at, action.id), 'nada')
            from public.chat_review_actions action where action.review_id = v_review);
end $$;
-- Por qué la base no la guardó.
create function pg_temp.boto(p_n integer) returns text language sql as $$
  select usage#>>'{botadas,0,por}' from public.chat_reviews where conversation_id = pg_temp.id('e', p_n) order by to_sequence desc, finished_at desc limit 1 $$;
create function pg_temp.dia(p_days integer) returns text language sql as $$ select (public.tenant_business_date(pg_temp.t(), clock_timestamp()) + p_days)::text $$;
-- «missing», «missing oído +5», «ordered +5 a Distribuidora Norte»; uno por pieza.
create function pg_temp.piezas(p_n integer) returns text language plpgsql as $$
declare v_text text;
begin
  perform pg_temp.soy(1);
  select string_agg(concat_ws(' ', split_part(part->>'name', ' ', 1), part->>'step', case when part ? 'heard' then 'oído' end,
                      '+' || (coalesce(part#>>'{heard,on}', part#>>'{order,on}')::date - pg_temp.dia(0)::date), 'a ' || coalesce(part#>>'{heard,supplier}', part#>>'{order,supplier}')), ', ' order by part->>'name')
    into v_text
    from jsonb_array_elements(public.job_parts_v1(array[pg_temp.id('a', p_n)])->'jobs') job cross join lateral jsonb_array_elements(job->'parts') part;
  perform pg_temp.soy(0);
  return v_text;
end $$;
create function pg_temp.oido(p_n integer) returns jsonb language plpgsql as $$
declare v_heard jsonb;
begin
  perform pg_temp.soy(1);
  select part->'heard' into v_heard from jsonb_array_elements(public.job_parts_v1(array[pg_temp.id('a', p_n)])->'jobs') job cross join lateral jsonb_array_elements(job->'parts') part
   where part ? 'heard' limit 1;
  perform pg_temp.soy(0);
  return v_heard;
end $$;
-- Lo que cuenta el asistente, y lo que muestra el Inicio.
create function pg_temp.cuenta(p_n integer) returns text language sql as $$
  select public.job_parts_text_internal(job, 'America/Santiago') from jsonb_array_elements(public.job_parts_read_internal(pg_temp.t(), array[pg_temp.id('a', p_n)])) job $$;
create function pg_temp.inicio(p_n integer) returns text language sql as $$
  select concat_ws(' ', part->>'step', case when (part->>'heard')::boolean then 'oído' end)
    from jsonb_path_query(public.home_queues_internal(pg_temp.t()), '$.parts.jobs[*] ? (@.job_id == $job).parts[*]', jsonb_build_object('job', pg_temp.id('a', p_n))) part limit 1 $$;
create function pg_temp.manda(p_n integer, p_command text) returns text language plpgsql as $$
declare v_item jsonb;
begin
  perform pg_temp.soy(1);
  select public.chat_review_action_command_v1(pg_temp.t(), action.id, p_command)->'item' into v_item from public.chat_review_actions action
   where action.conversation_id = pg_temp.id('e', p_n) order by action.created_at desc limit 1;
  perform pg_temp.soy(0);
  return v_item->>'state';
end $$;
create function pg_temp.decide(p_n integer, p_action text, p_details jsonb default '{}') returns void language plpgsql as $$
begin
  perform pg_temp.soy(1);
  perform public.job_part_decide_v1(need.id, p_action, p_details) from public.supply_needs need where need.mechanic_job_id = pg_temp.id('a', p_n) and need.supply_state <> 'cancelled';
  perform pg_temp.soy(0);
end $$;
create function pg_temp.queda(p_n integer) returns text language sql as $$
  select string_agg(concat_ws(':', action.state, action.result->>'skip_reason'), ' ' order by action.created_at) from public.chat_review_actions action where action.conversation_id = pg_temp.id('e', p_n) $$;
create function pg_temp.en_pedido(p_n integer) returns bigint language sql as $$
  select count(*) from public.stock_orders_internal(pg_temp.t()) o cross join lateral jsonb_array_elements(o.needs) l
   where l.value->>'key' in (select 'job:' || need.id from public.supply_needs need where need.mechanic_job_id = pg_temp.id('a', p_n)) $$;
create function pg_temp.hoy(p_n integer) returns text language sql as $$
  select string_agg(r.kind || ': ' || split_part(public.agent_today_line_internal(r.kind, r.data, clock_timestamp(), 'America/Santiago'), ' · ', 1), ' | ' order by r.kind)
    from (select kind, data from public.agent_today_parts_internal(pg_temp.t(), pg_temp.id('f', 1), clock_timestamp())
          union all select kind, data from public.agent_today_work_internal(pg_temp.t(), pg_temp.id('f', 1), clock_timestamp()) where kind = 'ask') r
   where r.data#>>'{job,id}' = pg_temp.id('a', p_n)::text $$;

-- ── 1. En sombra anota lo que habría propuesto, y nadie lo ve ──────────────
select pg_temp.caso(1, 1), pg_temp.dice(1, 'cliente', '¿y los neumáticos?', 30), pg_temp.dice(1, 'taller', 'Ya hicimos el pedido, llegan la próxima semana', 20);
select is(pg_temp.piezas(1), 'Neumático missing', 'falta, y nadie lo ha pedido');
select is(pg_temp.en_pedido(1), 1::bigint, 'va solo en el pedido de quien lo vende');
create temp table semana as select jsonb_build_object('plazo', pg_temp.dia(6) || ' 18:00', 'plazo_acordado', 'la próxima semana') as cuando;
select is(pg_temp.lee(1, pg_temp.pidio(1, 'Ya hicimos el pedido, llegan la próxima semana', array['Neumático Andino 29x2.25'], (select cuando from semana))),
  'part_ordered:skipped:shadow', 'sin ajuste, en sombra');
select is(pg_temp.piezas(1) || ' ' || pg_temp.en_pedido(1), 'Neumático missing 1', 'y nada cambia');

-- ── 2. Apagada no guarda nada ──────────────────────────────────────────────
select pg_temp.regla('off'), pg_temp.caso(2, 1), pg_temp.dice(2, 'taller', 'ya está pedido', 20);
select is(pg_temp.lee(2, pg_temp.pidio(2, 'ya está pedido', array['Neumático Andino 29x2.25'])) || ' ' || pg_temp.boto(2), 'nada apagada', 'apagada');

-- ── 3. Prendida: queda en el repuesto que falta, para confirmar ────────────
select pg_temp.regla('on'), pg_temp.caso(3, 1), pg_temp.dice(3, 'cliente', '¿y los neumáticos?', 30), pg_temp.dice(3, 'taller', 'Ya hicimos el pedido, llegan la próxima semana', 20);
select is(pg_temp.lee(3, pg_temp.pidio(3, 'Ya hicimos el pedido, llegan la próxima semana', array['Neumático Andino 29x2.25'], (select cuando from semana))),
  'part_ordered:proposed', 'la propone, y no la anota sola aunque Claude actúe solo en lo demás');
select is(pg_temp.piezas(3), 'Neumático missing oído +6', 'el repuesto lo dice, con su fecha');
select is(pg_temp.oido(3) - 'id' - 'at' - 'message_id' - 'conversation_id' - 'on', '{"by": "Elena", "text": "Ya hicimos el pedido, llegan la próxima semana", "when": "la próxima semana"}'::jsonb,
  'con el mensaje que lo prueba y quién lo escribió');
select is(pg_temp.oido(3)->>'conversation_id', pg_temp.id('e', 3)::text, 'y su chat');
select is(pg_temp.en_pedido(3), 0::bigint, 'mientras nadie lo confirma, no va solo en un pedido');
select is(pg_temp.hoy(3), 'part_buy: Confirmar que ya se pidió el neumático de Camilo', '«Hoy» pide confirmarlo en la misma fila, y no abre otra');
select is((select count(*)::integer from public.agent_open_items_internal(pg_temp.t()) item where item.job_id = pg_temp.id('a', 3)), 0, 'y Claude no lo vuelve a mirar pagando');
select matches(pg_temp.cuenta(3), '^el neumático: el taller le dijo al cliente el \d\d-\d\d que ya se pidió, llega el ' || to_char(pg_temp.dia(6)::date, 'DD-MM') || ', falta que alguien lo confirme$', 'el asistente lo cuenta así');
select is(pg_temp.inicio(3), 'missing oído', 'el Inicio también lo sabe');
insert into public.team_message_needs (tenant_id, conversation_id, message_id, supply_need_id, noted_by, noted_at)
select pg_temp.t(), pg_temp.id('e', 3), (select id from public.messages where conversation_id = pg_temp.id('e', 3) limit 1), need.id, pg_temp.id('f', 1), now() from public.supply_needs need where need.mechanic_job_id = pg_temp.id('a', 3);
select is((select one->>'step' || ' ' || (one->>'heard') from jsonb_array_elements(public.team_needs_internal(pg_temp.t(), pg_temp.id('e', 3), pg_temp.id('f', 1))) one), 'missing true', 'y el chat del equipo');
select is(pg_temp.lee(3, pg_temp.pidio(3, 'Ya hicimos el pedido, llegan la próxima semana', array['Neumático Andino 29x2.25'], (select cuando from semana))), 'nada', 'leer otra vez el mismo mensaje no la repite');

-- Se confirma en un toque, y se deshace.
select is(pg_temp.manda(3, 'apply'), 'applied', 'se confirma');
select is(pg_temp.piezas(3), 'Neumático ordered +6', 'queda pedido, para ese día');
select is((select applied_by = pg_temp.id('f', 1) and not applied_auto from public.chat_review_actions where conversation_id = pg_temp.id('e', 3)), true, 'con el nombre de quien lo confirmó');
select is((select concat_ws(' ', link.source, link.actor = pg_temp.id('f', 1)) from public.supply_need_links link join public.supply_needs need on need.id = link.supply_need_id
            where need.mechanic_job_id = pg_temp.id('a', 3) and link.undone_at is null), 'person t', 'por el comando de siempre');
select is((select (tell.promised_on - pg_temp.dia(0)::date) || ' ' || tell.day_text from public.job_part_tells tell where tell.mechanic_job_id = pg_temp.id('a', 3)), '6 la próxima semana',
  'el cliente ya lo sabe: se lo dijo ese mensaje');
select isnt(public.job_part_told_internal(pg_temp.t(), pg_temp.id('a', 3), now() - interval '1 day'), null, 'y el panel no ofrece avisarle otra vez');
select is(pg_temp.manda(3, 'undo'), 'proposed', 'se deshace');
select is(pg_temp.piezas(3), 'Neumático missing oído +6', 'y vuelve a quedar por confirmar, como estaba');
select is(pg_temp.manda(3, 'dismiss') || ' ' || pg_temp.piezas(3), 'skipped Neumático missing', '«Todavía no»');
select is(pg_temp.manda(3, 'undo') || ' ' || pg_temp.piezas(3), 'proposed Neumático missing oído +6', 'dicho por error, también se deshace');
select is(pg_temp.manda(3, 'undo') || ' ' || pg_temp.piezas(3), 'proposed Neumático missing oído +6', 'deshacer dos veces no hace nada más');
select is(pg_temp.manda(3, 'dismiss') || ' ' || pg_temp.lee(3, pg_temp.pidio(3, 'Ya hicimos el pedido, llegan la próxima semana', array['Neumático Andino 29x2.25'], (select cuando from semana))),
  'skipped nada', 'lo que alguien descartó no vuelve por leer otra vez lo mismo');
-- Un mensaje nuevo sí vuelve a proponer. Esta vez se confirma desde el repuesto.
select pg_temp.dice(3, 'taller', 'confirmado: tu pedido llega el jueves', 5);
select is(pg_temp.lee(3, pg_temp.pidio(3, 'confirmado: tu pedido llega el jueves', array['Neumático Andino 29x2.25'], jsonb_build_object('plazo', pg_temp.dia(3) || ' 18:00', 'plazo_acordado', 'el jueves'))),
  'part_ordered:proposed', 'con un mensaje nuevo, sí');
select pg_temp.decide(3, 'ordered', jsonb_build_object('expected_on', pg_temp.dia(4)));
select is(pg_temp.piezas(3) || ' ' || pg_temp.queda(3), 'Neumático ordered +4 skipped applied', 'anotarlo a mano, con otra fecha, también la confirma');
select pg_temp.decide(3, 'back');
select is(pg_temp.piezas(3) || ' ' || pg_temp.queda(3), 'Neumático missing oído +3 skipped proposed', '«Deshacer» la deja por confirmar otra vez');
select is(pg_temp.manda(3, 'dismiss'), 'skipped', 'si no era, se descarta');
select is(pg_temp.piezas(3) || ' ' || pg_temp.en_pedido(3), 'Neumático missing 1', 'y vuelve a ir en el pedido');
select matches(pg_temp.cuenta(3), '^el neumático: falta pedir, desde el ', 'el asistente vuelve a decir que falta');
select is(pg_temp.inicio(3), 'missing', 'y el Inicio');

-- ── 4. Si se resuelve por otro lado, se cierra sola ────────────────────────
select pg_temp.caso(4, 1), pg_temp.dice(4, 'taller', 'ya está pedido', 20);
select is(pg_temp.lee(4, pg_temp.pidio(4, 'ya está pedido', array['Neumático Andino 29x2.25'])), 'part_ordered:proposed', 'sin fecha también se propone');
select is(pg_temp.piezas(4), 'Neumático missing oído', 'y no inventa una');
select pg_temp.decide(4, 'here');
select public.chat_review_settle_internal(pg_temp.t());
select is(pg_temp.queda(4), 'skipped:already_ordered', 'alguien dijo que ya está aquí');
select pg_temp.caso(5, 1), pg_temp.dice(5, 'taller', 'ya está pedido', 20);
select is(pg_temp.lee(5, pg_temp.pidio(5, 'ya está pedido', array['Neumático Andino 29x2.25'])), 'part_ordered:proposed', 'otro trabajo');
set local session_replication_role = replica;
update public.mechanic_jobs set status = 'ENTREGADO', status_id = (select id from public.job_statuses where tenant_id = pg_temp.t() and code = 'ENTREGADO') where id = pg_temp.id('a', 5);
set local session_replication_role = origin;
select public.chat_review_settle_internal(pg_temp.t());
select is(pg_temp.queda(5), 'skipped:job_closed', 'se entregó');

-- ── 5. Sólo lo que dijo el taller, de lo que le falta a ese trabajo ────────
select pg_temp.caso(6, 1), pg_temp.dice(6, 'cliente', 'ya pedí el neumático por mi cuenta', 30), pg_temp.dice(6, 'erp', 'Ya pedimos su repuesto', 25), pg_temp.dice(6, 'taller', 'ya lo pedimos, creo', 20),
       pg_temp.dice(6, 'taller', 'la bocina ya está pedida', 18);
select is(pg_temp.lee(6, pg_temp.pidio(6, 'ya pedí el neumático por mi cuenta', array['Neumático Andino 29x2.25'])) || ' ' || pg_temp.boto(6), 'nada no_lo_dijo_el_taller', 'lo que pide el cliente no lo pidió el taller');
select is(pg_temp.lee(6, pg_temp.pidio(6, 'Ya pedimos su repuesto', array['Neumático Andino 29x2.25'])) || ' ' || pg_temp.boto(6), 'nada no_lo_dijo_el_taller', 'ni un aviso automático');
select is(pg_temp.lee(6, pg_temp.pidio(6, 'ya lo pedimos, creo', array['Neumático Andino 29x2.25'], '{"seguridad": "baja"}')) || ' ' || pg_temp.boto(6), 'nada dudosa', 'una sospecha no se propone');
select is(pg_temp.lee(6, pg_temp.pidio(6, 'la bocina ya está pedida', array['Bocina'])) || ' ' || pg_temp.boto(6), 'nada sin_repuesto', 'ni algo que ese trabajo no espera');
select is(pg_temp.lee(6, pg_temp.pidio(6, 'ya lo pedimos, creo', array[]::text[])) || ' ' || pg_temp.boto(6), 'nada sin_repuesto', 'ni sin decir qué');
select is(pg_temp.lee(6, pg_temp.pidio(6, 'ya lo pedimos, creo', array['Neumático Andino 29x2.25'], '{"trabajo": ""}')) || ' ' || pg_temp.boto(6), 'nada sin_repuesto', 'sin trabajo no queda como una tarea suelta');
select is(pg_temp.lee(6, pg_temp.pidio(6, 'ya lo pedimos, creo', array['Bocina'], '{"tarea_tipo": "otra"}')) || ' ' || pg_temp.boto(6), 'nada sin_repuesto', 'ni con otro tipo de tarea');

-- Con dos parecidos no se adivina cuál.
select pg_temp.caso(7, 3, 4), pg_temp.dice(7, 'taller', 'el neumático ya está pedido', 20);
select is(pg_temp.lee(7, pg_temp.pidio(7, 'el neumático ya está pedido', array['Neumático'])) || ' ' || pg_temp.boto(7), 'nada sin_repuesto', 'dos neumáticos, y no dijo cuál');
select is(pg_temp.lee(7, pg_temp.pidio(7, 'el neumático ya está pedido', array['Neumático Boreal trasero 26x2.1'])), 'part_ordered:proposed', 'nombrado, sí');
select is(pg_temp.piezas(7), 'Neumático missing, Neumático missing oído', 'sólo ése');

-- ── 6. Varias piezas ───────────────────────────────────────────────────────
select pg_temp.caso(8, 1, 2), pg_temp.dice(8, 'taller', 'la cadena ya la pedí', 40);
select is(pg_temp.lee(8, pg_temp.pidio(8, 'la cadena ya la pedí', array['Cadena Andina 9 velocidades'])), 'part_ordered:proposed', 'primero la cadena');
select pg_temp.dice(8, 'taller', 'y el neumático también', 30);
select is(pg_temp.lee(8, pg_temp.pidio(8, 'y el neumático también', array['Neumático Andino 29x2.25'])) || ' ' || pg_temp.queda(8), 'part_ordered:proposed proposed proposed', 'después el neumático: no borra la cadena');
select is(pg_temp.piezas(8), 'Cadena missing oído, Neumático missing oído', 'las dos por confirmar');
select pg_temp.dice(8, 'taller', 'todo llega el viernes', 20);
select is(pg_temp.lee(8, pg_temp.pidio(8, 'todo llega el viernes', array['Cadena Andina 9 velocidades', 'Neumático Andino 29x2.25'], jsonb_build_object('plazo', pg_temp.dia(2)))) || ' ' || pg_temp.queda(8),
  'part_ordered:proposed skipped:superseded skipped:superseded proposed', 'lo último que se dijo reemplaza a las dos');
select is(pg_temp.manda(8, 'apply') || ' ' || pg_temp.piezas(8), 'applied Cadena ordered +2, Neumático ordered +2', 'un toque las confirma juntas');
select is(pg_temp.manda(8, 'undo') || ' ' || pg_temp.piezas(8), 'proposed Cadena missing oído +2, Neumático missing oído +2', 'y las devuelve juntas');

-- ── 7. El proveedor y la fecha, sólo si se dijeron ─────────────────────────
select pg_temp.caso(9, 1), pg_temp.dice(9, 'taller', 'se lo pedí a Norte, llega mañana a su bicicleta', 20), pg_temp.dice(9, 'taller', 'ya está pedido', 10);
select is(public.chat_part_ordered_supplier_internal(pg_temp.t(), 'Distribuidora Norte', array(select id from public.messages where conversation_id = pg_temp.id('e', 9))), jsonb_build_object('id', pg_temp.id('5', 1), 'nombre', 'Distribuidora Norte'),
  'nombrado en el mensaje');
select is(public.chat_part_ordered_supplier_internal(pg_temp.t(), 'Comercial Sur', array(select id from public.messages where conversation_id = pg_temp.id('e', 9))), null, 'Claude lo dijo, el mensaje no');
select is(public.chat_part_ordered_supplier_internal(pg_temp.t(), 'Bicicletas Chile', array(select id from public.messages where conversation_id = pg_temp.id('e', 9))), null, '«su bicicleta» no nombra a nadie');
select is(public.chat_part_ordered_supplier_internal(pg_temp.t(), '', array(select id from public.messages where conversation_id = pg_temp.id('e', 9))), null, 'si no lo dijo, no se inventa');
select is(pg_temp.lee(9, pg_temp.pidio(9, 'se lo pedí a Norte, llega mañana a su bicicleta', array['Neumático Andino 29x2.25'], jsonb_build_object('proveedor', 'Norte', 'plazo', pg_temp.dia(-2) || ' 18:00', 'plazo_acordado', 'mañana'))),
  'part_ordered:proposed', 'con proveedor');
select is(pg_temp.piezas(9), 'Neumático missing oído a Distribuidora Norte', 'una fecha que ya pasó no se guarda');
select is(pg_temp.manda(9, 'apply') || ' ' || pg_temp.piezas(9), 'applied Neumático ordered a Distribuidora Norte', 'y queda pedido a él');

-- ── 8. Otro taller ni la ve ni la confirma ─────────────────────────────────
select pg_temp.caso(10, 1), pg_temp.dice(10, 'taller', 'ya está pedido', 20);
select is(pg_temp.lee(10, pg_temp.pidio(10, 'ya está pedido', array['Neumático Andino 29x2.25'])), 'part_ordered:proposed', 'una más');
select pg_temp.soy(9);
select throws_ok(format('select public.chat_review_action_command_v1(%L, %L, ''apply'')', pg_temp.t(), (select id from public.chat_review_actions where conversation_id = pg_temp.id('e', 10))), '42501', null, 'no la confirma');
select throws_ok(format('select public.job_part_decide_v1(%L, ''ordered'')', (select id from public.supply_needs where mechanic_job_id = pg_temp.id('a', 10) and supply_state = 'open')), 'P0002', null, 'ni por el repuesto');
select pg_temp.soy(0);
select pg_temp.regla('off');
select is(pg_temp.piezas(10) || ' ' || pg_temp.en_pedido(10), 'Neumático missing 1', 'apagarla la esconde en el acto');

select * from finish();
rollback;
