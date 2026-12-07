-- B3.2 del plan del ciclo del trabajo: el sí a un cambio, registrado desde
-- el ERP. Datos sintéticos, con rollback.
begin;
select plan(11);

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('b3200000-0000-4000-8000-000000000001', 'Cambios aprobados', 'cambios@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b3200000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'cambios@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id = 'b3200000-0000-4000-8000-000000000011';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b3200000-0000-4000-8000-000000000011', 'b3200000-0000-4000-8000-000000000001', 'admin', '{}', true);

insert into public.customers (id, tenant_id, name, is_active) values
  ('b3200000-0000-4000-8000-000000000101', 'b3200000-0000-4000-8000-000000000001', 'Camila Prueba', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('b3200000-0000-4000-8000-000000000301', 'b3200000-0000-4000-8000-000000000001',
   'b3200000-0000-4000-8000-000000000101', 'Oxford', 'Merak');
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by
) values (
  'b3200000-0000-4000-8000-000000000201', 'b3200000-0000-4000-8000-000000000001', 'PG-B32-1',
  'b3200000-0000-4000-8000-000000000101', 'b3200000-0000-4000-8000-000000000301',
  'quotation', 'pending', now() + interval '7 days',
  'PENDIENTE', (select id from public.job_statuses where tenant_id = 'b3200000-0000-4000-8000-000000000001' and code = 'PENDIENTE'),
  'NORMAL', 'Mantención', 0, 'b3200000-0000-4000-8000-000000000011'
);
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values ('b3200000-0000-4000-8000-000000000501', 'b3200000-0000-4000-8000-000000000001',
  'b3200000-0000-4000-8000-000000000201', 'Cadena KMC 8v', 'product', 1, 16000, 16000, 'none');

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3200000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b3200000-0000-4000-8000-000000000011', true);

-- El primer sí es el presupuesto.
select public.register_mechanic_job_approval_v1(
  'b3200000-0000-4000-8000-000000000201', 'in_person', null, 'b32-presupuesto');
select is((select scope from public.mechanic_job_approvals where operation_key = 'b32-presupuesto'),
          'quote', 'sin un sí vigente, se anota el presupuesto');
select is((select quotation_status from public.mechanic_jobs where id = 'b3200000-0000-4000-8000-000000000201'),
          'approved', 'y abre la puerta de facturar');

-- Al sacar la rueda, el eje: el cliente lo aprueba por teléfono.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.mechanic_job_items (id, tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values ('b3200000-0000-4000-8000-000000000502', 'b3200000-0000-4000-8000-000000000001',
  'b3200000-0000-4000-8000-000000000201', 'Eje trasero', 'product', 1, 12000, 12000, 'none');
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3200000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b3200000-0000-4000-8000-000000000011', true);

select is((select state from public.mechanic_job_line_approvals_v1('b3200000-0000-4000-8000-000000000201')
            where item_id = 'b3200000-0000-4000-8000-000000000502'),
          'pending', 'el eje espera el sí');

create temp table cambio as
select public.register_mechanic_job_approval_v1(
  'b3200000-0000-4000-8000-000000000201', 'phone', 'Lo aprobó al llamarla', 'b32-cambio') as r;
select is((select scope || ':' || approved_total::bigint from public.mechanic_job_approvals where operation_key = 'b32-cambio'),
          'change:28000', 'con un sí vigente, el nuevo es un cambio por el total de hoy');
select is((select jsonb_array_length(snapshot->'items') from public.mechanic_job_approvals where operation_key = 'b32-cambio'),
          2, 'su foto cubre las líneas de hoy');
select is((select string_agg(state, ',' order by product_name)
             from public.mechanic_job_line_approvals_v1('b3200000-0000-4000-8000-000000000201')),
          'approved,approved', 'y las dos líneas quedan aprobadas');
select ok(exists (select 1 from public.mechanic_job_timeline
                  where job_id = 'b3200000-0000-4000-8000-000000000201'
                    and event_type = 'approved'
                    and description = 'Cambio aprobado · Por teléfono · $28.000 · Lo aprobó al llamarla'),
          'el historial dice que fue un cambio, por dónde y cuánto');
select is((select count(*)::int from public.mechanic_job_approvals
            where job_id = 'b3200000-0000-4000-8000-000000000201' and undone_at is null),
          2, 'los dos sí quedan, el del presupuesto y el del cambio');
select is((public.register_mechanic_job_approval_v1(
            'b3200000-0000-4000-8000-000000000201', 'phone', null, 'b32-cambio'))->>'duplicate',
          'true', 'la misma operación no se anota dos veces');

-- Se deshace el cambio: manda otra vez el presupuesto y el eje espera.
select public.undo_mechanic_job_approval_v1(
  (select id from public.mechanic_job_approvals where operation_key = 'b32-cambio'), 'Era otro trabajo');
select is((select state from public.mechanic_job_line_approvals_v1('b3200000-0000-4000-8000-000000000201')
            where item_id = 'b3200000-0000-4000-8000-000000000502'),
          'pending', 'deshecho el cambio, el eje vuelve a esperar el sí');
select is((select quotation_status from public.mechanic_jobs where id = 'b3200000-0000-4000-8000-000000000201'),
          'approved', 'y el presupuesto sigue aprobado: su sí sigue vigente');

select * from finish();
rollback;
