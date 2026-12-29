-- 20261222130000, 20261222140000 y 20261222234000. Pasar una tarea del computador al teléfono: a quién se le puede
-- mandar, qué se mueve y quién no puede tocarla. Dos talleres inventados.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(n integer) returns uuid language sql immutable as $$
  select ('b1e30000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function pg_temp.as_person(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(n))::text, true)
$$;
create function pg_temp.state(p_handoff integer) returns text language sql as $$
  select state from public.phone_handoffs where id = pg_temp.id(p_handoff)
$$;

select is((select string_agg(routine.proname || ':' || role_name, ', ' order by routine.proname, role_name)
             from pg_proc routine cross join unnest(array['anon', 'authenticated', 'service_role']) role_name
            where routine.pronamespace = 'public'::regnamespace and routine.proname like 'phone_handoff%'
              and has_function_privilege(role_name, routine.oid, 'execute')),
  'phone_handoff_move_v1:authenticated, phone_handoff_rang_v1:service_role, phone_handoff_say_v1:authenticated, phone_handoff_start_v1:authenticated, phone_handoff_start_v2:authenticated, phone_handoff_targets_v1:authenticated, phone_handoff_targets_v2:authenticated, phone_handoff_v1:authenticated, phone_handoff_waiting_v1:authenticated',
  'las órdenes son del equipo, y ninguna para afuera');
select is((select string_agg(role_name || ':' || priv, ', ' order by role_name, priv)
             from unnest(array['anon', 'authenticated', 'service_role']) role_name, unnest(array['select', 'insert', 'update', 'delete']) priv
            where has_table_privilege(role_name, 'public.phone_handoffs', priv)), 'service_role:select', 'la tabla la lee sólo quien manda el aviso');
select is((select count(*)::integer from public.workshop_backup_policy_issues_internal() issue where issue::text like '%phone_handoffs%'), 0,
          'el respaldo del taller sabe qué hacer con ella');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller con teléfonos', 'traspaso1@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Otro taller', 'traspaso2@example.invalid', 'America/Santiago', true);
set local session_replication_role = replica;
insert into auth.users (id, instance_id, aud, role, email, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
select pg_temp.id(n), '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'persona' || n || '@example.invalid', now(), now(), '{}', '{}'
  from generate_series(11, 15) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{}', true),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{}', true), (pg_temp.id(14), pg_temp.id(1), 'mechanic', '{}', false),
  (pg_temp.id(15), pg_temp.id(2), 'admin', '{}', true);
insert into public.user_fcm_tokens (user_id, fcm_token, device_type, updated_at, device_name) values
  (pg_temp.id(11), 'a', 'android', now() - interval '3 days', 'Viejo'), (pg_temp.id(11), 'b', 'android', now(), 'Galaxy S23'),
  (pg_temp.id(12), 'c', 'android', now(), ' Moto G '), (pg_temp.id(12), 'c2', 'android', now() - interval '1 day', 'Otro'),
  (pg_temp.id(13), 'd', null, now(), 'Navegador'), (pg_temp.id(13), 'd2', 'web', now(), 'Navegador'),
  (pg_temp.id(13), 'e', 'android', now() - interval '90 days', 'Guardado'), (pg_temp.id(13), 'e2', 'android', now(), null),
  (pg_temp.id(14), 'f', 'android', now(), 'De otra persona'), (pg_temp.id(15), 'g', 'ios', now(), 'iPhone');
insert into public.customers (id, tenant_id, name, is_active) values
  (pg_temp.id(21), pg_temp.id(1), 'Camila Rojas', true), (pg_temp.id(22), pg_temp.id(2), 'De otro taller', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.id(31), pg_temp.id(1), pg_temp.id(21), 'Trek', 'Marlin');
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number) values (pg_temp.id(41), pg_temp.id(1), pg_temp.id(21), pg_temp.id(31), 'PG-T-41');
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id) values (pg_temp.id(51), pg_temp.id(1), pg_temp.id(41), pg_temp.id(31)),
  (pg_temp.id(52), pg_temp.id(2), pg_temp.id(42), pg_temp.id(32));
