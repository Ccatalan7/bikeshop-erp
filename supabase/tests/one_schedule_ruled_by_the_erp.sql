-- El horario de atención manda desde el ERP (20261225090000, 20261225110000).
begin;
select plan(69);

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name) values
  ('99b20000-0000-4000-8000-000000000001', 'Horario A'),
  ('99b20000-0000-4000-8000-000000000002', 'Horario B');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('99b20000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'horario-a@example.invalid', '', now(), '{}'::jsonb,
   jsonb_build_object('tenant_id', '99b20000-0000-4000-8000-000000000001'), now(), now()),
  ('99b20000-0000-4000-8000-000000000092', 'authenticated', 'authenticated', 'horario-mecanico@example.invalid', '', now(), '{}'::jsonb,
   jsonb_build_object('tenant_id', '99b20000-0000-4000-8000-000000000001'), now(), now()),
  ('99b20000-0000-4000-8000-000000000093', 'authenticated', 'authenticated', 'horario-b@example.invalid', '', now(), '{}'::jsonb,
   jsonb_build_object('tenant_id', '99b20000-0000-4000-8000-000000000002'), now(), now());
delete from public.user_profiles where user_id in (
  '99b20000-0000-4000-8000-000000000091', '99b20000-0000-4000-8000-000000000092', '99b20000-0000-4000-8000-000000000093');
insert into public.user_profiles (user_id, tenant_id, role) values
  ('99b20000-0000-4000-8000-000000000091', '99b20000-0000-4000-8000-000000000001', 'admin'),
  ('99b20000-0000-4000-8000-000000000092', '99b20000-0000-4000-8000-000000000001', 'mechanic'),
  ('99b20000-0000-4000-8000-000000000093', '99b20000-0000-4000-8000-000000000002', 'admin');
delete from public.website_settings where tenant_id in ('99b20000-0000-4000-8000-000000000001', '99b20000-0000-4000-8000-000000000002');

create temporary table caso (nombre text primary key, valor jsonb);
grant all on caso to authenticated, service_role;
insert into caso values
  -- Lo que guarda la pantalla: la forma de Google Business Profile.
  ('perfil', '{"source":"erp_settings","periods":[
     {"openDay":"MONDAY","openTime":{"hours":10,"minutes":30},"closeDay":"MONDAY","closeTime":{"hours":19,"minutes":0}},
     {"openDay":"TUESDAY","openTime":{"hours":10,"minutes":30},"closeDay":"TUESDAY","closeTime":{"hours":19}},
     {"openDay":"WEDNESDAY","openTime":{"hours":10,"minutes":30},"closeDay":"WEDNESDAY","closeTime":{"hours":19,"minutes":0}},
     {"openDay":"THURSDAY","openTime":{"hours":10,"minutes":30},"closeDay":"THURSDAY","closeTime":{"hours":19,"minutes":0}},
     {"openDay":"FRIDAY","openTime":{"hours":10,"minutes":30},"closeDay":"FRIDAY","closeTime":{"hours":19,"minutes":0}},
     {"openDay":"SATURDAY","openTime":{"hours":10,"minutes":30},"closeDay":"SATURDAY","closeTime":{"hours":15,"minutes":30}}]}'),
  -- Lo que copiaba Google Maps: la forma de Places, con sus adornos y desordenada.
  ('mapa', '{"opening_hours":{"open_now":true,"weekday_text":["lunes: 10:30–19:00"],"periods":[
     {"open":{"day":6,"time":"1030"},"close":{"day":6,"time":"1530"}},
     {"open":{"day":1,"time":"1030"},"close":{"day":1,"time":"1900"}},
     {"open":{"day":2,"time":"1030"},"close":{"day":2,"time":"1900"}},
     {"open":{"day":3,"time":"1030"},"close":{"day":3,"time":"1900"}},
     {"open":{"day":4,"time":"1030"},"close":{"day":4,"time":"1900"}},
     {"open":{"day":5,"time":"1030"},"close":{"day":5,"time":"1900"}}]}}');

