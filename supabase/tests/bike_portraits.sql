-- 20261222120000. La imagen de catálogo de una bici: cuándo se pide, quién la entrega,
-- dónde queda y por qué no le estorba a nadie. Dos talleres inventados; lo que sale a la
-- red queda en la fila de pg_net y se deshace.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(n integer) returns uuid language sql immutable as $$
  select ('b1d20000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function pg_temp.as_person(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', pg_temp.id(n))::text, true)
$$;
create function pg_temp.as_service() returns void language sql as $$
  select set_config('request.jwt.claims', '{"role":"service_role"}', true)
$$;
create function pg_temp.sheet(n integer) returns public.bike_photo_sets language sql as $$
  select s from public.bike_photo_sets s where s.id = pg_temp.id(n)
$$;
create function pg_temp.url(p_bike integer, p_name text) returns text language sql immutable as $$
  select 'https://taller.example.invalid/storage/v1/object/public/bike-images/' || pg_temp.id(1) || '/' || pg_temp.id(p_bike) || '/' || p_name
$$;
create function pg_temp.portrait(p_bike integer, p_set integer) returns text language sql immutable as $$
  select pg_temp.url(p_bike, 'portrait-' || pg_temp.id(p_set) || '.jpg')
$$;
create function pg_temp.image(p_bike integer) returns text language sql as $$
  select b.image_url || case when b.image_urls = array[b.image_url] then '' else ' ≠ ' || b.image_urls::text end
    from public.bikes b where b.id = pg_temp.id(p_bike)
$$;
-- Los pedidos que salieron por la red para un juego, y el último boleto.
create function pg_temp.asked(p_set integer) returns integer language sql as $$
  select count(*)::integer from net.http_request_queue q
   where q.url = 'https://taller.example.invalid/functions/v1/bike-portrait' and q.body ->> 'set_id' = pg_temp.id(p_set)::text
$$;
create function pg_temp.ticket(p_set integer) returns text language sql as $$
  select q.body ->> 'token' from net.http_request_queue q
   where q.body ->> 'set_id' = pg_temp.id(p_set)::text order by q.id desc limit 1
$$;
-- Un juego nuevo: las fotos llegan, parte y se lee.
create function pg_temp.arrives(p_set integer, p_bike integer, p_clear boolean default true) returns void language plpgsql as $$
begin
  set local session_replication_role = replica;
  insert into storage.objects (bucket_id, name) values ('vinabike-files', pg_temp.id(1) || '/bike-intake/' || pg_temp.id(p_set) || '/full.jpg');
  set local session_replication_role = origin;
  perform pg_temp.as_person(11);
  perform public.bike_photo_set_start_v1(pg_temp.id(p_set), array['full'], pg_temp.id(p_bike));
  perform pg_temp.as_service();
  perform public.bike_photo_read_finish_v1(pg_temp.id(1), pg_temp.id(p_set), 'see', array['full'],
    jsonb_build_object('clear', p_clear, 'facts', jsonb_build_object(
      'brand', jsonb_build_object('value', 'Trek', 'confidence', 'high'),
      'model', jsonb_build_object('value', 'Marlin', 'confidence', 'low'),
      'color', jsonb_build_object('value', 'Rojo', 'confidence', 'high'),
      'fork', jsonb_build_object('value', 'SR Suntour', 'confidence', 'high'),
      'crankset', jsonb_build_object('value', 'Shimano XT', 'confidence', 'low'),
      'cassette', jsonb_build_object('value', 'SunRace 11-34', 'confidence', 'high'))), null);
end
$$;
-- Lo que hace la función con una imagen que salió bien.
create function pg_temp.draws(p_set integer) returns text language plpgsql as $$
declare
  job jsonb;
begin
  perform pg_temp.as_service();
  job := public.redeem_bike_portrait_v1(pg_temp.id(p_set), pg_temp.ticket(p_set));
  set local session_replication_role = replica;
  insert into storage.objects (bucket_id, name) values ('bike-images', job ->> 'path');
  set local session_replication_role = origin;
  return public.finish_bike_portrait_v1(pg_temp.id(p_set), (job ->> 'attempt')::integer, job ->> 'path', 0.11, null);
end
$$;
create function pg_temp.saves(p_key text, p_bike integer, p_seen timestamptz, p_change jsonb) returns text language plpgsql as $$
begin
  perform pg_temp.as_person(11);
  perform public.save_bike_aggregate(p_key, pg_temp.id(p_bike), pg_temp.id(21), p_seen, null, p_change, null);
  return 'guardada';
exception when others then
  return sqlstate;
end
$$;

