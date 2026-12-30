begin;
select no_plan();

-- «Después» espera a que pase algo (20261231211000): qué puede esperar cada fila, cuándo se cumple y cómo vuelve. Necesita la forma de
-- producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as $$ select ('a2110000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.hoy() returns date language sql stable as $$ select (now() at time zone 'America/Santiago')::date $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Vuelta', 'vuelta@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-vuelta@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(90 + n), 'authenticated', 'authenticated', 'vuelta-' || n || '@example.invalid', '', now(), '{"account_type":"erp_staff"}', '{}', now(), now() from generate_series(1, 3) n;
delete from public.user_profiles where user_id in (select pg_temp.id(90 + n) from generate_series(1, 3) n);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(91), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(92), pg_temp.id(1), 'mechanic', '{}', true), (pg_temp.id(93), pg_temp.id(2), 'admin', '{}', true);
-- Abre de lunes a sábado.
insert into public.website_settings (tenant_id, key, value)
select t.id, 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text
  from (values (pg_temp.id(1)), (pg_temp.id(2))) t(id) cross join generate_series(1, 6) d group by t.id on conflict (tenant_id, key) do update set value = excluded.value;
delete from public.workshop_calendar_days where tenant_id in (pg_temp.id(1), pg_temp.id(2));
insert into public.customers (id, tenant_id, name, phone) values (pg_temp.id(10), pg_temp.id(1), 'Paulina Inventada', '+56900000010');
insert into public.suppliers (id, tenant_id, name, is_active) values (pg_temp.id(20), pg_temp.id(1), 'Rodados del Sur', true);
insert into public.supplier_contacts (id, tenant_id, supplier_id, name, phone, is_primary, is_active)
values (pg_temp.id(21), pg_temp.id(1), pg_temp.id(20), 'Nico', '+56900000020', true, true);
set local session_replication_role = replica;
insert into public.conversations (id, tenant_id, type, title, status, channel, counterparty_type, last_message_at, created_at, updated_at) values
  (pg_temp.id(30), pg_temp.id(1), 'support', 'Paulina', 'active', 'whatsapp', 'customer', now() - interval '2 hours', now(), now()),
  (pg_temp.id(31), pg_temp.id(1), 'support', 'Rodados', 'active', 'whatsapp', 'supplier', now() - interval '1 hour', now(), now()),
  (pg_temp.id(32), pg_temp.id(2), 'support', 'Vecino', 'active', 'whatsapp', 'customer', now() - interval '1 hour', now(), now());
insert into public.whatsapp_conversation_bindings (tenant_id, conversation_id, channel_id, external_wa_id, external_phone_number, contact_name, supplier_contact_id) values
  (pg_temp.id(1), pg_temp.id(31), pg_temp.id(29), '56900000020', '+56900000020', 'Nico', pg_temp.id(21));
create function pg_temp.escribe(p_chat integer, p_way text, p_at timestamptz) returns void language sql as $$
  insert into public.messages (id, conversation_id, tenant_id, content, type, message_direction, created_at)
  select gen_random_uuid(), pg_temp.id(p_chat), chat.tenant_id, 'hola', 'text', p_way, p_at from public.conversations chat where chat.id = pg_temp.id(p_chat) $$;
select pg_temp.escribe(30, 'outbound', now() - interval '2 hours'), pg_temp.escribe(31, 'outbound', now() - interval '1 hour');
set local session_replication_role = origin;

