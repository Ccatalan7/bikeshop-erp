-- B5.3 (20261207190000): un solo nombre por estado de factura, y el
-- disparador viejo del trabajo sin código muerto. Datos sintéticos, con
-- rollback.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(14);

select is(public.sales_invoice_status_canonical('Cancelado'), 'cancelled', 'cancelado es cancelled');
select is(public.sales_invoice_status_canonical(' anulada '), 'cancelled', 'anulada también');
select is(public.sales_invoice_status_canonical('enviado'), 'sent', 'enviado es sent');
select is(public.sales_invoice_status_canonical('borrador'), 'draft', 'borrador es draft');
select is(public.sales_invoice_status_canonical('paid'), 'paid', 'un nombre canónico queda igual');
select is(public.sales_invoice_status_canonical('raro'), 'raro', 'uno desconocido no se inventa');

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('b5300000-0000-4000-8000-000000000001', 'Nombres', 'nombres-b53@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b5300000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'admin-b53@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
-- Crear el taller deja una identidad puesta en la sesión: se limpia.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id = 'b5300000-0000-4000-8000-000000000011';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b5300000-0000-4000-8000-000000000011', 'b5300000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values
  ('b5300000-0000-4000-8000-000000000101', 'b5300000-0000-4000-8000-000000000001', 'Cliente Nombres', true);

create temp table st on commit drop as
select code, id from public.job_statuses
 where tenant_id = 'b5300000-0000-4000-8000-000000000001';

-- Quien escriba un nombre viejo, queda el canónico.
insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, status, total, paid_amount, balance)
values
  ('b5300000-0000-4000-8000-000000000301', 'b5300000-0000-4000-8000-000000000001', 'FV-B53-1',
   'b5300000-0000-4000-8000-000000000101', 'cancelado', 0, 0, 0),
  ('b5300000-0000-4000-8000-000000000302', 'b5300000-0000-4000-8000-000000000001', 'FV-B53-2',
   'b5300000-0000-4000-8000-000000000101', 'draft', 10000, 0, 10000),
  ('b5300000-0000-4000-8000-000000000303', 'b5300000-0000-4000-8000-000000000001', 'FV-B53-3',
   'b5300000-0000-4000-8000-000000000101', 'draft', 10000, 0, 10000),
  ('b5300000-0000-4000-8000-000000000304', 'b5300000-0000-4000-8000-000000000001', 'FV-B53-4',
   'b5300000-0000-4000-8000-000000000101', 'confirmed', 10000, 0, 10000);
select is((select status from public.sales_invoices where id = 'b5300000-0000-4000-8000-000000000301'),
  'cancelled', 'insertar «cancelado» guarda cancelled');
update public.sales_invoices set status = 'Borrador' where id = 'b5300000-0000-4000-8000-000000000301';
select is((select status from public.sales_invoices where id = 'b5300000-0000-4000-8000-000000000301'),
  'draft', 'y cambiarlo a «Borrador» guarda draft');

insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, client_request, job_type,
  status, status_id, invoice_id, created_by)
values
  ('b5300000-0000-4000-8000-000000000202', 'b5300000-0000-4000-8000-000000000001', 'PG-B53-2',
   'b5300000-0000-4000-8000-000000000101', 'Entregar borrador', 'service', 'PENDIENTE',
   (select id from st where code = 'PENDIENTE'), 'b5300000-0000-4000-8000-000000000302', 'b5300000-0000-4000-8000-000000000011'),
  ('b5300000-0000-4000-8000-000000000203', 'b5300000-0000-4000-8000-000000000001', 'PG-B53-3',
   'b5300000-0000-4000-8000-000000000101', 'Cancelar borrador', 'service', 'PENDIENTE',
   (select id from st where code = 'PENDIENTE'), 'b5300000-0000-4000-8000-000000000303', 'b5300000-0000-4000-8000-000000000011'),
  ('b5300000-0000-4000-8000-000000000204', 'b5300000-0000-4000-8000-000000000001', 'PG-B53-4',
   'b5300000-0000-4000-8000-000000000101', 'Cancelar confirmada', 'service', 'PENDIENTE',
   (select id from st where code = 'PENDIENTE'), 'b5300000-0000-4000-8000-000000000304', 'b5300000-0000-4000-8000-000000000011');

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b5300000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b5300000-0000-4000-8000-000000000011', true);

select public.transition_mechanic_job_status('b5300000-0000-4000-8000-000000000202',
  (select id from st where code = 'ENTREGADO'), 'b53:2');
select public.transition_mechanic_job_status('b5300000-0000-4000-8000-000000000203',
  (select id from st where code = 'CANCELADO'), 'b53:3');
select public.transition_mechanic_job_status('b5300000-0000-4000-8000-000000000204',
  (select id from st where code = 'CANCELADO'), 'b53:4');

select is((select status from public.sales_invoices where id = 'b5300000-0000-4000-8000-000000000302'),
  'sent', 'entregar «envía» el borrador, con el nombre canónico');
select is((select status from public.sales_invoices where id = 'b5300000-0000-4000-8000-000000000303'),
  'cancelled', 'cancelar anula el borrador, con el nombre canónico');
select is((select status from public.sales_invoices where id = 'b5300000-0000-4000-8000-000000000304'),
  'confirmed', 'una factura contabilizada no se anula sin su reverso');

select ok(exists (select 1 from public.mechanic_job_timeline timeline
                   where timeline.job_id = 'b5300000-0000-4000-8000-000000000204'
                     and timeline.event_type = 'status_changed'),
  'el historial sigue anotando el cambio de estado');

select is((select count(*)::int from public.sales_invoices
            where tenant_id = 'b5300000-0000-4000-8000-000000000001'
              and status is distinct from public.sales_invoice_status_canonical(status)),
  0, 'ninguna factura queda con un nombre viejo');

select ok(position('v_should_' in pg_get_functiondef('public.handle_mechanic_job_change()'::regprocedure)) = 0,
  'el disparador viejo ya no calcula marcas que nadie usa');

select * from finish();
rollback;