-- ---------------------------------------------------------------------------
-- Quién puede qué
-- ---------------------------------------------------------------------------
select is((select string_agg(routine.proname || ':' || role_name, ', ' order by routine.proname, role_name)
             from pg_proc routine cross join unnest(array['anon', 'authenticated', 'service_role']) role_name
            where routine.pronamespace = 'public'::regnamespace
              and (routine.proname like '%bike_portrait%' or routine.proname in ('bike_photo_set_moves_internal', 'bike_photo_set_start_v1'))
              and has_function_privilege(role_name, routine.oid, 'execute')),
  'bike_photo_set_start_v1:authenticated, finish_bike_portrait_v1:service_role, redeem_bike_portrait_v1:service_role',
  'la imagen la pide la base y la entrega la función; nadie más');
select is((select count(*)::integer from pg_proc where proname = 'bike_photo_set_start_v1'), 1, 'una sola forma de partir');
select ok(not has_column_privilege('authenticated', 'public.bike_photo_sets', 'portrait_usd', 'select'), 'lo que costó no se le muestra al taller');
select is((select count(*)::integer from cron.job where jobname = 'vinabike_bike_portraits'), 1, 'el barrido quedó programado');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller con imágenes', 'retrato1@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Otro taller', 'retrato2@example.invalid', 'America/Santiago', true);
set local session_replication_role = replica;
insert into auth.users (id, instance_id, aud, role, email, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
select pg_temp.id(n), '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'retrato' || n || '@example.invalid', now(), now(), '{}', '{}'
  from generate_series(11, 13) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'mechanic', '{}', true),
  (pg_temp.id(12), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(13), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(21), pg_temp.id(1), 'Persona', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, image_urls, image_url, updated_at)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(21), 'Trek', 'Marlin ' || n,
       case when n = 33 then array[pg_temp.url(33, 'a-mano.jpg')] else '{}' end, case when n = 33 then pg_temp.url(33, 'a-mano.jpg') end, '2026-12-01 10:00+00'
  from generate_series(31, 36) n;
insert into storage.objects (bucket_id, name) values
  ('bike-images', pg_temp.id(1) || '/' || pg_temp.id(33) || '/a-mano.jpg'),
  ('bike-images', pg_temp.id(1) || '/' || pg_temp.id(32) || '/propia.jpg');
set local session_replication_role = origin;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'bike_camera_mode', 'test')
  on conflict (tenant_id, key) do update set value = excluded.value;
delete from public.message_transcript_runtime;

-- ---------------------------------------------------------------------------
-- Cuándo se pide
-- ---------------------------------------------------------------------------
select pg_temp.arrives(41, 31);
select is((pg_temp.sheet(41)).reading_status || ' ' || (pg_temp.sheet(41)).portrait_status, 'seen queued', 'sin saber dónde está el servidor, la lectura sigue y la imagen espera');
insert into public.message_transcript_runtime (singleton, enabled, endpoint)
values (true, true, 'https://taller.example.invalid/functions/v1/message-transcribe');
select is(public.dispatch_bike_portraits(), 1, 'el barrido la recoge');
select is((pg_temp.sheet(41)).portrait_status || ' ' || pg_temp.asked(41), 'making 1', 'y sale un pedido con su boleto');
select is(public.dispatch_bike_portraits(), 0, 'una sola vez');
select ok(pg_temp.ticket(41) ~ '^[0-9a-f]{64}$' and (pg_temp.sheet(41)).portrait_token_hash <> pg_temp.ticket(41), 'el boleto no queda escrito en la base');

select pg_temp.arrives(42, 32);
select is(pg_temp.asked(42), 1, 'con servidor, se pide apenas se lee la foto');
select pg_temp.arrives(43, 32, false);
select is(pg_temp.asked(43), 0, 'de una foto que no sirve, no');