create function pg_temp.soy(p_n integer) returns void language sql as $$
  select set_config('request.jwt.claims', case p_n when 0 then '{}' else json_build_object('sub', pg_temp.id(90 + p_n), 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', case p_n when 0 then '' else pg_temp.id(90 + p_n)::text end, true) $$;

-- 1. Qué puede esperar cada fila -------------------------------------------------------------------------------------------------------------------

-- Un martes a las 15:00: el sábado es dentro de cuatro días, y el lunes siguiente abre.
create function pg_temp.puede(p_kind text, p_data jsonb, p_now timestamptz default '2026-12-15 18:00+00') returns text language sql as $$
  select string_agg(concat_ws(' ', way->>'for', way->>'who', way->>'what', to_char((way->>'until')::timestamptz at time zone 'America/Santiago', 'DD HH24:MI')), ' | ' order by n)
    from jsonb_array_elements(public.agent_today_ways_internal(pg_temp.id(1), p_now, jsonb_build_array(jsonb_build_object('kind', p_kind, 'data', p_data)))#>'{0,data,ways}') with ordinality x(way, n) $$;
select is(pg_temp.puede('job_pickup', '{}'), null, 'apagado, las filas llegan como siempre');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'today_return_mode', 'on');
select set_config('prueba.chat', jsonb_build_object('conversation_id', pg_temp.id(30), 'customer', '{"name": "Paulina Inventada"}'::jsonb, 'chat', '{"from_customer": false}'::jsonb)::text, true);
select is(pg_temp.puede('job_pickup', current_setting('prueba.chat')::jsonb), 'visit Paulina 19 10:30 | reply Paulina 17 10:30 | day 16 10:30',
  'una bici lista: el sábado si no ha venido, cuando conteste, o mañana');
select is(pg_temp.puede('job_pickup', current_setting('prueba.chat')::jsonb, '2026-12-18 18:00+00'), 'visit Paulina 21 10:30 | reply Paulina 21 10:30 | day 19 10:30',
  'un viernes, el sábado es mañana: se le da hasta el lunes');
select ok(pg_temp.puede('job_quote', current_setting('prueba.chat')::jsonb || '{"chat": {"from_customer": true}}') not like '%Paulina%', 'si el cliente escribió lo último, no se espera que conteste él');
select is(pg_temp.puede('job_quote', current_setting('prueba.chat')::jsonb, now()) like 'reply Paulina % | reply Rodados del Sur % | day %', true,
  'un presupuesto puede esperar al cliente y al proveedor que no ha contestado');
select is(pg_temp.puede('web_quote', '{"customer": {"name": "Andrés Inventado"}}', now()) like 'reply Rodados del Sur % | day %', true, 'el precio para un cliente espera al proveedor');
select is(pg_temp.puede('bill_due', '{"bill": {"kind": "monthly"}}'), 'bank 04 10:30 | day 16 10:30', 'una cuenta espera el banco, tres semanas a lo más');
select is(pg_temp.puede('order_pay', jsonb_build_object('conversation_id', pg_temp.id(31), 'chat', '{"from_customer": false}'::jsonb, 'order', '{"supplier": "Rodados del Sur"}'::jsonb)),
  'bank 04 10:30 | reply Rodados del Sur 16 10:30 | day 16 10:30', 'pagarle a un proveedor espera el banco, o que conteste él');
select is(pg_temp.puede('task', '{}'), 'day 16 10:30', 'una tarea, un día');
select is(pg_temp.puede('questions', '{}'), null, 'y lo que tiene su propio lugar, nada');

-- La pieza que ya viene.
insert into public.products (id, tenant_id, name, sku, price, cost) values (pg_temp.id(40), pg_temp.id(1), 'Cadena 9v inventada', 'CAD-9', 15000, 7000);
set local session_replication_role = replica;
insert into public.supply_needs (id, tenant_id, origin_kind, mechanic_job_id, original_description, product_id, quantity, identity_state, supply_state, usage_state, version)
values (pg_temp.id(41), pg_temp.id(1), 'mechanic_job', pg_temp.id(50), 'Cadena', pg_temp.id(40), 1, 'confirmed', 'committed', 'pending', 1);
set local session_replication_role = origin;

-- Lo que dice el seguimiento de los repuestos, inventado: una cadena que viene el viernes y, en otro trabajo, dos piezas.
create or replace function public.job_parts_wait_mode(p_tenant_id uuid) returns text language sql stable security definer set search_path to 'pg_catalog', 'public' as $$ select 'on' $$;
create or replace function public.job_parts_read_internal(p_tenant_id uuid, p_job_ids uuid[] default null, p_now timestamptz default clock_timestamp()) returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'public' as $$
  select jsonb_agg(job) from jsonb_array_elements('[
    {"job_id": "a2110000-0000-4000-8000-000000000050", "parts": [{"id": "a2110000-0000-4000-8000-000000000041", "spoken": "la cadena", "step": "coming", "order": {"on": "2026-12-18", "latest": "2026-12-21"}},
                                                                 {"id": "a2110000-0000-4000-8000-000000000042", "spoken": "el pedal", "step": "fitted"}]},
    {"job_id": "a2110000-0000-4000-8000-000000000051", "parts": [{"id": "a2110000-0000-4000-8000-000000000043", "spoken": "la cadena", "step": "ordered"},
                                                                 {"id": "a2110000-0000-4000-8000-000000000044", "spoken": "el piñón", "step": "ordered"}]}]') job
   where (job->>'job_id')::uuid = any (p_job_ids) $$;
select is(pg_temp.puede('job_workshop', jsonb_build_object('job', jsonb_build_object('id', pg_temp.id(50)))), 'part la cadena 22 10:30 | reply Rodados del Sur 16 10:30 | day 16 10:30',
  'una bici en el taller espera la pieza que viene, hasta el día después del último en que puede llegar');
select is(pg_temp.puede('job_workshop', jsonb_build_object('job', jsonb_build_object('id', pg_temp.id(51)))), 'part 23 10:30 | reply Rodados del Sur 16 10:30 | day 16 10:30', 'dos piezas sin fecha: una semana');
select is((select way->>'on' || ' ' || (way->'needs')::text from jsonb_array_elements(public.agent_today_ways_internal(pg_temp.id(1), '2026-12-15 18:00+00',
     jsonb_build_array(jsonb_build_object('kind', 'job_workshop', 'data', jsonb_build_object('job', jsonb_build_object('id', pg_temp.id(50))))))#>'{0,data,ways}') way limit 1),
  '2026-12-18 ["a2110000-0000-4000-8000-000000000041"]', 'con el día que viene y sólo lo que falta');

-- 2. Cuándo se cumple --------------------------------------------------------------------------------------------------------------------------------

create function pg_temp.paso(p_wait jsonb, p_since timestamptz, p_until timestamptz default now() + interval '2 days') returns text language sql as $$
  select public.agent_today_wait_over_internal(pg_temp.id(1), now(), p_wait, p_since, p_until)->>'what' $$;
select is(pg_temp.paso(jsonb_build_object('for', 'reply', 'conversation', pg_temp.id(30)), now() - interval '1 hour'), null, 'nadie ha contestado: sigue esperando');
select pg_temp.escribe(30, 'outbound', now() - interval '50 minutes');
select is(pg_temp.paso(jsonb_build_object('for', 'reply', 'conversation', pg_temp.id(30)), now() - interval '1 hour'), null, 'lo que escribe el taller no es una respuesta');
select is(pg_temp.paso(jsonb_build_object('for', 'reply', 'conversation', pg_temp.id(30)), now() - interval '3 days', now() - interval '1 minute'), 'late', 'pasado el tope vuelve igual');
select pg_temp.escribe(30, 'inbound', now() - interval '5 minutes');
select is(pg_temp.paso(jsonb_build_object('for', 'reply', 'conversation', pg_temp.id(30)), now() - interval '1 hour'), 'reply', 'contestó');
select is(pg_temp.paso(jsonb_build_object('for', 'reply', 'conversation', pg_temp.id(30)), now() - interval '1 minute'), null, 'lo que dijo antes de dejarla esperando no cuenta');
select is(pg_temp.paso(jsonb_build_object('for', 'part', 'needs', jsonb_build_array(pg_temp.id(41))), now() - interval '1 day'), null, 'la pieza no ha llegado');
-- La caja llegó y nadie la ha ingresado.
create or replace function public.job_parts_read_internal(p_tenant_id uuid, p_job_ids uuid[] default null, p_now timestamptz default clock_timestamp()) returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'public' as $$
  select jsonb_build_array(jsonb_build_object('job_id', p_job_ids[1], 'parts', jsonb_build_array(jsonb_build_object('id', 'a2110000-0000-4000-8000-000000000041', 'step', 'arrived', 'order', jsonb_build_object('arrived_at', now() - interval '20 minutes'))))) $$;
select is(pg_temp.paso(jsonb_build_object('for', 'part', 'needs', jsonb_build_array(pg_temp.id(41))), now() - interval '1 day'), 'part', 'llegó la caja, aunque falte ingresarla');
create or replace function public.job_parts_read_internal(p_tenant_id uuid, p_job_ids uuid[] default null, p_now timestamptz default clock_timestamp()) returns jsonb language sql stable security definer set search_path to 'pg_catalog', 'public' as $$ select '[]'::jsonb $$;
select is(pg_temp.paso(jsonb_build_object('for', 'part', 'needs', jsonb_build_array(pg_temp.id(41))), now() - interval '1 day'), null, 'mientras no se sabe nada, se espera');
set local session_replication_role = replica;
update public.supply_needs set supply_state = 'received', updated_at = now() where id = pg_temp.id(41);
set local session_replication_role = origin;
select is(pg_temp.paso(jsonb_build_object('for', 'part', 'needs', jsonb_build_array(pg_temp.id(41))), now() - interval '1 day'), 'part', 'llegó');
set local session_replication_role = replica;
update public.supply_needs set supply_state = 'cancelled', cancelled_at = now(), cancellation_reason = 'Inventado', updated_at = now() where id = pg_temp.id(41);
set local session_replication_role = origin;
select is(pg_temp.paso(jsonb_build_object('for', 'part', 'needs', jsonb_build_array(pg_temp.id(41))), now() - interval '1 day'), 'gone', 'o ya no hace falta');
select is(pg_temp.paso('{"for": "bank"}', now() - interval '9 days'), null, 'sin cartola nueva, sigue esperando');
select is(pg_temp.paso('{"for": "visit"}', now() - interval '2 days', now() - interval '1 hour'), 'late', 'no ha venido y llegó el día');

-- 3. En la lista -------------------------------------------------------------------------------------------------------------------------------------

insert into public.smart_tasks (id, tenant_id, title, status, created_by, due_date)
select pg_temp.id(60 + n), pg_temp.id(1), 'Tarea inventada ' || n, 'pending', pg_temp.id(91), now() from generate_series(1, 2) n;
create function pg_temp.lista(p_who integer default 1) returns jsonb language plpgsql as $$
declare v jsonb; begin perform pg_temp.soy(p_who); v := public.agent_today_v1(); perform pg_temp.soy(0); return v; end $$;
create function pg_temp.dejar(p_n integer, p_wait jsonb, p_who integer default 1) returns jsonb language plpgsql as $$
declare v jsonb; begin
  perform pg_temp.soy(p_who);
  v := public.agent_today_wait_v1(jsonb_build_array(jsonb_build_object('key', 'task:' || pg_temp.id(60 + p_n), 'kind', 'task')), jsonb_build_object('until', now() + interval '2 days') || p_wait);
  perform pg_temp.soy(0); return v; end $$;
create function pg_temp.fila(p_list jsonb, p_part text, p_n integer) returns jsonb language sql as $$
  select value from jsonb_array_elements(p_list->p_part) where value->>'key' = 'task:' || pg_temp.id(60 + p_n) $$;

create temp table antes as select pg_temp.lista() as l;
select ok((select pg_temp.fila(l, 'items', 1) is not null and l->'returns' = '[]' from antes), 'a la vista, y nada esperando');
select is((select pg_temp.fila(l, 'items', 1)#>>'{ways,0,for}' from antes), 'day', 'la fila trae qué puede esperar');
select is(pg_temp.dejar(1, jsonb_build_object('for', 'reply', 'conversation', pg_temp.id(31), 'who', 'Rodados del Sur', 'supplier', true, 'rut', '1-9'))->'wait',
  jsonb_build_object('for', 'reply', 'conversation', pg_temp.id(31), 'who', 'Rodados del Sur', 'supplier', true), 'se deja esperando, y sólo se guarda lo que se conoce');
create temp table espera as select pg_temp.lista() as l;
select is((select pg_temp.fila(l, 'items', 1) from espera), null, 'sale de la lista');
select is((select concat_ws(' ', pg_temp.fila(l, 'returns', 1)#>>'{wait,for}', pg_temp.fila(l, 'returns', 1)#>>'{wait,who}', l->>'later') from espera), 'reply Rodados del Sur 1', 'y queda con las que vuelven solas');
select is((select pg_temp.fila(pg_temp.lista(2), 'returns', 1)#>>'{wait,who}'), 'Rodados del Sur', 'el resto del taller también la ve ahí');
select pg_temp.escribe(31, 'inbound', clock_timestamp());
create temp table volvio as select pg_temp.lista() as l;
select is((select concat_ws(' ', pg_temp.fila(l, 'items', 1)#>>'{returned,came}', pg_temp.fila(l, 'items', 1)#>>'{returned,for}', pg_temp.fila(l, 'items', 1)#>>'{returned,who}', l->'returns') from volvio),
  'reply reply Rodados del Sur []', 'contestó: vuelve y dice quién');
select ok((select not (pg_temp.fila(l, 'items', 1)->'returned' ? 'conversation') and (pg_temp.fila(l, 'items', 1)#>>'{returned,at}')::timestamptz > now() - interval '1 minute' from volvio), 'y cuándo');
-- Dejarla otra vez espera la respuesta que sigue, no la que ya llegó.
select pg_temp.dejar(1, jsonb_build_object('for', 'reply', 'conversation', pg_temp.id(31), 'who', 'Rodados del Sur'));
select is((select pg_temp.fila(pg_temp.lista(), 'items', 1)), null, 'dejada de nuevo, espera la próxima');
select pg_temp.soy(1);
select public.agent_today_mark_v1('task:' || pg_temp.id(61), 'task', 'back');
select pg_temp.soy(0);
select ok((select pg_temp.fila(l, 'items', 1) is not null and not pg_temp.fila(l, 'items', 1) ? 'returned' from (select pg_temp.lista() as l) x), 'traída de vuelta a mano, vuelve como estaba');

-- Una versión instalada la deja para otro día: también está con las que vuelven.
select pg_temp.soy(1);
select public.agent_today_mark_v1('task:' || pg_temp.id(62), 'task', 'later', now() + interval '1 day');
select pg_temp.soy(0);
select is((select pg_temp.fila(pg_temp.lista(), 'returns', 2)#>>'{wait,for}'), 'day', 'lo que dejó una versión anterior espera su día');

-- 4. Lo que no entra -----------------------------------------------------------------------------------------------------------------------------------

select throws_ok($$select pg_temp.dejar(1, '{"for": "luna"}')$$, '22023', 'today_return_invalid', 'sólo lo que se sabe mirar');
select throws_ok($$select pg_temp.dejar(1, jsonb_build_object('for', 'day', 'until', now() - interval '1 hour'))$$, '22023', 'today_return_invalid', 'el tope es adelante');
select throws_ok($$select pg_temp.dejar(1, jsonb_build_object('for', 'day', 'until', now() + interval '90 days'))$$, '22023', 'today_return_invalid', 'y a la vuelta de la esquina: nada se pierde');
select throws_ok($$select pg_temp.dejar(1, jsonb_build_object('for', 'reply', 'conversation', pg_temp.id(32)))$$, '22023', 'today_return_invalid', 'un chat del taller vecino, no');
select throws_ok($$select pg_temp.dejar(1, '{"for": "day"}', 3)$$, '55000', 'today_return_off', 'apagado en el taller vecino');
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['today_return_mode_internal(uuid)', 'agent_today_wait_over_internal(uuid, timestamptz, jsonb, timestamptz, timestamptz)',
       'agent_today_ways_internal(uuid, timestamptz, jsonb)', 'agent_today_wait_v1(jsonb, jsonb)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'agent_today_wait_v1(jsonb, jsonb): authenticated', 'el equipo la deja esperando; lo demás es de la base');

-- Apagarlo no pierde nada: lo que espera vuelve en su tope.
select pg_temp.dejar(1, jsonb_build_object('for', 'reply', 'conversation', pg_temp.id(31), 'who', 'Rodados del Sur'));
update public.company_settings set value = 'off' where tenant_id = pg_temp.id(1) and key = 'today_return_mode';
create temp table apagado as select pg_temp.lista() as l;
select ok((select pg_temp.fila(l, 'items', 1) is null and l->'returns' = 'null' and (l->>'later')::integer = 2 from apagado), 'apagado sigue siendo un «después» de siempre');

select * from finish();
rollback;
