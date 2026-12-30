begin;
select no_plan();

-- Un chat se contesta desde «Hoy» (20261231128000): qué se ve para contestar, y la respuesta que Claude deja escrita
-- para que una persona la lea, la cambie y la mande. Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('e5c81280-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Contesta', 'contesta@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-contesta@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo' || n || '-contesta@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12, 13]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12), pg_temp.id(13));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'mechanic', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.website_settings (tenant_id, key, value)
select pg_temp.id(1), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from generate_series(0, 6) d;
insert into public.chat_after_hours_runtime (singleton, enabled, endpoint, quiet_minutes) values (true, true, 'https://example.invalid/after-hours', 2)
on conflict (singleton) do update set enabled = true, endpoint = excluded.endpoint;
insert into public.customers (id, tenant_id, name, phone, is_active) values
  (pg_temp.id(21), pg_temp.id(1), 'Persona Una', '+56 9 0000 0021', true), (pg_temp.id(22), pg_temp.id(1), 'Persona Dos', '+56 9 0000 0022', true);
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values (pg_temp.id(3), pg_temp.id(1), 'contesta-telefono', 'Taller', true);

create function pg_temp.soy(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_n is null then '{"role": "service_role"}'
           else jsonb_build_object('sub', pg_temp.id(p_n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', case when p_n is null then '' else pg_temp.id(p_n)::text end, true) $$;
create function pg_temp.chat(p_n integer, p_channel text, p_customer integer default null) returns void language sql as $$
  insert into public.conversations (id, tenant_id, type, channel, title, status, created_by, counterparty_type, last_message_at)
  values (pg_temp.id(p_n), pg_temp.id(1), 'support', p_channel, 'Chat ' || p_n, 'active', pg_temp.id(11), 'customer', now());
  insert into public.whatsapp_conversation_bindings (tenant_id, channel_id, conversation_id, external_wa_id, contact_name, customer_id)
  select pg_temp.id(1), pg_temp.id(3), pg_temp.id(p_n), '5690000' || p_n, 'Contacto ' || p_n, pg_temp.id(p_customer) where p_channel = 'whatsapp';
$$;
create function pg_temp.dice(p_n integer, p_chat integer, p_direction text, p_text text, p_ago interval, p_metadata jsonb default '{}', p_type text default 'text')
returns void language sql as $$
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata, message_direction, external_provider, external_message_id, created_at)
  select pg_temp.id(p_n), pg_temp.id(p_chat), case when p_direction = 'outbound' then pg_temp.id(11) end, pg_temp.id(1), p_text, p_type, p_metadata, p_direction,
         c.channel, 'wamid.contesta.' || p_n, now() - p_ago from public.conversations c where c.id = pg_temp.id(p_chat);
$$;
create function pg_temp.ficha(p_chat integer) returns jsonb language sql stable as $$ select public.chat_reply_sheet_v1(pg_temp.id(p_chat)) $$;
create function pg_temp.dichos(p_chat integer) returns text language sql stable as $$
  select string_agg((case when (item->>'from_customer')::boolean then 'cliente' when item ? 'automatic' then 'solo' else 'taller' end) || ': ' || (item->>'content'), ' / ' order by n)
    from jsonb_array_elements(pg_temp.ficha(p_chat)->'messages') with ordinality m(item, n) $$;
create function pg_temp.modo(p_mode text) returns void language sql as $$
  insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'chat_reply_proposal_mode', p_mode)
  on conflict (tenant_id, key) do update set value = excluded.value $$;
create function pg_temp.propuestas(p_chat integer) returns bigint language sql stable as $$
  select count(*) from public.chat_after_hours_replies where conversation_id = pg_temp.id(p_chat) and for_team $$;
create function pg_temp.pedida(p_chat integer) returns public.chat_after_hours_replies language sql stable as $$
  select reply from public.chat_after_hours_replies reply where conversation_id = pg_temp.id(p_chat) and for_team order by created_at desc, id limit 1 $$;
-- Lo que contesta Claude, como llega de su función.
create function pg_temp.escribe(p_chat integer, p_text text, p_kind text default 'servicio', p_answers boolean default true) returns text language sql as $$
  select concat_ws(' ', done->>'state', done->>'skip_reason') from public.chat_after_hours_finish_internal((pg_temp.pedida(p_chat)).id,
    jsonb_build_object('tipo', p_kind, 'responder', p_answers, 'respuesta', p_text, 'queda_para_el_equipo', false, 'por_que', 'Prueba.'), '{}', 'modelo', 0.03, null, now()) done $$;

set local session_replication_role = replica;

-- 1. Lo que se ve ------------------------------------------------------------------------------------------------
select pg_temp.chat(31, 'whatsapp', 21);
select pg_temp.dice(301, 31, 'inbound', 'Hola, dejé la bici ayer', '30 hours');
select pg_temp.dice(302, 31, 'outbound', 'Recibida', '29 hours', '{"client_message_id": "workshop-notice:302"}');
select pg_temp.dice(303, 31, 'outbound', 'Buenas! La vemos hoy', '28 hours', '{"client_message_id": "temp-wa-303"}');
select pg_temp.dice(304, 31, 'inbound', '¿Cuánto sale la instalación?', '50 minutes');
select pg_temp.dice(305, 31, 'inbound', 'De los dos frenos', '49 minutes');
select pg_temp.dice(306, 31, 'inbound', '', '48 minutes',
  '{"storage_path": "chat/foto.jpg", "content_type": "image/jpeg", "raw_payload": {"message": {"type": "image"}}, "whatsapp_status_payload": {"x": 1}}', 'image');
select pg_temp.soy(11);
select is(pg_temp.dichos(31), 'cliente: Hola, dejé la bici ayer / solo: Recibida / taller: Buenas! La vemos hoy / cliente: ¿Cuánto sale la instalación? / cliente: De los dos frenos / cliente: ',
  'la conversación en orden, con quién dijo cada cosa');
select is(pg_temp.ficha(31)->>'phone', '569000031', 'a qué número se manda');
select is((pg_temp.ficha(31)->>'until')::timestamptz, now() - interval '48 minutes' + interval '24 hours', 'hasta un día después de su último mensaje se le puede escribir');
select ok((pg_temp.ficha(31)->>'can_write')::boolean, 'quien está en el taller puede contestar');
select is(pg_temp.ficha(31)#>'{messages,5,metadata}', '{"storage_path": "chat/foto.jpg", "content_type": "image/jpeg"}'::jsonb,
  'de la foto, sólo lo que hace falta para mostrarla');
select is(pg_temp.ficha(31)->'proposes', 'false'::jsonb, 'sin encenderla, no se ofrece propuesta');
select is(public.chat_reply_propose_v1(pg_temp.id(31)), '{"state": "none"}'::jsonb, 'ni se le pide');
select is(pg_temp.propuestas(31), 0::bigint, 'y no queda nada pedido');

-- Lo que espera va entero, aunque sea largo.
select pg_temp.soy(null);
select pg_temp.chat(32, 'whatsapp', 22);
select pg_temp.dice(320 + n, 32, 'inbound', 'Mensaje ' || n, make_interval(mins => 60 - n)) from generate_series(1, 9) n;
select pg_temp.soy(11);
select is(jsonb_array_length(pg_temp.ficha(32)->'messages'), 9, 'todo lo que nadie le ha contestado');

-- Quién puede verlo.
select throws_ok($$select public.chat_reply_sheet_v1(pg_temp.id(99))$$, 'P0002', 'chat_reply_not_found', 'un chat que no existe');
select pg_temp.soy(12);
select throws_ok($$select public.chat_reply_sheet_v1(pg_temp.id(31))$$, 'P0002', 'chat_reply_not_found', 'el de otro taller no se ve');
select throws_ok($$select public.chat_reply_propose_v1(pg_temp.id(31))$$, 'P0002', 'chat_reply_not_found', 'ni se le pide respuesta');
select pg_temp.soy(13);
select throws_ok($$select public.chat_reply_sheet_v1(pg_temp.id(31))$$, '42501', 'chat_reply_forbidden', 'quien no es del taller, tampoco');
select ok(not has_function_privilege('anon', 'public.chat_reply_sheet_v1(uuid)', 'execute') and not has_function_privilege('anon', 'public.chat_reply_propose_v1(uuid)', 'execute'),
  'sin sesión no se puede');

-- 2. Pedirla ------------------------------------------------------------------------------------------------------
select pg_temp.modo('on');
select pg_temp.soy(11);
select is(pg_temp.ficha(31)->'proposes', 'true'::jsonb, 'encendida, se ofrece');
select is(public.chat_reply_propose_v1(pg_temp.id(31))->>'state', 'writing', 'se le pide y la está escribiendo');
select is(public.chat_reply_propose_v1(pg_temp.id(31))->>'state', 'writing', 'preguntar de nuevo es la misma');
select is(pg_temp.propuestas(31), 1::bigint, 'una sola por los mismos mensajes');
select is(pg_temp.ficha(31)#>>'{proposal,state}', 'writing', 'y la ficha lo dice al abrirla');
select ok((pg_temp.pedida(31)).replay and (pg_temp.pedida(31)).mode = 'shadow' and (pg_temp.pedida(31)).asked_by = pg_temp.id(11),
  'es un ensayo: ninguna regla de lo que contesta solo la toma, y queda quién la pidió');
select is((pg_temp.pedida(31)).from_sequence, (select message_sequence - 1 from public.messages where id = pg_temp.id(304)), 'contesta desde lo que preguntó');
select pg_temp.soy(null);
select ok(not exists (select 1 from public.chat_waiting_internal(pg_temp.id(1), pg_temp.id(31), now()) w where w.last_id is null)
          and (select w.asks from public.chat_waiting_internal(pg_temp.id(1), pg_temp.id(31), now()) w), 'la pregunta sigue esperando: una propuesta no es una respuesta');

-- 3. Lo que Claude recibe --------------------------------------------------------------------------------------------
insert into public.job_statuses (id, tenant_id, code, name, stage, sort_order)
select pg_temp.id(41), pg_temp.id(1), 'EN_CURSO', 'En reparación', 'taller', 3
where not exists (select 1 from public.job_statuses where tenant_id = pg_temp.id(1) and code = 'EN_CURSO');
insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.id(51), pg_temp.id(1), pg_temp.id(21), 'Trek', 'Marlin');
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, status, status_id, created_at, updated_at, total_cost)
select pg_temp.id(61), pg_temp.id(1), pg_temp.id(21), pg_temp.id(51), 'PG-90001', 'EN_CURSO',
       (select id from public.job_statuses where tenant_id = pg_temp.id(1) and code = 'EN_CURSO' limit 1), now() - interval '1 day', now(), 28000;
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, quantity, unit_price, total_price, item_type) values
  (pg_temp.id(71), pg_temp.id(1), pg_temp.id(61), 'Instalación freno delantero', 1, 8000, 8000, 'service'),
  (pg_temp.id(72), pg_temp.id(1), pg_temp.id(61), 'Instalación freno trasero', 1, 9000, 9000, 'service'),
  (pg_temp.id(73), pg_temp.id(1), pg_temp.id(61), 'Ajuste', 1, 11000, 11000, 'service');
