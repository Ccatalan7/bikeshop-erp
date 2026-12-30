begin;
select no_plan();

-- Claude también toma cosas de «Hoy» (20261231218000): qué puede tomar, con qué arma un presupuesto, qué deja la base de lo que él dice, y
-- que sólo una persona lo pone en el trabajo. Necesita la forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as $$ select ('c1a0de00-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.soy(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_n is null then '{"role": "service_role"}' else jsonb_build_object('sub', pg_temp.id(p_n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', case when p_n is null then '' else pg_temp.id(p_n)::text end, true) $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Toma', 'toma@example.invalid', 'America/Santiago', true), (pg_temp.id(2), 'Taller Vecino', 'vecino-toma@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo' || n || '-toma@example.invalid', '', now(), '{}', '{}', now(), now() from unnest(array[11, 12]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'mechanic', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.chat_after_hours_runtime (singleton, enabled, endpoint, quiet_minutes) values (true, true, 'https://example.invalid/functions/v1/chat-after-hours', 2)
on conflict (singleton) do update set enabled = true, endpoint = excluded.endpoint;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'install_price:tube:tubes', '2000')
on conflict (tenant_id, key) do update set value = excluded.value;

set local session_replication_role = replica;
insert into public.product_categories (id, tenant_id, name, full_path, is_active) values (pg_temp.id(41), pg_temp.id(1), 'Cámaras', 'Repuestos / Ruedas / Cámaras', true);
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, track_stock, inventory_qty, category_id) values
  (pg_temp.id(51), pg_temp.id(1), 'Cámara 26 x 1.95 válvula auto', 'CAM-26', 6000, 2100, false, 'product', true, true, 4, pg_temp.id(41)),
  (pg_temp.id(52), pg_temp.id(1), 'Centrado de rueda', 'SER-CEN', 10000, 0, true, 'service', true, false, 0, null),
  (pg_temp.id(53), pg_temp.id(1), 'Candado que nadie pidió', 'CAN-1', 9000, 3000, false, 'product', true, true, 2, null),
  (pg_temp.id(54), pg_temp.id(2), 'Centrado del vecino', 'VEC-1', 1, 0, true, 'service', true, false, 0, null);
insert into public.customers (id, tenant_id, name, phone, is_active) values (pg_temp.id(21), pg_temp.id(1), 'Persona Una', '+56 9 0000 0021', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size) values (pg_temp.id(31), pg_temp.id(1), pg_temp.id(21), 'Marca', 'Modelo', '26"');
create function pg_temp.trabajo(p_n integer, p_pide text, p_tenant integer default 1) returns void language sql as $$
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, client_request, status, status_id, workflow_kind, job_type, intake_kind, quotation_status, total_cost, created_at)
  values (pg_temp.id(p_n), pg_temp.id(p_tenant), 'TO-' || p_n, pg_temp.id(21), pg_temp.id(31), p_pide, 'PENDIENTE', (select st.id from public.job_statuses st where st.tenant_id = pg_temp.id(p_tenant) and upper(st.code) = 'PENDIENTE' limit 1), 'quotation', 'quotation', 'bike', 'pending', 0, now() - interval '1 hour');
  insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, order_index, work_requested) values (pg_temp.id(p_n + 1000), pg_temp.id(p_tenant), pg_temp.id(p_n), pg_temp.id(31), 0, p_pide);
$$;
select pg_temp.trabajo(101, 'CAMBIO DE CÁMARA TRASERA'), pg_temp.trabajo(102, 'DIAGNÓSTICO COMPLETO'), pg_temp.trabajo(103, null), pg_temp.trabajo(104, 'CENTRADO DE RUEDA TRASERA'),
       pg_temp.trabajo(105, 'CAMBIO DE CÁMARA DELANTERA', 2);
-- Uno parecido, de antes: así se cobró.
select pg_temp.trabajo(90, 'CAMBIO DE CAMARA TRASERA');
update public.mechanic_jobs set created_at = now() - interval '40 days', total_cost = 8000 where id = pg_temp.id(90);
insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, product_name, quantity, unit_price, total_price, item_type) values
  (pg_temp.id(901), pg_temp.id(1), pg_temp.id(90), pg_temp.id(51), 'Cámara 26 x 1.95 válvula auto', 1, 8000, 8000, 'product'),
  (pg_temp.id(902), pg_temp.id(1), pg_temp.id(104), pg_temp.id(52), 'Centrado de rueda', 1, 10000, 10000, 'service');