insert into public.bike_photo_sets (id, tenant_id, created_by, files) values
  (pg_temp.id(61), pg_temp.id(1), pg_temp.id(11), array['full']), (pg_temp.id(62), pg_temp.id(2), pg_temp.id(15), array['full']),
  (pg_temp.id(63), pg_temp.id(1), pg_temp.id(11), array['full']);
set local session_replication_role = origin;
insert into public.message_transcript_runtime (singleton, enabled, endpoint)
values (true, true, 'https://taller.example.invalid/functions/v1/message-transcribe')
on conflict (singleton) do update set endpoint = excluded.endpoint;

-- ---------------------------------------------------------------------------
-- A qué teléfonos
-- ---------------------------------------------------------------------------
select throws_ok($$ select public.phone_handoff_targets_v1() $$, '42501', 'bike_photo_forbidden', 'sin sesión, nada');
select pg_temp.as_person(14);
select throws_ok($$ select public.phone_handoff_targets_v1() $$, '42501', 'bike_photo_forbidden', 'quien ya no trabaja aquí, tampoco');
select pg_temp.as_person(11);
select is(public.phone_handoff_targets_v1(), jsonb_build_array(
  jsonb_build_object('userId', pg_temp.id(11), 'name', 'persona11', 'device', 'Galaxy S23', 'mine', true),
  jsonb_build_object('userId', pg_temp.id(12), 'name', 'persona12', 'device', 'Moto G', 'mine', false)),
  'el propio primero, con el que usó último; ni navegadores, ni teléfonos olvidados o sin actualizar, ni gente que ya no está');
select pg_temp.as_person(12);
select is(public.phone_handoff_targets_v1() -> 0 ->> 'name', 'persona12', 'para otra persona, el suyo va primero');

-- El dueño vive en otro país y en su computador usa la cuenta del taller: su teléfono se
-- puede elegir, marcado. A una versión que no conoce la marca no le llega.
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'agent_today_owner', pg_temp.id(11)::text);
select is((select string_agg(phone ->> 'name', ', ') from jsonb_array_elements(public.phone_handoff_targets_v1()) phone), 'persona12',
          'a una versión anterior no le sale: con uno solo en la lista, un toque lo haría sonar');
select is((select string_agg((phone ->> 'name') || case when (phone ->> 'away')::boolean then ' lejos' else '' end, ', ')
             from jsonb_array_elements(public.phone_handoff_targets_v2()) phone), 'persona12, persona11 lejos', 'la nueva lo ofrece al final y marcado');
select is(public.phone_handoff_start_v1(pg_temp.id(71), pg_temp.id(11), null), '{"error":"bike_not_found"}', 'y se le puede mandar si alguien lo elige');
select pg_temp.as_person(11);
select is((select string_agg(phone ->> 'name', ', ') from jsonb_array_elements(public.phone_handoff_targets_v1()) phone), 'persona11, persona12',
          'a él le sigue saliendo el suyo, y puede mandarle al del taller');
select is((select string_agg((phone ->> 'name') || case when (phone ->> 'away')::boolean then ' lejos' else '' end, ', ')
             from jsonb_array_elements(public.phone_handoff_targets_v2()) phone), 'persona11, persona12', 'y el suyo no es lejos para él');
delete from public.company_settings where tenant_id = pg_temp.id(1) and key = 'agent_today_owner';
select pg_temp.as_person(12);

-- 20261230220000. El computador del taller queda con la cuenta de uno y lo usa quien está:
-- el teléfono de quien marcó su salida queda en la lista y no se propone.
create function pg_temp.se_fue(p_gone boolean default true) returns text language sql as $$
  select string_agg((phone ->> 'name') || case when (phone ->> 'gone')::boolean then ' se fue' else '' end, ', ')
    from jsonb_array_elements(public.phone_handoff_targets_v2(p_gone)) phone