-- ---------------------------------------------------------------------------
-- El boleto
-- ---------------------------------------------------------------------------
select pg_temp.as_person(12);
select throws_ok($$ select public.redeem_bike_portrait_v1(pg_temp.id(41), pg_temp.ticket(41)) $$, '42501', 'bike_portrait_service_only', 'una persona no lo canjea');
select throws_ok($$ select public.finish_bike_portrait_v1(pg_temp.id(41), 1, 'x', 0, null) $$, '42501', 'bike_portrait_service_only', 'ni entrega una imagen');
select pg_temp.as_service();
select is(public.redeem_bike_portrait_v1(pg_temp.id(41), repeat('a', 64)), null, 'uno inventado no vale');
select is(public.redeem_bike_portrait_v1(pg_temp.id(42), pg_temp.ticket(41)), null, 'ni el de otro juego');
select is(public.redeem_bike_portrait_v1(pg_temp.id(41), pg_temp.ticket(41)),
  jsonb_build_object('attempt', 1, 'tenant', pg_temp.id(1), 'closeUps', '[]'::jsonb,
    'photo', pg_temp.id(1) || '/bike-intake/' || pg_temp.id(41) || '/full.jpg',
    'path', pg_temp.id(1) || '/' || pg_temp.id(31) || '/portrait-' || pg_temp.id(41) || '.jpg', 'facts', '{"brand": "Trek", "color": "Rojo", "fork": "SR Suntour"}'::jsonb),
  'el bueno dice qué foto mirar, dónde dejarla y sólo lo leído sin duda que se ve en la imagen');
select is(public.redeem_bike_portrait_v1(pg_temp.id(41), pg_temp.ticket(41)), null, 'y sirve una vez');

-- ---------------------------------------------------------------------------
-- La imagen y su bici se juntan, llegue primero la que sea
-- ---------------------------------------------------------------------------
set local session_replication_role = replica;
insert into storage.objects (bucket_id, name) values ('bike-images', pg_temp.id(1) || '/' || pg_temp.id(31) || '/portrait-' || pg_temp.id(41) || '.jpg');
set local session_replication_role = origin;
select is(public.finish_bike_portrait_v1(pg_temp.id(41), 9, 'x', 0, null), 'late', 'un resultado de otro intento no cuenta');
select is(public.finish_bike_portrait_v1(pg_temp.id(41), 1, pg_temp.id(1) || '/' || pg_temp.id(31) || '/portrait-' || pg_temp.id(41) || '.jpg', 0.0912, null),
  'done', 'la imagen llega antes que la bici');
select is(pg_temp.image(31), null, 'y espera a que la guarden');
select is((pg_temp.sheet(41)).portrait_usd, 0.0912, 'con lo que costó');
select pg_temp.as_person(11);
select is(public.bike_photo_set_attach_v1(pg_temp.id(41), pg_temp.id(31)) ->> 'portraitStatus', 'done', 'la bici se guarda');
select is(pg_temp.image(31), pg_temp.portrait(31, 41), 'y queda con su imagen');
select is(public.bike_photo_set_attach_v1(pg_temp.id(42), pg_temp.id(32)) ->> 'portraitStatus', 'making', 'otra se guarda antes que su imagen');
select is(pg_temp.draws(42), 'done', 'la imagen llega después');
select is(pg_temp.image(32), pg_temp.portrait(32, 42), 'y también queda puesta');

-- ---------------------------------------------------------------------------
-- Quien estaba editando la bici no se entera
-- ---------------------------------------------------------------------------
select is(pg_temp.saves('vieja', 32, '2026-11-30 10:00+00', '{"color": "Azul"}'), 'PT409', 'una versión que otra persona cambió sigue chocando');
select is(pg_temp.saves('estaba-editando', 32, '2026-12-01 10:00+00', '{"color": "Azul", "image_url": null, "image_urls": []}'), 'guardada', 'la que sólo recibió su imagen, no');
select is((select color from public.bikes where id = pg_temp.id(32)) || ' ' || pg_temp.image(32), 'Azul ' || pg_temp.portrait(32, 42), 'guarda lo escrito y no borra la imagen que no había visto');
select is(pg_temp.saves('estaba-editando', 32, '2026-12-01 10:00+00', '{"color": "Azul", "image_url": null, "image_urls": []}'), 'guardada', 'reintentar el mismo guardado contesta lo mismo');
update public.bike_photo_sets set portrait_on = (select updated_at from public.bikes where id = pg_temp.id(32)) where id = pg_temp.id(42);
select is(pg_temp.saves('con-foto', 32, '2026-12-01 10:00+00', jsonb_build_object('image_url', pg_temp.url(32, 'propia.jpg'), 'image_urls', array[pg_temp.url(32, 'propia.jpg')])), 'guardada', 'con una foto suya');
select is(pg_temp.image(32), pg_temp.url(32, 'propia.jpg'), 'manda la suya');

