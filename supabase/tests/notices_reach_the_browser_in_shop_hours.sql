begin;
select no_plan();

-- Los avisos en el navegador y el horario de cada cuenta (20261226200000). Necesita la forma de
-- producción: scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('4f4b0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.key(p_n integer) returns text language sql immutable as
$$ select 'B' || rpad('llave' || p_n, 86, 'x') $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Avisos', 'duenio-avisos@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Otro Taller', 'otro-avisos@example.invalid', 'America/Santiago', true);
-- Un feriado de verdad cierra el taller (el 2027-01-01 cayeron aquí): esta prueba pone su propio horario.
delete from public.workshop_calendar_days where tenant_id = pg_temp.id(1);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-avisos@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(11, 16) n;
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(11, 16) n);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true),
  (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{}', true),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{"access_accounting": true}', true),
  (pg_temp.id(14), pg_temp.id(1), 'mechanic', '{}', false),
  (pg_temp.id(16), pg_temp.id(2), 'mechanic', '{}', true);
insert into public.user_fcm_tokens (user_id, fcm_token, device_type, updated_at)
select pg_temp.id(n), 'telefono-' || n, 'android', now() from generate_series(11, 15) n;

-- El horario de este taller, para una hora cualquiera: abierto o cerrado ahora.
create function pg_temp.hours(p_open boolean) returns void language plpgsql as $$
begin
  delete from public.website_settings where tenant_id = pg_temp.id(1) and key = 'business_hours_json';
  insert into public.website_settings (tenant_id, key, value)
  select pg_temp.id(1), 'business_hours_json', jsonb_build_object('periods', case when p_open then jsonb_agg(jsonb_build_object(
           'open', jsonb_build_object('day', day, 'time', '0000'),
           'close', jsonb_build_object('day', (day + 1) % 7, 'time', '0000'))) else '[]'::jsonb end)::text
    from generate_series(0, 6) day;
end $$;
create function pg_temp.rings(p_route text default null) returns text language sql as $$
  select coalesce(string_agg(right(device.user_id::text, 2) || case when device.rings_until is null then '' else '*' end, ' ' order by device.user_id), '')
    from public.notice_devices_v1(pg_temp.id(1), (select array_agg(pg_temp.id(n)) from generate_series(11, 15) n), p_route) device
$$;

select pg_temp.hours(true);
select is(pg_temp.rings(), '11 12* 13 15', 'abierto: suena a todos; con hora de cierre a quien tiene horario, y nunca a una cuenta desactivada');
select pg_temp.hours(false);
select is(pg_temp.rings(), '11 13 15', 'cerrado: sólo a quien lleva la contabilidad, y a un cliente en su chat');
select pg_temp.hours(true);
select is(pg_temp.rings('/accounting/months'), '11 13 15', 'lo que lleva a una pantalla con permiso no le suena a quien no la abre');
select is(pg_temp.rings('/purchases/cart/1'), '11 13 15', 'una compra, a quien compra');
select is(pg_temp.rings('/website/orders/1'), '11 12* 13 15', 'un pedido de la web, a todos: lo prepara quien esté');
select is(pg_temp.rings('/taller/pegas/1'), '11 12* 13 15', 'y lo del taller, a todos');

-- Un aparato, una cuenta.
insert into public.user_fcm_tokens (user_id, fcm_token, device_type, updated_at) values (pg_temp.id(12), 'telefono-11', 'android', now());
select is((select string_agg(right(user_id::text, 2), ' ') from public.user_fcm_tokens where fcm_token = 'telefono-11'), '12',
  'al entrar con otra cuenta, el teléfono deja de sonar para la anterior');
insert into public.user_fcm_tokens (user_id, fcm_token, device_type, updated_at) values (pg_temp.id(11), 'telefono-11', 'android', now())
  on conflict (user_id, fcm_token) do update set updated_at = excluded.updated_at;
select is((select string_agg(right(user_id::text, 2), ' ') from public.user_fcm_tokens where fcm_token = 'telefono-11'), '11', 'y al volver, vuelve');

