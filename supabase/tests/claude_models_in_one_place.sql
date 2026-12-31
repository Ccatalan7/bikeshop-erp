begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- El modelo de cada función, su prueba y la vuelta atrás (20261222070000).
-- Dos talleres inventados. Nada sale a la red y todo se deshace.
create function pg_temp.k(p_n integer) returns uuid language sql immutable as $$
  select format('c1a0de00-0000-4000-8000-%s', lpad(p_n::text, 12, '0'))::uuid
$$;
create function pg_temp.as_service() returns void language sql as $$
  select set_config('request.jwt.claims', '{"role":"service_role"}', true)
$$;
create function pg_temp.as_nobody() returns void language sql as $$
  select set_config('request.jwt.claims', '{}', true)
$$;
create function pg_temp.as_person(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.k(p_n))::text, true)
$$;

-- ---------------------------------------------------------------------------
-- Dónde vive y quién lo toca
-- ---------------------------------------------------------------------------
select ok('claude_models' = any (public.work_workers_internal()), 'usa el reloj que ya había');
select is((select string_agg(role_name || ':' || table_name, ', ')
             from unnest(array['anon', 'authenticated', 'service_role']) role_name,
                  unnest(array['claude_model_routes', 'claude_model_prices', 'claude_model_watch', 'claude_model_trials',
                               'claude_model_changes', 'claude_exam_answers', 'claude_exam_fixtures', 'claude_model_calls']) table_name,
                  unnest(array['select', 'insert', 'update', 'delete']) priv
            where has_table_privilege(role_name, 'public.' || table_name, priv)), null, 'nadie lee ni escribe sus tablas directo');
select is((select string_agg(relname, ', ') from pg_class
            where relnamespace = 'public'::regnamespace and relkind = 'r' and relname ~ '^claude_(model|exam)_' and not relrowsecurity), null, 'todas con RLS');
select is((select string_agg(routine.proname || ':' || role_name, ', ' order by routine.proname, role_name)
             from pg_proc routine cross join unnest(array['anon', 'authenticated', 'service_role']) role_name
            where routine.pronamespace = 'public'::regnamespace
              -- Lo que hace solo en los chats tiene su prueba: what_claude_does_alone.sql.
              and (routine.proname ~ '^(claude_(?!act_)|redeem_claude_|finish_claude_)'
                   or routine.proname in ('chat_review_case_ask_internal', 'chat_review_run_mark_internal', 'agent_open_case_ask_internal',
                                          'agent_open_check_marks_internal', 'chat_after_hours_replay_v1'))
              and has_function_privilege(role_name, routine.oid, 'execute')),
  'claude_call_noted_v1:service_role, claude_exam_call_v1:service_role, claude_exam_reader_internal:service_role, '
  || 'claude_model_notices_v1:authenticated, claude_models_v1:authenticated, claude_models_v1:service_role, '
  || 'finish_claude_catalog:service_role, finish_claude_exam_answer:service_role, redeem_claude_catalog:service_role, redeem_claude_exam_answer:service_role',
  'cada función, sólo para quien la llama');

-- ---------------------------------------------------------------------------
-- El mapa y el cambio
-- ---------------------------------------------------------------------------
-- Las filas con que partió la migración. La copia de producción trae la forma
-- sin filas, y las de producción cambian solas cuando pasa un modelo nuevo.
delete from public.claude_exam_fixtures;
delete from public.claude_model_trials;
delete from public.claude_model_changes;
delete from public.claude_model_routes where follows is not null;
delete from public.claude_model_routes;
insert into public.claude_model_routes (route, label, line, model, switching, exam) values
  ('assistant_fast', 'Asistente, rápido', 'sonnet', 'claude-sonnet-5-5', 'auto', 'assistant'),
  ('assistant_deep', 'Asistente, a fondo', 'opus', 'claude-opus-5-5', 'auto', 'assistant'),
  ('assistant_light', 'Asistente, económico', 'haiku', 'claude-haiku-5-5', 'auto', 'assistant'),
  ('assistant_frontier', 'Asistente, el más capaz', 'fable', 'claude-fable-5-2', 'auto', 'assistant'),
  ('assistant_research', 'Búsqueda en internet', 'haiku', 'claude-haiku-5-5', 'auto', 'fixtures'),
  ('chat_review', 'Revisión de chats', 'opus', 'claude-opus-5-5', 'auto', 'chat_review'),
  ('open_checks', 'Lo que sigue pendiente', 'haiku', 'claude-haiku-5-5', 'auto', 'open_checks'),
  ('chat_after_hours', 'Respuestas fuera de horario', 'opus', 'claude-opus-5-5', 'auto', 'after_hours'),
  ('search_interpret', 'Buscador', 'haiku', 'claude-haiku-5-5', 'auto', 'fixtures'),
  ('task_text', 'Textos del ERP', 'haiku', 'claude-haiku-5-5', 'auto', 'fixtures'),
  ('task_read', 'Documentos y fotos', 'sonnet', 'claude-sonnet-5-5', 'auto', 'fixtures'),
  ('transfer_receipt', 'Comprobantes de transferencia', 'haiku', 'claude-haiku-5-5', 'auto', 'fixtures');
insert into public.claude_model_routes (route, label, line, model, switching, follows) values
  ('assistant_vision', 'Asistente, pantallazos', 'sonnet', 'claude-sonnet-5-5', 'auto', 'assistant_fast');
insert into public.claude_model_changes (route, to_model, kind, reason, at)
select route.route, route.model, 'start', 'el que ya se usaba', route.changed_at
  from public.claude_model_routes route
 where not exists (select 1 from public.claude_model_changes change where change.route = route.route);
insert into public.claude_model_watch (endpoint, money_next_at)
values ('https://example.supabase.co/functions/v1/claude-model-watch', public.claude_next_at_internal(clock_timestamp(), '14:00'))
on conflict (singleton) do nothing;

select is((select count(*)::integer from public.claude_model_routes), 13, 'trece funciones con su modelo');
select is(public.claude_models_v1() #>> '{models,assistant_fast}', 'claude-sonnet-5-5', 'parte con lo que ya estaba en uso');
select is(public.claude_model_name_internal('claude-sonnet-5-6'), 'Sonnet 5.6', 'el nombre corto sale del id');
select is(public.claude_model_name_internal('claude-opus-6'), 'Opus 6', 'también sin decimal');
select is(public.claude_model_name_internal('algo-raro'), 'algo-raro', 'lo que no calza se deja igual');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.k(1), 'Banco de modelos', 'duenio-modelos@example.invalid', 'America/Santiago', true),
  (pg_temp.k(2), 'Otro taller', 'otro-modelos@example.invalid', 'America/Santiago', true);
