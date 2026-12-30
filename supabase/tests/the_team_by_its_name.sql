-- Los nombres del equipo para cualquiera que trabaje aquí (20261231228000). Inventado, con rollback.
begin;
select plan(7);
insert into public.tenants (id, shop_name) values
  ('ac228000-0000-4000-8000-000000000001', 'Taller inventado'),
  ('ac228000-0000-4000-8000-000000000002', 'Otro taller');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('ac228000-0000-4000-8000-00000000001' || n)::uuid, 'authenticated', 'authenticated', 'nombre-' || n || '@example.invalid', '', now(),
       case when n = 5 then '{"account_type": "customer"}'::jsonb else '{"account_type": "erp_staff"}'::jsonb end,
       case when n = 3 then '{"display_name": "Mesón"}'::jsonb else '{}'::jsonb end, now(), now()
  from generate_series(1, 6) n;
delete from public.user_profiles where user_id::text like 'ac228000-%';
insert into public.employees (id, tenant_id, first_name, last_name, status, hire_date)
values ('ac228000-0000-4000-8000-000000000021', 'ac228000-0000-4000-8000-000000000001', 'Ulpiano', 'Cárcamo', 'active', current_date),
       ('ac228000-0000-4000-8000-000000000022', 'ac228000-0000-4000-8000-000000000001', 'Zenobia', 'Altuve', 'terminated', current_date);
insert into public.user_profiles (user_id, tenant_id, role, employee_id, is_active) values
  ('ac228000-0000-4000-8000-000000000011', 'ac228000-0000-4000-8000-000000000001', 'mechanic', 'ac228000-0000-4000-8000-000000000021', true),
  ('ac228000-0000-4000-8000-000000000012', 'ac228000-0000-4000-8000-000000000001', 'cashier', 'ac228000-0000-4000-8000-000000000022', false),
  ('ac228000-0000-4000-8000-000000000013', 'ac228000-0000-4000-8000-000000000001', 'admin', null, true),
  ('ac228000-0000-4000-8000-000000000014', 'ac228000-0000-4000-8000-000000000001', 'manager', null, true),
  ('ac228000-0000-4000-8000-000000000016', 'ac228000-0000-4000-8000-000000000002', 'admin', null, true);
create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', 'ac228000-0000-4000-8000-00000000001' || p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', 'ac228000-0000-4000-8000-00000000001' || p_user, true) $$;
create function pg_temp.dice(p_user text) returns text language sql as $$
  select public.staff_names_v1() ->> ('ac228000-0000-4000-8000-00000000001' || p_user) $$;
grant execute on all functions in schema pg_temp to authenticated;

select pg_temp.entra('1');
set local role authenticated;
select is(pg_temp.dice('1'), 'Ulpiano Cárcamo', 'un mecánico lee los nombres');
select is(pg_temp.dice('2'), 'Zenobia Altuve', 'también el de quien ya no trabaja aquí');
select is(pg_temp.dice('3'), 'Mesón', 'una cuenta sin ficha va con su nombre');
select is(pg_temp.dice('4'), 'Taller inventado', 'y si no tiene, con el del taller');
select is((select count(*)::integer from jsonb_object_keys(public.staff_names_v1())), 4, 'nadie de otro taller');
select ok(public.staff_names_v1()::text !~ '@', 'ningún correo');
reset role;
select pg_temp.entra('5');
set local role authenticated;
select is(public.staff_names_v1(), '{}'::jsonb, 'a un cliente no le dice nada');
reset role;
select * from finish();
rollback;