-- ---------------------------------------------------------------------------
-- Lo que puso alguien no se toca; lo que hizo antes, sí
-- ---------------------------------------------------------------------------
select pg_temp.arrives(44, 33);
select pg_temp.as_person(11);
select is(public.bike_photo_set_attach_v1(pg_temp.id(44), pg_temp.id(33)) ->> 'bikeId', pg_temp.id(33)::text, 'una bici que ya tiene su foto');
select is(pg_temp.draws(44), 'done', 'se le hace la imagen');
select is(pg_temp.image(33), pg_temp.url(33, 'a-mano.jpg'), 'y la foto que le pusieron se queda');
select pg_temp.arrives(45, 31);
select pg_temp.as_person(11);
select is(public.bike_photo_set_attach_v1(pg_temp.id(45), pg_temp.id(31)) ->> 'bikeId', pg_temp.id(31)::text, 'otra foto de la misma bici');
select is(pg_temp.draws(45), 'done', 'trae otra imagen');
select is(pg_temp.image(31), pg_temp.portrait(31, 45), 'que reemplaza a la anterior');

-- ---------------------------------------------------------------------------
-- Hacerla de nuevo con la misma foto (20261228180000)
-- ---------------------------------------------------------------------------
savepoint otra_vez;
select ok(not public.redraw_bike_portrait_internal(pg_temp.id(43)), 'de una foto que no sirve, no');
select pg_temp.as_person(12);
set local role authenticated;
select throws_ok(format('select public.redraw_bike_portrait_internal(%L)', pg_temp.id(45)), '42501', null, 'no la pide una persona: cada una cuesta plata');
reset role;
update public.bike_photo_sets set files = array['full', 'zoom-4', 'cockpit'] where id = pg_temp.id(45);
select ok(public.redraw_bike_portrait_internal(pg_temp.id(45)), 'se pide otra vez');
select ok(not public.redraw_bike_portrait_internal(pg_temp.id(45)), 'y mientras se hace, no dos veces');
select is(pg_temp.image(31), pg_temp.portrait(31, 45), 'la bici sigue con la que tenía');
select pg_temp.as_service();
create temp table otro_boleto on commit drop as
  select public.redeem_bike_portrait_v1(pg_temp.id(45), pg_temp.ticket(45)) as job;
select is((select job - 'facts' - 'tenant' from otro_boleto), jsonb_build_object('attempt', 1,
    'photo', pg_temp.id(1) || '/bike-intake/' || pg_temp.id(45) || '/full.jpg',
    'closeUps', jsonb_build_array(pg_temp.id(1) || '/bike-intake/' || pg_temp.id(45) || '/cockpit.jpg',
      pg_temp.id(1) || '/bike-intake/' || pg_temp.id(45) || '/zoom-4.jpg'),
    'path', pg_temp.id(1) || '/' || pg_temp.id(31) || '/portrait-' || pg_temp.id(45) || '-2.jpg'),
  'con sus acercamientos y en otra dirección: la anterior quedó guardada en los teléfonos');
set local session_replication_role = replica;
insert into storage.objects (bucket_id, name) select 'bike-images', job ->> 'path' from otro_boleto;
set local session_replication_role = origin;
select is((select public.finish_bike_portrait_v1(pg_temp.id(45), 1, job ->> 'path', 0.07, null) from otro_boleto), 'done', 'llega');
select is(pg_temp.image(31), pg_temp.url(31, 'portrait-' || pg_temp.id(45) || '-2.jpg'), 'y reemplaza a la anterior');
select ok(public.redraw_bike_portrait_internal(pg_temp.id(45)), 'una tercera');
select pg_temp.as_service();
select is(public.finish_bike_portrait_v1(pg_temp.id(45), 1, null, null, 'refused'), 'failed', 'que no resulta');
select is(pg_temp.image(31), pg_temp.url(31, 'portrait-' || pg_temp.id(45) || '-2.jpg'), 'deja la que había');
rollback to savepoint otra_vez;

-- Se guardó como otra bici que la prevista.
select pg_temp.arrives(46, 39);
select is(pg_temp.draws(46), 'done', 'hecha para una bici que al final fue otra');
select pg_temp.as_person(11);
select is(public.bike_photo_set_attach_v1(pg_temp.id(46), pg_temp.id(34)) ->> 'bikeId', pg_temp.id(34)::text, 'se guarda con otro número');
select is((pg_temp.sheet(46)).portrait_status || coalesce(pg_temp.image(34), ' sin imagen'), 'queued sin imagen', 'se pide de nuevo');
select is(public.dispatch_bike_portraits(pg_temp.id(46)), 1, 'sale otra vez');
select is(pg_temp.draws(46), 'done', 'y esta vez');
select is(pg_temp.image(34), pg_temp.portrait(34, 46), 'queda en la carpeta que corresponde');

