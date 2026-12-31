-- Lo que Claude hace solo, tipo por tipo (20261231120000): cada acción tiene su interruptor; la base comprueba
-- por su cuenta antes de hacerla y, si algo no calza, la deja propuesta y dice por qué; el trabajo se mueve por el
-- mismo comando que usa una persona, con la factura detrás; se deshace, y si se deshace dos veces de las últimas
-- veinte vuelve a proponer. El botón «Lista para retiro» (20261231121000) termina el trabajo en la pasada de cada minuto.
-- Necesita la forma de producción: scripts/db/test_production_shape.sh. Datos sintéticos, con rollback.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(101);

-- ── El taller ──────────────────────────────────────────────────────────────
create function pg_temp.id(p_kind text, p_n integer) returns uuid language sql immutable as
  $$ select ('d5120000-0000-4000-8000-0000000' || p_kind || lpad(p_n::text, 4, '0'))::uuid $$;
create function pg_temp.t() returns uuid language sql immutable as $$ select 'd5120000-0000-4000-8000-000000000001'::uuid $$;

insert into public.chat_review_runtime (singleton, endpoint) values (true, 'https://example.invalid/functions/v1/chat-review')
on conflict (singleton) do nothing;
insert into public.tenants (id, shop_name, owner_email, timezone) values
  (pg_temp.t(), 'Lo que hace solo', 'solo@example.invalid', 'America/Santiago');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id('f', n), 'authenticated', 'authenticated', 'solo-' || n || '@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(1, 2) n;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id in (pg_temp.id('f', 1), pg_temp.id('f', 2));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id('f', 1), pg_temp.t(), 'admin', '{}', true), (pg_temp.id('f', 2), pg_temp.t(), 'mechanic', '{}', true);
insert into public.job_statuses (tenant_id, name, code, phase, stage, sort_order) values
  (pg_temp.t(), 'Esperando Aprobación', 'ESPERANDO_APROBACION', 'in_progress', 'con_cliente', 0),
  (pg_temp.t(), 'COMENZAR', 'COMENZAR', 'in_progress', 'taller', 4)
on conflict (tenant_id, code) do nothing;
create temp table st on commit drop as select upper(code) as code, id from public.job_statuses where tenant_id = pg_temp.t();
insert into public.company_settings (tenant_id, key, value, updated_at)
select pg_temp.t(), key, value, now() - interval '1 day' from (values
  ('chat_review_mode', 'act'), ('chat_review_approved_status', 'COMENZAR'), ('chat_review_waiting_statuses', 'ESPERANDO_APROBACION'),
  ('job_accounting_gates_mode', 'on'), ('job_next_step_mode', 'on'), ('customer_message_restraint_mode', 'on')) s(key, value)
on conflict (tenant_id, key) do update set value = excluded.value;
insert into public.products (id, tenant_id, name, sku, price, cost, product_type, is_service, track_stock, inventory_qty, stock_quantity, min_stock_level, max_stock_level)
values (pg_temp.id('9', 1), pg_temp.t(), 'Cadena 8 velocidades', 'SOLO-CADENA', 15000, 8000, 'product', false, true, 0, 0, 0, 100);
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
update public.products set inventory_qty = 10, stock_quantity = 10 where id = pg_temp.id('9', 1);
select set_config('app.skip_stock_adjustment_trigger', '', true);
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active)
values (pg_temp.id('8', 1), pg_temp.t(), 'solo-phone', 'Sintético', true);

-- Un cliente con su bici, su chat y su trabajo.
create function pg_temp.caso(p_n integer, p_status text, p_price numeric default 24000) returns void language plpgsql as $$
begin
  insert into public.customers (id, tenant_id, name, phone, is_active) values (pg_temp.id('c', p_n), pg_temp.t(), 'Camila ' || p_n, null, true);
  insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.id('b', p_n), pg_temp.t(), pg_temp.id('c', p_n), 'Oxford', 'Beast');
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status, quotation_valid_until, status, status_id, priority, created_by, arrival_date, created_at)
  values (pg_temp.id('a', p_n), pg_temp.t(), 'SOLO-' || p_n, pg_temp.id('c', p_n), pg_temp.id('b', p_n), 'quotation', 'pending', now() + interval '10 days',
          p_status, (select id from st where code = p_status), 'NORMAL', pg_temp.id('f', 1), now() - interval '2 days', now() - interval '2 days');
  insert into public.mechanic_job_bikes (tenant_id, job_id, bike_id) values (pg_temp.t(), pg_temp.id('a', p_n), pg_temp.id('b', p_n));
  if p_price > 0 then
    insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, item_type, quantity, unit_price, total_price, location_key, created_at, updated_at) values
      (pg_temp.t(), pg_temp.id('a', p_n), pg_temp.id('9', 1), 'Cadena 8 velocidades', 'product', 1, 15000, 15000, 'none', now() - interval '2 days', now() - interval '2 days'),
      (pg_temp.t(), pg_temp.id('a', p_n), null, 'Cambio de cadena', 'service', 1, p_price - 15000, p_price - 15000, 'none', now() - interval '2 days', now() - interval '2 days');
  end if;
  insert into public.conversations (id, tenant_id, type, channel, title, context_type, context_id, status, created_by)
  values (pg_temp.id('e', p_n), pg_temp.t(), 'support', 'whatsapp', 'Camila ' || p_n, 'job', pg_temp.id('a', p_n), 'active', pg_temp.id('f', 1));
  insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id, customer_id, external_wa_id, external_phone_number, contact_name)
  values (pg_temp.t(), pg_temp.id('e', p_n), pg_temp.id('8', 1), pg_temp.id('c', p_n), '5690000' || lpad(p_n::text, 4, '0'), '5690000' || lpad(p_n::text, 4, '0'), 'Camila ' || p_n);
end $$;
-- Un mensaje: `cliente`, `taller` (alguien desde el chat) o `erp` (lo manda solo).
create function pg_temp.dice(p_n integer, p_who text, p_text text, p_minutes integer, p_meta jsonb default '{}', p_type text default 'text')
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, message_direction, metadata, created_at)
  values (v_id, pg_temp.id('e', p_n), case when p_who <> 'cliente' then pg_temp.id('f', 2) end, pg_temp.t(), p_text, p_type,
          case when p_who = 'cliente' then 'inbound' else 'outbound' end,
          case p_who when 'taller' then jsonb_build_object('client_message_id', 'temp-' || v_id, 'source', 'flutter_erp')
                     when 'erp' then jsonb_build_object('client_message_id', 'workshop-notice:' || v_id, 'source', 'workshop_notice') else '{}'::jsonb end || p_meta,
          clock_timestamp() - make_interval(mins => p_minutes));
  return v_id;
