-- B6.4 (20261207220000): lo recomendado que el cliente no aceptó queda en la
-- memoria de la bici, en el sistema de la línea, y se va si la línea vuelve.
-- Datos sintéticos, con rollback.
begin;
select plan(9);

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('b6c00000-0000-4000-8000-000000000001', 'No aceptó', 'no-acepto@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b6c00000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'no-acepto@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id = 'b6c00000-0000-4000-8000-000000000011';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b6c00000-0000-4000-8000-000000000011', 'b6c00000-0000-4000-8000-000000000001', 'admin', '{}', true);

insert into public.customers (id, tenant_id, name, is_active) values
  ('b6c00000-0000-4000-8000-000000000101', 'b6c00000-0000-4000-8000-000000000001', 'Cliente No Aceptó', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('b6c00000-0000-4000-8000-000000000301', 'b6c00000-0000-4000-8000-000000000001',
   'b6c00000-0000-4000-8000-000000000101', 'Oxford', 'Merak');

insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by
) values
  ('b6c00000-0000-4000-8000-000000000201', 'b6c00000-0000-4000-8000-000000000001', 'PG-B6C-1',
   'b6c00000-0000-4000-8000-000000000101', 'b6c00000-0000-4000-8000-000000000301',
   'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', (select id from public.job_statuses where tenant_id = 'b6c00000-0000-4000-8000-000000000001' and code = 'PENDIENTE'),
   'NORMAL', 'Ruedas', 0, 'b6c00000-0000-4000-8000-000000000011'),
  ('b6c00000-0000-4000-8000-000000000202', 'b6c00000-0000-4000-8000-000000000001', 'PG-B6C-2',
   'b6c00000-0000-4000-8000-000000000101', null,
   'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', (select id from public.job_statuses where tenant_id = 'b6c00000-0000-4000-8000-000000000001' and code = 'PENDIENTE'),
   'NORMAL', 'Sin bici', 0, 'b6c00000-0000-4000-8000-000000000011');

insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key, system_key)
values
  ('b6c00000-0000-4000-8000-000000000501', 'b6c00000-0000-4000-8000-000000000001',
   'b6c00000-0000-4000-8000-000000000201', 'Eje trasero', 'product', 1, 12000, 12000, 'rear', 'rear_wheel'),
  ('b6c00000-0000-4000-8000-000000000502', 'b6c00000-0000-4000-8000-000000000001',
   'b6c00000-0000-4000-8000-000000000201', 'Lavado', 'service', 1, 8000, 8000, 'none', null),
  ('b6c00000-0000-4000-8000-000000000503', 'b6c00000-0000-4000-8000-000000000001',
   'b6c00000-0000-4000-8000-000000000202', 'Luz delantera', 'product', 1, 9000, 9000, 'none', null);

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b6c00000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b6c00000-0000-4000-8000-000000000011', true);

-- No acepta el eje.
select public.decline_mechanic_job_line_v1('b6c00000-0000-4000-8000-000000000501', null, null, 'b6c:eje');

create temporary view memoria as
select system_key, location_key, observation_kind, observation_key, summary, severity, source,
       payload ->> 'declined_item_id' as declined_item_id, job_id
  from public.bike_observations
 where tenant_id = 'b6c00000-0000-4000-8000-000000000001'
   and bike_id = 'b6c00000-0000-4000-8000-000000000301';

select is((select count(*)::int from memoria where source = 'job_declined_item'), 1,
  'lo no aceptado queda en la memoria de la bici');
select is((select system_key || ':' || location_key from memoria where source = 'job_declined_item'),
  'rear_wheel:rear', 'en el sistema y la posición de la línea');
select is((select summary from memoria where source = 'job_declined_item'),
  'No aceptó: Eje trasero · PG-B6C-1', 'dice qué y en qué trabajo');
select is((select observation_kind || ':' || severity from memoria where source = 'job_declined_item'),
  'condition_assessment:warning', 'como un aviso, que la ficha muestra en sus diagnósticos');
select is((select declined_item_id from memoria where source = 'job_declined_item'),
  (select id::text from public.mechanic_job_declined_items where operation_key = 'b6c:eje'),
  'apunta a su «no aceptó»');

-- Sin sistema anotado, va a General.
select public.decline_mechanic_job_line_v1('b6c00000-0000-4000-8000-000000000502', null, null, 'b6c:lavado');
select is((select system_key from memoria where summary = 'No aceptó: Lavado · PG-B6C-1'), 'general',
  'una línea sin sistema queda en General');

-- Un trabajo sin bici: el «no aceptó» pasa igual y no escribe memoria.
select is((public.decline_mechanic_job_line_v1('b6c00000-0000-4000-8000-000000000503', null, null, 'b6c:luz'))
            ->> 'duplicate', 'false', 'sin bici, el «no aceptó» pasa igual');

-- Marcado por error: vuelve, y la observación se va con él.
select public.restore_mechanic_job_declined_line_v1(
  (select id from public.mechanic_job_declined_items where operation_key = 'b6c:eje'), 'b6c:vuelve');
select is((select count(*)::int from memoria where summary = 'No aceptó: Eje trasero · PG-B6C-1'), 0,
  'si la línea vuelve al trabajo, la observación se va');
select is((select count(*)::int from memoria where source = 'job_declined_item'), 1,
  'la otra sigue');

select * from finish();
rollback;