-- ── Una sola forma ─────────────────────────────────────────────────────────
select is(public.business_hours_time_internal('"1030"'), '10:30', 'la hora de Places');
select is(public.business_hours_time_internal('"9:05"'), '09:05', 'la hora escrita con dos puntos');
select is(public.business_hours_time_internal('{"hours":19}'), '19:00', 'Google omite los minutos en cero');
select is(public.business_hours_time_internal('{"minutes":30}'), '00:30', 'y la hora en cero');
select is(public.business_hours_time_internal('{"hours":24}'), null, 'las 24 no son una hora del día');
select is(public.business_hours_time_internal('"2560"'), null, 'ni las 25:60');
select is(public.business_hours_day_internal('"SUNDAY"'), 0, 'domingo es cero');
select is(public.business_hours_day_internal('6'), 6, 'sábado es seis');
select is(public.business_hours_day_internal('"MARTES"'), null, 'otra palabra no es un día');
select is(
  public.business_hours_week_internal((select valor from caso where nombre = 'perfil')),
  public.business_hours_week_internal((select valor from caso where nombre = 'mapa')),
  'las dos formas de Google dicen la misma semana');
select is(
  public.business_hours_week_internal((select valor from caso where nombre = 'perfil')) -> '7',
  '[]'::jsonb, 'un día sin tramos está cerrado');
select is(
  public.business_hours_words_internal(public.business_hours_week_internal((select valor from caso where nombre = 'perfil'))),
  'Lunes a viernes 10:30 a 19:00 · Sábado 10:30 a 15:30', 'la semana en palabras');
select is(
  public.business_hours_words_internal('{"1":[["10:00","14:00"],["15:00","19:00"]],"2":[["10:00","14:00"],["15:00","19:00"]],"6":[["10:00","14:00"]]}'),
  'Lunes y martes 10:00 a 14:00 y 15:00 a 19:00 · Sábado 10:00 a 14:00', 'con pausa al almuerzo y sólo los días que dice');
select is(public.business_hours_words_internal('{}'), null, 'sin días no hay palabras');
select is(public.business_hours_periods_internal('{"periods":[{"open":{"day":1,"time":"1900"},"close":{"day":1,"time":"1030"}}]}'), null, 'cerrar antes de abrir no se entiende');
select is(public.business_hours_periods_internal('{"periods":[{"open":{"day":1,"time":"1030"}}]}'), null, 'sin hora de cierre, tampoco');
select is(public.business_hours_periods_internal('{"periods":[]}'), '[]'::jsonb, 'cerrado toda la semana es un horario');

-- ── Lo guardado ────────────────────────────────────────────────────────────
insert into public.website_settings (tenant_id, key, value) values
  ('99b20000-0000-4000-8000-000000000001', 'business_hours_json', (select valor::text from caso where nombre = 'perfil'));