end $$;
create function pg_temp.dijo(p_n integer, p_text text) returns uuid language sql as
  $$ select id from public.messages where conversation_id = pg_temp.id('e', p_n) and content = p_text order by message_sequence desc limit 1 $$;
-- El presupuesto que el cliente tiene en la mano.
create function pg_temp.manda(p_n integer, p_minutes integer) returns void language sql as $$
  select public.mechanic_job_record_quote_version_internal(pg_temp.t(), pg_temp.id('a', p_n), null,
           pg_temp.dice(p_n, 'erp', 'Te dejamos el presupuesto', p_minutes), pg_temp.id('f', 1), clock_timestamp() - make_interval(mins => p_minutes)) $$;
create function pg_temp.accion(p_n integer, p_tipo text, p_cita text, p_seguridad text default 'alta', p_mas jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('tipo', p_tipo, 'trabajo', 'SOLO-' || p_n, 'mensajes_evidencia', jsonb_build_array(pg_temp.dijo(p_n, p_cita)), 'cita', p_cita,
           'seguridad', p_seguridad, 'motivo', 'Lo dice el chat.', 'en_el_erp', 'La tabla no lo muestra.', 'plazo', '', 'plazo_acordado', '', 'tarea_tipo', 'no_aplica',
           'paso', 'no_aplica', 'tarea_titulo', '', 'tarea_detalle', '', 'tarea_vence', '', 'monto', 0, 'lineas', '[]'::jsonb) || p_mas $$;
create function pg_temp.paso(p_n integer, p_paso text, p_cita text, p_seguridad text default 'alta') returns jsonb language sql as $$
  select pg_temp.accion(p_n, 'tarea', p_cita, p_seguridad, jsonb_build_object('tarea_tipo', 'estado', 'paso', p_paso, 'tarea_titulo', 'Marcar la bici de Camila')) $$;
-- Claude termina de leer: lo mismo que hace la función Edge.
create function pg_temp.lee(p_n integer, variadic p_actions jsonb[]) returns text language plpgsql as $$
declare v_review uuid; v_result jsonb;
begin
  insert into public.chat_reviews (tenant_id, conversation_id, mode, state, from_sequence, to_sequence, dispatched_at, started_at)
  select pg_temp.t(), pg_temp.id('e', p_n), case public.chat_review_tenant_mode_internal(pg_temp.t()) when 'act' then 'act' else 'shadow' end, 'running', 0,
         (select max(message_sequence) from public.messages where conversation_id = pg_temp.id('e', p_n)), clock_timestamp(), clock_timestamp()
  returning id into v_review;
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  v_result := public.finish_chat_review(v_review, jsonb_build_object('resumen', 'x', 'visitas', '[]'::jsonb, 'acciones', to_jsonb(p_actions)), '{}'::jsonb, 'prueba', 0.01);
  perform set_config('request.jwt.claims', '{}', true);
  return (select string_agg(coalesce(public.claude_act_type_internal(action), action.payload->>'tarea_tipo') || ':' || action.state || coalesce(':' || nullif(action.result->>'would', 'act'), ''), ' '
                            order by action.created_at, action.id) from public.chat_review_actions action where action.review_id = v_review);
end $$;
create function pg_temp.estado(p_n integer) returns text language sql as $$ select status from public.mechanic_jobs where id = pg_temp.id('a', p_n) $$;
create function pg_temp.fecha(p_n integer) returns text language sql as
  $$ select coalesce(to_char(deadline at time zone 'America/Santiago', 'YYYY-MM-DD HH24:MI'), 'sin fecha') from public.mechanic_jobs where id = pg_temp.id('a', p_n) $$;
create function pg_temp.factura(p_n integer) returns text language sql as $$
  select invoice.status || ' ' || invoice.total::bigint || ' ' || (select count(*) from public.journal_entries entry where entry.tenant_id = job.tenant_id
           and entry.source_module = 'sales_invoices' and entry.source_reference = invoice.invoice_number)
    from public.mechanic_jobs job join public.sales_invoices invoice on invoice.id = job.invoice_id where job.id = pg_temp.id('a', p_n) $$;
create function pg_temp.cuadra() returns boolean language sql as $$
  select coalesce(sum(line.debit_amount), 0) = coalesce(sum(line.credit_amount), 0) from public.journal_entries entry
    join public.journal_lines line on line.entry_id = entry.id where entry.tenant_id = pg_temp.t() $$;
create function pg_temp.stock() returns integer language sql as $$ select inventory_qty::integer from public.products where id = pg_temp.id('9', 1) $$;
create function pg_temp.soy(p_n integer) returns text language sql as $$
  select set_config('request.jwt.claims', case when p_n = 0 then '{}' else jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id('f', p_n))::text end, true) $$;