-- ---------------------------------------------------------------------------
-- Cuando falla
-- ---------------------------------------------------------------------------
select pg_temp.arrives(47, 35);
select pg_temp.as_service();
select is(public.finish_bike_portrait_v1(pg_temp.id(47), 1, null, null, 'no_credit'), 'waiting_credit', 'sin saldo, espera');
select ok((pg_temp.sheet(47)).portrait_attempts = 0 and (pg_temp.sheet(47)).portrait_next_at > clock_timestamp() + interval '5 hours', 'sin gastar un intento, y se prueba más tarde');
select is(public.dispatch_bike_portraits(), 0, 'no insiste a cada rato');
select pg_temp.as_person(12);
select is((select string_agg(item ->> 'text', ' | ') from jsonb_array_elements(public.claude_model_notices_v1()) item where item ->> 'kind' = 'no_credit'),
  'Sin saldo en Google: 1 imagen de bici espera', 'quien puede cargarlo lo ve');
-- Un ingreso que nadie guardó ya no se hace: tampoco espera saldo (20261223310000).
savepoint sin_guardar;
update public.bike_photo_sets set bike_id = null, created_at = now() - interval '2 hours' where id = pg_temp.id(47);
select is((select count(*)::integer from jsonb_array_elements(public.claude_model_notices_v1()) item where item ->> 'kind' = 'no_credit'), 0, 'el que nadie guardó no se cuenta');
rollback to savepoint sin_guardar;
select pg_temp.as_person(13);
select is((select count(*)::integer from jsonb_array_elements(public.claude_model_notices_v1()) item where item ->> 'kind' = 'no_credit'), 0, 'el otro taller, no');
select pg_temp.arrives(48, 36);
select is(pg_temp.draws(48), 'done', 'vuelve a haber saldo');
select is(public.dispatch_bike_portraits(), 1, 'y la que esperaba sigue al tiro');

select is(public.finish_bike_portrait_v1(pg_temp.id(47), 1, null, null, 'provider_down'), 'queued', 'una falla del proveedor se intenta de nuevo');
update public.bike_photo_sets set portrait_next_at = clock_timestamp() where id = pg_temp.id(47);
select is(public.dispatch_bike_portraits(), 1, 'a los minutos');
update public.bike_photo_sets set portrait_lease_until = clock_timestamp() - interval '1 second' where id = pg_temp.id(47);
select is(public.dispatch_bike_portraits(), 0, 'una que se colgó vuelve a la fila');
select is((pg_temp.sheet(47)).portrait_status || ' ' || (pg_temp.sheet(47)).portrait_error, 'queued timeout', 'con su motivo');
update public.bike_photo_sets set portrait_next_at = clock_timestamp() where id = pg_temp.id(47);
select is(public.dispatch_bike_portraits(), 1, 'el tercer intento');
select is(public.finish_bike_portrait_v1(pg_temp.id(47), 3, null, null, 'provider_down'), 'failed', 'es el último');

select pg_temp.arrives(49, 35);
select is(public.finish_bike_portrait_v1(pg_temp.id(49), 1, null, null, 'refused'), 'failed', 'una rechazada no se repite');

-- ---------------------------------------------------------------------------
-- Cuánto se gasta
-- ---------------------------------------------------------------------------
update public.company_settings set value = 'off' where tenant_id = pg_temp.id(1) and key = 'bike_camera_mode';
update public.bike_photo_sets set portrait_status = 'queued', portrait_attempts = 0, portrait_next_at = clock_timestamp() where id in (pg_temp.id(47), pg_temp.id(49));
select is(public.dispatch_bike_portraits(), 0, 'apagada la cámara, no se pide ninguna');
update public.company_settings set value = 'on' where tenant_id = pg_temp.id(1) and key = 'bike_camera_mode';
update public.bike_photo_sets set created_at = clock_timestamp() - interval '2 hours' where id in (pg_temp.id(47), pg_temp.id(49));
select is(public.dispatch_bike_portraits(), 0, 'un ingreso que nadie guardó no se hace horas después');
update public.bike_photo_sets set bike_id = pg_temp.id(35) where id = pg_temp.id(47);
select is(public.dispatch_bike_portraits(), 1, 'uno guardado, sí');
insert into public.bike_photo_sets (id, tenant_id, created_by, files, portrait_status, portrait_at)
select pg_temp.id(100 + n), pg_temp.id(1), pg_temp.id(11), array['full'], 'done', clock_timestamp() from generate_series(1, 40) n;
update public.bike_photo_sets set bike_id = pg_temp.id(35) where id = pg_temp.id(49);
select is(public.dispatch_bike_portraits(), 0, 'cuarenta en un día es el tope');
select is((pg_temp.sheet(49)).portrait_status, 'queued', 'y la que sobra espera a mañana');

select * from finish();
rollback;