-- El navegador.
create function pg_temp.as_person(p_who integer, p_sql text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', pg_temp.id(p_who), 'role', 'authenticated')::text, true),
          set_config('request.jwt.claim.sub', pg_temp.id(p_who)::text, true);
  set local role authenticated;
  execute p_sql;
  reset role;
  perform set_config('request.jwt.claims', '', true), set_config('request.jwt.claim.sub', '', true);
end $$;
select lives_ok($$ select pg_temp.as_person(12, 'select public.forget_phone_v1(''telefono-11'')') $$, 'nadie borra el teléfono de otra cuenta');
select is((select count(*) from public.user_fcm_tokens where fcm_token = 'telefono-11'), 1::bigint, 'sigue sonando');
select lives_ok($$ select pg_temp.as_person(11, 'select public.forget_phone_v1(''telefono-11'')') $$, 'al cerrar la sesión, el suyo');
select is((select count(*) from public.user_fcm_tokens where fcm_token = 'telefono-11'), 0::bigint, 'deja de sonar');
create function pg_temp.saves(p_who integer, p_endpoint text, p_device integer default null) returns text language sql as $$
  select format('select public.save_web_push_device_v1(%L, %L, %L, %L, %L)', p_endpoint, pg_temp.key(p_who), rpad('a', 22, 'a'), 'https://erp.example', pg_temp.id(p_device))
$$;
select lives_ok($$ select pg_temp.as_person(12, pg_temp.saves(12, 'https://web.push.apple.com/uno', 71)) $$, 'un mecánico anota su iPhone');
select is((select kind || ' ' || address || ' ' || origin from public.notice_devices_v1(pg_temp.id(1), array[pg_temp.id(12)]) where kind = 'browser'),
  'browser https://web.push.apple.com/uno https://erp.example', 'y le suena ahí');
select lives_ok($$ select pg_temp.as_person(12, pg_temp.saves(12, 'https://web.push.apple.com/dos', 71)) $$, 'su dirección cambia');
select is((select string_agg(endpoint, ' ') from public.web_push_devices), 'https://web.push.apple.com/dos', 'y la anterior del mismo aparato se va');
select lives_ok($$ select pg_temp.as_person(11, pg_temp.saves(11, 'https://web.push.apple.com/dos', 71)) $$, 'en el mismo navegador entra otra cuenta');
select is((select right(user_id::text, 2) from public.web_push_devices), '11', 'y es de ella');
select lives_ok($$ select pg_temp.as_person(12, 'select public.forget_web_push_device_v1(''https://web.push.apple.com/dos'')') $$, 'nadie borra el de otra cuenta');
select is((select count(*) from public.web_push_devices), 1::bigint, 'sigue ahí');
select lives_ok($$ select pg_temp.as_person(11, 'select public.forget_web_push_device_v1(''https://web.push.apple.com/dos'')') $$, 'el suyo sí');
select is((select count(*) from public.web_push_devices), 0::bigint, 'y no queda');
select throws_ok($$ select pg_temp.as_person(12, pg_temp.saves(12, 'https://intranet.example/x')) $$, '23514', null, 'sólo direcciones de los servicios de avisos');
reset role;
select throws_ok($$ select pg_temp.as_person(12, pg_temp.saves(12, 'https://web.push.apple.com.example.org/x')) $$, '23514', null, 'también si se parece');
reset role;
select throws_ok($$ select pg_temp.as_person(14, pg_temp.saves(14, 'https://web.push.apple.com/tres')) $$, '42501', null, 'una cuenta desactivada no se anota');
reset role;

select pg_temp.as_person(12, pg_temp.saves(12, 'https://fcm.googleapis.com/fcm/send/cuatro', 72));
select lives_ok($$ select pg_temp.as_person(11, 'select public.confirm_web_push_device_v1(''https://fcm.googleapis.com/fcm/send/cuatro'')') $$, 'el de otra cuenta no se confirma');
select is((select told_at from public.web_push_devices), null, 'ni se toca');
select lives_ok($$ select pg_temp.as_person(12, 'select public.confirm_web_push_device_v1(''https://fcm.googleapis.com/fcm/send/cuatro'')') $$, 'el suyo sí');
select isnt((select told_at from public.web_push_devices), null, 'y queda la hora');
select public.web_push_told_v1('https://fcm.googleapis.com/fcm/send/cuatro', 201);
select is((select told_status from public.web_push_devices), 201, 'queda lo que contestó el servicio');
select public.web_push_told_v1('https://fcm.googleapis.com/fcm/send/cuatro', 410);
select is((select count(*) from public.web_push_devices), 0::bigint, 'una dirección que ya no existe se borra');

-- De un teléfono se sabe cómo se llama; de un computador, no (20261230200000).
select pg_temp.as_person(12, format('select public.save_web_push_device_v1(%L, %L, %L, %L, %L, %L)', 'https://web.push.apple.com/cinco',
  pg_temp.key(12), rpad('a', 22, 'a'), 'https://erp.example', pg_temp.id(73), ' iPhone '));
select pg_temp.as_person(12, pg_temp.saves(12, 'https://fcm.googleapis.com/fcm/send/seis', 74));
select is((select string_agg(coalesce(device_name, 'computador'), ', ' order by device_name)
             from public.notice_devices_v1(pg_temp.id(1), array[pg_temp.id(12)]) where kind = 'browser'),
  'iPhone, computador', 'quien hace sonar sabe cuál es un teléfono');
delete from public.web_push_devices;

-- La firma nace una vez.
select is(public.web_push_identity_create_v1(pg_temp.key(1), 'privada-uno') ->> 'publicKey', pg_temp.key(1), 'la firma nace');
select is(public.web_push_identity_create_v1(pg_temp.key(2), 'privada-dos'),
  jsonb_build_object('publicKey', pg_temp.key(1), 'privateKey', 'privada-uno'), 'y la segunda vez es la misma');
select is(public.web_push_public_key_v1(), null, 'sin sesión no se entrega');

select * from finish();
rollback;