select is(
  (select value::jsonb #> '{periods,0}' from public.website_settings where tenant_id = '99b20000-0000-4000-8000-000000000001' and key = 'business_hours_json'),
  '{"open":{"day":1,"time":"1030"},"close":{"day":1,"time":"1900"}}'::jsonb,
  'lo que guarda la pantalla queda en la forma que lee la base');
select is(
  (select count(*)::integer from public.workshop_week_hours_internal('99b20000-0000-4000-8000-000000000001')), 6,
  'y el taller sigue abierto seis días');
select throws_ok(
  $$update public.website_settings set value = '{"periods":[{"openDay":"LUNES"}]}' where tenant_id = '99b20000-0000-4000-8000-000000000001' and key = 'business_hours_json'$$,
  '22023', 'business_hours_unreadable', 'un horario que no se entiende no reemplaza al que hay');
select throws_ok(
  $$update public.website_settings set value = 'lunes a viernes' where tenant_id = '99b20000-0000-4000-8000-000000000001' and key = 'business_hours_json'$$,
  '22023', 'business_hours_unreadable', 'ni un texto suelto');
select lives_ok(
  $$insert into public.website_settings (tenant_id, key, value) values ('99b20000-0000-4000-8000-000000000001', 'otra_cosa', 'lunes a viernes')$$,
  'los demás ajustes no cambian');

-- ── Un cambio en el ERP ────────────────────────────────────────────────────
select is(
  (select state from public.business_hours_places where tenant_id = '99b20000-0000-4000-8000-000000000001' and place = 'whatsapp_shop'),
  'to_confirm', 'el WhatsApp del local se cambia en su teléfono: queda por confirmar');
select is(
  (select title from public.erp_notifications where tenant_id = '99b20000-0000-4000-8000-000000000001' and type = 'business_hours_differs'),
  'Revisar el horario en WhatsApp (local)', 'y avisa');
select ok(
  (select publish_due_at is not null from public.business_hours_sync where tenant_id = '99b20000-0000-4000-8000-000000000001'),
  'queda por publicar');
update public.business_hours_sync set publish_due_at = null where tenant_id = '99b20000-0000-4000-8000-000000000001';
update public.website_settings set value = (select valor::text from caso where nombre = 'mapa')
 where tenant_id = '99b20000-0000-4000-8000-000000000001' and key = 'business_hours_json';
select ok(
  (select publish_due_at is null from public.business_hours_sync where tenant_id = '99b20000-0000-4000-8000-000000000001'),
  'el mismo horario en otra forma no es un cambio');
select ok(
  (select not (value::jsonb ? 'opening_hours') and jsonb_array_length(value::jsonb -> 'periods') = 6
     from public.website_settings where tenant_id = '99b20000-0000-4000-8000-000000000001' and key = 'business_hours_json'),
  'y también queda en la única forma');
insert into public.workshop_calendar_days (tenant_id, day, closed, name, origin)
values ('99b20000-0000-4000-8000-000000000001', current_date + 7, true, 'Inventario', 'workshop')
on conflict (tenant_id, day) do update set closed = true;
select ok(
  (select days_due_at is not null and publish_due_at is null from public.business_hours_sync where tenant_id = '99b20000-0000-4000-8000-000000000001'),
  'un día cerrado se publica sin tocar la semana');
update public.business_hours_sync set publish_due_at = now() where tenant_id = '99b20000-0000-4000-8000-000000000001';

-- ── La pasada, con su interruptor y su boleto ──────────────────────────────
select is(public.dispatch_business_hours_sync('99b20000-0000-4000-8000-000000000001'), 0, 'apagada no llama a nadie');
-- La fila la deja la migración; una copia hecha sólo de la estructura no la trae.
insert into public.business_hours_sync_runtime (singleton, enabled, endpoint)
values (true, true, 'https://example.invalid/business-hours-sync')
on conflict (singleton) do update set enabled = excluded.enabled, endpoint = excluded.endpoint;
select is(public.dispatch_business_hours_sync('99b20000-0000-4000-8000-000000000001'), 1, 'encendida llama una vez');
select is(public.dispatch_business_hours_sync('99b20000-0000-4000-8000-000000000001'), 0, 'y no otra mientras esa trabaja');
select is(public.dispatch_business_hours_sync('99b20000-0000-4000-8000-000000000002'), 0, 'un taller sin horario no tiene qué publicar');
update public.business_hours_sync set token_hash = encode(extensions.digest('boleto', 'sha256'), 'hex')
 where tenant_id = '99b20000-0000-4000-8000-000000000001';

select throws_ok($$select public.redeem_business_hours_sync('99b20000-0000-4000-8000-000000000001', 'boleto')$$,
  '42501', 'business_hours_requires_service_role', 'sólo el servidor cambia el boleto');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is(public.redeem_business_hours_sync('99b20000-0000-4000-8000-000000000001', 'otro'), null, 'un boleto cualquiera no vale');
select is(public.redeem_business_hours_sync('99b20000-0000-4000-8000-000000000002', 'boleto'), null, 'ni el de otro taller');
insert into caso select 'pasada', public.redeem_business_hours_sync('99b20000-0000-4000-8000-000000000001', 'boleto');
select ok((select (valor ->> 'publish')::boolean and valor #>> '{week,1,0,0}' = '10:30' and valor #>> '{days,0,closed}' = 'true'
  from caso where nombre = 'pasada'), 'trae qué publicar: la semana y los días cerrados');
select is(public.redeem_business_hours_sync('99b20000-0000-4000-8000-000000000001', 'boleto'), null, 'y sirve una sola vez');

-- ── Lo que muestra cada lugar ──────────────────────────────────────────────
select is(public.business_hours_note_place('99b20000-0000-4000-8000-000000000001', 'google',
  jsonb_build_object('outcome', 'read', 'week', (select valor -> 'week' from caso where nombre = 'pasada'), 'published', true)),
  'same', 'Google Maps calza');
select is(public.business_hours_note_place('99b20000-0000-4000-8000-000000000001', 'instagram',
  '{"outcome":"read","week":{"1":[["10:00","18:30"]],"6":[["10:30","15:30"]]},"text":"L 10:00 a 18:30","suggested":"L 10:30 a 19:00"}'),
  'different', 'Instagram dice otra hora un día');
select is(public.business_hours_note_place('99b20000-0000-4000-8000-000000000001', 'facebook', '{"outcome":"read","week":{}}'),
  'silent', 'Facebook no muestra horario');
select is(
  (select title || E'\n' || body from public.erp_notifications
    where tenant_id = '99b20000-0000-4000-8000-000000000001' and type = 'business_hours_differs' and data ->> 'place' = 'instagram'),
  E'Instagram muestra otro horario\nLunes 10:00 a 18:30 · Sábado 10:30 a 15:30\nERP: Lunes a viernes 10:30 a 19:00 · Sábado 10:30 a 15:30',
  'el aviso trae los dos horarios');
update public.erp_notifications set read_at = now() where tenant_id = '99b20000-0000-4000-8000-000000000001' and data ->> 'place' = 'instagram';
select public.business_hours_note_place('99b20000-0000-4000-8000-000000000001', 'instagram',
  '{"outcome":"read","week":{"1":[["10:00","18:30"]],"6":[["10:30","15:30"]]},"text":"L 10:00 a 18:30"}');
select ok((select read_at is not null from public.erp_notifications
  where tenant_id = '99b20000-0000-4000-8000-000000000001' and data ->> 'place' = 'instagram'), 'la misma diferencia no se avisa dos veces');
select public.business_hours_note_place('99b20000-0000-4000-8000-000000000001', 'instagram',
  '{"outcome":"read","week":{"1":[["09:00","18:30"]],"6":[["10:30","15:30"]]},"text":"L 9:00 a 18:30"}');
select ok((select read_at is null from public.erp_notifications
  where tenant_id = '99b20000-0000-4000-8000-000000000001' and data ->> 'place' = 'instagram'), 'una diferencia nueva sí');
select is(public.business_hours_note_place('99b20000-0000-4000-8000-000000000001', 'instagram', '{"outcome":"failed","error":"meta_190"}'),
  'failed', 'lo que no se pudo leer lo dice');
select is((select shown_text from public.business_hours_places where tenant_id = '99b20000-0000-4000-8000-000000000001' and place = 'instagram'),
  'L 9:00 a 18:30', 'y conserva la última lectura');
select is(public.business_hours_note_place('99b20000-0000-4000-8000-000000000001', 'instagram',
  '{"outcome":"read","week":{"1":[["10:30","19:00"]],"6":[["10:30","15:30"]]}}'), 'same', 'los días que dice calzan');
select ok((select read_at is not null from public.erp_notifications
  where tenant_id = '99b20000-0000-4000-8000-000000000001' and data ->> 'place' = 'instagram'), 'y el aviso se da por visto');
select throws_ok($$select public.business_hours_note_place('99b20000-0000-4000-8000-000000000001', 'whatsapp_shop', '{"outcome":"read"}')$$,
  '22023', 'business_hours_invalid_note', 'el WhatsApp del local no se lee desde afuera');
select is(public.business_hours_note_place('99b20000-0000-4000-8000-000000000001', 'website',
  '{"outcome":"read","week":{"6":[["10:30","15:30"]]},"text":"/ Sábado de 10:30 a 15:30"}'), 'same', 'la página web también se revisa');
select public.finish_business_hours_sync('99b20000-0000-4000-8000-000000000001', '{}');
select ok((select next_look_at between clock_timestamp() + interval '59 minutes' and clock_timestamp() + interval '1 hour'
  from public.business_hours_sync where tenant_id = '99b20000-0000-4000-8000-000000000001'), 'lo publicado se mira de nuevo en una hora');
select ok((select publish_due_at is not null and days_due_at is not null and lease_until is null from public.business_hours_sync
  where tenant_id = '99b20000-0000-4000-8000-000000000001'), 'lo que falló sigue pendiente');
select public.finish_business_hours_sync('99b20000-0000-4000-8000-000000000001',
  jsonb_build_object('publish_due_at', now() - interval '1 day', 'days_due_at', now() - interval '1 day'));
select ok((select publish_due_at is not null and days_due_at is not null from public.business_hours_sync
  where tenant_id = '99b20000-0000-4000-8000-000000000001'), 'un cambio que llegó mientras publicaba, también');
select public.finish_business_hours_sync('99b20000-0000-4000-8000-000000000001',
  (select jsonb_build_object('publish_due_at', publish_due_at, 'days_due_at', days_due_at, 'google_days', '["2027-01-01"]'::jsonb)
     from public.business_hours_sync where tenant_id = '99b20000-0000-4000-8000-000000000001'));
select ok((select publish_due_at is null and days_due_at is null and google_days = '["2027-01-01"]' from public.business_hours_sync
  where tenant_id = '99b20000-0000-4000-8000-000000000001'), 'y lo que publicó queda hecho');
select public.finish_business_hours_sync('99b20000-0000-4000-8000-000000000001', '{}');
select ok((select next_look_at > clock_timestamp() + interval '5 hours' from public.business_hours_sync
  where tenant_id = '99b20000-0000-4000-8000-000000000001'), 'sin nada que publicar, en seis');
select is(public.dispatch_business_hours_sync('99b20000-0000-4000-8000-000000000001'), 0, 'y hasta entonces no llama');

-- ── La pantalla ────────────────────────────────────────────────────────────
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"99b20000-0000-4000-8000-000000000092"}', true);
select set_config('request.jwt.claim.sub', '99b20000-0000-4000-8000-000000000092', true);
set local role authenticated;
select ok(not (public.business_hours_board_v1() ->> 'can_edit')::boolean, 'un mecánico mira el horario sin cambiarlo');
select throws_ok($$select public.save_business_hours_v1('{"periods":[]}')$$, '42501', 'business_hours_not_allowed', 'no lo guarda');
select throws_ok($$select public.business_hours_place_command_v1('google', 'use_erp')$$, '42501', 'business_hours_not_allowed', 'ni manda publicar');
select throws_ok($$select public.start_google_business_connection_v1()$$, '42501', 'business_hours_not_allowed', 'ni conecta la cuenta');