set local session_replication_role = origin;

create function pg_temp.pide(p_n integer, p_note text default null) returns jsonb language sql as $$
  select public.today_claude_take_v1(jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('key', 'job:' || p_n, 'kind', 'quote', 'job', pg_temp.id(p_n), 'note', p_note)))) $$;
create function pg_temp.negada(p jsonb) returns text language sql as $$ select p#>>'{refused,0,why}' $$;
create function pg_temp.va(p_n integer) returns jsonb language sql as $$
  select live from jsonb_array_elements(public.today_claude_works_internal(pg_temp.id(1))) live where live->>'key' = 'job:' || p_n $$;
create function pg_temp.obra(p_n integer) returns public.today_claude_work language sql as $$
  select work from public.today_claude_work work where work.item_key = 'job:' || p_n order by work.created_at desc, work.id limit 1 $$;
create function pg_temp.deja(p_n integer, p_result jsonb, p_error text default null) returns text language plpgsql as $$
declare v text; v_was text := current_setting('request.jwt.claims', true);
begin
  perform pg_temp.soy(null);
  -- Lo recoge la función con su boleto, y ahí se ve qué se le ofreció.
  update public.today_claude_work set token_hash = encode(extensions.digest('boleto', 'sha256'), 'hex') where id = (pg_temp.obra(p_n)).id;
  perform public.today_claude_redeem_v1((pg_temp.obra(p_n)).id, 'boleto');
  v := public.today_claude_finish_v1((pg_temp.obra(p_n)).id, 'modelo', p_result, p_error, 0.03);
  perform set_config('request.jwt.claims', v_was, true);
  return v;
end $$;
create function pg_temp.linea(p_product integer, p_quantity integer default 1, p_side text default 'rear', p_fitted boolean default true) returns jsonb language sql as $$
  select jsonb_build_object('id', pg_temp.id(p_product), 'cantidad', p_quantity, 'lado', p_side, 'puesto', p_fitted, 'por_que', 'Lo pidió') $$;
create function pg_temp.lineas(p_n integer) returns text language sql as $$
  select string_agg(concat_ws(' ', item.product_name, item.quantity::integer, item.unit_price::integer, item.total_price::integer, item.location_key, item.item_type), ' / ' order by item.created_at, item.id)
    from public.mechanic_job_items item where item.job_id = pg_temp.id(p_n) $$;

-- 1. Apagado no existe ------------------------------------------------------------------------------------------------------------------

select pg_temp.soy(11);
select throws_ok($$select pg_temp.pide(101)$$, '55000', 'today_claude_off', 'apagado no se le pasa nada');
select is(public.today_claude_internal(pg_temp.id(1)), '{}'::jsonb, 'y la lista no lo nombra');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'today_claude_mode', 'on'), (pg_temp.id(2), 'today_claude_mode', 'on');
select is(public.today_claude_internal(pg_temp.id(1)), '{"taken": {"works": []}}'::jsonb, 'prendido, la app sabe que se le puede pasar');

-- 2. Qué puede tomar ----------------------------------------------------------------------------------------------------------------------

select is(pg_temp.negada(pg_temp.pide(102)), 'falta revisarla', 'un diagnóstico completo es mirarla');
select is(pg_temp.negada(pg_temp.pide(103)), 'no dice qué pidió', 'sin pedido no hay qué armar');
select is(pg_temp.negada(pg_temp.pide(104)), 'ya tiene líneas', 'lo que alguien empezó no se toca');
select is(pg_temp.negada(pg_temp.pide(105)), 'ya no está', 'el trabajo del vecino no existe');
select is((select count(*) from public.today_claude_work), 0::bigint, 'y nada de eso queda anotado');
select is(pg_temp.negada(pg_temp.pide(102, 'Cotízale una cámara trasera')), null, 'con una nota que dice qué cotizar, sí');
select throws_ok($$select public.today_claude_take_v1('[]')$$, '22023', 'today_claude_invalid', 'una lista vacía no es nada');
select throws_ok($$select public.today_claude_take_v1('[{"key": "job:1", "kind": "quote", "job": "1"}]')$$, '22023', 'today_claude_invalid', 'ni un trabajo que no es un trabajo');