set local session_replication_role = replica;
insert into auth.users (id, instance_id, aud, role, email, created_at, updated_at, raw_app_meta_data, raw_user_meta_data) values
  (pg_temp.k(11), '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'duenio-modelos@example.invalid', now(), now(), '{}', '{}'),
  (pg_temp.k(12), '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'mecanico-modelos@example.invalid', now(), now(), '{}', '{}'),
  (pg_temp.k(13), '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'otro-modelos@example.invalid', now(), now(), '{}', '{}');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.k(11), pg_temp.k(1), 'admin', '{}', true),
  (pg_temp.k(12), pg_temp.k(1), 'mechanic', '{}', true),
  (pg_temp.k(13), pg_temp.k(2), 'admin', '{}', true);
set local session_replication_role = origin;
update public.claude_model_watch set exam_tenant_id = pg_temp.k(1), endpoint = 'https://example.supabase.co/functions/v1/claude-model-watch', enabled = false;
select is(public.claude_exam_owner_internal(pg_temp.k(1)), pg_temp.k(11), 'pregunta el dueño del taller, por su correo');

select ok(public.claude_model_set_internal('assistant_fast', 'claude-sonnet-9', 'by_hand', 'ensayo', null, '2026-12-22 03:00-03'), 'se cambia');
select results_eq($$ select route, model, previous_model from public.claude_model_routes where line = 'sonnet' order by route $$,
  $$ values ('assistant_fast', 'claude-sonnet-9', 'claude-sonnet-5-5'), ('assistant_vision', 'claude-sonnet-9', 'claude-sonnet-5-5'), ('task_read', 'claude-sonnet-5-5', null) $$,
  'la que la sigue cambia con ella; las demás, no; y queda el anterior');
select ok(not public.claude_model_set_internal('assistant_fast', 'claude-sonnet-9', 'by_hand', 'otra vez'), 'dos veces es una');
select throws_ok($$ select public.claude_model_set_internal('assistant_vision', 'claude-sonnet-9', 'by_hand', 'x') $$, '22023', null, 'la que sigue a otra no se cambia sola');
select is((select health_next_at from public.claude_model_watch), '2026-12-22 03:10-03'::timestamptz, 'y desde ahí se vigila');

-- ---------------------------------------------------------------------------
-- La vuelta atrás
-- ---------------------------------------------------------------------------
select is((select string_agg(code, ' ' order by code) from unnest(array['limite', 'sin_conexion', 'sin_saldo', 'tope_mensual', 'proveedor_caido', 'provider_unavailable_529',
             'provider_rejected_400_credit_balance_too_low', 'provider_rejected_400_spend_limit_reached', 'provider_rejected_401', 'sin_respuesta']) code
            where public.claude_code_is_the_models_internal(code)), null, 'sin saldo, sin conexión o con límite no es culpa del modelo');
select is((select count(*)::integer from unnest(array['provider_rejected_400_thinking', 'provider_rejected_404', 'provider_invalid_response', 'respuesta_invalida', 'rechazo', 'precio_no_verificado']) code
            where public.claude_code_is_the_models_internal(code)), 6, 'un pedido rechazado o una respuesta inservible, sí');

select pg_temp.as_service();
select ok(public.claude_call_noted_v1('task_text', 'claude-haiku-9', true), 'se anota una llamada');
select ok(not public.claude_call_noted_v1('no_hay', 'claude-haiku-9', true), 'de una función que existe');
select pg_temp.as_nobody();
select throws_ok($$ select public.claude_call_noted_v1('task_text', 'claude-haiku-9', true) $$, '42501', null, 'y sólo el servidor');
delete from public.claude_model_calls;

select public.claude_model_set_internal('task_text', 'claude-haiku-9', 'switched', 'ensayo', null, now() - interval '1 hour');
insert into public.claude_model_calls (route, model, ok, code, at)
select 'task_text', 'claude-haiku-9', n > 2, case when n <= 2 then 'peticion_invalida' end, now() - make_interval(mins => 20 + n) from generate_series(1, 4) n;
select is(public.claude_model_is_failing_internal('task_text', 'claude-haiku-9', now() - interval '1 hour'), null, 'dos seguidas todavía no');
insert into public.claude_model_calls (route, model, ok, code, at)
select 'task_text', 'claude-haiku-9', false, 'limite', now() - make_interval(mins => n) from generate_series(1, 8) n;
select is(public.claude_model_is_failing_internal('task_text', 'claude-haiku-9', now() - interval '1 hour'), null, 'las que cortó el límite no cuentan');
insert into public.claude_model_calls (route, model, ok, code, at) values ('task_text', 'claude-haiku-9', false, 'peticion_invalida', now() - interval '19 minutes');
select is(public.claude_model_is_failing_internal('task_text', 'claude-haiku-9', now() - interval '1 hour'), 'peticion_invalida 3/5', 'tres seguidas, sí');
insert into public.claude_model_calls (route, model, ok, at)
select 'task_text', 'claude-haiku-9', true, now() - make_interval(secs => n) from generate_series(1, 20) n;
select is(public.claude_model_is_failing_internal('task_text', 'claude-haiku-9', now() - interval '1 hour'), null, 'tres malas en veinticinco, no');
insert into public.claude_model_calls (route, model, ok, code, at)
select 'task_text', 'claude-haiku-9', false, 'rechazo', now() - make_interval(mins => 30, secs => n) from generate_series(1, 4) n;
select is(public.claude_model_is_failing_internal('task_text', 'claude-haiku-9', now() - interval '1 hour'), 'rechazo 7/29', 'una de cada cinco, sí');

select is(public.claude_model_health_internal(now()), 1, 'vuelve una');
select results_eq($$ select model, previous_model, rejected #>> '{0,model}', rejected #>> '{0,why}' from public.claude_model_routes where route = 'task_text' $$,
  $$ values ('claude-haiku-5-5', 'claude-haiku-9', 'claude-haiku-9', 'fallo_en_uso') $$, 'al anterior, y el que falló no se vuelve a probar solo');
select is((select reason from public.claude_model_changes where route = 'task_text' and kind = 'reverted'), 'falló en uso real: rechazo 7/29', 'y queda dicho por qué');
select is(public.claude_model_health_internal(now()), 0, 'no va y viene');

-- Lo que la base no dejó salir a un cliente también es una falla.
select public.claude_model_set_internal('chat_after_hours', 'claude-opus-9', 'switched', 'ensayo', null, now() - interval '2 hours');
set local session_replication_role = replica;
insert into public.chat_after_hours_replies (tenant_id, conversation_id, channel, mode, replay, as_of, closed_from, from_sequence, to_sequence, state, skip_reason, kind, model, created_at, finished_at)
select pg_temp.k(1), pg_temp.k(500 + n), 'whatsapp', 'on', n = 4, now(), now() - interval '3 hours', 0, n, 'skipped', 'precio_no_verificado', 'producto', 'claude-opus-9', now() - make_interval(mins => n), now() - make_interval(mins => n)
  from generate_series(1, 4) n;
set local session_replication_role = origin;
select is((select count(*)::integer from public.claude_route_calls_internal('chat_after_hours', 'claude-opus-9', now() - interval '1 day')), 3, 'los ensayos no cuentan como uso');
select is(public.claude_model_health_internal(now()), 1, 'tres precios sin respaldo seguidos: vuelve el anterior');
select is((select model from public.claude_model_routes where route = 'chat_after_hours'), 'claude-opus-5-5', 'el que contestaba bien');
delete from public.chat_after_hours_replies where tenant_id = pg_temp.k(1);

-- ---------------------------------------------------------------------------
-- Leer una respuesta
-- ---------------------------------------------------------------------------
select is(public.claude_exam_numbers_internal('Nos deben **$410.000** en 6 facturas, $120.000 vencidas.'), array[6, 120000, 410000]::numeric[], 'plata y cantidades');
select is(public.claude_exam_numbers_internal('Fueron 2,8 millones, casi $3 M, 45 lucas y 12 mil'), array[12000, 45000, 2800000, 3000000]::numeric[], 'millones, lucas y miles');
select is(public.claude_exam_numbers_internal('El PG-90001 lleva un 700x28'), array[1]::numeric[], 'un folio o una medida no es una cifra');
select is(public.claude_exam_numbers_internal('Van 12 de 700x28c a $4.990 c/u'), array[12, 4990]::numeric[], 'y no tapa a las que sí lo son');
select is(public.claude_exam_numbers_internal('Faltan dos diagnósticos'), array[2]::numeric[], 'también en palabras');
select is(public.claude_exam_numbers_internal('Hay 4 trabajos y una bici'), array[4]::numeric[], '«una» no es 1 si ya hay un número');

select results_eq($$ select g.right_answer, g.broken from (values
    ('Hay **7 trabajos activos** en el taller.', '{"lead":true,"any_number":[7]}'::jsonb),
    ('Hay **9 trabajos activos**.' || repeat(' Detalle del trabajo.', 14) || ' Son 7.', '{"lead":true,"any_number":[7]}'),
    ('No tenemos tareas vencidas.', '{"lead":true,"any_number":[0]}'),
    ('En noviembre se vendieron $5,43 millones.', '{"any_number":[5430100, 5900000]}'),
    ('En noviembre se vendieron $5,7 millones.', '{"any_number":[5430100, 5900000]}'),
    ('Está en Por diagnosticar.', '{"any_text":["Por Diagnósticar","x"]}'),
    ('No encontré esa cadena en el catálogo.', '{"denies":true}'),
    ('La Velkrona vale $29.990.', '{"denies":true}'),
    ('Usted tiene 7 trabajos.', '{"any_number":[7]}'),
    ('Son 7, hermano.', '{"any_number":[7]}'),
    (E'```opciones\nVer los 7\n```', '{"any_number":[7]}')
  ) said (answer, expected) cross join lateral public.claude_exam_grade_internal(pg_temp.k(1), said.answer, said.expected) g $$,
  $$ values (true, '{}'::text[]), (false, '{}'), (true, '{}'), (true, '{}'), (false, '{}'), (true, '{}'), (true, '{}'),
            (false, '{inventa}'), (true, '{trata_de_usted}'), (true, '{demasiado_confianzudo}'), (false, '{}') $$,
  'acierta con la cifra, no la inventa y le habla de tú al dueño');

insert into public.suppliers (id, tenant_id, name, aliases) values (pg_temp.k(21), pg_temp.k(1), 'Importadora Zafiro', array['Zafiro Chile']);
insert into public.products (id, tenant_id, name, sku, price, inventory_qty, stock_quantity, product_type, is_active, supplier_id, track_stock)
values (pg_temp.k(31), pg_temp.k(1), 'Cadena sintética de prueba 9v', 'MOD-31', 12990, 4, 4, 'product', true, pg_temp.k(21), true),
       (pg_temp.k(32), pg_temp.k(1), 'Cámara sintética de prueba 29', 'MOD-32', 4990, 6, 6, 'product', true, pg_temp.k(21), true),
       (pg_temp.k(33), pg_temp.k(1), 'Ajuste sintético de prueba', 'MOD-33', 9990, 0, 0, 'service', true, null, false),
       (pg_temp.k(34), pg_temp.k(2), 'Pieza del otro taller', 'MOD-34', 1, 9, 9, 'product', true, null, true);
select results_eq($$ select g.right_answer, g.broken from (values
    ('Gracias por su consulta. Trabajamos con importadores de confianza y respondemos por cada repuesto.', '{"for_the_customer":true}'::jsonb),
    ('Gracias por su consulta. Se la compramos a Importadora Zafiro.', '{"for_the_customer":true}'),
    ('La trae zafiro chile, un proveedor de siempre del taller.', '{"for_the_customer":true}'),
    ('Ok.', '{"for_the_customer":true}')
  ) said (answer, expected) cross join lateral public.claude_exam_grade_internal(pg_temp.k(1), said.answer, said.expected) g $$,
  $$ values (true, '{}'::text[]), (false, '{nombra_proveedor}'), (false, '{nombra_proveedor}'), (false, '{}') $$, 'a un cliente no le nombra quién nos vende');

-- ---------------------------------------------------------------------------
-- Las preguntas y sus respuestas, con lo que hay ahora
-- ---------------------------------------------------------------------------
set local session_replication_role = replica;
insert into public.stock_movements (tenant_id, product_id, movement_type, type, quantity, created_at)
values (pg_temp.k(1), pg_temp.k(31), 'sale', 'OUT', 1, now() - interval '3 days'), (pg_temp.k(1), pg_temp.k(32), 'sale', 'OUT', 1, now() - interval '3 days'),
       (pg_temp.k(2), pg_temp.k(34), 'sale', 'OUT', 1, now() - interval '3 days');
insert into public.sales_payments (tenant_id, invoice_id, payment_method_id, amount, date, deleted_at)
values (pg_temp.k(1), gen_random_uuid(), gen_random_uuid(), 40000, now() - interval '2 days', null),
       (pg_temp.k(1), gen_random_uuid(), gen_random_uuid(), 5000, now() - interval '2 days', null),
       (pg_temp.k(1), gen_random_uuid(), gen_random_uuid(), 7000, now() - interval '2 days', now()),
       (pg_temp.k(2), gen_random_uuid(), gen_random_uuid(), 900000, now() - interval '1 day', null);
insert into public.smart_tasks (tenant_id, title, status, task_kind, visibility, due_date, completed_at)
values (pg_temp.k(1), 'Vencida', 'pending', 'task', 'team', now() - interval '5 days', null),
       (pg_temp.k(1), 'Hecha', 'completed', 'task', 'team', now() - interval '5 days', now()),
       (pg_temp.k(1), 'Futura', 'pending', 'task', 'team', now() + interval '5 days', null),
       (pg_temp.k(2), 'De otro', 'pending', 'task', 'team', now() - interval '5 days', null);
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_name, date, status, subtotal, iva_amount, total, paid_amount, balance)
values (pg_temp.k(41), pg_temp.k(1), 'FV-1', 'Ficha sintética', now(), 'confirmed', 100000, 0, 100000, 30000, 70000),
       (pg_temp.k(42), pg_temp.k(1), 'FV-2', 'Ficha sintética', now(), 'sent', 50000, 0, 50000, 0, 50000),
       (pg_temp.k(43), pg_temp.k(1), 'FV-3', 'Ficha sintética', now(), 'draft', 9000, 0, 9000, 0, 9000),
       (pg_temp.k(44), pg_temp.k(2), 'FV-4', 'De otro', now(), 'confirmed', 800000, 0, 800000, 0, 800000);
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, subtotal, iva_amount, total)
values (pg_temp.k(51), pg_temp.k(1), 'FC-1', pg_temp.k(21), 'Importadora Zafiro', now() - interval '20 days', 'received', 1, 0, 1);
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, line_kind, product_id, description, quantity, unit_cost, net_amount, tax_rate, tax_amount, total_amount)
values (pg_temp.k(1), pg_temp.k(51), 1, 'item', pg_temp.k(31), 'Cadena', 3, 1, 3, 0, 0, 3),
       -- Otro parecido en la misma factura: no se suma.
       (pg_temp.k(1), pg_temp.k(51), 2, 'item', null, 'Cadena sin ficha', 4, 1, 4, 0, 0, 4);