$$;
set local session_replication_role = replica;
insert into public.employees (id, tenant_id, first_name, last_name, employee_number, hire_date, status) values
  (pg_temp.id(81), pg_temp.id(1), 'Quien', 'Abrió', 'T-81', current_date - 90, 'active'),
  (pg_temp.id(82), pg_temp.id(1), 'Quien', 'Está', 'T-82', current_date - 90, 'active');
update public.user_profiles set employee_id = pg_temp.id(81) where user_id = pg_temp.id(12);
update public.user_profiles set employee_id = pg_temp.id(82) where user_id = pg_temp.id(11);
insert into public.attendances (id, tenant_id, employee_id, check_in, check_out) values
  (pg_temp.id(91), pg_temp.id(1), pg_temp.id(81), now() - interval '4 hours', null),
  (pg_temp.id(92), pg_temp.id(1), pg_temp.id(82), now() - interval '3 hours', null);
set local session_replication_role = origin;
select is(pg_temp.se_fue(), 'Quien Abrió, Quien Está', 'con los dos en el taller, el de la cuenta va primero y se propone');
update public.attendances set check_out = now() - interval '1 hour' where id = pg_temp.id(91);
select is(pg_temp.se_fue(), 'Quien Abrió se fue, Quien Está', 'marcó su salida: sigue en la lista, y ya no se propone solo');
select is(pg_temp.se_fue(false), 'Quien Está', 'a las versiones que proponen el último usado no les llega');
update public.attendances set check_out = now() - interval '1 hour' where id = pg_temp.id(92);
select is(pg_temp.se_fue(), 'Quien Abrió, Quien Está', 'sin nadie marcado no se sabe quién está: como siempre');
set local session_replication_role = replica;
delete from public.attendances where id in (pg_temp.id(91), pg_temp.id(92));
update public.user_profiles set employee_id = null where user_id in (pg_temp.id(11), pg_temp.id(12));
delete from public.employees where id in (pg_temp.id(81), pg_temp.id(82));
set local session_replication_role = origin;

-- ---------------------------------------------------------------------------
-- Mandarlo
-- ---------------------------------------------------------------------------
select pg_temp.as_person(11);
select is(public.phone_handoff_start_v1(pg_temp.id(71), pg_temp.id(13), pg_temp.id(31)), '{"error":"no_phone"}', 'a quien no tiene teléfono, no');
select is(public.phone_handoff_start_v1(pg_temp.id(71), pg_temp.id(15), pg_temp.id(31)), '{"error":"no_phone"}', 'ni al de otro taller');
select is(public.phone_handoff_start_v1(pg_temp.id(71), pg_temp.id(11), pg_temp.id(31), pg_temp.id(22)), '{"error":"customer_not_found"}', 'ni con un cliente ajeno');
select is((select count(*)::integer from public.phone_handoffs), 0, 'y nada queda anotado');
select is(public.phone_handoff_start_v1(pg_temp.id(71), pg_temp.id(11), pg_temp.id(39), pg_temp.id(21), true) - 'createdAt',
  jsonb_build_object('id', pg_temp.id(71), 'kind', 'bike_photo', 'bikeId', pg_temp.id(39), 'customerId', pg_temp.id(21), 'customerName', 'Camila Rojas',
    'canReview', true, 'canSign', false, 'jobId', null, 'setId', null, 'jobBikeId', null, 'toUser', pg_temp.id(11), 'rang', null, 'said', '{}'::jsonb, 'state', 'sent'), 'sale para una bici que todavía no se guarda');
select is(public.phone_handoff_start_v1(pg_temp.id(71), pg_temp.id(11), pg_temp.id(39), pg_temp.id(21), true) ->> 'state', 'sent', 'apretar dos veces no lo manda de nuevo');
select is((select count(*)::integer from public.phone_handoffs), 1, 'sigue siendo uno');