-- El de otra persona no le llega.
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, status, created_at, updated_at)
values (pg_temp.id(62), pg_temp.id(1), pg_temp.id(22), 'PG-90002', 'EN_CURSO', now() - interval '1 day', now());
create function pg_temp.contexto(p_chat integer) returns jsonb language sql stable as $$ select public.chat_after_hours_context_internal((pg_temp.pedida(p_chat)).id) $$;
select is(pg_temp.contexto(31)->>'para', 'equipo', 'sabe que la lee una persona');
select is(jsonb_array_length(pg_temp.contexto(31)->'trabajos'), 1, 'sólo los trabajos de quien escribe');
select is((select string_agg(line->>'nombre' || ' ' || (line->>'total'), ', ' order by line->>'nombre') from jsonb_array_elements(pg_temp.contexto(31)#>'{trabajos,0,lineas}') line),
  (select string_agg(product_name || ' ' || total_price, ', ' order by product_name) from public.mechanic_job_items where job_id = pg_temp.id(61)), 'con sus líneas y lo que cuestan');
select ok(not (pg_temp.contexto(31)#>'{trabajos,0}' ? 'estados') and not (pg_temp.contexto(31)#>'{trabajos,0}' ? 'avisos'), 'sin la bitácora');
insert into public.chat_after_hours_replies (id, tenant_id, conversation_id, channel, mode, as_of, closed_from, from_sequence, to_sequence, state, while_open)
values (pg_temp.id(80), pg_temp.id(1), pg_temp.id(32), 'whatsapp', 'on', now(), now() - interval '1 hour', 0, 1, 'dispatched', true);
select ok(not (public.chat_after_hours_context_internal(pg_temp.id(80)) ?| array['para', 'trabajos', 'quien_responde']),
  'lo que contesta solo recibe lo de siempre: los montos de un trabajo no van ahí');

-- 4. Lo que queda propuesto ------------------------------------------------------------------------------------------
create function pg_temp.de_nuevo(p_chat integer) returns void language sql as $$
  update public.chat_after_hours_replies set state = 'dispatched', skip_reason = null, reply_text = null, finished_at = null, lease_until = now() + interval '3 minutes'
   where id = (pg_temp.pedida(p_chat)).id $$;
select is(pg_temp.escribe(31, 'Buenas! La instalación de los dos frenos sale $17.000.'), 'drafted', 'la suma de dos líneas se puede decir');
select pg_temp.soy(11);
select is(pg_temp.ficha(31)->'proposal', '{"state": "ready", "text": "Buenas! La instalación de los dos frenos sale $17.000."}'::jsonb, 'y la persona la lee');
select is(public.chat_reply_propose_v1(pg_temp.id(31))->>'text', 'Buenas! La instalación de los dos frenos sale $17.000.', 'pedirla otra vez no gasta de nuevo');
select pg_temp.soy(null);
select is((select count(*) from public.messages where conversation_id = pg_temp.id(31) and message_direction = 'outbound'), 2::bigint, 'no salió nada');
select is((select count(*) from public.whatsapp_outbox where tenant_id = pg_temp.id(1)), 0::bigint, 'ni quedó en la bandeja');

select pg_temp.de_nuevo(31);
select is(pg_temp.escribe(31, 'El total es $28.000.'), 'drafted', 'el total del trabajo');
select pg_temp.de_nuevo(31);
select is(pg_temp.escribe(31, 'Sale $19.500.'), 'skipped precio_no_verificado', 'una cifra que no está en ninguna parte no se propone');
select pg_temp.de_nuevo(31);
select is(pg_temp.escribe(31, 'Atendemos hasta las 19:00.', 'horario'), 'drafted', 'una hora del horario');
select pg_temp.de_nuevo(31);
select is(pg_temp.escribe(31, 'Va a estar a las 16:45.', 'bicicleta'), 'skipped hora_no_verificada', 'una hora inventada, no');
select pg_temp.de_nuevo(31);
select is(pg_temp.escribe(31, 'Su bici está lista para retiro.', 'bicicleta'), 'drafted', 'en qué va lo confirma quien la manda');
select pg_temp.de_nuevo(31);
select is(pg_temp.escribe(31, 'Más en https://otra-tienda.example.com'), 'skipped enlace_no_permitido', 'sólo enlaces del taller');
select pg_temp.de_nuevo(31);
select is(pg_temp.escribe(31, '', 'persona', false), 'skipped para_el_equipo', 'si sólo lo sabe la persona, no propone nada');
select pg_temp.soy(11);
select is(pg_temp.ficha(31)->'proposal', '{"state": "none"}'::jsonb, 'y la ficha queda con el campo vacío');

-- 5. Los productos que miró, con lo que queda ---------------------------------------------------------------------------
select pg_temp.soy(null);
insert into public.products (id, tenant_id, name, sku, price, inventory_qty, is_active, is_service, track_stock) values
  (pg_temp.id(91), pg_temp.id(1), 'Cámara 29', 'CONTESTA-91', 6000, 3, true, false, true),
  (pg_temp.id(92), pg_temp.id(1), 'Cámara 26', 'CONTESTA-92', 5000, 0, true, false, true);
select pg_temp.de_nuevo(31);
update public.chat_after_hours_replies set facts = facts || '{"catalogo": [
  {"sku": "CONTESTA-92", "nombre": "Cámara 26", "precio": 5000, "hay_stock": false},
  {"sku": "CONTESTA-91", "nombre": "Cámara 29", "precio": 6000, "hay_stock": true},
  {"sku": "CONTESTA-91", "nombre": "Cámara 29", "precio": 6000, "hay_stock": true}]}'::jsonb where id = (pg_temp.pedida(31)).id;
select is(pg_temp.escribe(31, 'Sí, la cámara 29 sale $6.000.', 'producto'), 'drafted', 'un precio del catálogo');
select pg_temp.soy(11);
select is(pg_temp.ficha(31)#>'{proposal,products}', '[{"left": 3, "name": "Cámara 29", "price": 6000}, {"left": 0, "name": "Cámara 26", "price": 5000}]'::jsonb,
  'primero el que nombra, sin repetir, y cuántos quedan ahora');

-- 6. Un mensaje nuevo pide otra; contestado, ninguna -----------------------------------------------------------------------
select pg_temp.soy(null);
select pg_temp.dice(307, 31, 'inbound', '¿Y para cuándo?', '2 minutes');
select pg_temp.soy(11);
select is(pg_temp.ficha(31)->'proposal', null, 'la de antes no contesta lo nuevo');
select is(public.chat_reply_propose_v1(pg_temp.id(31))->>'state', 'writing', 'se pide otra');
select is(pg_temp.propuestas(31), 2::bigint, 'y son dos');
select pg_temp.soy(null);
update public.chat_after_hours_replies set lease_until = now() - interval '1 minute' where id = (select id from public.chat_after_hours_replies where conversation_id = pg_temp.id(31) and for_team and state = 'dispatched');
select pg_temp.soy(11);
select is(public.chat_reply_propose_v1(pg_temp.id(31))->>'state', 'none', 'si no contestó a tiempo, no se espera más');
select pg_temp.soy(null);
select pg_temp.dice(308, 31, 'outbound', 'El lunes', '1 minute', '{"client_message_id": "temp-wa-308"}');
select pg_temp.soy(11);
select is(pg_temp.ficha(31)->'proposes', 'false'::jsonb, 'contestado, no hay qué proponer');
select is(public.chat_reply_propose_v1(pg_temp.id(31)), '{"state": "none"}'::jsonb, 'ni aunque se pida');

-- 7. Nada la manda ----------------------------------------------------------------------------------------------------------
select pg_temp.soy(null);
set local session_replication_role = origin;
select throws_ok($$update public.chat_after_hours_replies set state = 'sent' where for_team and conversation_id = pg_temp.id(31)$$, '23514', null, 'una propuesta no puede quedar como enviada');
select throws_ok($$update public.chat_after_hours_replies set replay = false where for_team and conversation_id = pg_temp.id(31)$$, '23514', null, 'ni pasar a ser una respuesta de Claude');

select * from finish();
rollback;