-- 3. Con qué lo arma ----------------------------------------------------------------------------------------------------------------------

create temp table contexto on commit drop as select public.today_claude_quote_context_internal(pg_temp.id(1), pg_temp.id(101), 'Válvula de auto') as c;
select is((select concat_ws(' | ', c->>'nota', c->>'pedido', c#>>'{bicicleta,aro}') from contexto), 'Válvula de auto | CAMBIO DE CÁMARA TRASERA | 26"', 'la nota, lo que pidió y qué bicicleta es');
select is((select concat_ws(' ', option->>'lado', option->>'instalacion', part->>'nombre', round((part->>'precio')::numeric), part->>'stock')
     from contexto, jsonb_array_elements(c->'opciones') option, jsonb_array_elements(option->'repuestos') part limit 1),
  'rear 2000 Cámara 26 x 1.95 válvula auto 6000 4', 'los repuestos de la bodega para eso, con lo que se suma por ponerlo');
select is((select string_agg(one->>'nombre', ', ') from contexto, jsonb_array_elements(c->'servicios') one), 'Centrado de rueda', 'los servicios de este taller, no los del vecino');
select is((select c#>>'{antes,0,lineas,0,nombre}' from contexto), 'Cámara 26 x 1.95 válvula auto', 'y cómo se cobró uno parecido');
select ok((select c::text !~ '(Persona Una|0000 0021|2100|"cost)' from contexto), 'sin el nombre del cliente, su teléfono ni lo que nos cuesta');

-- 4. Lo toma, y nadie más lo pide de nuevo ----------------------------------------------------------------------------------------------------

select is(pg_temp.pide(101)#>>'{works,0,state}', 'working', 'lo toma y lo está armando');
select is((select count(*) from net.http_request_queue where url = 'https://example.invalid/functions/v1/today-prepare' and body->>'work_id' = (pg_temp.obra(101)).id::text), 1::bigint,
  'se le pide a su función, con un boleto');
select pg_temp.pide(101);
select is((select count(*) from public.today_claude_work where item_key = 'job:101'), 1::bigint, 'pasárselo otra vez es el mismo');
select pg_temp.pide(101, 'Con válvula francesa');
select is((select string_agg(state, ' ' order by created_at, state) from public.today_claude_work where item_key = 'job:101'), 'dropped working', 'con otra nota es otro pedido, y el anterior se suelta');
select is(jsonb_array_length((public.agent_today_v1())#>'{taken,works}'), 2, 'la lista dice lo que tiene');

-- 5. Lo que él dice pasa por la base -------------------------------------------------------------------------------------------------------------

select throws_ok($$select public.today_claude_redeem_v1((pg_temp.obra(101)).id, 'x')$$, '42501', 'today_claude_service_only', 'una persona no recoge el encargo');
select throws_ok($$select public.today_claude_finish_v1((pg_temp.obra(101)).id, 'm', '{}')$$, '42501', 'today_claude_service_only', 'ni lo contesta');
select pg_temp.soy(null);
select is(public.today_claude_redeem_v1((pg_temp.obra(101)).id, 'otro boleto'), null, 'con otro boleto no se recoge');
select pg_temp.soy(11);
select is(pg_temp.deja(101, jsonb_build_object('no_puede', '', 'lineas', jsonb_build_array(pg_temp.linea(51), pg_temp.linea(52, 2, 'both', false), pg_temp.linea(53), pg_temp.linea(54), '{"id": "inventado"}'::jsonb),
    'falta_saber', '[{"que": "válvula de la cámara", "a_quien": "cliente", "pregunta": "¿Es de auto o francesa?"}, {"que": "si la llanta está sana", "a_quien": "taller", "pregunta": "x"}]'::jsonb)),
  'ready', 'queda lista');
select is((select string_agg(concat_ws(' ', line->>'name', line->>'quantity', line->>'unit', line->>'total', line->>'side', line->>'stock'), ' / ' order by n)
     from jsonb_array_elements(pg_temp.va(101)->'lines') with ordinality x(line, n)),
  'Cámara 26 x 1.95 válvula auto 1 8000 8000 rear 4 / Centrado de rueda 2 10000 20000 both',
  'la base pone el nombre y el precio, con la instalación; lo que no se le ofreció, lo del vecino y lo inventado no entran');
select is((select string_agg(concat_ws(' ', item->>'what', item->>'who', item->>'ask'), ' / ') from jsonb_array_elements(pg_temp.va(101)->'unknown') item),
  'válvula de la cámara customer ¿Es de auto o francesa? / si la llanta está sana shop', 'y dice qué le faltó, con la pregunta sólo si es para el cliente');
select is(pg_temp.lineas(101), null, 'en el trabajo todavía no hay nada');
select pg_temp.soy(null);
select is(public.today_claude_finish_v1((pg_temp.obra(101)).id, 'm', '{"lineas": []}'), 'ignored', 'una segunda respuesta no pisa la primera');
select pg_temp.soy(11);

-- 6. Una persona lo aprueba ------------------------------------------------------------------------------------------------------------------------

select throws_ok($$select public.today_claude_quote_add_v1((pg_temp.obra(101)).id, array[1, 2])$$, '22023', 'today_claude_invalid', 'sin ninguna línea no hay presupuesto');
select is((public.today_claude_quote_add_v1((pg_temp.obra(101)).id, array[2]))->>'total', '8000', 'lo que se desmarcó no va');
select is(pg_temp.lineas(101), 'Cámara 26 x 1.95 válvula auto 1 8000 8000 rear product', 'queda en el trabajo, con su lado');
select is((select concat_ws(' ', job_bike_id = pg_temp.id(1101), product_id = pg_temp.id(51), service_product_id) from public.mechanic_job_items where job_id = pg_temp.id(101)), 't t', 'en su bicicleta y con su producto');
select is((select round(total_cost) from public.mechanic_jobs where id = pg_temp.id(101)), 8000::numeric, 'y el trabajo suma');
select is((public.today_claude_quote_add_v1((pg_temp.obra(101)).id, array[2]))->>'replayed', 'true', 'el mismo toque otra vez no agrega de nuevo');
select is((select count(*) from public.mechanic_job_items where job_id = pg_temp.id(101)), 1::bigint, 'sigue siendo una línea');
select is(pg_temp.va(101), null, 'y sale de lo que tiene Claude');
select is((select settled_by from public.today_claude_work where id = (pg_temp.obra(101)).id), pg_temp.id(11), 'a nombre de quien lo aprobó');

savepoint puesto;
select is((public.today_claude_quote_undo_v1((pg_temp.obra(101)).id))->>'undone', 'true', 'se deshace');
select is(pg_temp.lineas(101), null, 'el trabajo queda como estaba');
select is(pg_temp.va(101)->>'state', 'ready', 'y lo armado sigue ahí');
rollback to savepoint puesto;
update public.mechanic_job_items set unit_price = 7000, total_price = 7000 where job_id = pg_temp.id(101);
select throws_ok($$select public.today_claude_quote_undo_v1((pg_temp.obra(101)).id)$$, '55000', 'today_claude_changed', 'si alguien cambió la línea, no se borra desde aquí');
rollback to savepoint puesto;
insert into public.mechanic_job_approvals (tenant_id, job_id, scope, channel, approved_at, approved_total, snapshot, evidence, operation_key, actor_id)
select pg_temp.id(1), pg_temp.id(101), 'quote', 'in_person', now(), 8000, '{}', '{}', 'toma-aprobada', pg_temp.id(11);
select throws_ok($$select public.today_claude_quote_undo_v1((pg_temp.obra(101)).id)$$, '55000', 'today_claude_changed', 'aprobado por el cliente, tampoco');
rollback to savepoint puesto;

-- 7. Cuando no puede, o alguien se adelantó ------------------------------------------------------------------------------------------------------------

select is(pg_temp.deja(102, '{"lineas": [], "falta_saber": [], "no_puede": "falta revisarla"}'), 'failed', 'si no puede, lo dice');
select is((select concat_ws(' ', v->>'state', v->>'why') from pg_temp.va(102) v), 'failed falta revisarla', 'con sus palabras');
select pg_temp.pide(102, 'Una cámara trasera');
select is(pg_temp.va(102)->>'state', 'working', 'y se le puede pasar de nuevo');
select is(pg_temp.deja(102, null, 'tiempo_agotado'), 'failed', 'si la función falla');
select is(pg_temp.va(102)->>'why', 'no respondió', 'también se sabe');
select pg_temp.pide(102, 'Una cámara trasera, otra vez');
update public.today_claude_work set lease_until = now() - interval '1 second' where id = (pg_temp.obra(102)).id;
select is((select concat_ws(' ', v->>'state', v->>'why') from pg_temp.va(102) v), 'failed no respondió', 'una que nunca volvió no queda armándose para siempre');
select pg_temp.pide(102, 'Una cámara más');
select is(pg_temp.deja(102, jsonb_build_object('lineas', jsonb_build_array(pg_temp.linea(51)))), 'ready', 'esta vez sí');
set local session_replication_role = replica;
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, quantity, unit_price, total_price, item_type) values (pg_temp.id(1), pg_temp.id(102), pg_temp.id(52), 'Centrado de rueda', 1, 10000, 10000, 'service');
set local session_replication_role = origin;
select is(pg_temp.va(102), null, 'si alguien le puso líneas mientras tanto, lo de Claude ya no se ofrece');
select throws_ok($$select public.today_claude_quote_add_v1((pg_temp.obra(102)).id)$$, '55000', 'today_claude_changed', 'ni se agrega encima');
select public.today_claude_drop_v1(array[(pg_temp.obra(102)).id]);
select is((select state from public.today_claude_work where id = (pg_temp.obra(102)).id), 'dropped', 'y se le puede quitar');

-- Lo que no va adelante ni atrás también queda en el trabajo (20261231220000): un servicio, o algo de las dos ruedas.
set local session_replication_role = replica;
select pg_temp.trabajo(106, 'CENTRAR Y CAMBIAR LAS DOS CÁMARAS');
set local session_replication_role = origin;
select pg_temp.pide(106);
select is(pg_temp.deja(106, jsonb_build_object('lineas', jsonb_build_array(pg_temp.linea(52, 1, 'none', false), pg_temp.linea(51, 2, 'both')))), 'ready', 'un servicio sin lado y dos cámaras');
select is((public.today_claude_quote_add_v1((pg_temp.obra(106)).id)->>'count'), '2', 'se aprueban las dos');
select is(pg_temp.lineas(106), 'Centrado de rueda 1 10000 10000 none service / Cámara 26 x 1.95 válvula auto 2 8000 16000 none product', 'sin lado, como las escribe el formulario');
select is((public.today_claude_quote_undo_v1((pg_temp.obra(106)).id)->>'count'), '2', 'y también se deshacen');

-- Uno que se cancela con la ficha abierta: ni líneas ni presupuesto al cliente.
select ok((select live->>'state' from jsonb_array_elements(public.today_claude_works_internal(pg_temp.id(1))) live where live->>'key' = 'job:106') = 'ready', 'deshecho, sigue por aprobar');
set local session_replication_role = replica;
update public.mechanic_jobs set status_id = (select st.id from public.job_statuses st where st.tenant_id = pg_temp.id(1) and upper(st.code) = 'CANCELADO' limit 1) where id = pg_temp.id(106);
set local session_replication_role = origin;
select throws_ok($$select public.today_claude_quote_add_v1((pg_temp.obra(106)).id)$$, '55000', 'today_claude_changed', 'cancelado, ya no se aprueba');
select public.today_claude_drop_v1(array[(pg_temp.obra(106)).id]);
select is(pg_temp.negada(pg_temp.pide(106)), 'ya no se presupuesta', 'ni se le puede pasar otra vez');

-- 8. La respuesta de un chat ---------------------------------------------------------------------------------------------------------------------------

set local session_replication_role = replica;
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values (pg_temp.id(3), pg_temp.id(1), 'toma-telefono', 'Taller', true);
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type, last_message_at)
values (pg_temp.id(71), pg_temp.id(1), 'support', 'whatsapp', 'Chat', 'active', pg_temp.id(11), 'customer', now()), (pg_temp.id(72), pg_temp.id(1), 'support', 'whatsapp', 'Contestado', 'active', pg_temp.id(11), 'customer', now());
insert into public.whatsapp_conversation_bindings (tenant_id, channel_id, conversation_id, external_wa_id, contact_name, customer_id) values (pg_temp.id(1), pg_temp.id(3), pg_temp.id(71), '56900000071', 'Contacto', pg_temp.id(21));
insert into public.messages (id, conversation_id, tenant_id, content, type, metadata, message_direction, external_provider, external_message_id, created_at) values
  (pg_temp.id(711), pg_temp.id(71), pg_temp.id(1), '¿A qué hora cierran?', 'text', '{}', 'inbound', 'whatsapp', 'wamid.toma.1', now() - interval '20 minutes');
set local session_replication_role = origin;
create function pg_temp.pide_chat(p_n integer) returns jsonb language sql as $$
  select public.today_claude_take_v1(jsonb_build_array(jsonb_build_object('key', 'chat:' || p_n, 'kind', 'reply', 'chat', pg_temp.id(p_n)))) $$;
create function pg_temp.va_chat(p_n integer) returns jsonb language sql as $$
  select live from jsonb_array_elements(public.today_claude_works_internal(pg_temp.id(1))) live where live->>'key' = 'chat:' || p_n $$;
select is(pg_temp.negada(pg_temp.pide_chat(72)), 'ya se contestó', 'un chat sin nada que contestar no se le pasa');
select ok(pg_temp.negada(pg_temp.pide_chat(71)) is null, 'uno que espera, sí');
select is(pg_temp.va_chat(71)->>'state', 'working', 'la está escribiendo');
select is((select concat_ws(' ', for_team, replay, mode) from public.chat_after_hours_replies where id = (select reply_id from public.today_claude_work where item_key = 'chat:71')), 't t shadow', 'es la misma propuesta de la ficha: no puede salir sola');
select public.chat_after_hours_finish_internal((select reply_id from public.today_claude_work where item_key = 'chat:71'),
  '{"tipo": "servicio", "responder": true, "respuesta": "Buenas! La vemos hoy.", "queda_para_el_equipo": false, "por_que": "Prueba."}'::jsonb, '{}', 'modelo', 0.03, null, now());
select is((select concat_ws(' ', v->>'state', v->>'text') from pg_temp.va_chat(71) v), 'ready Buenas! La vemos hoy.', 'vuelve lista, con lo que escribió');
select ok((select finished_at is not null from public.today_claude_work where item_key = 'chat:71'), 'y la fila se entera sola: cambia su tabla, que es la que avisa');
set local session_replication_role = replica;
insert into public.messages (id, conversation_id, tenant_id, content, type, metadata, message_direction, external_provider, external_message_id, created_at) values
  (pg_temp.id(712), pg_temp.id(71), pg_temp.id(1), '¿Y el sábado?', 'text', '{}', 'inbound', 'whatsapp', 'wamid.toma.2', now());
set local session_replication_role = origin;
select is(pg_temp.va_chat(71), null, 'si escribe de nuevo, ésa ya no sirve');

-- 9. El vecino y los permisos ------------------------------------------------------------------------------------------------------------------------

select pg_temp.soy(12);
select throws_ok($$select public.today_claude_quote_add_v1((pg_temp.obra(101)).id)$$, 'P0002', 'today_claude_not_found', 'el vecino no aprueba lo de otro');
select throws_ok($$select public.today_claude_quote_undo_v1((pg_temp.obra(101)).id)$$, 'P0002', 'today_claude_not_found', 'ni lo deshace');
select is(public.today_claude_drop_v1(array[(pg_temp.obra(101)).id]), '{"works": []}'::jsonb, 'ni lo ve');
select is((select string_agg(distinct p.proname, ' ' order by p.proname) from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.proname like 'today_claude%' and has_function_privilege('authenticated', p.oid, 'execute')),
  'today_claude_drop_v1 today_claude_quote_add_v1 today_claude_quote_undo_v1 today_claude_take_v1', 'una sesión sólo pasa, suelta, aprueba y deshace');
select ok(not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'today_claude%' or p.proname = 'chat_reply_ask_internal') and has_function_privilege('anon', p.oid, 'execute')),
  'sin sesión, nada');
select ok(not has_table_privilege('authenticated', 'public.today_claude_work', 'select'), 'y la tabla no se lee directo');

select * from finish();
rollback;