create function pg_temp.deshace(p_n integer, p_type text) returns text language plpgsql as $$
declare v_item jsonb;
begin
  perform pg_temp.soy(1);
  select public.chat_review_action_command_v1(pg_temp.t(), action.id, 'undo')->'item' into v_item from public.chat_review_actions action
   where action.job_id = pg_temp.id('a', p_n) and action.state = 'applied' and public.claude_act_type_internal(action) = p_type order by action.created_at desc limit 1;
  perform pg_temp.soy(0);
  return (v_item->>'state') || coalesce(' ' || (v_item#>>'{result,undo_note}'), '');
end $$;
create function pg_temp.modo(p_type text) returns text language sql as
  $$ select value from public.company_settings where tenant_id = pg_temp.t() and key = 'claude_act_' || p_type $$;

-- ── 1. Quién puede qué ─────────────────────────────────────────────────────
select ok(not has_function_privilege('authenticated', 'public.move_mechanic_job_internal(uuid,uuid,uuid,text,text,text,uuid,text,text,uuid,text)', 'execute')
      and not has_function_privilege('service_role', 'public.move_mechanic_job_internal(uuid,uuid,uuid,text,text,text,uuid,text,text,uuid,text)', 'execute')
      and not has_function_privilege('authenticated', 'public.claude_move_job_internal(uuid,uuid,text,text,text,uuid,text)', 'execute')
      and not has_function_privilege('authenticated', 'public.job_ready_by_message_internal(uuid)', 'execute'),
  'mover un trabajo por dentro no se le abre a nadie');
select ok(has_function_privilege('authenticated', 'public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid,text,text,uuid)', 'execute')
      and has_function_privilege('authenticated', 'public.claude_act_set_v1(uuid,text,boolean)', 'execute')
      and not has_function_privilege('anon', 'public.claude_act_set_v1(uuid,text,boolean)', 'execute'), 'la app mueve trabajos y prende tipos por su puerta');
select pg_temp.soy(2);
select throws_ok($$ select public.claude_act_set_v1(pg_temp.t(), 'approval', true) $$, '42501', null, 'el mecánico no prende lo que Claude hace solo');
select pg_temp.soy(1);
select throws_ok($$ select public.claude_act_set_v1(pg_temp.t(), 'pagar', true) $$, '22023', null, 'no existe un tipo para pagar');

-- ── 2. Apagado propone, y anota que lo habría hecho ────────────────────────
select pg_temp.soy(0);
select pg_temp.caso(1, 'ESPERANDO_APROBACION'), pg_temp.manda(1, 60), pg_temp.dice(1, 'cliente', 'dale, hágale', 30);
select is(pg_temp.lee(1, pg_temp.accion(1, 'aprobacion_presupuesto', 'dale, hágale')), 'approval:proposed', 'sin su interruptor, el sí escrito queda propuesto');
select is((select result->>'would' from public.chat_review_actions where job_id = pg_temp.id('a', 1)), 'act', 'y queda anotado que lo habría hecho');
select is(pg_temp.estado(1), 'ESPERANDO_APROBACION', 'el trabajo no se movió');
select pg_temp.soy(1);
select is((select a.value->>'on' from jsonb_array_elements(public.claude_act_set_v1(pg_temp.t(), 'approval', true)->'acts') a where a.value->>'type' = 'approval'), 'true',
  'el dueño lo prende y la pantalla lo muestra prendido');
select pg_temp.soy(0);

-- ── 3. El sí escrito ───────────────────────────────────────────────────────
select pg_temp.caso(2, 'ESPERANDO_APROBACION'), pg_temp.manda(2, 60), pg_temp.dice(2, 'cliente', 'ya dale', 30);
select is(pg_temp.lee(2, pg_temp.accion(2, 'aprobacion_presupuesto', 'ya dale')) || ' ' || pg_temp.estado(2), 'approval:applied COMENZAR', 'prendido, el sí al presupuesto que se le mandó lo pasa a Comenzar');
select is((select channel || ' ' || approved_total::bigint from public.mechanic_job_approvals where job_id = pg_temp.id('a', 2) and undone_at is null), 'whatsapp_text 24000', 'y la aprobación queda anotada con su total');
select is((select title from public.erp_notifications where tenant_id = pg_temp.t() and type = 'chat_review_actions'), 'Claude registró algo del chat con Camila 2', 'la campana suena por el sí');
select is((select public.claude_act_title_internal(action) from public.chat_review_actions action where job_id = pg_temp.id('a', 2)), 'Camila · aprobó $24.000, a COMENZAR', '«Automático» lo dice en una línea');

select pg_temp.caso(3, 'ESPERANDO_APROBACION'), pg_temp.manda(3, 60), pg_temp.dice(3, 'cliente', 'dale', 30);
update public.mechanic_job_items set product_name = 'Cambio de pastillas' where job_id = pg_temp.id('a', 3) and item_type = 'service';
select is(pg_temp.lee(3, pg_temp.accion(3, 'aprobacion_presupuesto', 'dale')), 'approval:proposed:presupuesto_cambio', 'el mismo total con otras líneas no es lo que aprobó');
select pg_temp.caso(4, 'ESPERANDO_APROBACION'), pg_temp.dice(4, 'cliente', 'sí, dale', 90), pg_temp.manda(4, 60);
select is(pg_temp.lee(4, pg_temp.accion(4, 'aprobacion_presupuesto', 'sí, dale')), 'approval:proposed:anterior_al_presupuesto', 'un sí de antes no aprueba lo que se mandó después');
select pg_temp.caso(5, 'ESPERANDO_APROBACION'), pg_temp.manda(5, 60), pg_temp.dice(5, 'cliente', 'Audio recibido', 30, '{}', 'file');
select is(pg_temp.lee(5, pg_temp.accion(5, 'aprobacion_presupuesto', 'Audio recibido')), 'approval:proposed:no_esta_escrito', 'un audio no aprueba solo');
select pg_temp.caso(6, 'ESPERANDO_APROBACION'), pg_temp.manda(6, 60), pg_temp.dice(6, 'cliente', 'ok dale', 30);
insert into public.chat_reviews (id, tenant_id, conversation_id, mode, state, from_sequence, to_sequence, dispatched_at, started_at)
select pg_temp.id('7', 6), pg_temp.t(), pg_temp.id('e', 6), 'act', 'running', 0, max(message_sequence), clock_timestamp(), clock_timestamp() from public.messages where conversation_id = pg_temp.id('e', 6);
select pg_temp.dice(6, 'cliente', 'espera, mejor no', 0);
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select public.finish_chat_review(pg_temp.id('7', 6), jsonb_build_object('resumen', 'x', 'acciones', jsonb_build_array(pg_temp.accion(6, 'aprobacion_presupuesto', 'ok dale'))), '{}', 'prueba', 0.01);
select pg_temp.soy(0);
select is((select state || ':' || (result->>'would') || ' ' || pg_temp.estado(6) from public.chat_review_actions where job_id = pg_temp.id('a', 6)),
  'proposed:siguieron_escribiendo ESPERANDO_APROBACION', 'si escribió otra cosa mientras Claude leía, no se mueve');
select pg_temp.caso(7, 'ESPERANDO_APROBACION'), pg_temp.dice(7, 'taller', 'te sale $24.000 con todo', 40), pg_temp.dice(7, 'cliente', 'hágale nomás', 30);
select is(pg_temp.lee(7, pg_temp.accion(7, 'aprobacion_presupuesto', 'hágale nomás')), 'approval:applied', 'también vale el precio que el taller le escribió, si es el de las líneas');
select pg_temp.caso(8, 'ESPERANDO_APROBACION'), pg_temp.dice(8, 'taller', 'te sale $20.000 con todo', 40), pg_temp.dice(8, 'cliente', 'hágale', 30);
select is(pg_temp.lee(8, pg_temp.accion(8, 'aprobacion_presupuesto', 'hágale')), 'approval:proposed:presupuesto_sin_enviar', 'y si le escribió otro precio, no');

-- ── 4. La fecha acordada ───────────────────────────────────────────────────
insert into public.company_settings (tenant_id, key, value, updated_at) select pg_temp.t(), 'claude_act_' || k, 'on', now() - interval '1 hour' from unnest(array['deadline', 'finish', 'start', 'deliver', 'ready_button']) k;
select pg_temp.caso(10, 'EN_CURSO'), pg_temp.dice(10, 'taller', 'el sábado a las 11 la tienes', 30);
select is(pg_temp.lee(10, pg_temp.accion(10, 'plazo', 'el sábado a las 11 la tienes', 'media', '{"plazo":"2031-03-08 11:00","plazo_acordado":"el sábado a las 11"}')), 'deadline:applied', 'una fecha que el taller dio queda en el trabajo');
select is(pg_temp.fecha(10), '2031-03-08 11:00', 'con su hora de Chile');
select pg_temp.dice(10, 'taller', 'mejor el lunes a las 12', 10);
select is(pg_temp.lee(10, pg_temp.accion(10, 'plazo', 'mejor el lunes a las 12', 'alta', '{"plazo":"2031-03-10 12:00","plazo_acordado":"el lunes"}')), 'deadline:proposed:ya_tiene_fecha', 'cambiar una fecha que sigue en pie lo decide una persona');

-- ── 5. «Ya está lista» ─────────────────────────────────────────────────────
select pg_temp.caso(20, 'EN_CURSO');
select pg_temp.soy(1);
select public.register_mechanic_job_approval_v1(pg_temp.id('a', 20), 'in_person', null, 'solo:si-20');
select pg_temp.soy(0);
select pg_temp.dice(20, 'taller', 'ya está lista tu bici', 20);
select is(pg_temp.lee(20, pg_temp.paso(20, 'terminar', 'ya está lista tu bici')) || ' ' || pg_temp.estado(20), 'finish:applied FINALIZADO', 'el taller le escribió que está lista: Terminado');
select is(pg_temp.factura(20) || ' ' || pg_temp.stock() || ' ' || pg_temp.cuadra(), 'confirmed 24000 1 9 true', 'con el sí del cliente, la factura sale como si lo moviera una persona: su asiento, su stock y el libro cuadra');
select is((select step || ' ' || step_source || ' ' || accounting_gate_result || ' ' || coalesce(actor_user_id::text, 'nadie') from public.mechanic_job_status_transitions where job_id = pg_temp.id('a', 20) order by occurred_at desc limit 1),
  'finish claude facturada nadie', 'la fila del cambio dice que fue Claude, no una persona');
insert into public.workshop_customer_notices (id, tenant_id, job_id, customer_id, kind, channel, source_id, source_at, actor_id, recipient, state, available_at, expires_at)
select pg_temp.id('6', 20), pg_temp.t(), pg_temp.id('a', 20), pg_temp.id('c', 20), 'ready', 'whatsapp', t.id, t.occurred_at, pg_temp.id('f', 1), '56900000020', 'pending', now(), now() + interval '1 day'
  from public.mechanic_job_status_transitions t where t.job_id = pg_temp.id('a', 20) order by t.occurred_at desc limit 1
on conflict do nothing;
select ok((select public.workshop_notice_told_by_person_internal(n.id, clock_timestamp()) from public.workshop_customer_notices n where n.job_id = pg_temp.id('a', 20) and n.kind = 'ready' and n.channel = 'whatsapp' limit 1),
  'el aviso automático de «lista» no sale: ya se lo escribieron');
select is((select state || ' ' || reason from public.workshop_customer_notices where job_id = pg_temp.id('a', 20) and kind = 'ready' and channel = 'whatsapp' limit 1), 'sent told_by_person', 'y queda dicho que fue por eso');

select pg_temp.caso(21, 'EN_CURSO'), pg_temp.dice(21, 'taller', 'terminé, pero el centrado pasaría a $12.000', 20);
select is(pg_temp.lee(21, pg_temp.paso(21, 'terminar', 'terminé, pero el centrado pasaría a $12.000'),
    pg_temp.accion(21, 'tarea', 'terminé, pero el centrado pasaría a $12.000', 'alta', '{"tarea_tipo":"cambio","tarea_titulo":"Cambiar el precio","lineas":[{"nombre":"Cambio de cadena","sku":"","cantidad":1,"precio":12000}]}')),
  'finish:proposed:precio_por_decidir cambio:proposed', 'terminó con otro precio: las dos cosas esperan, aunque Claude haya dicho el precio después');
select pg_temp.caso(22, 'EN_CURSO'), pg_temp.dice(22, 'cliente', 'ya está lista?', 20);
select is(pg_temp.lee(22, pg_temp.paso(22, 'terminar', 'ya está lista?')), 'finish:proposed:no_lo_dijo_el_taller', 'que lo pregunte el cliente no la termina');
select pg_temp.caso(23, 'EN_CURSO', 0), pg_temp.dice(23, 'taller', 'quedó lista', 20);
select is(pg_temp.lee(23, pg_temp.paso(23, 'terminar', 'quedó lista')), 'finish:proposed:sin_precio', 'sin precio, falta algo que anotar');
select pg_temp.caso(24, 'EN_CURSO'), pg_temp.dice(24, 'taller', 'la tuya ya está lista', 20);
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, status, status_id, created_by) values
  (pg_temp.id('a', 124), pg_temp.t(), 'SOLO-124', pg_temp.id('c', 24), pg_temp.id('b', 24), 'service', 'EN_CURSO', (select id from st where code = 'EN_CURSO'), pg_temp.id('f', 1));
select is(pg_temp.lee(24, pg_temp.paso(24, 'terminar', 'la tuya ya está lista')), 'finish:proposed:otra_bici', 'con dos bicis en el taller no se sabe cuál');
-- El sí lo leyó Claude y nadie tocó el trabajo entremedio: dos lecturas no se prueban entre ellas.
select pg_temp.dice(2, 'taller', 'está lista', 5);
select is(pg_temp.lee(2, pg_temp.paso(2, 'terminar', 'está lista')), 'finish:proposed:el_si_lo_leyo_claude', 'si el sí también lo leyó Claude, no factura sin que haya pasado una persona');
select pg_temp.soy(2);
select public.transition_mechanic_job_status_v2(pg_temp.id('a', 2), (select id from st where code = 'EN_CURSO'), 'solo:persona-2', p_step => 'start');
select pg_temp.soy(0);
select is((select step_source || ' ' || (actor_user_id = pg_temp.id('f', 2))::text from public.mechanic_job_status_transitions where job_id = pg_temp.id('a', 2) order by occurred_at desc limit 1), 'boton true',
  'el botón de la app sigue firmando como persona');
select pg_temp.dice(2, 'taller', 'ahora sí, lista para retirar', 0);
select is(pg_temp.lee(2, pg_temp.paso(2, 'terminar', 'ahora sí, lista para retirar')) || ' ' || pg_temp.estado(2), 'finish:applied FINALIZADO', 'con el mecánico entremedio, sí');

-- Alguien tocó el trabajo después del mensaje: manda esa persona (20261231124000).
select pg_temp.caso(26, 'EN_CURSO'), pg_temp.dice(26, 'taller', 'ya la terminamos', 20);
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity, unit_price, total_price, location_key)
values (pg_temp.t(), pg_temp.id('a', 26), 'Cámara', 'service', 1, 5000, 5000, 'none');
select is(pg_temp.lee(26, pg_temp.paso(26, 'terminar', 'ya la terminamos')) || ' ' || pg_temp.estado(26), 'finish:proposed:cambio_despues EN_CURSO', 'dijo que está lista y después le agregaron una línea: no factura sola');
select pg_temp.dice(26, 'taller', 'con la cámara nueva, está lista', 0);
select is(pg_temp.lee(26, pg_temp.paso(26, 'terminar', 'con la cámara nueva, está lista')) || ' ' || pg_temp.estado(26), 'finish:applied FINALIZADO', 'y si lo repite después del cambio, sí');
select pg_temp.caso(27, 'EN_CURSO'), pg_temp.dice(27, 'taller', 'quedó lista tu bici', 20);
delete from public.mechanic_job_items where job_id = pg_temp.id('a', 27) and item_type = 'service';
select is(pg_temp.lee(27, pg_temp.paso(27, 'terminar', 'quedó lista tu bici')), 'finish:proposed:cambio_despues', 'sacarle una línea también cuenta');
select pg_temp.caso(28, 'EN_CURSO'), pg_temp.dice(28, 'taller', 'lista, pasa cuando quieras', 20), pg_temp.caso(29, 'COMENZAR'), pg_temp.dice(29, 'taller', 'ya la estoy viendo', 20);
select pg_temp.soy(2);
select public.transition_mechanic_job_status_v2(pg_temp.id('a', 28), (select id from st where code = 'COMENZAR'), 'solo:antes-28', 'trabajo_pendiente'),
       public.transition_mechanic_job_status_v2(pg_temp.id('a', 29), (select id from st where code = 'EN_CURSO'), 'solo:antes-29a', p_step => 'start'),
       public.transition_mechanic_job_status_v2(pg_temp.id('a', 29), (select id from st where code = 'COMENZAR'), 'solo:antes-29b', 'error');