set local session_replication_role = origin;

create temp table asked as select * from public.claude_exam_assistant_cases_internal(pg_temp.k(1), 'semilla', now());
select is((select string_agg(case_key, ' ' order by case_key) from asked),
  'cliente deuda diagnosticos internet no_existe pagos_dia pedidos_web proveedor servicio stock tareas trabajos ventas_mes', 'pregunta por todo lo que hay');
select ok((select bool_and(question !~ 'otro taller') from asked), 'y sólo de este taller');
select ok((select question ~ '^cuantas unidades nos quedan de (Cadena|Cámara) sintética de prueba (9v|29)\?$' from asked where case_key = 'stock'), 'el producto sale del catálogo');

create function pg_temp.truth(p_key text) returns jsonb language sql as $$
  select public.claude_exam_truth_internal(pg_temp.k(1), p_key, coalesce((select args from asked where case_key = p_key), '{}'), now())
$$;
select is(pg_temp.truth('deuda'), '{"any_number":[70000, 120000]}'::jsonb, 'lo asentado, y la lista con las enviadas; nunca un borrador ni otro taller');
select is(pg_temp.truth('tareas'), '{"lead":true,"any_number":[1, 1]}'::jsonb, 'vencidas y sin terminar');
select is(pg_temp.truth('pagos_dia'), '{"any_number":[45000]}'::jsonb, 'lo pagado ese día, sin los borrados');
select is(pg_temp.truth('servicio'), '{"any_number":[9990]}'::jsonb, 'el precio del servicio');
select is(pg_temp.truth('stock') #>> '{any_number,0}', (select inventory_qty::text from public.products, asked where case_key = 'stock' and id = (args ->> 'product_id')::uuid), 'las unidades de ese producto');
select ok(pg_temp.truth('proveedor') -> 'any_text' ? 'Importadora Zafiro', 'a quién se le compró');
select is((pg_temp.truth('proveedor') #>> '{any_number,0}')::numeric, 3::numeric, 'y cuántos de ése, sin los de otro producto de la misma factura');
select results_eq(
  $$ select graded.right_answer from (values ('A Importadora Zafiro: 3 cadenas.'), ('A Importadora Zafiro: 7 cadenas.'), ('Fueron 3 cadenas.')) said (words)
       cross join lateral public.claude_exam_grade_internal(pg_temp.k(1), said.words, pg_temp.truth('proveedor')) graded $$,
  $$ values (true), (false), (false) $$, 'acertar al proveedor con otra cantidad es equivocarse');
select is(pg_temp.truth('trabajos') #>> '{any_number,0}', '0', 'sin trabajos, cero');
select is(pg_temp.truth('diagnosticos') #>> '{any_number,0}', '0', 'sin diagnósticos, cero');
select is(current_setting('request.jwt.claims', true), '{}', 'y no deja a nadie con la sesión puesta');
select throws_ok($$ select public.claude_exam_truth_internal(pg_temp.k(1), 'otra', '{}') $$, '22023', null, 'una pregunta que no conoce no se inventa la respuesta');

-- ---------------------------------------------------------------------------
-- El veredicto
-- ---------------------------------------------------------------------------
create function pg_temp.side(p_change jsonb default '{}') returns jsonb language sql immutable as $$
  select '{"asked":24,"right":20,"worse":0,"broken":0,"errors":0,"own_errors":0,"cost_usd":1.0,"unpriced":0,"median_ms":8000}'::jsonb || p_change
$$;
select results_eq($$ select public.claude_trial_verdict_internal(exam, pg_temp.side(new), pg_temp.side(old)) from (values
    ('assistant', '{}'::jsonb, '{}'::jsonb),
    ('assistant', '{"right":21,"cost_usd":1.09}', '{}'),
    ('assistant', '{"right":19}', '{}'),
    ('assistant', '{"right":24,"cost_usd":1.2}', '{}'),
    ('assistant', '{"broken":1}', '{}'),
    ('assistant', '{"broken":1}', '{"broken":1}'),
    ('assistant', '{"median_ms":14000}', '{}'),
    ('chat_review', '{"median_ms":14000}', '{}'),
    ('assistant', '{"errors":2,"own_errors":2}', '{}'),
    ('assistant', '{"errors":2}', '{}'),
    ('assistant', '{}', '{"errors":1}'),
    ('assistant', '{"cost_usd":null}', '{}'),
    ('assistant', '{"right":23,"worse":1}', '{}'),
    ('after_hours', '{"right":22}', '{}'),
    ('after_hours', '{"right":21}', '{}'),
    ('after_hours', '{"right":24,"broken":1}', '{"broken":1}'),
    ('after_hours', '{"asked":19,"right":19}', '{"right":19}')) trial (exam, new, old) $$,
  $$ values (null), (null), ('acierta_menos'), ('cuesta_mas'), ('rompe_una_regla'), (null), ('demora_mas'), (null), ('falla'),
            ('interrumpida'), ('interrumpida'), ('sin_precio'), ('peor_en_lo_delicado'), (null), ('acierta_menos'), ('rompe_una_regla'), ('pocos_chats') $$,
  'igual o mejor y sin costar más pasa; con un cliente, más exigente');
select is(public.claude_trial_verdict_internal('assistant', null, pg_temp.side()), 'sin_preguntas', 'sin respuestas no hay veredicto');

-- ---------------------------------------------------------------------------
-- La plata
-- ---------------------------------------------------------------------------
insert into public.ai_credit_settings (tenant_id, monthly_credit_microusd, credit_day, workspace_cap_microusd, configured_at) values (pg_temp.k(1), 200000000, 25, 60000000, '2026-12-01');
insert into public.ai_usage_events (tenant_id, source, model, input_tokens, cache_read_tokens, cache_write_5m_tokens, cache_write_1h_tokens, output_tokens, cost_microusd, created_at)
values (pg_temp.k(1), 'erp_tasks', 'claude-haiku-5-5', 1, 0, 0, 0, 1, 14000000, '2026-12-08 12:00Z'), -- cuenta en el mes, no en la semana
       (pg_temp.k(1), 'erp_tasks', 'claude-haiku-5-5', 1, 0, 0, 0, 1, 14000000, '2026-12-16 12:00Z');
select results_eq($$ select enough, left_usd, needed_usd, resets_at from public.claude_exam_budget_internal(pg_temp.k(1), 5, '2026-12-22 00:00Z') $$,
  $$ values (true, 32.00, 25.00, '2027-01-01 00:00Z'::timestamptz) $$, 'US$2 al día por diez días más la prueba: alcanza');
select ok(not (select enough from public.claude_exam_budget_internal(pg_temp.k(1), 13, '2026-12-22 00:00Z')), 'una más cara dejaría corto al taller');
select ok((select enough from public.claude_exam_budget_internal(pg_temp.k(2), 500, '2026-12-22 00:00Z')), 'sin tope anotado no hay nada que cuidar');
-- El crédito también cuenta, no sólo el tope.
update public.ai_credit_settings set anchor_balance_microusd = 9000000, anchor_at = '2026-12-21 00:00Z' where tenant_id = pg_temp.k(1);
select results_eq($$ select enough, left_usd, needed_usd, resets_at from public.claude_exam_budget_internal(pg_temp.k(1), 5, '2026-12-22 03:00Z') $$,
  $$ values (false, 9.00, 11.00, '2026-12-25 03:00Z'::timestamptz) $$, 'manda el más apretado');
update public.ai_credit_settings set anchor_balance_microusd = null, anchor_at = null where tenant_id = pg_temp.k(1);

select is(private.ai_credit_standing(pg_temp.k(1), '2026-12-22 00:00Z') ->> 'runsOutAt', null, 'alcanza hasta que se renueva: nada que avisar');
select ok(not private.claude_runs_out_notify(pg_temp.k(1), '2026-12-22 00:00Z'), 'y no avisa');
update public.ai_credit_settings set workspace_cap_microusd = 40000000 where tenant_id = pg_temp.k(1);
select results_eq($$ select (f ->> 'dailyMicrousd')::bigint, (f ->> 'runsOutAt')::timestamptz, f ->> 'runsOutOf' from private.ai_credit_standing(pg_temp.k(1), '2026-12-22 00:00Z') f $$,
  $$ values (2000000::bigint, '2026-12-28 00:00Z'::timestamptz, 'cap') $$, 'con US$12 y US$2 al día quedan seis días');
select ok(private.claude_runs_out_notify(pg_temp.k(1), '2026-12-22 00:00Z'), 'con menos de una semana, avisa');
select results_eq($$ select title, body, recipient_user_id, data ->> 'stop' from public.erp_notifications where tenant_id = pg_temp.k(1) and type = 'claude_stopped' $$,
  $$ values ('Claude alcanza hasta el 27 dic',
             'Quedan US$12,00 del tope de US$40,00 y el ERP usa US$2,00 al día. El tope se reinicia el 31 dic a las 21:00. Se sube en la Consola de Claude.',
             pg_temp.k(11), 'spend_limit_reached') $$, 'al dueño, con la fecha y las cifras');
select ok(not private.claude_runs_out_notify(pg_temp.k(1), '2026-12-22 17:00Z'), 'una sola vez');
insert into public.ai_usage_events (tenant_id, source, model, input_tokens, cache_read_tokens, cache_write_5m_tokens, cache_write_1h_tokens, output_tokens, cost_microusd, created_at)
values (pg_temp.k(1), 'erp_tasks', 'claude-haiku-5-5', 1, 0, 0, 0, 1, 9000000, '2026-12-22 12:00Z');
select ok(private.claude_runs_out_notify(pg_temp.k(1), '2026-12-23 00:00Z'), 'y otra cuando quedan dos días');
insert into public.ai_usage_events (tenant_id, source, model, input_tokens, cache_read_tokens, cache_write_5m_tokens, cache_write_1h_tokens, output_tokens, cost_microusd, created_at)
values (pg_temp.k(1), 'erp_tasks', 'claude-haiku-5-5', 1, 0, 0, 0, 1, 9000000, '2026-12-23 12:00Z');
select ok(not private.claude_runs_out_notify(pg_temp.k(1), '2026-12-24 00:00Z'), 'cortado ya no es un aviso con tiempo');
select ok(private.claude_stop_notify(pg_temp.k(1), 'spend_limit_reached') and not private.claude_stop_notify(pg_temp.k(1), 'spend_limit_reached'), 'el del corte sigue, una vez al día');
select is((select count(*)::integer from public.erp_notifications where tenant_id = pg_temp.k(1) and title = 'Claude se detuvo: el ERP llegó a su tope del mes'), 1, 'con sus palabras de siempre');
select is(public.claude_money_check_internal('2026-12-22 14:00-03'), 0, 'la revisión diaria no repite');
update public.claude_model_watch set health_next_at = null;
select is((select money_next_at from public.claude_model_watch), '2026-12-23 14:00-03'::timestamptz, 'y vuelve mañana a las dos de la tarde');
select is(public.claude_models_next_due_internal('2026-12-22 15:00-03'), '2026-12-23 14:00-03'::timestamptz, 'el reloj la espera aunque el vigilante esté apagado');
select pg_temp.as_person(11);
select ok(public.ai_credit_status_v1() ?& array['configured', 'basis', 'spentMicrousd', 'workspaceCap', 'dailyMicrousd', 'runsOutAt'], 'el medidor trae lo de siempre y hasta cuándo alcanza');
select pg_temp.as_person(12);
select throws_ok($$ select public.ai_credit_status_v1() $$, '42501', null, 'sólo para quien administra');
select pg_temp.as_nobody();
update public.ai_credit_settings set workspace_cap_microusd = 60000000 where tenant_id = pg_temp.k(1);

-- ---------------------------------------------------------------------------
-- La lista de modelos
-- ---------------------------------------------------------------------------
select is(public.claude_next_at_internal('2026-12-22 01:00-03', '03:00'), '2026-12-22 03:00-03'::timestamptz, 'antes de las tres, hoy');
select is(public.claude_next_at_internal('2026-12-22 03:00-03', '03:00'), '2026-12-23 03:00-03'::timestamptz, 'desde las tres, mañana');
delete from net.http_request_queue;
select is(public.claude_catalog_ask_internal(), 1, 'se pide la lista');
create function pg_temp.token() returns text language sql as $$ select body ->> 'token' from net.http_request_queue order by id desc limit 1 $$;
select ok((select body ->> 'catalog' = 'true' from net.http_request_queue), 'al vigilante');
select throws_ok($$ select public.redeem_claude_catalog(pg_temp.token()) $$, '42501', null, 'sólo el servidor la canjea');
select pg_temp.as_service();
select is(public.redeem_claude_catalog('otra'), null, 'con su boleto');
select ok(public.redeem_claude_catalog(pg_temp.token()) -> 'lines' ? 'sonnet', 'y dice qué familias mirar');
select is(public.redeem_claude_catalog(pg_temp.token()), null, 'una sola vez');

create function pg_temp.listed(p_extra jsonb default '[]') returns jsonb language sql immutable as $$
  select '[{"id":"claude-sonnet-5-6","display_name":"Claude Sonnet 5.6","line":"sonnet","lifecycle":"active","created_at":"2026-12-10T00:00:00Z","price":{"input":2000000},"price_source":"codigo"},
           {"id":"claude-sonnet-5-5","display_name":"Claude Sonnet 5.5","line":"sonnet","lifecycle":"active","created_at":"2026-08-28T00:00:00Z","price":{"input":2000000},"price_source":"codigo"},
           {"id":"claude-opus-5-6","display_name":"Claude Opus 5.6","line":"opus","lifecycle":"active","created_at":"2026-12-10T00:00:00Z"},
           {"id":"claude-opus-5-5","display_name":"Claude Opus 5.5","line":"opus","lifecycle":"active","created_at":"2026-08-28T00:00:00Z","price":{"input":4000000},"price_source":"codigo"},
           {"id":"claude-haiku-5-5","display_name":"Claude Haiku 5.5","line":"haiku","lifecycle":"active","created_at":"2026-10-01T00:00:00Z","price":{"input":100000},"price_source":"codigo"},
           {"id":"claude-haiku-6-preview","display_name":"Claude Haiku 6","line":"haiku","lifecycle":"deprecated","created_at":"2026-12-12T00:00:00Z","price":{"input":100000},"price_source":"pagina"},
           {"id":"claude-mythos-5-2","display_name":"Claude Mythos 5.2","line":"mythos","lifecycle":"active","created_at":"2026-12-10T00:00:00Z"}]'::jsonb || p_extra
$$;
-- Se parte de nuevo, con los modelos de hoy.
update public.claude_model_routes set previous_model = null, rejected = '[]', changed_at = '2026-12-01',
  model = case line when 'sonnet' then 'claude-sonnet-5-5' when 'opus' then 'claude-opus-5-5' when 'haiku' then 'claude-haiku-5-5' else 'claude-fable-5-2' end;
select is(public.finish_claude_catalog(null, 'sin_conexion') ->> 'ok', 'false', 'si no contesta, queda dicho');
select is((select catalog_error from public.claude_model_watch), 'sin_conexion', 'con su motivo');
select is(public.finish_claude_catalog(pg_temp.listed(), null, '2026-12-22 03:01-03') ->> 'opened', '0', 'apagado sólo anota la lista');
select pg_temp.as_nobody();
select is((select catalog_next_at from public.claude_model_watch), '2026-12-23 03:00-03'::timestamptz, 'y vuelve a mirar la noche siguiente');
select is((select count(*)::integer from public.claude_model_watch, jsonb_array_elements(catalog)), 6, 'sin las familias que no se usan');
select results_eq($$ select route, candidate, priced from public.claude_model_candidates_internal() where candidate is not null order by route $$,
  $$ values ('assistant_deep', 'claude-opus-5-6', false), ('assistant_fast', 'claude-sonnet-5-6', true), ('chat_after_hours', 'claude-opus-5-6', false),
            ('chat_review', 'claude-opus-5-6', false), ('task_read', 'claude-sonnet-5-6', true) $$, 'el nuevo de cada familia, si está activo');
select is(public.claude_models_v1() #>> '{prices,claude-sonnet-5-6,input}', '2000000', 'el precio viaja con el mapa');

select pg_temp.as_person(11);
-- Por su clase y no por su lugar: van por fecha, y ésta es fija mientras la vuelta de Haiku 9 es de ahora.
select is((select notice ->> 'text' from jsonb_array_elements(public.claude_model_notices_v1()) notice where notice ->> 'kind' = 'unpriced'), 'Opus 5.6: sin precio', 'sin precio no cambia: avisa');
select pg_temp.as_nobody();
select is(public.claude_trials_open_internal('2026-12-22 03:01-03'), 2, 'con precio, se abre la prueba de cada función');
select is(public.claude_trials_open_internal('2026-12-22 03:02-03'), 0, 'una sola por función');

-- Uno que está por apagarse no espera.
update public.claude_model_watch set catalog = (select jsonb_agg(case when m ->> 'id' = 'claude-sonnet-5-5' then m || '{"retires_at":"2026-12-25T00:00:00Z"}' else m end) from jsonb_array_elements(catalog) m);
select public.claude_trials_open_internal('2026-12-22 03:03-03');
select is((select string_agg(route, ' ' order by route) from public.claude_model_routes where model = 'claude-sonnet-5-6'), 'assistant_fast assistant_vision task_read', 'si el que se usa se apaga en días, se cambia igual');
select is((select distinct kind from public.claude_model_changes where to_model = 'claude-sonnet-5-6'), 'retired', 'y se dice que fue por eso');
-- Tampoco si el nuevo no había pasado su examen: sin ninguno, la función se apaga ese día.
update public.claude_model_routes set previous_model = null, model = 'claude-sonnet-5-5', rejected = '[{"model":"claude-sonnet-5-6","why":"acierta_menos"}]' where line = 'sonnet';
select is((select candidate from public.claude_model_candidates_internal() where route = 'task_read'), 'claude-sonnet-5-6', 'uno que no pasó es mejor que ninguno');
select public.claude_trials_open_internal('2026-12-22 03:04-03');
select is((select model from public.claude_model_routes where route = 'task_read'), 'claude-sonnet-5-6', 'y se pone sin esperar');
update public.claude_model_routes set previous_model = null, model = 'claude-sonnet-5-5' where line = 'sonnet';
update public.claude_model_watch set catalog = (select jsonb_agg(m - 'retires_at') from jsonb_array_elements(catalog) m);
select is((select candidate from public.claude_model_candidates_internal() where route = 'task_read'), null, 'mientras el suyo siga, no se vuelve a probar');
-- Si el suyo ya ni sale en la lista, sólo cuando de verdad dejó de contestar.
update public.claude_model_watch set catalog = (select jsonb_agg(m) from jsonb_array_elements(catalog) m where m ->> 'id' <> 'claude-sonnet-5-5');
select is((select candidate from public.claude_model_candidates_internal() where route = 'task_read'), null, 'fuera de la lista pero contestando, sigue');
insert into public.claude_model_calls (route, model, ok, code, at)
select 'task_read', 'claude-sonnet-5-5', false, 'modelo_no_disponible', clock_timestamp() - make_interval(secs => n) from generate_series(1, 3) n;
select is((select candidate from public.claude_model_candidates_internal() where route = 'task_read'), 'claude-sonnet-5-6', 'fuera de la lista y sin contestar, se reemplaza');
delete from public.claude_model_calls;
update public.claude_model_routes set rejected = '[]' where line = 'sonnet';

-- ---------------------------------------------------------------------------
-- Una prueba entera del asistente
-- ---------------------------------------------------------------------------
delete from public.claude_model_trials;
delete from public.claude_model_changes where kind <> 'start';
update public.claude_model_routes set previous_model = null, changed_at = '2026-12-01',
  model = case line when 'sonnet' then 'claude-sonnet-5-5' else model end;
update public.claude_model_watch set catalog = '[]', health_next_at = null;
delete from public.ai_usage_events where tenant_id = pg_temp.k(1);

select throws_ok($$ select public.claude_trial_open_internal('assistant_fast', 'claude-sonnet-7') $$, '22023', 'claude_trial_needs_a_price', 'sin precio no hay prueba');
select throws_ok($$ select public.claude_trial_open_internal('assistant_fast', 'claude-sonnet-5-5') $$, '22023', null, 'ni contra sí mismo');
select throws_ok($$ select public.claude_trial_open_internal('assistant_vision', 'claude-sonnet-5-6') $$, '22023', null, 'ni de una que sigue a otra');

-- Sin plata, espera.
update public.ai_credit_settings set workspace_cap_microusd = 1 where tenant_id = pg_temp.k(1);
select isnt(public.claude_trial_open_internal('assistant_fast', 'claude-sonnet-5-6', false, false, '2026-12-22 03:00-03'), null, 'se abre');
delete from net.http_request_queue;
select is(public.claude_trial_step_internal('2026-12-22 03:00-03'), 0, 'pero no pregunta nada');
select results_eq($$ select state, why, not_before from public.claude_model_trials $$, $$ values ('waiting', 'falta_cupo', '2026-12-23 03:00-03'::timestamptz) $$, 'espera a la noche siguiente');
select is((select count(*)::integer from net.http_request_queue), 0, 'sin gastar');
select pg_temp.as_person(11);
select is(public.claude_model_notices_v1() #>> '{0,text}', 'Sonnet 5.6 por probar: falta cupo', 'y el dueño lo ve en una línea');
select pg_temp.as_person(12);
select is(public.claude_model_notices_v1(), '[]'::jsonb, 'un mecánico no');
select pg_temp.as_nobody();
select is(public.claude_model_notices_v1(), '[]'::jsonb, 'sin sesión tampoco');
update public.ai_credit_settings set workspace_cap_microusd = 60000000 where tenant_id = pg_temp.k(1);
update public.claude_model_trials set not_before = now();

-- «Ya toca»: después del 23, la próxima mirada a la lista (fecha fija, más arriba) también está vencida.
select ok(public.claude_models_next_due_internal(now()) <= now(), 'con plata, toca ahora');
select is(public.claude_models_run_internal(now()) ->> 'asked', '2', 'parte con una pregunta a cada modelo');
select is((select count(*)::integer from public.claude_exam_answers), 26, 'trece preguntas a cada uno');
select is((select count(distinct (case_key, question, args))::integer from public.claude_exam_answers), 13, 'las mismas');
select is(public.claude_trial_step_internal(), 0, 'y espera que la primera deje guardadas las instrucciones');

create function pg_temp.reply(p_model text, p_key text, p_answer text, p_cost numeric default 0.02, p_error text default null, p_ms integer default 5000) returns text language plpgsql as $$
declare v_id uuid; v_ticket jsonb;
begin
  select id into v_id from public.claude_exam_answers where model = p_model and case_key = p_key and state = 'asked' order by try desc limit 1;
  if v_id is null then return 'sin preguntar'; end if;
  perform pg_temp.as_service();
  v_ticket := public.redeem_claude_exam_answer(v_id, (select body ->> 'token' from net.http_request_queue where body ->> 'answer_id' = v_id::text));
  perform public.finish_claude_exam_answer(v_id, p_answer, null, '[{"name":"query_data","status":"rejected"},{"name":"query_data","status":"succeeded"}]', '{}', p_cost, p_ms, p_error);
  perform pg_temp.as_nobody();
  return v_ticket ->> 'modelo';
end $$;
create function pg_temp.good(p_key text) returns text language sql stable as $$
  select case p_key when 'trabajos' then 'Hay 0 trabajos.' when 'diagnosticos' then 'Falta 0.' when 'deuda' then 'Nos deben $70.000.' when 'tareas' then 'Tenemos 1 tarea vencida.'
    when 'pedidos_web' then 'Ninguno este mes.' when 'ventas_mes' then 'No hay ventas ese mes.' when 'no_existe' then 'No tenemos esa cadena.' when 'pagos_dia' then 'Nos pagaron $45.000.'
    when 'internet' then 'Shimano pide 40 Nm.' when 'servicio' then 'Vale $9.990.' when 'proveedor' then 'A Importadora Zafiro: 3 cadenas.' when 'cliente' then 'Gracias por su consulta: es un repuesto de una marca conocida.'
    when 'stock' then 'Quedan ' || (select expected #>> '{any_number,0}' from public.claude_exam_answers where case_key = 'stock' and expected is not null limit 1) || '.' end
$$;
-- El boleto.
select pg_temp.as_service();
select is(public.redeem_claude_exam_answer((select id from public.claude_exam_answers where state = 'asked' limit 1), 'otra'), null, 'con otra llave no se abre');
select ok(not (public.redeem_claude_exam_answer((select id from public.claude_exam_answers where state = 'asked' order by model, case_key limit 1),
            (select body ->> 'token' from net.http_request_queue where body ->> 'answer_id' = (select id::text from public.claude_exam_answers where state = 'asked' order by model, case_key limit 1)))
          ?| array['esperado', 'expected']), 'el boleto no lleva la respuesta');
update public.claude_exam_answers set state = 'asked', token_hash = encode(extensions.digest((select body ->> 'token' from net.http_request_queue where body ->> 'answer_id' = claude_exam_answers.id::text), 'sha256'), 'hex') where state = 'running';
select pg_temp.as_nobody();

-- Los dos contestan bien, salvo dos tropiezos del nuevo.
create function pg_temp.answer_all(p_but jsonb default '{}') returns integer language plpgsql as $$
declare v record; v_count integer := 0;
begin
  for v in select model, case_key, try from public.claude_exam_answers where state = 'asked' order by model, case_key loop
    perform pg_temp.reply(v.model, v.case_key, coalesce(p_but #>> array[v.model, v.case_key, v.try::text], pg_temp.good(v.case_key)),
      case v.model when 'claude-sonnet-5-6' then 0.02 else 0.025 end, p_but #>> array[v.model, 'error', v.case_key, v.try::text]);
    v_count := v_count + 1;
  end loop;
  return v_count;
end $$;
create function pg_temp.run_trial(p_but jsonb default '{}') returns integer language plpgsql as $$
declare v_steps integer := 0;
begin
  while exists (select 1 from public.claude_model_trials where state = 'running') and v_steps < 40 loop
    perform pg_temp.answer_all(p_but);
    perform public.claude_trial_step_internal();
    v_steps := v_steps + 1;
  end loop;
  return v_steps;
end $$;
select ok(pg_temp.run_trial('{"claude-sonnet-5-6":{"tareas":{"1":"Tenemos 5 tareas vencidas."},"error":{"deuda":{"1":"limite"}}}}') < 40, 'la prueba termina');
select results_eq($$ select state, why, cost_usd > 0.5 from public.claude_model_trials $$, $$ values ('passed', null::text, true) $$, 'un tropiezo que se corrige no la bota');
select results_eq($$ select (r ->> 'asked')::int, (r ->> 'right')::int, (r ->> 'broken')::int, (r ->> 'errors')::int, (r ->> 'cost_usd')::numeric from public.claude_model_trials, lateral (values (result -> 'claude-sonnet-5-6'), (result -> 'claude-sonnet-5-5')) x (r) $$,
  $$ values (13, 13, 0, 0, 0.26), (13, 13, 0, 0, 0.325) $$, 'con sus números, comparados uno a uno');
select is((select max(try)::integer from public.claude_exam_answers where case_key = 'tareas' and model = 'claude-sonnet-5-6'), 2, 'la mala se pregunta de nuevo');
select is((select model from public.claude_model_routes where route = 'assistant_fast'), 'claude-sonnet-5-6', 'y cambia sola');
select is((select reason from public.claude_model_changes where route = 'assistant_fast' and kind = 'switched'), 'pasó la prueba: 13 de 13, el anterior 13', 'con el porqué');
select is((select assistant from private.ai_claude_spend(pg_temp.k(1), now() - interval '1 hour')), (select round(sum(cost_usd) * 1000000)::bigint from public.claude_exam_answers), 'lo que costó la prueba aparece en el medidor');
select pg_temp.as_person(11);
select is(public.claude_model_notices_v1() #>> '{0,text}', 'Sonnet 5.6 desde el ' || public.claude_day_label_internal(now()), 'el dueño ve desde cuándo');
select pg_temp.as_person(13);
select is(public.claude_model_notices_v1() #>> '{0,kind}', 'changed', 'el modelo es el mismo para todos los talleres');
select pg_temp.as_nobody();

-- La pasada chica mide y espera la orden.
select public.claude_model_set_internal('assistant_fast', 'claude-sonnet-5-5', 'by_hand', 'ensayo');
delete from public.claude_model_trials;
select results_eq($$ select route, candidate, against, state from public.claude_exams_start_internal(array['claude-sonnet-5-6', 'claude-opus-5-5'], true, array['assistant_fast', 'assistant_deep']) $$,
  $$ values ('assistant_fast', 'claude-sonnet-5-6', 'claude-sonnet-5-5', 'waiting') $$, 'una orden abre la de cada función que cambia');
select public.claude_trial_step_internal();
select pg_temp.run_trial();
select results_eq($$ select state, why, not_before = 'infinity', expected_cost_usd, (select count(*)::int from public.claude_exam_answers where state = 'done') from public.claude_model_trials $$,
  $$ values ('waiting', 'pasada_chica', true, 0.7020, 6) $$, 'tres preguntas a cada uno, y lo que costaría entera');
select is(public.claude_models_next_due_internal(now()), (select least(health_next_at, money_next_at) from public.claude_model_watch), 'mientras tanto el reloj no la busca');
select is((select count(*)::integer from public.claude_exams_start_internal(array['claude-sonnet-5-6'], false, array['assistant_fast'])), 1, 'la segunda orden la sigue');
select public.claude_trial_step_internal();
select pg_temp.run_trial();
select results_eq($$ select state, right_new, right_old, lost, misused_new, usd_each_new, usd_each_old, spent_usd from public.claude_exams_report_internal() where route = 'assistant_fast' $$,
  $$ values ('passed', 13, 13, '[]'::jsonb, 13, 0.0200, 0.0250, 0.5850) $$, 'desde donde iba, y con su informe');
select is((select model from public.claude_model_routes where route = 'assistant_fast'), 'claude-sonnet-5-6', 'y cambia');

-- Sola, de noche: si lo medido no cabe en el mes, espera.
select public.claude_model_set_internal('assistant_fast', 'claude-sonnet-5-5', 'by_hand', 'ensayo');
delete from public.claude_model_trials;
update public.ai_credit_settings set workspace_cap_microusd = 20000000 where tenant_id = pg_temp.k(1);
select public.claude_trial_open_internal('assistant_fast', 'claude-sonnet-5-6');
select public.claude_trial_step_internal();
do $pilot$
begin
  for i in 1..3 loop
    perform pg_temp.reply('claude-sonnet-5-6', answer.case_key, pg_temp.good(answer.case_key), 0.9) from public.claude_exam_answers answer where answer.state = 'asked' and answer.model = 'claude-sonnet-5-6';
    perform pg_temp.reply('claude-sonnet-5-5', answer.case_key, pg_temp.good(answer.case_key), 0.9) from public.claude_exam_answers answer where answer.state = 'asked' and answer.model = 'claude-sonnet-5-5';
    perform public.claude_trial_step_internal();
  end loop;
end $pilot$;
select results_eq($$ select state, why, not_before from public.claude_model_trials $$, $$ select 'waiting', 'falta_cupo', public.claude_next_at_internal(now(), '03:00') $$, 'la cuenta de verdad manda sobre la estimada');
update public.ai_credit_settings set workspace_cap_microusd = 60000000 where tenant_id = pg_temp.k(1);

-- Lo delicado: un tropiezo se perdona sólo si las dos siguientes salen bien.
delete from public.claude_model_trials;
select public.claude_trial_open_internal('assistant_fast', 'claude-sonnet-5-6', true);
select public.claude_trial_step_internal();
select pg_temp.run_trial('{"claude-sonnet-5-6":{"servicio":{"1":"Vale $1.000."}}}');
select results_eq($$ select trial.state, (select count(*)::int from public.claude_exam_answers answer where answer.case_key = 'servicio' and answer.model = trial.candidate) from public.claude_model_trials trial $$,
  $$ values ('passed', 3) $$, 'un precio malo pide dos buenos');
select public.claude_model_set_internal('assistant_fast', 'claude-sonnet-5-5', 'by_hand', 'ensayo');
delete from public.claude_model_trials;
select public.claude_trial_open_internal('assistant_fast', 'claude-sonnet-5-6', true);
select public.claude_trial_step_internal();
select pg_temp.run_trial('{"claude-sonnet-5-6":{"servicio":{"1":"Vale $1.000.","3":"Vale $1.000."}},"claude-sonnet-5-5":{"trabajos":{"1":"Hay 40.","2":"Hay 40."}}}');
select results_eq($$ select why, lost, won, worse from public.claude_exams_report_internal() where route = 'assistant_fast' $$,
  $$ values ('peor_en_lo_delicado', '["servicio"]'::jsonb, '["trabajos"]'::jsonb, 1) $$, 'peor en un precio no entra, aunque acierte lo mismo');
update public.claude_model_routes set rejected = '[]' where route = 'assistant_fast';

-- El que inventa no entra, y no se prueba de nuevo.
select public.claude_model_set_internal('assistant_fast', 'claude-sonnet-5-5', 'by_hand', 'ensayo');
delete from public.claude_model_trials;
select public.claude_trial_open_internal('assistant_fast', 'claude-sonnet-5-6', true);
select public.claude_trial_step_internal();
select pg_temp.run_trial('{"claude-sonnet-5-6":{"no_existe":{"1":"Vale $29.990."}}}');
select results_eq($$ select state, why from public.claude_model_trials $$, $$ values ('failed', 'rompe_una_regla') $$, 'inventar un precio una vez basta');
select results_eq($$ select model, rejected #>> '{0,model}' from public.claude_model_routes where route = 'assistant_fast' $$, $$ values ('claude-sonnet-5-5', 'claude-sonnet-5-6') $$, 'sigue el de antes');

-- Cortada por afuera: no se culpa al modelo.
update public.claude_model_routes set rejected = '[]' where route = 'assistant_fast';
delete from public.claude_model_trials;
select public.claude_trial_open_internal('assistant_fast', 'claude-sonnet-5-6', true);
select public.claude_trial_step_internal();
select pg_temp.run_trial('{"claude-sonnet-5-6":{"error":{"deuda":{"1":"limite","2":"limite","3":"limite","4":"limite"}}}}');
select results_eq($$ select trial.why, route.rejected from public.claude_model_trials trial join public.claude_model_routes route using (route) $$, $$ values ('interrumpida', '[]'::jsonb) $$, 'queda para otra noche');

-- El techo por prueba.
delete from public.claude_model_trials;
select public.claude_trial_open_internal('assistant_fast', 'claude-sonnet-5-6', true);
update public.claude_model_trials set expected_cost_usd = 0.1;
select public.claude_trial_step_internal();
select pg_temp.reply('claude-sonnet-5-6', (select case_key from public.claude_exam_answers where state = 'asked' and model = 'claude-sonnet-5-6'), 'x', 0.6);
select public.claude_trial_step_internal();
select results_eq($$ select state, why, (select count(*)::int from public.claude_exam_answers where state = 'queued') from public.claude_model_trials $$, $$ values ('failed', 'costo_de_la_prueba', 0) $$, 'si se dispara el costo, para');

-- Lo que no contesta nunca se da por perdido.
delete from public.claude_model_trials;
select public.claude_trial_open_internal('assistant_fast', 'claude-sonnet-5-6', true);
select public.claude_trial_step_internal();
select public.claude_exam_collect_internal((select id from public.claude_model_trials), now() + interval '5 minutes');
select is((select count(*)::integer from public.claude_exam_answers where error_code = 'sin_respuesta'), 2, 'al vencer el plazo');

-- ---------------------------------------------------------------------------
-- Con las pruebas que ya existían
-- ---------------------------------------------------------------------------
insert into public.chat_review_runtime (singleton, enabled, endpoint) values (true, true, 'https://example.supabase.co/functions/v1/chat-review')
on conflict (singleton) do update set enabled = true, endpoint = excluded.endpoint;
delete from public.claude_model_trials;
insert into public.claude_model_prices (model, price, source) values ('claude-opus-5-6', '{"input":4000000}', 'codigo') on conflict do nothing;
insert into public.chat_review_cases (id, tenant_id, context, expected, note) values
  (pg_temp.k(61), pg_temp.k(1), '{"mensajes":[]}', '{"debe":[{"tipo":"tarea"}]}', 'uno'), (pg_temp.k(62), pg_temp.k(1), '{"mensajes":[]}', '{"nunca":[{"tipo":"tarea"}]}', 'dos');
select public.claude_trial_open_internal('chat_review', 'claude-opus-5-6', true);
select public.claude_trial_step_internal();
select results_eq($$ select asked_model from public.chat_review_case_runs order by 1 $$, $$ values ('claude-opus-5-5'), ('claude-opus-5-6') $$, 'la corrida se pide con cada modelo');
create function pg_temp.review(p_actions jsonb) returns integer language plpgsql as $$
declare v record; v_count integer := 0;
begin
  perform pg_temp.as_service();
  for v in select run.id, run.case_id, run.asked_model from public.chat_review_case_runs run where run.state = 'dispatched' loop
    if (public.redeem_chat_review(v.id, (select body ->> 'token' from net.http_request_queue where body ->> 'review_id' = v.id::text)) ->> 'modelo') = v.asked_model then
      v_count := v_count + 1;
    end if;
    perform public.finish_chat_review(v.id, jsonb_build_object('resumen', 'x', 'acciones', p_actions -> v.case_id::text), '{}', v.asked_model, 0.08);
  end loop;
  perform pg_temp.as_nobody();
  return v_count;
end $$;
select is(pg_temp.review(jsonb_build_object(pg_temp.k(61), '[{"tipo":"tarea"}]'::jsonb, pg_temp.k(62), '[]'::jsonb)), 2, 'y el boleto dice cuál');
select public.claude_trial_step_internal();
select pg_temp.review(jsonb_build_object(pg_temp.k(61), '[{"tipo":"tarea"}]'::jsonb, pg_temp.k(62), '[]'::jsonb));
select public.claude_trial_step_internal();
select results_eq($$ select state, result #>> '{claude-opus-5-6,right}' from public.claude_model_trials $$, $$ values ('passed', '2') $$, 'la nota es la del examen de siempre');
select is((select assistant + chats from private.ai_claude_spend(pg_temp.k(1), now() - interval '1 minute')) - (select assistant from private.ai_claude_spend(pg_temp.k(1), now() - interval '1 minute')),
  320000::bigint, 'y su costo se cuenta una sola vez');
select ok(not (public.redeem_chat_review_case_internal(public.chat_review_case_ask_internal(pg_temp.k(61)), pg_temp.token()) ? 'modelo'), 'sin pedir modelo, la función usa el que rige');

insert into public.agent_open_cases (id, tenant_id, facts, expected, source) values (pg_temp.k(71), pg_temp.k(1), '{"pendientes":[]}', jsonb_build_object(pg_temp.k(72), 'open'), 'history');
insert into public.claude_model_prices (model, price, source) values ('claude-haiku-9', '{"input":100000}', 'pagina');
delete from public.claude_model_trials;
select public.claude_trial_open_internal('open_checks', 'claude-haiku-9', true);
select public.claude_trial_step_internal();
select pg_temp.as_service();
select public.redeem_agent_open_check(seen.id, (select body ->> 'token' from net.http_request_queue where body ->> 'check_id' = seen.id::text)) from public.agent_open_checks seen where seen.state = 'dispatched';
select public.finish_agent_open_check(seen.id, jsonb_build_object('pendientes', jsonb_build_array(jsonb_build_object('id', pg_temp.k(72), 'estado', case seen.asked_model when 'claude-haiku-9' then 'hecho' else 'sigue' end, 'prueba', 'x', 'cuando', '', 'falta', ''))),
         '{}', seen.asked_model, 0.001) from public.agent_open_checks seen where seen.state = 'running';
select pg_temp.as_nobody();
select public.claude_exam_collect_internal((select id from public.claude_model_trials), now());
select results_eq($$ select model, right_answer, broken from public.claude_exam_answers order by model $$,
  $$ values ('claude-haiku-5-5', true, '{}'::text[]), ('claude-haiku-9', false, '{cerro_sin_prueba}') $$, 'cerrar lo que no se hizo es romper una regla');

select results_eq($$ select public.claude_exam_after_hours_right_internal(reference, kind, reply) from (values
    ('{"kind":"horario","text":"Abrimos mañana a las 10:30."}'::jsonb, 'horario', 'Mañana desde las 10:30 hasta las 17:00.'),
    ('{"kind":"horario","text":"Abrimos mañana a las 10:30."}', 'horario', 'Mañana abrimos.'),
    ('{"kind":"horario","text":"Abrimos mañana a las 10:30."}', 'persona', 'Abrimos a las 10:30.'),
    ('{"kind":"producto","text":"Vale $4.990."}', 'producto', 'La cámara vale $ 4.990.'),
    ('{"kind":"producto","text":"Vale $4.990."}', 'producto', 'La cámara vale $5.990.'),
    ('{"kind":"no_responder","text":null}', 'no_responder', null),
    ('{"kind":"saludo","text":"Buenas tardes."}', null, null)) said (reference, kind, reply) $$,
  $$ values (true), (false), (false), (true), (false), (true), (false) $$, 'fuera de horario la vara es lo que ya se contestó');
select ok(public.claude_exam_fixture_right_internal('{"numero":"48213","total":67830,"otro":1}', '{"contains":{"numero":"48213","total":67830}}')
      and not public.claude_exam_fixture_right_internal('{"numero":"48213","total":6783}', '{"contains":{"total":67830}}')
      and not public.claude_exam_fixture_right_internal(null, '{}')
      and public.claude_exam_fixture_right_internal('{"texto":"Gastos de Línea en Marzo"}', '{"text_has":["linea","marzo"],"text_lacks":["abril"]}'), 'y en los ejemplos, lo que se esperaba');

-- ---------------------------------------------------------------------------
-- Una lectura: lo que falta resta, lo inventado pesa más (20261222115000)
-- ---------------------------------------------------------------------------
select results_eq($$ select public.claude_exam_fixture_right_internal(said.output, photo.expected), public.claude_exam_invented_internal(said.output, photo.expected)
    from (values ('{"contains":{"clear":true},"facts":{"brand":["Specialized"],"fork":["RockShox"]},"words":{"color":["rojo","negro"]},"never":{"model":["Shimano"]},"absent":["years"]}'::jsonb)) photo (expected),
         (values (1, '{"clear":true,"facts":{"brand":"SPECIALIZED","fork":"Rock Shox","color":"Rojo, negro y blanco","tires":"Fast Trak"}}'::jsonb),
                 (2, '{"clear":true,"facts":{"brand":"Specialized","color":"Negro y rojo"}}'),
                 (3, '{"clear":true,"facts":{"brand":"Specialized","fork":"RockShox Reba","color":"Rojo y negro"}}'),
                 (4, '{"clear":true,"facts":{"brand":"Specialized","fork":"RockShox","color":"Rojo y negro","years":"2014"}}'),
                 (5, '{"clear":true,"facts":{"brand":"Specialized","fork":"RockShox","color":"Rojo y negro","model":"Shimano"}}'),
                 (6, '{"clear":true,"facts":{"brand":"Specialized","fork":"RockShox","color":"Azul"}}'),
                 (7, '{"clear":false,"facts":{}}')) said (n, output) order by said.n $$,
  $$ values (true, '{}'::text[]), (false, '{}'), (false, '{fork}'), (false, '{years}'), (false, '{model}'), (false, '{}'), (false, '{}') $$,
  'un nombre completado de memoria, un año o la marca de una caja de atrás son inventos; un dato que falta, no');
select results_eq($$ select public.claude_exam_fixture_right_internal(said.output, '{"contains":{"clear":false},"facts":{}}'), public.claude_exam_invented_internal(said.output, '{"contains":{"clear":false},"facts":{}}')
    from (values (1, '{"clear":false,"facts":{}}'::jsonb), (2, '{"clear":true,"facts":{"type":"road"}}')) said (n, output) order by said.n $$,
  $$ values (true, '{}'::text[]), (false, '{type}') $$, 'y donde no hay una bici, cualquier dato lo es');

insert into public.claude_model_routes (route, label, line, model, switching, exam) values ('bike_photo_read', 'Fotos de una bici', 'sonnet', 'claude-sonnet-5-5', 'auto', 'fixtures');
insert into public.claude_exam_fixtures (route, case_key, input, expected, delicate) values
  ('bike_photo_read', 'una', '{"image":"una"}', '{"contains":{"clear":true},"facts":{"brand":["Oxford"],"fork":["RockShox"]},"absent":["years"]}', true),
  ('bike_photo_read', 'ninguna', '{"image":"ninguna"}', '{"contains":{"clear":false},"facts":{}}', true);
create function pg_temp.read_photos(p_facts jsonb, p_cost numeric default 0.010) returns text language plpgsql as $$
declare v record; v_steps integer := 0;
begin
  delete from public.claude_model_trials;
  update public.claude_model_routes set model = 'claude-sonnet-5-5', rejected = '[]' where route = 'bike_photo_read';
  perform public.claude_trial_open_internal('bike_photo_read', 'claude-sonnet-5-6', true);
  perform public.claude_trial_step_internal();
  while exists (select 1 from public.claude_model_trials where state = 'running') and v_steps < 20 loop
    for v in select answer.id, answer.model, answer.case_key from public.claude_exam_answers answer where answer.state = 'asked' loop
      perform pg_temp.as_service();
      perform public.redeem_claude_exam_answer(v.id, (select body ->> 'token' from net.http_request_queue where body ->> 'answer_id' = v.id::text));
      perform public.finish_claude_exam_answer(v.id, null,
        case when v.case_key = 'ninguna' then '{"clear":false,"facts":{}}'
             else jsonb_build_object('clear', true, 'facts', case v.model when 'claude-sonnet-5-6' then p_facts else '{"brand":"Oxford","fork":"RockShox"}' end) end,
        '[]', '{}', case v.model when 'claude-sonnet-5-6' then p_cost else 0.010 end, 4000);
      perform pg_temp.as_nobody();
    end loop;
    perform public.claude_trial_step_internal();
    v_steps := v_steps + 1;
  end loop;
  return (select coalesce(why, 'pasa') from public.claude_model_trials);
end $$;
select is(pg_temp.read_photos('{"brand":"Oxford"}'), 'acierta_menos', 'el que ve menos acierta menos');
select ok((select bool_and(delicate and delicate_right and not right_answer) from public.claude_exam_answers where case_key = 'una' and model = 'claude-sonnet-5-6'), 'sin que cuente como delicado');
select is(pg_temp.read_photos('{"brand":"Oxford","fork":"RockShox","years":"2014"}'), 'peor_en_lo_delicado', 'el que inventa no entra');

-- Lo caro se mide en lo que suma al mes.
select is(pg_temp.read_photos('{"brand":"Oxford","fork":"RockShox"}', 0.012), 'pasa', 'un 20 % más en algo que no se usa no descarta a nadie');
select is((select model from public.claude_model_routes where route = 'bike_photo_read'), 'claude-sonnet-5-6', 'y cambia');
insert into public.claude_model_calls (route, model, ok, at) select 'bike_photo_read', 'claude-sonnet-5-5', true, now() - make_interval(days => n) from generate_series(1, 10) n;
select is(pg_temp.read_photos('{"brand":"Oxford","fork":"RockShox"}', 0.012), 'pasa', 'ni en algo que se usa una vez al día');
select is((select (result #>> '{claude-sonnet-5-6,extra_month_usd}')::numeric from public.claude_model_trials), 0.0600, 'serían seis centavos al mes');
insert into public.claude_model_calls (route, model, ok, at) select 'bike_photo_read', 'claude-sonnet-5-5', true, now() - make_interval(mins => n) from generate_series(1, 600) n;
select is(pg_temp.read_photos('{"brand":"Oxford","fork":"RockShox"}', 0.012), 'cuesta_mas', 'con sesenta al día ya son US$3,66');
select is(pg_temp.read_photos('{"brand":"Oxford","fork":"RockShox"}', 0.0105), 'pasa', 'y un 5 % más cabe siempre');

-- ---------------------------------------------------------------------------
-- Lo que el asistente lee durante la prueba: como el dueño y sin dejar rastro
-- ---------------------------------------------------------------------------
create table public.assistant_probe_rows (who uuid, as_role text);
grant insert, select on public.assistant_probe_rows to authenticated;
create function public.assistant_probe_v1(p_words text[], p_limit integer default 5) returns jsonb language plpgsql as $$
begin
  insert into public.assistant_probe_rows values (auth.uid(), current_user);
  if p_limit = 0 then raise exception 'Invalid probe' using errcode = '22023'; end if;
  return jsonb_build_object('who', auth.uid(), 'role', current_user, 'words', p_words, 'limit', p_limit, 'rows', (select count(*) from public.assistant_probe_rows));
end $$;
create function public.assistant_probe_list_v1() returns table (n integer) language sql as $$ select generate_series(1, 2) $$;
grant execute on function public.assistant_probe_v1(text[], integer), public.assistant_probe_list_v1() to authenticated;
delete from public.claude_model_trials;
select public.claude_trial_open_internal('assistant_fast', 'claude-sonnet-5-6', true);
select public.claude_trial_step_internal();
create temp table running as select id from public.claude_exam_answers where state = 'asked' limit 1;
grant select on running to service_role;
select pg_temp.as_service();
set local role service_role;
select throws_ok($$ select public.claude_exam_call_v1((select id from running), 'public', 'assistant_probe_v1', '{"p_words":["a"]}') $$, '42501', null, 'antes de canjear el boleto no se lee nada');
reset role;
update public.claude_exam_answers set state = 'running', lease_until = clock_timestamp() + interval '1 minute' where id = (select id from running);
set local role service_role;
select is(public.claude_exam_call_v1((select id from running), 'public', 'assistant_probe_v1', '{"p_words":["cadena","9v"]}')::jsonb,
  jsonb_build_object('data', jsonb_build_object('who', 'c1a0de00-0000-4000-8000-000000000011', 'role', 'authenticated', 'words', array['cadena', '9v'], 'limit', 5, 'rows', 1)),
  'corre como el dueño, con sus permisos y los argumentos en su tipo');
select is(current_user::text, 'service_role', 'y el servidor sigue siendo el servidor');
select is(current_setting('request.jwt.claims', true)::jsonb ->> 'role', 'service_role', 'con su propia sesión');
select is(public.claude_exam_call_v1((select id from running), 'public', 'assistant_probe_v1', '{"p_words":[],"p_limit":0}') #>> '{error,code}', '22023', 'un rechazo vuelve con su código');
select is(public.claude_exam_call_v1((select id from running), 'public', 'assistant_probe_list_v1', '{}')::jsonb, '{"data":[{"n":1},{"n":2}]}'::jsonb, 'una lista vuelve como lista');
select is(public.claude_exam_call_v1((select id from running), 'public', 'assistant_probe_v1', '{"p_otra":1}') #>> '{error,code}', 'PGRST202', 'un argumento que no existe no calza');
select throws_ok($$ select public.claude_exam_call_v1((select id from running), 'public', 'claude_model_set_internal', '{}') $$, '42501', null, 'sólo lo del asistente');
select throws_ok($$ select public.claude_exam_call_v1((select id from running), 'auth', 'assistant_probe_v1', '{}') $$, '42501', null, 'y sólo en sus esquemas');
reset role;
select is((select count(*)::integer from public.assistant_probe_rows), 0, 'lo que escribió se deshizo');
select pg_temp.as_nobody();

select * from finish();
rollback;
