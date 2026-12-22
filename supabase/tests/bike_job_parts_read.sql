-- 20261222060000: los nombres de cada trabajo, por bici, para encontrarla.
-- Datos sintéticos, con rollback.
begin;
select plan(6);

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('b1d00000-0000-4000-8000-000000000001', 'Taller Uno', 'uno@example.invalid', 'America/Santiago'),
  ('b1d00000-0000-4000-8000-000000000002', 'Taller Dos', 'dos@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b1d00000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'uno@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id = 'b1d00000-0000-4000-8000-000000000011';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b1d00000-0000-4000-8000-000000000011', 'b1d00000-0000-4000-8000-000000000001', 'admin', '{}', true);

insert into public.customers (id, tenant_id, name, is_active) values
  ('b1d00000-0000-4000-8000-000000000101', 'b1d00000-0000-4000-8000-000000000001', 'Cliente Uno', true),
  ('b1d00000-0000-4000-8000-000000000102', 'b1d00000-0000-4000-8000-000000000002', 'Cliente Dos', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('b1d00000-0000-4000-8000-000000000301', 'b1d00000-0000-4000-8000-000000000001', 'b1d00000-0000-4000-8000-000000000101', 'Oxford', 'Uno'),
  ('b1d00000-0000-4000-8000-000000000302', 'b1d00000-0000-4000-8000-000000000001', 'b1d00000-0000-4000-8000-000000000101', 'Trek', 'Dos'),
  ('b1d00000-0000-4000-8000-000000000303', 'b1d00000-0000-4000-8000-000000000001', 'b1d00000-0000-4000-8000-000000000101', 'Scott', 'Tres'),
  ('b1d00000-0000-4000-8000-000000000309', 'b1d00000-0000-4000-8000-000000000002', 'b1d00000-0000-4000-8000-000000000102', 'Ajena', 'Ajena');

insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, status, status_id, priority,
  client_request, total_cost, created_by)
select v.id::uuid, v.tenant::uuid, v.number, v.customer::uuid, v.bike::uuid, 'PENDIENTE',
       (select s.id from public.job_statuses s where s.tenant_id = v.tenant::uuid and s.code = 'PENDIENTE'),
       'NORMAL', 'Revisión', 0, 'b1d00000-0000-4000-8000-000000000011'
  from (values
    -- Una bici, con su fila.
    ('b1d00000-0000-4000-8000-000000000201', 'b1d00000-0000-4000-8000-000000000001', 'PG-BP-1', 'b1d00000-0000-4000-8000-000000000101', 'b1d00000-0000-4000-8000-000000000301'),
    -- Dos bicis en el mismo trabajo.
    ('b1d00000-0000-4000-8000-000000000202', 'b1d00000-0000-4000-8000-000000000001', 'PG-BP-2', 'b1d00000-0000-4000-8000-000000000101', 'b1d00000-0000-4000-8000-000000000301'),
    ('b1d00000-0000-4000-8000-000000000209', 'b1d00000-0000-4000-8000-000000000002', 'PG-BP-9', 'b1d00000-0000-4000-8000-000000000102', 'b1d00000-0000-4000-8000-000000000309')
  ) as v(id, tenant, number, customer, bike);
delete from public.mechanic_job_bikes where job_id in (
  'b1d00000-0000-4000-8000-000000000201', 'b1d00000-0000-4000-8000-000000000202',
  'b1d00000-0000-4000-8000-000000000209');
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id) values
  ('b1d00000-0000-4000-8000-000000000401', 'b1d00000-0000-4000-8000-000000000001', 'b1d00000-0000-4000-8000-000000000201', 'b1d00000-0000-4000-8000-000000000301'),
  ('b1d00000-0000-4000-8000-000000000402', 'b1d00000-0000-4000-8000-000000000001', 'b1d00000-0000-4000-8000-000000000202', 'b1d00000-0000-4000-8000-000000000301'),
  ('b1d00000-0000-4000-8000-000000000403', 'b1d00000-0000-4000-8000-000000000001', 'b1d00000-0000-4000-8000-000000000202', 'b1d00000-0000-4000-8000-000000000302'),
  ('b1d00000-0000-4000-8000-000000000409', 'b1d00000-0000-4000-8000-000000000002', 'b1d00000-0000-4000-8000-000000000209', 'b1d00000-0000-4000-8000-000000000309');
insert into public.mechanic_job_items (tenant_id, job_id, job_bike_id, product_name, item_type,
  quantity, unit_price, total_price, location_key)
select v.tenant::uuid, v.job::uuid, v.bike::uuid, v.name, 'product', 1, 1000, 1000, 'none'
  from (values
    ('b1d00000-0000-4000-8000-000000000001', 'b1d00000-0000-4000-8000-000000000201', 'b1d00000-0000-4000-8000-000000000401', 'Piñón 7 velocidades'),
    ('b1d00000-0000-4000-8000-000000000001', 'b1d00000-0000-4000-8000-000000000201', 'b1d00000-0000-4000-8000-000000000401', ' Piñón 7 velocidades '),
    ('b1d00000-0000-4000-8000-000000000001', 'b1d00000-0000-4000-8000-000000000201', null, 'Lavado'),
    ('b1d00000-0000-4000-8000-000000000001', 'b1d00000-0000-4000-8000-000000000202', 'b1d00000-0000-4000-8000-000000000403', 'Rotor 160'),
    ('b1d00000-0000-4000-8000-000000000001', 'b1d00000-0000-4000-8000-000000000202', null, 'Despacho'),
    ('b1d00000-0000-4000-8000-000000000002', 'b1d00000-0000-4000-8000-000000000209', 'b1d00000-0000-4000-8000-000000000409', 'Ajeno')
  ) as v(tenant, job, bike, name);

select throws_ok('select public.bike_job_parts_v1()', '42501', null, 'sin sesión no responde');

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b1d00000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b1d00000-0000-4000-8000-000000000011', true);
set local role authenticated;
create temporary table leido on commit drop as select public.bike_job_parts_v1() as j;

select is((select j -> 'b1d00000-0000-4000-8000-000000000301' -> 'b1d00000-0000-4000-8000-000000000201' from leido),
  '["Lavado", "Piñón 7 velocidades"]'::jsonb, 'los suyos, sin repetir, y la línea de General de su única bici');
select is((select j -> 'b1d00000-0000-4000-8000-000000000302' -> 'b1d00000-0000-4000-8000-000000000202' from leido),
  '["Rotor 160"]'::jsonb, 'en un trabajo de dos bicis, lo de cada una');
select ok((select not (j -> 'b1d00000-0000-4000-8000-000000000301' ? 'b1d00000-0000-4000-8000-000000000202') from leido),
  'con dos bicis, una línea de General no se le anota a ninguna');
select ok((select not (j ? 'b1d00000-0000-4000-8000-000000000303') from leido), 'una bici sin trabajos no viene');
select ok((select j::text not like '%Ajeno%' from leido), 'nada de otro taller');

reset role;
select * from finish();
rollback;