select pg_temp.soy(0);
select is((select bool_and(public.claude_act_touched_internal(pg_temp.t(), pg_temp.id('a', n), pg_temp_said.created_at, false)) from (values (28), (29)) j(n)
             join lateral (select created_at from public.messages where conversation_id = pg_temp.id('e', n) order by message_sequence desc limit 1) pg_temp_said on true), true, 'devolverla después del mensaje también es tocarla');

-- ── 6. Deshacer ────────────────────────────────────────────────────────────
update public.mechanic_job_status_transitions set occurred_at = occurred_at - interval '3 hours' where job_id = pg_temp.id('a', 20);
select is(pg_temp.deshace(20, 'finish') || ' ' || pg_temp.estado(20) || ' ' || pg_temp.factura(20), 'undone EN_CURSO draft 24000 0', 'horas después se deshace: vuelve a En curso y la factura a borrador, sin asiento');
select is(pg_temp.stock() || ' ' || pg_temp.cuadra(), '9 true', 'su cadena vuelve al stock (la otra sigue afuera) y el libro cuadra');
select is(pg_temp.modo('finish'), 'propose', 'tocó una factura: a la primera, ese tipo vuelve solo a proponer');
select is((select title from public.erp_notifications where tenant_id = pg_temp.t() and type = 'claude_act_rests'), 'Claude vuelve a proponer: «ya está lista»', 'y lo avisa');
select is(pg_temp.deshace(10, 'deadline') || ' ' || pg_temp.fecha(10) || ' ' || pg_temp.modo('deadline'), 'undone sin fecha on', 'una fecha deshecha una vez no apaga nada');