-- Si la notificación llegó lo anota quien la manda, y sólo él.
select is(public.phone_handoff_v1(pg_temp.id(71)) ->> 'rang', null, 'todavía no se sabe si sonó');
select throws_ok($$ select public.phone_handoff_rang_v1(pg_temp.id(71), 1) $$, '42501', 'phone_handoff_service_only', 'una persona no lo anota');
select set_config('request.jwt.claims', '{"role": "service_role"}', true);
select public.phone_handoff_rang_v1(pg_temp.id(71), 0);
select pg_temp.as_person(11);
select is(public.phone_handoff_v1(pg_temp.id(71)) ->> 'rang', '0', 'no le llegó a nadie: el computador ofrece el código');
select set_config('request.jwt.claims', '{"role": "service_role"}', true);
select public.phone_handoff_rang_v1(pg_temp.id(71), 1);
select pg_temp.as_person(11);
select is(public.phone_handoff_v1(pg_temp.id(71)) ->> 'rang', '1', 'y si llegó, lo dice');
select pg_temp.as_person(15);
select throws_ok($$ select public.phone_handoff_start_v1(pg_temp.id(71), pg_temp.id(15), pg_temp.id(39)) $$, '42501', 'bike_photo_forbidden', 'otro taller no toma ese número');
select is(public.phone_handoff_v1(pg_temp.id(71)), null, 'ni lo ve');
select is(public.phone_handoff_move_v1(pg_temp.id(71), 'open'), '{"error":"handoff_not_found"}', 'ni lo mueve');

-- ---------------------------------------------------------------------------
-- Lo que va pasando
-- ---------------------------------------------------------------------------
select pg_temp.as_person(12);
select is(public.phone_handoff_move_v1(pg_temp.id(71), 'open') ->> 'state', 'open', 'el teléfono lo abre');
select is(public.phone_handoff_move_v1(pg_temp.id(71), 'photo', pg_temp.id(62)), '{"error":"set_not_found"}', 'fotos de otro taller, no');
select is(public.phone_handoff_move_v1(pg_temp.id(71), 'photo', pg_temp.id(61)) ->> 'setId', pg_temp.id(61)::text, 'dice cuáles fotos sacó');
select is(public.phone_handoff_move_v1(pg_temp.id(71), 'open') ->> 'state', 'photo', 'volver a abrirlo no lo devuelve');
select is(public.phone_handoff_move_v1(pg_temp.id(71), 'review') ->> 'state', 'review', 'pide el diagnóstico');
select is((select state || ' ' || (set_id = pg_temp.id(63)) from public.phone_handoffs, public.phone_handoff_move_v1(pg_temp.id(71), 'photo', pg_temp.id(63)) moved where id = pg_temp.id(71)),
  'review false', 'la lectura de la misma orden ve lo de antes');
