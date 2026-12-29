begin;
select no_plan();

-- Un gasto dice quién lo anotó (20261230090000), aunque la app no lo mande. Todo inventado.

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('a0700000-0000-4000-8000-000000000001', 'Taller Autor', 'duenio-autor@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('a0700000-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated', 'autor' || n || '@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from unnest(array['11', '12']) n;
delete from public.user_profiles where user_id in ('a0700000-0000-4000-8000-000000000011', 'a0700000-0000-4000-8000-000000000012');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
select ('a0700000-0000-4000-8000-0000000000' || n)::uuid, 'a0700000-0000-4000-8000-000000000001', 'admin', '{}', true from unnest(array['11', '12']) n;

select set_config('request.jwt.claims', '{"sub": "a0700000-0000-4000-8000-000000000011", "role": "authenticated"}', true),
       set_config('request.jwt.claim.sub', 'a0700000-0000-4000-8000-000000000011', true);
set local role authenticated;
insert into public.expenses (tenant_id, expense_number) values ('a0700000-0000-4000-8000-000000000001', 'AUTOR-1');
select is((select created_by from public.expenses where expense_number = 'AUTOR-1'), 'a0700000-0000-4000-8000-000000000011'::uuid, 'queda quien tiene la sesión');
insert into public.expenses (tenant_id, expense_number, created_by) values ('a0700000-0000-4000-8000-000000000001', 'AUTOR-2', 'a0700000-0000-4000-8000-000000000012');
select is((select created_by from public.expenses where expense_number = 'AUTOR-2'), 'a0700000-0000-4000-8000-000000000012'::uuid, 'si ya viene dicho, se respeta');
reset role;

select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
insert into public.expenses (tenant_id, expense_number) values ('a0700000-0000-4000-8000-000000000001', 'AUTOR-3');
select is((select created_by from public.expenses where expense_number = 'AUTOR-3'), null, 'lo que anota el servidor no tiene persona');

select * from finish();
rollback;