-- Con doce buenas entremedio siguen siendo dos de las últimas veinte.
insert into public.chat_review_actions
select (jsonb_populate_record(null::public.chat_review_actions, to_jsonb(action) || jsonb_build_object('id', gen_random_uuid(), 'state', 'applied',
          'undone_at', null, 'undone_by', null, 'applied_at', clock_timestamp() + make_interval(secs => n), 'result', action.result - 'undo_note'))).*
  from public.chat_review_actions action cross join generate_series(1, 13) n
 where action.job_id = pg_temp.id('a', 10) and action.state = 'undone' and action.kind = 'deadline';
select is(public.claude_act_rest_internal(pg_temp.t(), 'deadline')::text || ' ' || pg_temp.modo('deadline'), 'false on', 'una de catorce no la apaga');
update public.chat_review_actions set state = 'undone' where id = (select id from public.chat_review_actions where job_id = pg_temp.id('a', 10) and kind = 'deadline' and state = 'applied' order by applied_at desc limit 1);
select is(public.claude_act_rest_internal(pg_temp.t(), 'deadline')::text || ' ' || pg_temp.modo('deadline'), 'true propose', 'dos de las últimas veinte, aunque haya doce buenas entremedio, sí');
delete from public.chat_review_actions where job_id = pg_temp.id('a', 10) and kind = 'deadline' and applied_at > clock_timestamp();
delete from public.erp_notifications where tenant_id = pg_temp.t() and type = 'claude_act_rests' and data->>'type' = 'deadline';
update public.company_settings set value = 'on', updated_at = now() - interval '1 hour' where tenant_id = pg_temp.t() and key = 'claude_act_deadline';

-- Lo que ya siguió su camino no se devuelve: el trabajo queda donde está y la nota lo dice.
select pg_temp.soy(2);
select throws_ok($$ select public.transition_mechanic_job_status_v2(pg_temp.id('a', 20), (select id from st where code = 'FINALIZADO'), 'solo:tarde-20', null, null,
    (select id from public.mechanic_job_status_transitions where job_id = pg_temp.id('a', 20) and step_source = 'claude')) $$, 'P0001', null, 'una persona no deshace por la puerta de siempre lo que ya se deshizo');
select pg_temp.soy(0);
select pg_temp.caso(25, 'COMENZAR'), pg_temp.dice(25, 'taller', 'ya empecé', 20);
select is(pg_temp.lee(25, pg_temp.paso(25, 'empezar', 'ya empecé')), 'start:applied', 'otra que se movió sola');
select pg_temp.soy(2);
select public.transition_mechanic_job_status_v2(pg_temp.id('a', 25), (select id from st where code = 'FINALIZADO'), 'solo:sigue-25', p_step => 'finish');
select pg_temp.soy(0);
select is(pg_temp.deshace(25, 'start') || ' ' || pg_temp.estado(25), 'undone estado_cambiado_despues FINALIZADO', 'si alguien ya la terminó, deshacer no la devuelve');
update public.company_settings set value = 'on', updated_at = clock_timestamp() where tenant_id = pg_temp.t() and key = 'claude_act_start';

