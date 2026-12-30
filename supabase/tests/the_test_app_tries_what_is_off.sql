-- La app de prueba y la cuenta que lo prueba primero ven lo apagado; nadie más (20261231209000, 20261231231000). Inventado, con rollback.
begin;
select plan(8);
insert into public.tenants (id, shop_name) values ('ac1f0000-0000-4000-8000-000000000001', 'Taller inventado');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('ac1f0000-0000-4000-8000-00000000000' || n)::uuid, 'authenticated', 'authenticated', 'prueba-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now() from generate_series(2, 3) n;
insert into public.user_profiles (user_id, tenant_id, role) values
  ('ac1f0000-0000-4000-8000-000000000002', 'ac1f0000-0000-4000-8000-000000000001', 'admin'),
  ('ac1f0000-0000-4000-8000-000000000003', 'ac1f0000-0000-4000-8000-000000000001', 'mechanic');
create function pg_temp.pide(p_user text, p_headers text) returns text language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user, true), set_config('request.headers', p_headers, true);
  select public.today_handoff_mode_internal('ac1f0000-0000-4000-8000-000000000001') $$;
select is(pg_temp.pide('ac1f0000-0000-4000-8000-000000000002', ''), 'off', 'sin encabezado, apagado');
select is(pg_temp.pide('ac1f0000-0000-4000-8000-000000000002', '{"x-vinabike-trying":"on"}'), 'on', 'la app de prueba de quien administra lo ve');
select is(pg_temp.pide('ac1f0000-0000-4000-8000-000000000003', '{"x-vinabike-trying":"on"}'), 'off', 'otra cuenta, no');
select is(pg_temp.pide('ac1f0000-0000-4000-8000-000000000002', 'no es json'), 'off', 'algo que no se entiende, no');
insert into public.company_settings (tenant_id, key, value) values ('ac1f0000-0000-4000-8000-000000000001', 'new_things_for', ' AC1F0000-0000-4000-8000-000000000003 ,otra');
select is(pg_temp.pide('ac1f0000-0000-4000-8000-000000000003', ''), 'on', 'la cuenta que lo prueba primero lo ve sin encabezado');
select is(pg_temp.pide('ac1f0000-0000-4000-8000-000000000002', ''), 'off', 'las demás siguen igual');
update public.user_profiles set is_active = false where user_id = 'ac1f0000-0000-4000-8000-000000000003';
select is(pg_temp.pide('ac1f0000-0000-4000-8000-000000000003', ''), 'off', 'una cuenta apagada, no');
insert into public.company_settings (tenant_id, key, value) values ('ac1f0000-0000-4000-8000-000000000001', 'today_handoff_mode', 'on');
select is(pg_temp.pide('ac1f0000-0000-4000-8000-000000000003', ''), 'on', 'prendido, para todos');
select * from finish();
rollback;
