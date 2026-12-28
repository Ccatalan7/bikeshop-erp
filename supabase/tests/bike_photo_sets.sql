-- 20261222110000. Las fotos del ingreso de una bici: quién las usa, qué se lee y
-- cuánto se puede pedir. Dos talleres inventados; nada sale a la red.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(n integer) returns uuid language sql immutable as $$
  select ('b1c10000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function pg_temp.as_person(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(n))::text, true)
$$;
create function pg_temp.as_service() returns void language sql as $$
  select set_config('request.jwt.claims', '{"role":"service_role"}', true)
$$;
create function pg_temp.arrives(p_set integer, variadic p_names text[]) returns void language sql as $$
  insert into storage.objects (bucket_id, name)
  select 'vinabike-files', pg_temp.id(1) || '/bike-intake/' || pg_temp.id(p_set) || '/' || photo || '.jpg' from unnest(p_names) photo
$$;
create function pg_temp.status(p_set integer) returns text language sql as $$
  select reading_status from public.bike_photo_sets where id = pg_temp.id(p_set)
$$;

-- ---------------------------------------------------------------------------
-- Dónde vive y quién lo toca
-- ---------------------------------------------------------------------------
select is((select string_agg(role_name || ':' || priv, ', ' order by role_name, priv)
             from unnest(array['anon', 'authenticated', 'service_role']) role_name, unnest(array['select', 'insert', 'update', 'delete']) priv
            where has_table_privilege(role_name, 'public.bike_photo_sets', priv)), null, 'nadie lee la tabla entera ni la escribe directo');
select ok(has_column_privilege('authenticated', 'public.bike_photo_sets', 'reading', 'select')
      and not has_column_privilege('authenticated', 'public.bike_photo_sets', 'portrait_token_hash', 'select'),
      'el taller ve lo leído y no el boleto de la imagen');
select is((select string_agg(routine.proname || ':' || role_name, ', ' order by routine.proname, role_name)
             from pg_proc routine cross join unnest(array['anon', 'authenticated', 'service_role']) role_name
            where routine.pronamespace = 'public'::regnamespace
              and routine.proname in ('bike_camera_mode_internal', 'bike_camera_shop_v1', 'bike_photo_set_json_internal', 'bike_photo_shop_internal', 'bike_photo_set_start_v1',
                                      'bike_photo_set_attach_v1', 'bike_photo_set_v1', 'bike_photo_read_begin_v1', 'bike_photo_read_finish_v1')
              and has_function_privilege(role_name, routine.oid, 'execute')),
  'bike_camera_shop_v1:authenticated, bike_photo_read_begin_v1:service_role, bike_photo_read_finish_v1:service_role, bike_photo_set_attach_v1:authenticated, '
  || 'bike_photo_set_start_v1:authenticated, bike_photo_set_v1:authenticated', 'cada orden, sólo para quien la llama');
select is((select count(*)::integer from public.workshop_backup_policy_issues_internal() issue where issue::text like '%bike_photo_sets%'), 0,
          'el respaldo del taller sabe qué hacer con ella');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller con cámara', 'camara1@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Otro taller', 'camara2@example.invalid', 'America/Santiago', true);
set local session_replication_role = replica;
insert into auth.users (id, instance_id, aud, role, email, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
select pg_temp.id(n), '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'camara' || n || '@example.invalid', now(), now(), '{}', '{}'
  from generate_series(11, 13) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'mechanic', '{}', true),
  (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{}', false);
insert into public.customers (id, tenant_id, name, is_active)
select pg_temp.id(20 + n), pg_temp.id(n), 'Persona ' || n, true from generate_series(1, 2) n;
insert into public.bikes (id, tenant_id, customer_id, brand, model)
select pg_temp.id(n), pg_temp.id(t), pg_temp.id(20 + t), 'Marca', 'Modelo ' || n from (values (31, 1), (32, 1), (33, 2)) v (n, t);
select pg_temp.arrives(41, 'full', 'drivetrain', 'zoom-1');
select pg_temp.arrives(42, 'drivetrain');
set local session_replication_role = origin;

-- ---------------------------------------------------------------------------
-- Al terminar de subir
-- ---------------------------------------------------------------------------
select throws_ok($$ select public.bike_photo_set_start_v1(pg_temp.id(41), array['full']) $$, '42501', 'bike_photo_forbidden', 'sin sesión, nada');
select pg_temp.as_person(13);
select throws_ok($$ select public.bike_photo_set_start_v1(pg_temp.id(41), array['full']) $$, '42501', 'bike_photo_forbidden', 'quien ya no trabaja aquí, tampoco');
select throws_ok($$ select public.bike_camera_shop_v1() $$, '42501', 'bike_photo_forbidden', 'ni pregunta qué ve la cámara');
select pg_temp.as_person(11);
select is(public.bike_camera_shop_v1(), null, 'apagada, la cámara no mira nada');
select is(public.bike_photo_set_start_v1(pg_temp.id(41), array['full']), '{"error":"off"}', 'sin interruptor está apagada');
select is((select count(*)::integer from public.bike_photo_sets), 0, 'y no guarda nada');

insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'bike_camera_mode', 'test'), (pg_temp.id(2), 'bike_camera_mode', 'on')
  on conflict (tenant_id, key) do update set value = excluded.value;
select is(public.bike_camera_mode_internal(pg_temp.id(1)) || ' ' || public.bike_camera_mode_internal(pg_temp.id(2)), 'test on', 'en prueba y encendida');
select is(public.bike_camera_shop_v1(), pg_temp.id(1), 'encendida, mira por el taller de esa persona');
update public.company_settings set value = 'cualquiera' where tenant_id = pg_temp.id(2) and key = 'bike_camera_mode';
select is(public.bike_camera_mode_internal(pg_temp.id(2)), 'off', 'lo que no se entiende es apagada');

select is(public.bike_photo_set_start_v1(pg_temp.id(42), array['full', 'drivetrain']), '{"error":"full_photo_missing"}', 'dicen que subió la completa y no llegó');
select is(public.bike_photo_set_start_v1(pg_temp.id(41), null), '{"error":"full_photo_missing"}', 'sin nombres tampoco parte');
select is(public.bike_photo_set_start_v1(pg_temp.id(41), array['drivetrain.jpg', 'full.jpg', 'cockpit.jpg', '../otra']) - 'createdAt',
  jsonb_build_object('id', pg_temp.id(41), 'tenantId', pg_temp.id(1), 'bikeId', null, 'files', array['drivetrain', 'full'], 'reading', null,
    'readingStatus', 'pending', 'readingError', null, 'portraitStatus', 'queued', 'portraitPath', null),
  'parte con las que de verdad llegaron');
select is(public.bike_photo_set_start_v1(pg_temp.id(41), array['full'])->'files', '["drivetrain", "full"]', 'repetirla no quita ni cambia');
select is((select created_by from public.bike_photo_sets), pg_temp.id(11), 'y queda quién la hizo');

-- ---------------------------------------------------------------------------
-- Lo leído
-- ---------------------------------------------------------------------------
select throws_ok($$ select public.bike_photo_read_begin_v1(pg_temp.id(1), pg_temp.id(41), 'see') $$, '42501', 'bike_photo_read_service_only', 'una persona no aparta lecturas');
select throws_ok($$ select public.bike_photo_read_finish_v1(pg_temp.id(1), pg_temp.id(41), 'see', '{full}', '{}', null) $$, '42501', 'bike_photo_read_service_only', 'ni escribe lo leído');

select pg_temp.as_service();
select is(public.bike_photo_read_begin_v1(pg_temp.id(1), pg_temp.id(41), 'see'), null, 'el servidor sí');
select is(public.bike_photo_read_begin_v1(pg_temp.id(2), pg_temp.id(41), 'see'), 'off', 'con el taller apagado no se gasta');
select ok(not public.bike_photo_read_finish_v1(pg_temp.id(2), pg_temp.id(41), 'see', '{full,drivetrain}', '{"clear":true}', null), 'ni se escribe en el juego de otro taller');
select ok(public.bike_photo_read_finish_v1(pg_temp.id(1), pg_temp.id(41), 'see', '{full,drivetrain}', '{"clear":true,"facts":{"brand":{}}}', null), 'se guarda lo que se vio');
select is(pg_temp.status(41), 'seen', 'falta la ficha');

select pg_temp.as_person(11);
select is(public.bike_photo_set_start_v1(pg_temp.id(41), array['full', 'zoom-1'])->>'readingStatus', 'pending', 'con otra foto hay que leer de nuevo');
select is(public.bike_photo_set_v1(pg_temp.id(41))->'files', '["drivetrain", "full", "zoom-1"]', 'y se suma a las que había');
select pg_temp.as_service();
select public.bike_photo_read_finish_v1(pg_temp.id(1), pg_temp.id(41), 'see', '{full,drivetrain}', '{"clear":true,"n":1}', null);
select is(pg_temp.status(41), 'pending', 'una lectura sin la foto nueva no la da por leída');
select public.bike_photo_read_finish_v1(pg_temp.id(1), pg_temp.id(41), 'see', '{full,drivetrain,zoom-1}', '{"clear":true,"n":2}', null);
select public.bike_photo_read_finish_v1(pg_temp.id(1), pg_temp.id(41), 'lookup', '{full,drivetrain,zoom-1}', null, 'sin_respuesta');
select results_eq($$ select reading_status, reading_error, reading->>'n' from public.bike_photo_sets $$,
  $$ values ('failed', 'sin_respuesta', '2') $$, 'una búsqueda que falla no borra lo que se vio');
select public.bike_photo_read_finish_v1(pg_temp.id(1), pg_temp.id(41), 'lookup', '{full,drivetrain,zoom-1}', '{"clear":true,"n":3}', null);
select ok(not public.bike_photo_read_finish_v1(pg_temp.id(1), pg_temp.id(41), 'see', '{full,drivetrain,zoom-1}', '{"clear":true,"n":4}', null)
      and not public.bike_photo_read_finish_v1(pg_temp.id(1), pg_temp.id(41), 'lookup', '{full,drivetrain,zoom-1}', null, 'limite'), 'una respuesta atrasada');
select results_eq($$ select reading_status, reading_error, reading->>'n' from public.bike_photo_sets $$,
  $$ values ('done', null::text, '3') $$, 'no pisa la completa');

-- La ficha la busca el servidor solo: quien la pida mientras tanto espera esa (20261228200000).
select is(public.bike_photo_read_begin_v1(pg_temp.id(1), pg_temp.id(41), 'lookup'), null, 'se busca la ficha');
select is(public.bike_photo_read_begin_v1(pg_temp.id(1), pg_temp.id(41), 'lookup'), 'already_searching', 'una sola vez, aunque la pidan dos');
select is((select read_calls from public.bike_photo_sets where id = pg_temp.id(41)), 2, 'y se cuenta una');
update public.bike_photo_sets set searching_since = clock_timestamp() - interval '151 seconds' where id = pg_temp.id(41);
select is(public.bike_photo_read_begin_v1(pg_temp.id(1), pg_temp.id(41), 'lookup'), null, 'si la búsqueda murió a la mitad, se puede hacer de nuevo');
select public.bike_photo_read_finish_v1(pg_temp.id(1), pg_temp.id(41), 'lookup', '{full,drivetrain,zoom-1}', '{"clear":true,"n":3}', null);
select is((select searching_since from public.bike_photo_sets where id = pg_temp.id(41)), null, 'al terminar ya nadie la busca');
select is((select count(public.bike_photo_read_begin_v1(pg_temp.id(1), pg_temp.id(41), 'see'))::integer from generate_series(1, 9)), 4,
          'ocho lecturas por juego y no más');
select is((select read_calls from public.bike_photo_sets), 8, 'las que no se hicieron no cuentan');

-- Una foto que no sirve: no hay ficha que buscar.
select pg_temp.arrives(43, 'full');
select pg_temp.as_person(11);
select public.bike_photo_set_start_v1(pg_temp.id(43), array['full']);
select pg_temp.as_service();
select public.bike_photo_read_finish_v1(pg_temp.id(1), pg_temp.id(43), 'see', '{full}', '{"clear":false,"facts":{}}', null);
select is(pg_temp.status(43), 'done', 'una foto que no sirve termina ahí');
update public.bike_photo_sets set read_calls = 142 where id = pg_temp.id(43);
select is(public.bike_photo_read_begin_v1(pg_temp.id(1), pg_temp.id(43), 'see'), 'too_many_readings', 'ciento cincuenta al día en el taller');
update public.bike_photo_sets set read_calls = 0 where id = pg_temp.id(43);

-- ---------------------------------------------------------------------------
-- Al guardar la bici
-- ---------------------------------------------------------------------------
select pg_temp.as_person(12);
select is(public.bike_photo_set_v1(pg_temp.id(41)), null, 'otro taller no lo ve');
select is(public.bike_photo_set_attach_v1(pg_temp.id(41), pg_temp.id(33)), '{"error":"set_not_found"}', 'ni lo toma');
update public.company_settings set value = '"on"' where tenant_id = pg_temp.id(2) and key = 'bike_camera_mode';
insert into storage.objects (bucket_id, name) values ('vinabike-files', pg_temp.id(2) || '/bike-intake/' || pg_temp.id(41) || '/full.jpg');
select throws_ok($$ select public.bike_photo_set_start_v1(pg_temp.id(41), array['full']) $$, '42501', 'bike_photo_forbidden', 'ni repitiendo su número');

select pg_temp.as_person(11);
delete from public.company_settings where tenant_id = pg_temp.id(1) and key = 'bike_camera_mode';
select is(public.bike_photo_set_attach_v1(pg_temp.id(41), pg_temp.id(33)), '{"error":"bike_not_found"}', 'a la bici de otro taller, no');
select is(public.bike_photo_set_attach_v1(pg_temp.id(41), pg_temp.id(31))->>'bikeId', pg_temp.id(31)::text, 'a la suya sí, aunque recién se haya apagado');
select is(public.bike_photo_set_attach_v1(pg_temp.id(41), pg_temp.id(31))->>'bikeId', pg_temp.id(31)::text, 'dos veces es una');
select is(public.bike_photo_set_attach_v1(pg_temp.id(41), bike), '{"error":"set_of_another_bike"}', 'y no se pasa a otra ni se suelta')
  from unnest(array[pg_temp.id(32), null]) bike;

set local role authenticated;
select is((select count(*)::integer from (select id, bike_id, reading, portrait_status from public.bike_photo_sets) mine), 2, 'el taller lee los suyos');
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"b1c10000-0000-4000-8000-000000000012"}', true);
select is((select count(id)::integer from public.bike_photo_sets), 0, 'y ninguno ajeno');
select throws_ok($$ update public.bike_photo_sets set reading = '{}' $$, '42501', null, 'nadie los escribe por fuera');
reset role;

set local session_replication_role = origin;
delete from public.bikes where id = pg_temp.id(31);
select is((select count(*)::integer from public.bike_photo_sets where id = pg_temp.id(41) and bike_id is null), 1, 'borrar la bici no borra sus fotos');

select * from finish();
rollback;