-- ── 7. «La estoy trabajando» ───────────────────────────────────────────────
select pg_temp.caso(30, 'COMENZAR'), pg_temp.dice(30, 'taller', 'ya la estoy trabajando', 20);
select is(pg_temp.lee(30, pg_temp.paso(30, 'empezar', 'ya la estoy trabajando')) || ' ' || pg_temp.estado(30), 'start:applied EN_CURSO', 'el taller dijo que la está trabajando: En curso');
select pg_temp.caso(31, 'ESPERANDO_APROBACION'), pg_temp.manda(31, 60), pg_temp.dice(31, 'taller', 'la estamos viendo', 20);
select is(pg_temp.lee(31, pg_temp.paso(31, 'empezar', 'la estamos viendo')), 'start:proposed:espera_el_si', 'no salta el sí que falta');
select pg_temp.caso(34, 'PENDIENTE'), pg_temp.dice(34, 'taller', 'en eso estamos', 20);
select is(pg_temp.lee(34, pg_temp.paso(34, 'empezar', 'en eso estamos')) || ' ' || pg_temp.estado(34), 'start:proposed:espera_el_si PENDIENTE', 'antes del sí, «en eso estamos» suele ser el diagnóstico');
select pg_temp.caso(35, 'PENDIENTE'), pg_temp.dice(35, 'taller', 'ya la estamos reparando', 20);
insert into public.mechanic_job_approvals (tenant_id, job_id, channel, approved_at, operation_key) values (pg_temp.t(), pg_temp.id('a', 35), 'in_person', now(), 'solo:si-35');
select is(pg_temp.lee(35, pg_temp.paso(35, 'empezar', 'ya la estamos reparando')) || ' ' || pg_temp.estado(35), 'start:applied EN_CURSO', 'con un sí en pie, sí empieza');
select pg_temp.soy(2);
select public.transition_mechanic_job_status_v2(pg_temp.id('a', 30), (select id from st where code = 'COMENZAR'), 'solo:vuelve-30', 'error');
select pg_temp.soy(0);
select public.claude_acts_follow_internal(pg_temp.t());
select is((select state || ' ' || (result->>'undo_note') from public.chat_review_actions where job_id = pg_temp.id('a', 30)), 'undone lo_devolvieron', 'si alguien lo devuelve a mano por error, cuenta igual que «Deshacer»');
select is(pg_temp.modo('start'), 'on', 'una vez no basta');
select pg_temp.caso(32, 'COMENZAR'), pg_temp.dice(32, 'taller', 'estoy en eso', 20);
select is(pg_temp.lee(32, pg_temp.paso(32, 'empezar', 'estoy en eso')) || ' ' || pg_temp.deshace(32, 'start') || ' ' || pg_temp.modo('start'), 'start:applied undone propose', 'a la segunda vuelve a proponer');
select pg_temp.caso(33, 'COMENZAR'), pg_temp.dice(33, 'taller', 'ya partí con ella', 20);
select is(pg_temp.lee(33, pg_temp.paso(33, 'empezar', 'ya partí con ella')) || ' ' || pg_temp.estado(33), 'start:proposed COMENZAR', 'y desde ahí sólo propone');

-- ── 8. «Ya la retiré» ──────────────────────────────────────────────────────
select pg_temp.dice(2, 'cliente', 'ya la tengo, quedó súper', 0);
select is(pg_temp.lee(2, pg_temp.paso(2, 'entregado', 'ya la tengo, quedó súper')), 'deliver:proposed:debe', 'se la llevó y debe: es una pregunta');
select pg_temp.soy(1);
insert into public.sales_payments (tenant_id, invoice_id, payment_method_id, amount, date)
select pg_temp.t(), job.invoice_id, (select id from public.payment_methods where tenant_id = pg_temp.t() and code = 'cash' limit 1), 24000, now() from public.mechanic_jobs job where job.id = pg_temp.id('a', 2);
select pg_temp.soy(0);
select pg_temp.dice(2, 'cliente', 'pasan perfecto los cambios, gracias', 0);
select is(pg_temp.lee(2, pg_temp.paso(2, 'entregado', 'pasan perfecto los cambios, gracias')) || ' ' || pg_temp.estado(2), 'deliver:applied ENTREGADO', 'pagada entera, queda Entregada');
select is(pg_temp.cuadra(), true, 'y el libro sigue cuadrado');

-- ── 9. El botón «Lista para retiro» ────────────────────────────────────────
create function pg_temp.avisa(p_n integer, p_who text default 'taller') returns text language sql as $$
  select public.job_ready_by_message_internal(pg_temp.dice(p_n, p_who, 'Hola, tu bicicleta está lista para retiro', 0, '{"template_name":"bicicleta_lista_retiro"}')) $$;
select pg_temp.caso(40, 'COMENZAR'), pg_temp.caso(41, 'EN_CURSO'), pg_temp.caso(42, 'EN_CURSO', 0);
select is(pg_temp.avisa(40) || ' ' || pg_temp.estado(40), 'terminado FINALIZADO', 'apretar «Lista para retiro» deja el trabajo en Terminado');
select is((select step_source || ' ' || (actor_user_id = pg_temp.id('f', 2))::text || ' ' || accounting_gate_result from public.mechanic_job_status_transitions where job_id = pg_temp.id('a', 40) order by occurred_at desc limit 1),
  'accion true sin_si', 'a nombre de quien lo apretó; sin el sí del cliente no se factura');
select is(pg_temp.avisa(40), 'ya_estaba', 'avisar de nuevo no hace nada');
select is(pg_temp.avisa(41, 'erp') || ' ' || pg_temp.estado(41), 'no_es_ese_aviso EN_CURSO', 'lo que manda el ERP solo no termina un trabajo');
select is(pg_temp.avisa(42) || ' ' || pg_temp.avisa(24), 'sin_precio otra_bici', 'sin precio o con dos bicis, lo marca una persona');
-- El mensaje sólo despierta a la pasada de cada minuto: no espera a la factura ni se cae con ella.
create function pg_temp.pasa() returns integer language plpgsql as $$
begin
  delete from public.work_wakeups where worker <> 'ready_button';
  return public.run_due_work_v1();
