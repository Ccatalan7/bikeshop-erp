-- El cambio de turno se enciende en Configuración, y la app de prueba lo ve antes (20261231226000). Inventado, con rollback.
begin;
select plan(24);
insert into public.tenants (id, shop_name) values ('ac220000-0000-4000-8000-000000000001', 'Taller inventado');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('ac220000-0000-4000-8000-00000000000' || n)::uuid, 'authenticated', 'authenticated', 'turno-prueba-' || n || '@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(2, 3) n;
delete from public.user_profiles where user_id::text like 'ac220000-%';
insert into public.user_profiles (user_id, tenant_id, role) values
  ('ac220000-0000-4000-8000-000000000002', 'ac220000-0000-4000-8000-000000000001', 'admin'),
  ('ac220000-0000-4000-8000-000000000003', 'ac220000-0000-4000-8000-000000000001', 'mechanic');
create function pg_temp.pide(p_user text, p_headers text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', 'ac220000-0000-4000-8000-00000000000' || p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', 'ac220000-0000-4000-8000-00000000000' || p_user, true), set_config('request.headers', p_headers, true) $$;
create function pg_temp.k() returns uuid language sql immutable as $$ select 'ac220000-0000-4000-8000-000000000009'::uuid $$;
create function pg_temp.avisos() returns bigint language sql as $$
  select count(*) from public.erp_notifications where tenant_id = 'ac220000-0000-4000-8000-000000000001' $$;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.pide('2', '');
set local role authenticated;
select is(public.shop_computer_v1(pg_temp.k()), '{"mode": "off"}'::jsonb, 'sin encabezado, apagado');
select throws_ok($$ select public.shop_computer_add_v1(pg_temp.k(), 'De prueba', repeat('a', 64)) $$, '42501', 'shop_computer_forbidden', 'ni se marca un equipo');
reset role;
select pg_temp.pide('3', '{"x-vinabike-trying": "on"}');
set local role authenticated;
select is(public.shop_computer_v1(pg_temp.k()), '{"mode": "off"}'::jsonb, 'quien no administra no lo ve');
reset role;
select pg_temp.pide('2', '{"x-vinabike-trying": "on"}');
set local role authenticated;
select is(public.shop_computer_v1(pg_temp.k()), '{"mode": "on", "shop": false}'::jsonb, 'la app de prueba de quien administra, sí');
select is(public.shop_computer_add_v1(pg_temp.k(), 'De prueba', encode(sha256('uno'), 'hex')) ->> 'name', 'De prueba', 'y marca su equipo');
select is(public.shop_computer_v1(pg_temp.k(), 'uno') -> 'known', 'true'::jsonb, 'que después se conoce por su secreto');
select is(public.shop_computers_v1() ->> 'mode', 'on', 'y se ve en Configuración');
select is(public.shop_computers_v1() -> 'started', 'false'::jsonb, 'que dice que en el taller sigue apagado');
reset role;
select pg_temp.pide('2', '');
set local role authenticated;
select is(public.shop_computer_v1(pg_temp.k(), 'uno'), '{"mode": "off"}'::jsonb, 'el mismo equipo sin el encabezado sigue como siempre');
reset role;

select pg_temp.pide('2', '{"x-vinabike-trying": "on"}');
select public.shop_account_notice_internal('ac220000-0000-4000-8000-000000000001', 'ac220000-0000-4000-8000-000000000002', 'shop_computer_kept', 'Abierto', 'Sin confirmar');
select is(pg_temp.avisos(), 0::bigint, 'probando no le llega un aviso a nadie');

-- La cuenta que lo prueba primero: todo funciona para ella, y sólo para ella.
select ok(not public.shift_session_for_internal('ac220000-0000-4000-8000-000000000001', 'ac220000-0000-4000-8000-000000000002'), 'con la app de prueba, su teléfono no suena');
insert into public.company_settings (tenant_id, key, value) values ('ac220000-0000-4000-8000-000000000001', 'new_things_for', 'AC220000-0000-4000-8000-000000000003');
select ok(public.shift_session_for_internal('ac220000-0000-4000-8000-000000000001', 'ac220000-0000-4000-8000-000000000003'), 'a quien lo prueba primero, sí');
select ok(not public.shift_session_for_internal('ac220000-0000-4000-8000-000000000001', 'ac220000-0000-4000-8000-000000000002'), 'y a las demás, no');
select pg_temp.pide('3', '');
set local role authenticated;
select is(public.shop_computer_v1(pg_temp.k()) ->> 'mode', 'on', 'lo ve sin la app de prueba');
reset role;
delete from public.company_settings where tenant_id = 'ac220000-0000-4000-8000-000000000001' and key = 'new_things_for';

-- ---------------------------------------------------------------- Encenderlo y apagarlo desde Configuración
select pg_temp.pide('3', '');
set local role authenticated;
select is(public.shop_computers_v1(), '{"mode": "off", "manages": false}'::jsonb, 'apagado, quien no maneja al equipo no tiene qué ver');
select throws_ok($$ select public.shift_session_set_mode_v1('on') $$, '42501', 'shop_computer_forbidden', 'ni lo enciende');
reset role;
select pg_temp.pide('2', '');
set local role authenticated;
select is(public.shop_computers_v1(), '{"mode": "off", "manages": true}'::jsonb, 'quien maneja al equipo ve el interruptor');
select throws_ok($$ select public.shift_session_set_mode_v1('quizás') $$, '22023', 'shift_session_invalid_mode', 'encendido o apagado, nada más');
select is(public.shift_session_set_mode_v1('on'), 'on', 'y lo enciende');
select is(public.shop_computers_v1() -> 'started', 'true'::jsonb, 'queda dicho');
reset role;
select pg_temp.pide('3', '');
set local role authenticated;
select is(public.shop_computer_v1(pg_temp.k()) ->> 'mode', 'on', 'prendido, para todos');
reset role;
select public.shop_account_notice_internal('ac220000-0000-4000-8000-000000000001', 'ac220000-0000-4000-8000-000000000002', 'shop_computer_kept', 'Abierto', 'Sin confirmar');
select is(pg_temp.avisos(), 1::bigint, 'y entonces sí avisa');

-- Al apagarlo, quien estaba a un toque termina; la sesión de la pantalla sigue siendo la de siempre.
update public.shop_computers set user_id = 'ac220000-0000-4000-8000-000000000002', user_since = now(), user_how = 'password' where computer_key = pg_temp.k();
insert into auth.sessions (id, user_id, created_at, updated_at, aal)
select ('ac220000-0000-4000-8000-00000000003' || n)::uuid, ('ac220000-0000-4000-8000-00000000000' || n)::uuid, now(), now(), 'aal1' from generate_series(2, 3) n;
insert into public.shop_computer_people (tenant_id, computer_id, user_id, session_id, until)
select c.tenant_id, c.id, ('ac220000-0000-4000-8000-00000000000' || n)::uuid, ('ac220000-0000-4000-8000-00000000003' || n)::uuid, now() + interval '5 hours'
  from public.shop_computers c, generate_series(2, 3) n where c.computer_key = pg_temp.k();
select pg_temp.pide('2', '');
set local role authenticated;
select is(public.shift_session_set_mode_v1('off'), 'off', 'se apaga ahí mismo');
reset role;
select results_eq($$ select user_id from auth.sessions where id::text like 'ac220000-0000-4000-8000-00000000003%' $$,
                  $$ values ('ac220000-0000-4000-8000-000000000002'::uuid) $$, 'y sólo queda la sesión que estaba en la pantalla');
select * from finish();
rollback;