reset role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select public.business_hours_note_place('99b20000-0000-4000-8000-000000000001', 'google',
  '{"outcome":"read","week":{"1":[["10:00","18:00"]],"2":[["10:00","18:00"]],"3":[["10:00","18:00"]],"4":[["10:00","18:00"]],"5":[["10:00","18:00"]],"6":[],"7":[]}}');
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"99b20000-0000-4000-8000-000000000091"}', true);
select set_config('request.jwt.claim.sub', '99b20000-0000-4000-8000-000000000091', true);
set local role authenticated;
select is(public.business_hours_board_v1() #>> '{places,1,shown}', 'Lunes a viernes 10:00 a 18:00', 'lo que cambió Google se ve');
select is(public.business_hours_place_command_v1('google', 'use_place') ->> 'words', 'Lunes a viernes 10:00 a 18:00',
  'usar el de Google en todos lados lo deja en el ERP');
select throws_ok($$select public.business_hours_place_command_v1('instagram', 'use_place')$$, '22023', 'business_hours_invalid_command',
  'un lugar que no dice la semana entera no se copia');
select is(
  (select place.value ->> 'state' from jsonb_array_elements(public.business_hours_place_command_v1('whatsapp_shop', 'confirm') -> 'places') as place(value)
    where place.value ->> 'place' = 'whatsapp_shop'), 'same', 'el WhatsApp del local se confirma con un toque');

-- ── La cuenta de Google ────────────────────────────────────────────────────
insert into caso select 'permiso', to_jsonb(public.start_google_business_connection_v1());
select throws_ok($$select vault_secret_id from public.google_business_connections$$, '42501', null, 'nadie de fuera lee la conexión');
reset role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is(public.redeem_google_business_state('gbp_otro'), null, 'un permiso cualquiera no vale');
select is(
  public.redeem_google_business_state((select valor #>> '{}' from caso where nombre = 'permiso')) ->> 'tenant_id',
  '99b20000-0000-4000-8000-000000000001', 'el permiso dice de qué taller es');
select is(public.redeem_google_business_state((select valor #>> '{}' from caso where nombre = 'permiso')), null, 'y sirve una sola vez');
select public.store_google_business_connection('99b20000-0000-4000-8000-000000000001', '99b20000-0000-4000-8000-000000000091',
  'llave-de-prueba', 'taller@example.invalid', 'locations/1');
select is(public.get_google_business_refresh_token('99b20000-0000-4000-8000-000000000001'), 'llave-de-prueba', 'la llave queda guardada y la lee el servidor');

-- ── Quién puede qué ────────────────────────────────────────────────────────
select ok(not exists (
  select 1 from unnest(array[
    'public.dispatch_business_hours_sync(uuid)', 'public.redeem_business_hours_sync(uuid,text)',
    'public.business_hours_note_place(uuid,text,jsonb)', 'public.finish_business_hours_sync(uuid,jsonb)',
    'public.redeem_google_business_state(text)', 'public.store_google_business_connection(uuid,uuid,text,text,text)',
    'public.get_google_business_refresh_token(uuid)', 'public.business_hours_publish_soon_internal(uuid)',
    'public.business_hours_tell_internal(uuid,text)', 'public.business_hours_erp_week_internal(uuid)']) as fn(name)
   where has_function_privilege('anon', fn.name, 'execute') or has_function_privilege('authenticated', fn.name, 'execute')),
  'lo del servidor no lo llama nadie más');

select * from finish();
rollback;