end $$;
select pg_temp.caso(43, 'EN_CURSO'), pg_temp.caso(44, 'EN_CURSO'), pg_temp.caso(45, 'ESPERANDO_APROBACION');
delete from public.work_wakeups;
select pg_temp.dice(43, 'cliente', '¿está lista?', 0), pg_temp.dice(43, 'taller', 'hoy la vemos', 0);
select is((select count(*)::integer from public.work_wakeups where worker = 'ready_button'), 0, 'un mensaje cualquiera no despierta a nadie');
select pg_temp.dice(43, 'taller', 'Hola, tu bicicleta está lista para retiro', 0, '{"template_name":"bicicleta_lista_retiro"}');
select is((select count(*)::integer from public.work_wakeups where worker = 'ready_button') || ' ' || pg_temp.estado(43), '1 EN_CURSO', 'el aviso se guarda y sólo anota que hay algo que mirar');
select is(pg_temp.pasa() || ' ' || pg_temp.estado(43), '1 FINALIZADO', 'y al minuto el trabajo está en Terminado');
select is((select sources::text || ' ' || (outcome->>'moved') || ' ' || unannounced::text from public.work_runs where worker = 'ready_button' order by id desc limit 1), '{write} 1 false', 'queda anotado en la pasada');
select pg_temp.soy(2);
select public.transition_mechanic_job_status_v2(pg_temp.id('a', 43), (select id from st where code = 'EN_CURSO'), 'solo:vuelve-43', 'trabajo_pendiente');
select pg_temp.soy(0);
insert into public.work_wakeups (worker, source) values ('ready_button', 'heartbeat');
select is(pg_temp.pasa() || ' ' || pg_temp.estado(43), '1 EN_CURSO', 'si alguien lo devolvió después del aviso, manda esa persona');
select is(pg_temp.avisa(44), 'terminado', '(otra que se avisa)');
update public.mechanic_job_status_transitions set occurred_at = occurred_at - interval '3 hours' where job_id = pg_temp.id('a', 44);
select pg_temp.soy(1);
select is((select public.transition_mechanic_job_status_v2(pg_temp.id('a', 44), (select id from st where code = 'EN_CURSO'), 'solo:deshace-44',
             p_undoes_transition_id => (select id from public.mechanic_job_status_transitions where job_id = pg_temp.id('a', 44) and step_source = 'accion')) is not null)::text || ' ' || pg_temp.estado(44),
  'true EN_CURSO', '«Deshacer» sirve también tres horas después');
select pg_temp.soy(0);
delete from public.work_wakeups;
insert into public.work_wakeups (worker, source) values ('ready_button', 'heartbeat');
select pg_temp.pasa();
select is(pg_temp.estado(44) || ' ' || (select count(*) from public.work_runs where worker = 'ready_button' and unannounced), 'EN_CURSO 0',
  'lo que alguien deshizo no se mueve de nuevo, ni la pasada de respaldo lo cuenta como algo que nadie avisó');
select public.move_mechanic_job_internal(pg_temp.t(), pg_temp.id('a', 45), (select id from st where code = 'COMENZAR'), 'solo:boton-45', p_step => 'approve', p_step_source => 'accion');
select is((select (item->>'type') || ' ' || (item ? 'undo_id')::text from public.claude_did_internal(pg_temp.t(), now() - interval '1 hour') where item->>'job_id' = pg_temp.id('a', 45)::text),
  'approved false', 'el sí del cliente con su botón se ve, y no se ofrece deshacerlo');
select public.claude_acts_follow_internal(pg_temp.t());
select is(pg_temp.modo('ready_button'), 'on', 'lo devolvieron una vez desde que se prendió: sigue');
select pg_temp.caso(47, 'EN_CURSO');
create temp table aviso on commit drop as select pg_temp.dice(47, 'taller', 'Hola, tu bicicleta está lista para retiro', 0, '{"template_name":"bicicleta_lista_retiro"}') as id;
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity, unit_price, total_price, location_key, created_at, updated_at)
values (pg_temp.t(), pg_temp.id('a', 47), 'Cámara', 'service', 1, 5000, 5000, 'none', clock_timestamp(), clock_timestamp());
select is((select public.job_ready_by_message_internal(id) from aviso) || ' ' || pg_temp.estado(47), 'cambio_despues EN_CURSO', 'avisó y siguió editando las líneas: la termina una persona');
select pg_temp.caso(46, 'EN_CURSO'), pg_temp.avisa(46);
select pg_temp.soy(2);
select public.transition_mechanic_job_status_v2(pg_temp.id('a', 46), (select id from st where code = 'EN_CURSO'), 'solo:vuelve-46', 'error');
select pg_temp.soy(0);
select public.claude_acts_follow_internal(pg_temp.t());
select is(pg_temp.modo('ready_button'), 'propose', 'a la segunda, el aviso vuelve a no tocar el trabajo');
-- ── Pagó en el local una bici lista (20261231820000) ───────────────────────
insert into public.company_settings (tenant_id, key, value, updated_at) values (pg_temp.t(), 'claude_act_paid_gone', 'on', now() - interval '5 hours');
-- Terminada hace una hora, con su factura; y se paga hace tantos minutos.
create function pg_temp.lista(p_n integer) returns void language plpgsql as $$
begin
  perform pg_temp.caso(p_n, 'EN_CURSO');
  perform pg_temp.soy(2);
  perform public.transition_mechanic_job_status_v2(pg_temp.id('a', p_n), (select id from st where code = 'FINALIZADO'), 'solo:lista-' || p_n,
            p_step => 'finish', p_approval_channel => 'in_person');
  perform pg_temp.soy(0);
  update public.mechanic_job_status_transitions set occurred_at = occurred_at - interval '1 hour' where job_id = pg_temp.id('a', p_n);
  update public.mechanic_jobs set status_updated_at = clock_timestamp() - interval '1 hour' where id = pg_temp.id('a', p_n);
end $$;
create function pg_temp.paga(p_n integer, p_minutes integer, p_medio text default 'card_debit', p_monto numeric default 24000) returns uuid language sql as $$
  insert into public.sales_payments (tenant_id, invoice_id, payment_method_id, amount, date, created_at)
  select pg_temp.t(), job.invoice_id, (select id from public.payment_methods where tenant_id = pg_temp.t() and code = p_medio limit 1), p_monto, now(), clock_timestamp() - make_interval(mins => p_minutes)
    from public.mechanic_jobs job where job.id = pg_temp.id('a', p_n) returning id $$;
insert into public.payment_methods (tenant_id, code, name, is_active)
select pg_temp.t(), v.code, v.name, true from (values ('card_debit', 'Tarjeta de débito'), ('transfer', 'Transferencia')) v(code, name)
 where not exists (select 1 from public.payment_methods m where m.tenant_id = pg_temp.t() and m.code = v.code);
create function pg_temp.pendiente(p_n integer) returns text language sql as $$
  select case when pending.due_at <= clock_timestamp() then 'toca' else 'espera' end from public.paid_gone_pending_internal(clock_timestamp()) pending where pending.job_id = pg_temp.id('a', p_n) $$;
