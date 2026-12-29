-- 20261222200000. Un computador y un celular que se vinculan una vez: quién puede, qué
-- pasa al leer el código, y a qué aparato va después lo que se manda. Dos talleres
-- inventados.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(n integer) returns uuid language sql immutable as $$
  select ('b1e40000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function pg_temp.as_person(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(n))::text, true)
$$;
create function pg_temp.names(p_device integer) returns text language sql as $$
  select string_agg((link ->> 'computerName') || ' > ' || (link ->> 'phoneName'), ', ' order by link ->> 'computerName', link ->> 'phoneName')
    from jsonb_array_elements(public.phone_links_v1(pg_temp.id(p_device))) link
$$;

select is((select string_agg(routine.proname || ':' || role_name, ', ' order by routine.proname, role_name)
             from pg_proc routine cross join unnest(array['anon', 'authenticated', 'service_role']) role_name
            where routine.pronamespace = 'public'::regnamespace and routine.proname like 'phone_link%'
              and has_function_privilege(role_name, routine.oid, 'execute')),
  'phone_link_accept_v1:authenticated, phone_link_change_v1:authenticated, phone_link_offer_v1:authenticated, phone_link_v1:authenticated, phone_links_v1:authenticated',
  'las órdenes son del equipo, y ninguna para afuera');
select is((select string_agg(role_name || ':' || priv, ', ' order by role_name, priv)
             from unnest(array['anon', 'authenticated', 'service_role']) role_name, unnest(array['select', 'insert', 'update', 'delete']) priv
            where has_table_privilege(role_name, 'public.phone_links', priv)), 'service_role:select', 'la tabla la lee sólo quien manda el aviso');
select is((select count(*)::integer from public.workshop_backup_policy_issues_internal() issue where issue::text like '%phone_links%'), 0,
          'el respaldo del taller sabe qué hacer con ella');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller', 'vinculo1@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Otro taller', 'vinculo2@example.invalid', 'America/Santiago', true);
set local session_replication_role = replica;
insert into auth.users (id, instance_id, aud, role, email, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
select pg_temp.id(n), '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'persona' || n || '@example.invalid', now(), now(), '{}', '{}'
  from generate_series(11, 15) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  -- 11, la cuenta del taller en el computador; 12, la del celular; 13, otra persona.
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{}', true),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{}', true), (pg_temp.id(14), pg_temp.id(1), 'mechanic', '{}', false),
  (pg_temp.id(15), pg_temp.id(2), 'admin', '{}', true);
insert into public.user_fcm_tokens (user_id, fcm_token, device_type, updated_at, device_name, device_key) values
  (pg_temp.id(12), 'viejo', 'android', now() - interval '9 days', 'Galaxy', pg_temp.id(72)),
  (pg_temp.id(12), 'nuevo', 'android', now(), 'Galaxy', pg_temp.id(72)),
  (pg_temp.id(12), 'otro', 'android', now(), 'Tablet', pg_temp.id(73)),
  (pg_temp.id(15), 'ajeno', 'android', now(), 'Ajeno', pg_temp.id(75));
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(21), pg_temp.id(1), 'Camila Rojas', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  (pg_temp.id(31), pg_temp.id(1), pg_temp.id(21), 'Trek', 'Marlin'), (pg_temp.id(32), pg_temp.id(1), pg_temp.id(21), 'GT', 'Aggressor');
set local session_replication_role = origin;
insert into public.message_transcript_runtime (singleton, enabled, endpoint)
values (true, true, 'https://taller.example.invalid/functions/v1/message-transcribe')
on conflict (singleton) do update set endpoint = excluded.endpoint;

-- ---------------------------------------------------------------------------
-- El código
-- ---------------------------------------------------------------------------
select throws_ok($$ select public.phone_link_offer_v1(pg_temp.id(71), 'Mac') $$, '42501', 'bike_photo_forbidden', 'sin sesión, nada');
select pg_temp.as_person(14);
select throws_ok($$ select public.phone_link_offer_v1(pg_temp.id(71), 'Mac') $$, '42501', 'bike_photo_forbidden', 'quien ya no trabaja aquí, tampoco');
select pg_temp.as_person(11);
create temporary table made as select (public.phone_link_offer_v1(pg_temp.id(71), '  Mac del mesón ') ->> 'id')::uuid as first;
select is(public.phone_links_v1(pg_temp.id(71)), '[]'::jsonb, 'un código que nadie leyó no es un vínculo');
alter table made add column code uuid;
update made set code = (public.phone_link_offer_v1(pg_temp.id(71), '  Mac del mesón ') ->> 'id')::uuid;
select is((select count(*)::integer from public.phone_links), 1, 'pedir otro bota el que nadie leyó');

select pg_temp.as_person(15);
select is(public.phone_link_v1((select code from made)), null, 'en otro taller el código no dice nada');
select is(public.phone_link_accept_v1((select code from made), pg_temp.id(75), 'Ajeno'), '{"error":"code_expired"}', 'ni vincula');

select pg_temp.as_person(12);
select is(public.phone_link_v1((select code from made)) ->> 'computerName', 'Mac del mesón', 'el celular ve con qué computador es antes de aceptar');
select is(public.phone_link_accept_v1((select first from made), pg_temp.id(72), 'Galaxy'), '{"error":"code_expired"}', 'el código anterior ya no sirve');
select is(public.phone_link_accept_v1((select code from made), pg_temp.id(71), 'Mac'), '{"error":"same_device"}', 'un aparato no se vincula consigo mismo');
select is(public.phone_link_accept_v1((select code from made), pg_temp.id(72), ' Galaxy S23 Ultra ', true) - 'id' - 'linkedAt',
  jsonb_build_object('computerKey', pg_temp.id(71), 'computerName', 'Mac del mesón', 'phoneKey', pg_temp.id(72),
                     'phoneName', 'Galaxy S23 Ultra', 'opens', true, 'person', pg_temp.id(12), 'personName', 'persona12', 'rings', true, 'gone', false), 'quedan vinculados');
select is(public.phone_link_accept_v1((select code from made), pg_temp.id(72), 'x') ->> 'phoneName', 'Galaxy S23 Ultra', 'leerlo dos veces no cambia nada');
select is(public.phone_link_accept_v1((select code from made), pg_temp.id(73), 'Tablet'), '{"error":"code_expired"}', 'un código es para un solo celular');

select is(pg_temp.names(72), 'Mac del mesón > Galaxy S23 Ultra', 'el celular ve sus computadores');
select pg_temp.as_person(11);
select is(pg_temp.names(71), 'Mac del mesón > Galaxy S23 Ultra', 'y el computador sus celulares, con otra cuenta');
select pg_temp.as_person(15);
select is(public.phone_links_v1(pg_temp.id(71)), '[]'::jsonb, 'otro taller no ve ninguno');

-- Un código viejo.
select pg_temp.as_person(11);
update made set first = (public.phone_link_offer_v1(pg_temp.id(71), 'Mac del mesón') ->> 'id')::uuid;
update public.phone_links set created_at = created_at - interval '11 minutes' where id = (select first from made);
select pg_temp.as_person(12);
select is(public.phone_link_v1((select first from made)), null, 'a los diez minutos el código venció');
select is(public.phone_link_accept_v1((select first from made), pg_temp.id(73), 'Tablet'), '{"error":"code_expired"}', 'y no vincula');

-- Vincular de nuevo los mismos dos no los deja dos veces.
insert into public.phone_links (id, tenant_id, computer_key, computer_name, created_by, phone_key, phone_name, linked_by, linked_at)
values (pg_temp.id(91), pg_temp.id(2), pg_temp.id(71), 'Mac', pg_temp.id(15), pg_temp.id(72), 'Galaxy', pg_temp.id(15), now());
select pg_temp.as_person(11);
update made set first = (public.phone_link_offer_v1(pg_temp.id(71), 'Mac nuevo') ->> 'id')::uuid;
select pg_temp.as_person(12);
select is(public.phone_link_accept_v1((select first from made), pg_temp.id(72), 'Galaxy S23 Ultra') ->> 'opens', 'false', 'con lo que se eligió esta vez');
select is(pg_temp.names(72), 'Mac nuevo > Galaxy S23 Ultra', 'y queda uno solo');
select is((select ended_at from public.phone_links where id = pg_temp.id(91)), null, 'el mismo par en otro taller no se toca');

-- ---------------------------------------------------------------------------
-- A dónde va
-- ---------------------------------------------------------------------------
select pg_temp.as_person(11);
select is(public.phone_handoff_start_v1(pg_temp.id(81), pg_temp.id(13), pg_temp.id(31)), '{"error":"no_phone"}', 'a quien no tiene celular no se le manda');
select is(public.phone_handoff_start_v2(pg_temp.id(81), p_bike_id => pg_temp.id(31), p_customer_id => pg_temp.id(21), p_link_id => (select first from made)) ->> 'toUser',
          pg_temp.id(12)::text, 'va a quien usa hoy ese celular, aunque el computador tenga otra cuenta');
select is((select link_id from public.phone_handoffs where id = pg_temp.id(81)), (select first from made), 'y dice a qué aparato');
select is(public.phone_handoff_start_v2(pg_temp.id(82), pg_temp.id(12), pg_temp.id(31)) ->> 'state', 'sent', 'sin vínculo sigue siendo por persona');
select is((select link_id from public.phone_handoffs where id = pg_temp.id(82)), null, 'a todos sus celulares');

-- ---------------------------------------------------------------------------
-- Lo que espera al abrir la app, sin tocar la notificación (20261228190000)
-- ---------------------------------------------------------------------------
savepoint espera;
create function pg_temp.waits(p_device integer default null) returns text language sql as $$
  select right(public.phone_handoff_waiting_v1(pg_temp.id(p_device)) ->> 'id', 2)
$$;
select throws_ok($$ select set_config('request.jwt.claims', '{}', true), public.phone_handoff_waiting_v1() $$, '42501', 'bike_photo_forbidden', 'sin sesión, nada');
select is((select string_agg(role_name, ', ') from unnest(array['anon', 'authenticated', 'service_role']) role_name
            where has_function_privilege(role_name, 'public.phone_handoff_waiting_v1(uuid)', 'execute')), 'authenticated', 'la pregunta sólo el equipo');
select pg_temp.as_person(11);
select is(public.phone_handoff_start_v2(pg_temp.id(86), p_bike_id => pg_temp.id(32), p_link_id => (select first from made)) ->> 'error', null, 'va una al celular vinculado');
select pg_temp.as_person(12);
select is(pg_temp.waits(72), null, 'lo que mandó otra persona se abre desde su notificación, y lo del vínculo, si lo aceptó');
select is(public.phone_link_change_v1((select first from made), p_opens => true) ->> 'opens', 'true', 'acepta que se abra solo');
select is(pg_temp.waits(72), '86', 'en el celular vinculado se abre solo');
select is(pg_temp.waits(73), null, 'en otro aparato de la misma persona, no');
select is(pg_temp.waits(), null, 'ni en uno que no dice cuál es');
select is(public.phone_handoff_start_v2(pg_temp.id(85), pg_temp.id(12), pg_temp.id(31)) ->> 'error', null, 'se manda una tarea a su propio celular');
select is(pg_temp.waits(73), '85', 'lo suyo lo encuentra en cualquiera de sus aparatos');
select pg_temp.as_person(11);
select is(pg_temp.waits(71), null, 'quien lo mandó no lo recibe');
select pg_temp.as_person(15);
select is(pg_temp.waits(72), null, 'otro taller, nada');
select pg_temp.as_person(12);
select is(public.phone_handoff_move_v1(pg_temp.id(85), 'open') ->> 'state', 'open', 'la abre');
select is(pg_temp.waits(73), null, 'una abierta ya no espera');
update public.phone_handoffs set state = 'sent', created_at = now() - interval '11 minutes' where id = pg_temp.id(85);
select is(pg_temp.waits(73), null, 'a los diez minutos ya nadie la espera');
rollback to savepoint espera;

-- ---------------------------------------------------------------------------
-- Un celular que usa el ERP desde su navegador (20261230200000)
-- ---------------------------------------------------------------------------
savepoint navegador;
create function pg_temp.offered(p_person integer) returns text language sql as $$
  select phone ->> 'device' from jsonb_array_elements(public.phone_handoff_targets_v2()) phone where phone ->> 'userId' = pg_temp.id(p_person)::text
$$;
select pg_temp.as_person(11);
create temporary table browser as select (public.phone_link_offer_v1(pg_temp.id(71), 'Mac del mesón') ->> 'id')::uuid as code;
select pg_temp.as_person(13);
select is(public.phone_link_accept_v1((select code from browser), pg_temp.id(74), 'iPhone', true, true) - 'id' - 'linkedAt',
  jsonb_build_object('computerKey', pg_temp.id(71), 'computerName', 'Mac del mesón', 'phoneKey', pg_temp.id(74), 'phoneName', 'iPhone',
                     'opens', false, 'person', pg_temp.id(13), 'personName', 'persona13', 'rings', false, 'gone', false),
  'un iPhone se vincula desde su navegador: es de quien lo vinculó, y no se abre solo');
select pg_temp.as_person(11);
select is(pg_temp.offered(13), null, 'sin avisos no está entre los que suenan');
select is(public.phone_handoff_start_v2(pg_temp.id(87), p_bike_id => pg_temp.id(31), p_link_id => (select code from browser)) ->> 'toUser',
  pg_temp.id(13)::text, 'pero se le manda igual: lo abre con el código');
select pg_temp.as_person(13);
select is(right(public.phone_handoff_waiting_v1(pg_temp.id(79)) ->> 'id', 2), '87', 'y al abrir el ERP lo encuentra, en Safari o en la pantalla de inicio');
select pg_temp.as_person(12);
select is(public.phone_handoff_waiting_v1(pg_temp.id(72)), null, 'otra persona no');
insert into public.web_push_devices (endpoint, tenant_id, user_id, p256dh, auth, origin, device_key, phone_name)
values ('https://web.push.apple.com/trece', pg_temp.id(1), pg_temp.id(13), 'B' || rpad('x', 86, 'x'), rpad('a', 22, 'a'), 'https://erp.example', pg_temp.id(79), 'iPhone');
select pg_temp.as_person(11);
select is((select link ->> 'rings' from jsonb_array_elements(public.phone_links_v1(pg_temp.id(71))) link where link ->> 'phoneName' = 'iPhone'), 'true',
  'con los avisos activados en la pantalla de inicio le suena');
select is(pg_temp.offered(13), 'iPhone', 'y se le puede mandar sin vincularlo');
update public.web_push_devices set phone_name = null where endpoint = 'https://web.push.apple.com/trece';
select is(pg_temp.offered(13), null, 'el navegador de un computador no se ofrece como celular');
set local session_replication_role = replica;
update public.user_profiles set is_active = false where user_id = pg_temp.id(13);
set local session_replication_role = origin;
select is(public.phone_handoff_start_v2(pg_temp.id(88), p_bike_id => pg_temp.id(31), p_link_id => (select code from browser)), '{"error":"no_phone"}',
  'a quien ya no trabaja aquí, nada');
rollback to savepoint navegador;

-- Otra persona entra en ese celular: el vínculo es del aparato.
update public.user_fcm_tokens set updated_at = now() - interval '1 hour' where device_key = pg_temp.id(72);
insert into public.user_fcm_tokens (user_id, fcm_token, device_type, updated_at, device_name, device_key)
values (pg_temp.id(13), 'cambio', 'android', now(), 'Galaxy', pg_temp.id(72));
select is(public.phone_handoff_start_v2(pg_temp.id(83), p_bike_id => pg_temp.id(31), p_link_id => (select first from made)) ->> 'toUser',
          pg_temp.id(13)::text, 'sigue al celular, no a la cuenta');

select is(public.phone_link_change_v1((select first from made), p_opens => true) ->> 'opens', 'true', 'que se abra sola se cambia después');
select is(public.phone_link_change_v1((select first from made), p_end => true) ->> 'id', (select first from made)::text, 'desvincular');
select is(public.phone_links_v1(pg_temp.id(71)), '[]'::jsonb, 'desaparece de los dos lados');
select is(public.phone_handoff_start_v2(pg_temp.id(84), p_bike_id => pg_temp.id(31), p_link_id => (select first from made)), '{"error":"no_phone"}', 'y ya no se le manda');
select is(public.phone_link_change_v1((select first from made), p_opens => false), '{"error":"link_not_found"}', 'ni se cambia');

-- Un celular que nadie abre hace meses.
select is(public.phone_link_person_internal(pg_temp.id(1), pg_temp.id(73)), pg_temp.id(12), 'uno que se usa');
update public.user_fcm_tokens set updated_at = now() - interval '60 days' where device_key = pg_temp.id(73);
select is(public.phone_link_person_internal(pg_temp.id(1), pg_temp.id(73)), null, 'uno olvidado no recibe nada');
select is(public.phone_link_person_internal(pg_temp.id(1), pg_temp.id(75)), null, 'ni uno de otro taller');

select * from finish();
rollback;
