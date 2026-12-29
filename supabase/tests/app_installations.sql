-- Qué versión usa cada equipo y quién se quedó atrás (20261217013000). Todo
-- sintético: versiones 9.0.x, miradas el viernes 18 de diciembre de 2026.
begin;
select no_plan();

insert into public.tenants (id, shop_name, timezone) values
  ('5e3b0000-0000-4000-8000-000000000001', 'Taller Uno', 'America/Santiago'),
  ('5e3b0000-0000-4000-8000-000000000002', 'Taller Dos', 'America/Santiago');
set local session_replication_role = replica;
insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
select v.id::uuid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v.mail, '', now(), now(), now(), '{}', '{}'
  from (values ('5e3b0000-0000-4000-8000-000000000091', 'duena-equipos@example.invalid'), ('5e3b0000-0000-4000-8000-000000000092', 'mecanico-equipos@example.invalid'),
               ('5e3b0000-0000-4000-8000-000000000093', 'vecino-equipos@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id::text like '5e3b0000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e3b0000-0000-4000-8000-000000000091', '5e3b0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5e3b0000-0000-4000-8000-000000000092', '5e3b0000-0000-4000-8000-000000000001', 'mechanic', '{}', true),
  ('5e3b0000-0000-4000-8000-000000000093', '5e3b0000-0000-4000-8000-000000000002', 'admin', '{}', true);
insert into public.employees (id, tenant_id, user_id, first_name, last_name, status) values
  ('5e3b0000-0000-4000-8000-000000000012', '5e3b0000-0000-4000-8000-000000000001', '5e3b0000-0000-4000-8000-000000000092', 'Bruno Prueba', 'Sintético', 'active');
set local session_replication_role = origin;

create function pg_temp.como(p_user uuid) returns void language sql as $f$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true) $f$;
create function pg_temp.atrasados(p_now timestamptz, p_tenant uuid default '5e3b0000-0000-4000-8000-000000000001') returns setof jsonb language sql as $f$
  select a.data->'app' from public.agent_today_apps_internal(p_tenant, null, p_now) a order by a.item_key $f$;

-- Anotarse
select pg_temp.como('5e3b0000-0000-4000-8000-000000000091');
set local role authenticated;
select is(public.app_installation_checkin_v1('5e3b0000-0000-4000-8000-0000000000a1', 'macos', 'macos-v9.0.1-901'), '{"auto_update": true}'::jsonb,
  'un equipo se anota y sabe que puede instalar solo');
select is(public.app_installation_checkin_v1('5e3b0000-0000-4000-8000-0000000000a1', 'macos', 'macos-v9.0.1-901', 'macos-v9.0.2-902', 'in_use'), '{"auto_update": true}'::jsonb,
  'y dice qué tiene bajado y qué espera');
select throws_ok($$ select count(*) from public.app_installations $$, '42501', null, 'la tabla no se lee directo');
select throws_ok($$ select count(*) from public.app_versions_seen $$, '42501', null, 'la de versiones tampoco');
reset role;
select is((select count(*)::integer from public.app_installations where tenant_id = '5e3b0000-0000-4000-8000-000000000001'), 1, 'es el mismo equipo, no otro');
select results_eq($$ select version, ready_version, waiting_for from public.app_installations where installation_id = '5e3b0000-0000-4000-8000-0000000000a1' $$,
  $$ values ('macos-v9.0.1-901', 'macos-v9.0.2-902', 'in_use') $$, 'queda lo último que dijo');
select results_eq($$ select version from public.app_versions_seen where tenant_id = '5e3b0000-0000-4000-8000-000000000001' order by version $$,
  $$ values ('macos-v9.0.1-901'), ('macos-v9.0.2-902') $$, 'las dos versiones quedan vistas');

-- El interruptor
insert into public.company_settings (tenant_id, key, value) values ('5e3b0000-0000-4000-8000-000000000001', 'desktop_auto_update', 'off');
set local role authenticated;
select is(public.app_installation_checkin_v1('5e3b0000-0000-4000-8000-0000000000a1', 'macos', 'macos-v9.0.1-901'), '{"auto_update": false}'::jsonb, 'apagado desde la base, sin publicar la app');
reset role;
select pg_temp.como('5e3b0000-0000-4000-8000-000000000093');
set local role authenticated;
select is(public.app_installation_checkin_v1('5e3b0000-0000-4000-8000-0000000000b1', 'macos', 'macos-v9.0.9-909'), '{"auto_update": true}'::jsonb, 'al vecino no lo apaga');
select throws_ok($$ select public.app_installation_checkin_v1('5e3b0000-0000-4000-8000-0000000000b1', 'tostadora', 'x') $$, '23514', null, 'una plataforma que no existe se rechaza');
select throws_ok($$ select public.app_installation_checkin_v1(null, 'macos', 'x') $$, '22023', 'app_installation_invalid', 'sin equipo se rechaza');
reset role;
select set_config('request.jwt.claims', '{"role": "authenticated"}', true);
set local role authenticated;
select throws_ok($$ select public.app_installation_checkin_v1('5e3b0000-0000-4000-8000-0000000000c1', 'macos', 'x') $$, '42501', 'app_installation_forbidden', 'quien no es del taller no se anota');
reset role;

-- Quién se quedó atrás. Salió la 9.0.2 el martes y la 9.0.3 el jueves.
delete from public.app_installations;
delete from public.app_versions_seen;
insert into public.app_versions_seen (tenant_id, platform, version, seen_since) values
  ('5e3b0000-0000-4000-8000-000000000001', 'macos', 'macos-v9.0.1-901', '2026-12-14 12:00-03'),
  ('5e3b0000-0000-4000-8000-000000000001', 'macos', 'macos-v9.0.2-902', '2026-12-15 12:00-03'),
  ('5e3b0000-0000-4000-8000-000000000001', 'macos', 'macos-v9.0.3-903', '2026-12-17 20:00-03'),
  ('5e3b0000-0000-4000-8000-000000000002', 'macos', 'macos-v9.0.9-909', '2026-12-10 12:00-03');
set local session_replication_role = replica;
insert into public.workshop_command_attempts (tenant_id, user_id, attempt_id, operation_key, command_kind, attempt_number, trigger, outcome, client_started_at, client_platform, app_version, received_at)
select '5e3b0000-0000-4000-8000-000000000001'::uuid, '5e3b0000-0000-4000-8000-000000000092'::uuid, gen_random_uuid(), gen_random_uuid()::text, 'job_status_transition', 1, 'save', 'committed', v.at, 'macos', v.version, v.at
  from (values (timestamptz '2026-12-14 16:00-03', 'macos-v9.0.1-901'), (timestamptz '2026-12-18 11:00-03', 'macos-v9.0.1-901')) v(at, version);
set local session_replication_role = origin;

select is((select count(*)::integer from pg_temp.atrasados('2026-12-18 12:00-03')), 1, 'uno solo va atrasado');
select is((select a from pg_temp.atrasados('2026-12-18 12:00-03') a) - 'since', jsonb_build_object('user_id', '5e3b0000-0000-4000-8000-000000000092', 'person', 'Bruno', 'version', '9.0.1', 'latest', '9.0.3'),
  'dice quién, cuál usa y cuál es la última');
select is((select (a->>'since')::timestamptz from pg_temp.atrasados('2026-12-18 12:00-03') a), timestamptz '2026-12-15 12:00-03',
  'atrasado desde la primera que no instaló, no desde la última');
select is((select count(*)::integer from pg_temp.atrasados('2026-12-18 12:00-03', '5e3b0000-0000-4000-8000-000000000002')), 0, 'el vecino no tiene a nadie');

-- Quien no la ha abierto desde entonces no va atrasado: está apagado.
set local session_replication_role = replica;
delete from public.workshop_command_attempts where received_at = '2026-12-18 11:00-03' and tenant_id = '5e3b0000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
select is((select count(*)::integer from pg_temp.atrasados('2026-12-18 12:00-03')), 0, 'apagado no es atrasado');

-- Con la app nueva, lo que el equipo dice manda sobre sus comandos.
insert into public.app_installations (tenant_id, installation_id, user_id, platform, version, version_since, ready_version, ready_since, waiting_for, seen_at) values
  ('5e3b0000-0000-4000-8000-000000000001', '5e3b0000-0000-4000-8000-0000000000a2', '5e3b0000-0000-4000-8000-000000000092', 'macos', 'macos-v9.0.1-901', '2026-12-14 12:00-03', 'macos-v9.0.3-903', '2026-12-17 20:00-03', 'unsaved', '2026-12-18 11:30-03');
select is((select a->>'waiting' from pg_temp.atrasados('2026-12-18 12:00-03') a), 'unsaved', 'y qué la detiene');
update public.app_installations set version = 'macos-v9.0.3-903', ready_version = null, waiting_for = null where installation_id = '5e3b0000-0000-4000-8000-0000000000a2';
select is((select count(*)::integer from pg_temp.atrasados('2026-12-18 12:00-03')), 0, 'con la última, nadie va atrasado');

-- El celular de la misma persona es otro equipo, con su propia versión (20261230070000).
insert into public.app_versions_seen (tenant_id, platform, version, seen_since) values
  ('5e3b0000-0000-4000-8000-000000000001', 'android', 'android-v9.0.1-2901', '2026-12-14 12:00-03'),
  ('5e3b0000-0000-4000-8000-000000000001', 'android', 'android-v9.0.2-2902', '2026-12-16 12:00-03');
insert into public.app_installations (tenant_id, installation_id, user_id, platform, version, version_since, ready_version, ready_since, waiting_for, seen_at) values
  ('5e3b0000-0000-4000-8000-000000000001', '5e3b0000-0000-4000-8000-0000000000a3', '5e3b0000-0000-4000-8000-000000000092', 'android', 'android-v9.0.1-2901', '2026-12-14 12:00-03', 'android-v9.0.2-2902', '2026-12-16 12:00-03', 'tap', '2026-12-18 11:40-03');
select is((select a from pg_temp.atrasados('2026-12-18 12:00-03') a) - 'since',
  jsonb_build_object('user_id', '5e3b0000-0000-4000-8000-000000000092', 'person', 'Bruno', 'device', 'phone', 'version', '9.0.1', 'latest', '9.0.2', 'waiting', 'tap'),
  'el celular atrasado sale aunque su computador esté al día, y contra las versiones del celular');
select is((select item_key from public.agent_today_apps_internal('5e3b0000-0000-4000-8000-000000000001', null, '2026-12-18 12:00-03')),
  'app:5e3b0000-0000-4000-8000-000000000092:android:9.0.1', 'con su propia fila');
select is(public.agent_today_line_internal('app_behind', '{"app": {"person": "Bruno", "device": "phone", "version": "9.0.1", "latest": "9.0.2", "since": "2026-12-16T15:00:00Z"}}', '2026-12-18 12:00-03', 'America/Santiago'),
  'El celular de Bruno sigue en la versión 9.0.1 · atrasado ' || public.agent_today_ago_internal('2026-12-16T15:00:00Z', '2026-12-18 12:00-03', 'America/Santiago') || ' · ya está la 9.0.2', 'y se dice que es el celular');
update public.app_installations set version = 'macos-v9.0.1-901' where installation_id = '5e3b0000-0000-4000-8000-0000000000a2';
select is((select count(*)::integer from pg_temp.atrasados('2026-12-18 12:00-03')), 2, 'los dos equipos pueden ir atrasados a la vez');
delete from public.app_installations where installation_id = '5e3b0000-0000-4000-8000-0000000000a3';

-- En «Hoy», y cómo se dice. Lo mira alguien de ese taller: la lista trae también
-- lo que el manual pregunta, y eso no se le lee a un vecino.
select pg_temp.como('5e3b0000-0000-4000-8000-000000000091');
select ok(public.agent_today_list_internal('5e3b0000-0000-4000-8000-000000000001', '5e3b0000-0000-4000-8000-000000000091', '2026-12-18 12:00-03')::text not like '%source_down%', '«Hoy» la lee sin caerse');
select is(public.agent_today_line_internal('app_behind', '{"app": {"person": "Bruno", "version": "9.0.1", "latest": "9.0.3", "since": "2026-12-15T15:00:00Z"}}', '2026-12-18 12:00-03', 'America/Santiago'),
  'El programa de Bruno sigue en la versión 9.0.1 · atrasado ' || public.agent_today_ago_internal('2026-12-15T15:00:00Z', '2026-12-18 12:00-03', 'America/Santiago') || ' · ya está la 9.0.3', 'el asistente la lee en una línea');

select * from finish();
rollback;