select pg_temp.lista(n) from generate_series(60, 67) n;
select pg_temp.paga(60, 25), pg_temp.paga(61, 5), pg_temp.paga(62, 25, 'transfer'), pg_temp.paga(63, 25, 'cash', 10000), pg_temp.paga(64, 25), pg_temp.paga(65, 25), pg_temp.paga(66, 90), pg_temp.paga(67, 25);
select pg_temp.dice(64, 'cliente', 'ya voy', 10);
select pg_temp.soy(2);
select public.transition_mechanic_job_status_v2(pg_temp.id('a', 65), (select id from st where code = 'EN_CURSO'), 'solo:vuelve-65', 'trabajo_pendiente');
select pg_temp.soy(0);
select is(pg_temp.pendiente(60), 'toca', 'pagó con tarjeta hace 25 minutos una bici lista: toca');
select is(pg_temp.pendiente(61), 'espera', 'hace cinco: todavía la puede marcar quien le cobró');
select is(pg_temp.pendiente(62), null, 'una transferencia se hace desde la casa');
select is(pg_temp.pendiente(63), null, 'un abono no es el pago entero');
select is(pg_temp.pendiente(64), null, 'escribió después de pagar: puede venir en camino');
select is(pg_temp.pendiente(65), null, 'alguien la movió después: manda esa persona');
select is(pg_temp.pendiente(66), null, 'la pagó antes de que estuviera lista');
delete from public.work_wakeups;
insert into public.work_wakeups (worker, source) values ('paid_gone', 'heartbeat');
select public.run_due_work_v1();
select is(pg_temp.estado(60) || ' ' || pg_temp.estado(61) || ' ' || pg_temp.estado(62) || ' ' || pg_temp.estado(64), 'ENTREGADO FINALIZADO FINALIZADO FINALIZADO', 'la pasada entrega sólo la que toca');
select is((select (change_actor->>'kind') || ' ' || (change_actor->>'source') || ' ' || step_source || ' ' || (actor_user_id is null)::text from public.mechanic_job_status_transitions
            where job_id = pg_temp.id('a', 60) order by occurred_at desc limit 1), 'system rule accion true', 'firmada por la regla, no por una persona');
select is((select (item->>'type') || ' ' || (item->>'title') || ' ' || (item ? 'undo_id')::text from public.claude_did_internal(pg_temp.t(), now() - interval '1 hour') where item->>'job_id' = pg_temp.id('a', 60)::text),
  'paid_gone Camila · pagó en el local, a Entregado true', 'se ve en «Automático», con «Deshacer»');
select is(public.paid_gone_run_internal(clock_timestamp()) ->> 'moved', '0', 'una sola vez');
select ok(pg_temp.cuadra(), 'y la contabilidad sigue cuadrada');
-- La marca del estado ofrece deshacerlo ahí mismo (20261231830000).
create function pg_temp.marca(p_n integer) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  perform pg_temp.soy(1);
  v := public.change_marks_v1('job', array[pg_temp.id('a', p_n)::text], array['status']) #> array[pg_temp.id('a', p_n)::text, 'status'];
  perform pg_temp.soy(0);
  return v;
end $$;
select is((select (m#>>'{actor,kind}') || ' ' || (m->>'what') || ' ' || (m->>'undo_id' = 'status:' || (select t.id from public.mechanic_job_status_transitions t
            where t.job_id = pg_temp.id('a', 60) and t.step_source = 'accion'))::text from pg_temp.marca(60) m), 'system deliver true', 'la marca del estado trae con qué deshacerlo');
select is(coalesce(pg_temp.marca(61)->>'undo_id', 'nada'), 'nada', 'lo que movió una persona no se deshace desde la marca');
update public.mechanic_job_status_transitions set occurred_at = occurred_at - interval '3 hours' where job_id = pg_temp.id('a', 60);
select pg_temp.soy(1);
select is((select public.transition_mechanic_job_status_v2(pg_temp.id('a', 60), (select id from st where code = 'FINALIZADO'), 'solo:deshace-60',
             p_undoes_transition_id => (select id from public.mechanic_job_status_transitions where job_id = pg_temp.id('a', 60) and step_source = 'accion')) is not null)::text || ' ' || pg_temp.estado(60),
  'true FINALIZADO', 'se deshace también tres horas después');
select pg_temp.soy(0);
select is(coalesce(pg_temp.pendiente(60), 'nada'), 'nada', 'lo que alguien deshizo no se mueve de nuevo');
select public.claude_acts_follow_internal(pg_temp.t());
select is(pg_temp.modo('paid_gone'), 'propose', 'le mandó el comprobante al cliente: con una deshecha vuelve a proponer');
select pg_temp.lista(68), pg_temp.paga(68, 25);
select is(coalesce(pg_temp.pendiente(68), 'nada'), 'nada', 'y apagada no toca ninguna otra');

select pg_temp.soy(1);
select public.chat_review_set_mode_v1(pg_temp.t(), 'shadow');
select pg_temp.soy(0);
select is(pg_temp.avisa(41) || ' ' || pg_temp.estado(41), 'apagado EN_CURSO', '«Sólo propone» corta todo, también esto');

-- ── 10. Lo que se lee ──────────────────────────────────────────────────────
select is((select string_agg((item->>'type') || ' ' || (item->>'title'), ' | ' order by at) from public.claude_did_internal(pg_temp.t(), now() - interval '1 hour')
            where item->>'job_id' in (pg_temp.id('a', 2)::text, pg_temp.id('a', 40)::text)),
  'approval Camila · aprobó $24.000, a COMENZAR | finish Camila · a Finalizado | deliver Camila · a Entregado | ready_button Camila · avisada, a Finalizado',
  '«Automático» dice de quién es y qué pasó, también lo que movió el botón del taller');
select ok((select bool_and(item ? 'undo_id') from public.claude_did_internal(pg_temp.t(), now() - interval '1 hour') where item->>'type' <> 'approved'), 'y cada fila trae con qué deshacerla');
select pg_temp.soy(1);
create temp table ov on commit drop as select a.value from jsonb_array_elements(public.chat_review_overview_v1(pg_temp.t())->'acts') a;
select is((select string_agg((value->>'type') || ' ' || (value->>'done') || coalesce('-' || (value->>'undone'), ''), ', ') from ov),
  'ready_button 4-3, approval 2, deadline 1-1, start 4-3, finish 3-1, paid_gone 2-1, deliver 1', 'cada tipo dice cuántas hizo y cuántas se deshicieron');
select is((select string_agg((value->>'type') || ' ' || coalesce(value->>'recent', '-') || coalesce(' ' || (value->>'rested'), ''), ', ') from ov),
  'ready_button 0100 true, approval 11, deadline 0, start 0010 true, finish 011 true, paid_gone 01 true, deliver 1', 'sus últimas veinte, de la más antigua a la más nueva, y si se apagó sola');
select is((select string_agg(value->>'type', ', ') from ov where (value->>'rested_at')::timestamptz > now() - interval '1 minute'), 'ready_button, start, finish, paid_gone', 'y desde cuándo');
select is((select public.claude_act_set_v1(pg_temp.t(), 'finish', true)->>'mode' || ' ' || pg_temp.modo('finish')), 'shadow on', 'el dueño lo vuelve a prender cuando quiera');
select is((select coalesce(a.value->>'rested', 'no') || ' ' || coalesce(a.value->>'rested_at', 'no') from jsonb_array_elements(public.chat_review_overview_v1(pg_temp.t())->'acts') a where a.value->>'type' = 'finish'), 'no no', 'prendido de nuevo, ya no lo dice');
select * from finish();
rollback;