select is((select state || ' ' || (set_id = pg_temp.id(63)) from public.phone_handoffs where id = pg_temp.id(71)), 'review true', 'repetir la foto no olvida que lo pidió');
select is(public.phone_handoff_move_v1(pg_temp.id(71), 'saved', null, pg_temp.id(51)), '{"error":"job_not_found"}', 'un trabajo de otra bici no calza');
select is(public.phone_handoff_move_v1(pg_temp.id(71), 'cualquiera'), '{"error":"unknown_move"}', 'lo que no existe se dice');
-- Lo que se confirma o se corrige con la bici al frente.
select is(public.phone_handoff_say_v1(pg_temp.id(71), '{"fork": "RST Gila", "tires": "Maxxis Ardent"}') -> 'said', '{"fork": "RST Gila", "tires": "Maxxis Ardent"}'::jsonb, 'lo confirmado queda en el traspaso');
select is(public.phone_handoff_say_v1(pg_temp.id(71), '{"tires": ""}') -> 'said', '{"fork": "RST Gila", "tires": ""}'::jsonb, 'y lo último que se dijo manda');
select is(public.phone_handoff_v1(pg_temp.id(71)) ->> 'state', 'review', 'decir algo no mueve la tarea');
select is(public.phone_handoff_say_v1(pg_temp.id(71), '{"fork": 3}'), '{"error":"bad_facts"}', 'sólo textos');
select is(public.phone_handoff_say_v1(pg_temp.id(71), '["fork"]'), '{"error":"bad_facts"}', 'por dato');
select is(public.phone_handoff_say_v1(pg_temp.id(71), jsonb_build_object('fork', repeat('x', 101))), '{"error":"bad_facts"}', 'y cortos');
select pg_temp.as_person(15);
select is(public.phone_handoff_say_v1(pg_temp.id(71), '{"fork": "Otra"}'), '{"error":"handoff_not_found"}', 'otro taller no');
select pg_temp.as_person(12);
select is(public.phone_handoff_move_v1(pg_temp.id(71), 'done') ->> 'state', 'done', 'termina');
select is(public.phone_handoff_say_v1(pg_temp.id(71), '{"fork": "Tarde"}') #>> '{said,fork}', 'RST Gila', 'y terminada ya no cambia');
select is(public.phone_handoff_move_v1(pg_temp.id(71), 'back') ->> 'state', 'done', 'y ya no se mueve');

select pg_temp.as_person(11);
select is(public.phone_handoff_start_v1(pg_temp.id(72), pg_temp.id(12), pg_temp.id(31), pg_temp.id(21)) ->> 'state', 'sent', 'otra bici, a otro teléfono');
select is(public.phone_handoff_move_v1(pg_temp.id(72), 'review'), '{"error":"no_review"}', 'sin trabajo que guardar no hay diagnóstico');
select is(public.phone_handoff_move_v1(pg_temp.id(72), 'saved', null, pg_temp.id(51)) ->> 'state', 'sent', 'el computador guarda el trabajo sin mover al teléfono');
select is(public.phone_handoff_move_v1(pg_temp.id(72), 'review') ->> 'jobBikeId', pg_temp.id(51)::text, 'y ahí sí: contesta cuál revisar');
select is(public.phone_handoff_start_v1(pg_temp.id(73), pg_temp.id(11), p_job_bike_id => pg_temp.id(51)) - 'createdAt',
  jsonb_build_object('id', pg_temp.id(73), 'kind', 'quick_review', 'bikeId', pg_temp.id(31), 'customerId', pg_temp.id(21), 'customerName', 'Camila Rojas',
    'canReview', false, 'canSign', false, 'jobId', pg_temp.id(41), 'setId', null, 'jobBikeId', pg_temp.id(51), 'toUser', pg_temp.id(11), 'rang', null, 'said', '{}'::jsonb, 'state', 'sent'),
  'con el trabajo guardado va directo al diagnóstico: la bici y el cliente salen del trabajo');
select is(pg_temp.state(72) || ' ' || pg_temp.state(73), 'back sent', 'mandarla de nuevo deja sin efecto la anterior');
select is(public.phone_handoff_start_v1(pg_temp.id(74), pg_temp.id(11), pg_temp.id(39), null, false, pg_temp.id(51)), '{"error":"job_not_found"}', 'un trabajo de otra bici, no');
select is(public.phone_handoff_start_v1(pg_temp.id(74), pg_temp.id(11), p_job_bike_id => pg_temp.id(52)), '{"error":"job_not_found"}', 'ni uno de otro taller');
select is(public.phone_handoff_start_v1(pg_temp.id(74), pg_temp.id(11)), '{"error":"bike_not_found"}', 'ni sin decir cuál bici');

update public.phone_handoffs set created_at = clock_timestamp() - interval '13 hours' where id = pg_temp.id(73);
select is(public.phone_handoff_v1(pg_temp.id(73)) ->> 'state', 'back', 'uno de ayer ya no espera');
select is(public.phone_handoff_move_v1(pg_temp.id(73), 'open') ->> 'state', 'back', 'ni se puede abrir');
insert into public.phone_handoffs (id, tenant_id, created_by, to_user, kind, bike_id, state)
select pg_temp.id(100 + n), pg_temp.id(1), pg_temp.id(11), pg_temp.id(11), 'bike_photo', pg_temp.id(200 + n), 'done' from generate_series(1, 40) n;
select is(public.phone_handoff_start_v1(pg_temp.id(75), pg_temp.id(11), pg_temp.id(31)), '{"error":"too_many"}', 'algo que se repite solo no hace sonar el teléfono sin fin');

select * from finish();
rollback;
