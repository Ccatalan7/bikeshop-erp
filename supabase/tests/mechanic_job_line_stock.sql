-- B3.4 del plan del ciclo del trabajo: el stock de cada repuesto del
-- trabajo y lo que apartan los otros trabajos que siguen adelante
-- (20261207150000 y 20261207151000). Sólo lee; nunca frena. Datos
-- sintéticos, con rollback.
begin;
select plan(15);

select is((select prosecdef from pg_proc where oid = 'public.mechanic_job_line_stock_v1(uuid)'::regprocedure),
          false, 'lee como quien llama');
select ok(not has_function_privilege('anon', 'public.mechanic_job_line_stock_v1(uuid)', 'EXECUTE'),
          'sin sesión no se lee');

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('b3400000-0000-4000-8000-000000000001', 'Stock del taller', 'stock@example.invalid', 'America/Santiago'),
  ('b3400000-0000-4000-8000-000000000002', 'Otro taller', 'otro-b34@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b3400000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'stock@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('b3400000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'otro-b34@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles
 where user_id in ('b3400000-0000-4000-8000-000000000011', 'b3400000-0000-4000-8000-000000000012');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b3400000-0000-4000-8000-000000000011', 'b3400000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('b3400000-0000-4000-8000-000000000012', 'b3400000-0000-4000-8000-000000000002', 'admin', '{}', true);

insert into public.customers (id, tenant_id, name, is_active) values
  ('b3400000-0000-4000-8000-000000000101', 'b3400000-0000-4000-8000-000000000001', 'Cliente Stock', true);
insert into public.products (
  id, tenant_id, name, sku, inventory_qty, stock_quantity, min_stock_level,
  track_stock, is_service, purchase_treatment, is_active
) values
  ('b3400000-0000-4000-8000-000000000401', 'b3400000-0000-4000-8000-000000000001',
   'Cadena KMC 8v', 'B34-CAD', 6, 6, 1, true, false, 'inventory', true),
  ('b3400000-0000-4000-8000-000000000402', 'b3400000-0000-4000-8000-000000000001',
   'Pastillas freno disco', 'B34-PAS', 1, 1, 1, true, false, 'inventory', true),
  ('b3400000-0000-4000-8000-000000000403', 'b3400000-0000-4000-8000-000000000001',
   'Eje trasero', 'B34-EJE', 0, 0, 1, true, false, 'inventory', true);

-- 201: el trabajo que se mira, un presupuesto pendiente en recepción.
-- 202: un presupuesto en el taller sin el sí anotado: aparta.
-- 203: entregado: su pedido ya no cuenta.
-- 204: un presupuesto rechazado que sigue en «Presupuesto»: no aparta
--      (el caso real que encontró la lectura de producción).
-- 205: un presupuesto pendiente en recepción: todavía no pide nada.
-- 206: un presupuesto en recepción con el sí anotado: aparta.
-- 207: un servicio en recepción: aparta.
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by
) values
  ('b3400000-0000-4000-8000-000000000201', 'b3400000-0000-4000-8000-000000000001', 'PG-B34-1',
   'b3400000-0000-4000-8000-000000000101', 'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', (select id from public.job_statuses where tenant_id = 'b3400000-0000-4000-8000-000000000001' and code = 'PENDIENTE'),
   'NORMAL', 'Mantención', 0, 'b3400000-0000-4000-8000-000000000011'),
  ('b3400000-0000-4000-8000-000000000202', 'b3400000-0000-4000-8000-000000000001', 'PG-B34-2',
   'b3400000-0000-4000-8000-000000000101', 'quotation', 'pending', now() + interval '7 days',
   'EN_CURSO', (select id from public.job_statuses where tenant_id = 'b3400000-0000-4000-8000-000000000001' and code = 'EN_CURSO'),
   'NORMAL', 'Frenos', 0, 'b3400000-0000-4000-8000-000000000011'),
  ('b3400000-0000-4000-8000-000000000203', 'b3400000-0000-4000-8000-000000000001', 'PG-B34-3',
   'b3400000-0000-4000-8000-000000000101', 'service', null, null,
   'ENTREGADO', (select id from public.job_statuses where tenant_id = 'b3400000-0000-4000-8000-000000000001' and code = 'ENTREGADO'),
   'NORMAL', 'Viejo', 0, 'b3400000-0000-4000-8000-000000000011'),
  ('b3400000-0000-4000-8000-000000000204', 'b3400000-0000-4000-8000-000000000001', 'PG-B34-4',
   'b3400000-0000-4000-8000-000000000101', 'quotation', 'pending', now() + interval '7 days',
   'PRESUPUESTO', (select id from public.job_statuses where tenant_id = 'b3400000-0000-4000-8000-000000000001' and code = 'PRESUPUESTO'),
   'NORMAL', 'No aceptó', 0, 'b3400000-0000-4000-8000-000000000011'),
  ('b3400000-0000-4000-8000-000000000205', 'b3400000-0000-4000-8000-000000000001', 'PG-B34-5',
   'b3400000-0000-4000-8000-000000000101', 'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', (select id from public.job_statuses where tenant_id = 'b3400000-0000-4000-8000-000000000001' and code = 'PENDIENTE'),
   'NORMAL', 'Por cotizar', 0, 'b3400000-0000-4000-8000-000000000011'),
  ('b3400000-0000-4000-8000-000000000206', 'b3400000-0000-4000-8000-000000000001', 'PG-B34-6',
   'b3400000-0000-4000-8000-000000000101', 'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', (select id from public.job_statuses where tenant_id = 'b3400000-0000-4000-8000-000000000001' and code = 'PENDIENTE'),
   'NORMAL', 'Con el sí', 0, 'b3400000-0000-4000-8000-000000000011'),
  ('b3400000-0000-4000-8000-000000000207', 'b3400000-0000-4000-8000-000000000001', 'PG-B34-7',
   'b3400000-0000-4000-8000-000000000101', 'service', null, null,
   'PENDIENTE', (select id from public.job_statuses where tenant_id = 'b3400000-0000-4000-8000-000000000001' and code = 'PENDIENTE'),
   'NORMAL', 'Servicio', 0, 'b3400000-0000-4000-8000-000000000011');

insert into public.mechanic_job_approvals (
  tenant_id, job_id, scope, channel, approved_total, snapshot, evidence,
  approved_at, operation_key
) values (
  'b3400000-0000-4000-8000-000000000001', 'b3400000-0000-4000-8000-000000000206',
  'quote', 'in_person', 16000, '{}'::jsonb, '{}'::jsonb,
  now() - interval '1 hour', 'b34:si-en-recepcion'
);

insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, product_name, item_type,
  quantity, unit_price, total_price, location_key)
values
  ('b3400000-0000-4000-8000-000000000501', 'b3400000-0000-4000-8000-000000000001',
   'b3400000-0000-4000-8000-000000000201', 'b3400000-0000-4000-8000-000000000401',
   'Cadena KMC 8v', 'product', 1, 16000, 16000, 'none'),
  ('b3400000-0000-4000-8000-000000000502', 'b3400000-0000-4000-8000-000000000001',
   'b3400000-0000-4000-8000-000000000201', 'b3400000-0000-4000-8000-000000000402',
   'Pastillas freno disco', 'product', 1, 12000, 12000, 'none'),
  ('b3400000-0000-4000-8000-000000000503', 'b3400000-0000-4000-8000-000000000001',
   'b3400000-0000-4000-8000-000000000201', 'b3400000-0000-4000-8000-000000000403',
   'Eje trasero', 'product', 1, 12000, 12000, 'none'),
  ('b3400000-0000-4000-8000-000000000504', 'b3400000-0000-4000-8000-000000000001',
   'b3400000-0000-4000-8000-000000000201', null,
   'Mantención', 'service', 1, 9000, 9000, 'none'),
  ('b3400000-0000-4000-8000-000000000511', 'b3400000-0000-4000-8000-000000000001',
   'b3400000-0000-4000-8000-000000000202', 'b3400000-0000-4000-8000-000000000402',
   'Pastillas freno disco', 'product', 1, 12000, 12000, 'none'),
  ('b3400000-0000-4000-8000-000000000521', 'b3400000-0000-4000-8000-000000000001',
   'b3400000-0000-4000-8000-000000000203', 'b3400000-0000-4000-8000-000000000401',
   'Cadena KMC 8v', 'product', 2, 16000, 32000, 'none'),
  ('b3400000-0000-4000-8000-000000000531', 'b3400000-0000-4000-8000-000000000001',
   'b3400000-0000-4000-8000-000000000204', 'b3400000-0000-4000-8000-000000000402',
   'Pastillas freno disco', 'product', 1, 12000, 12000, 'none'),
  ('b3400000-0000-4000-8000-000000000541', 'b3400000-0000-4000-8000-000000000001',
   'b3400000-0000-4000-8000-000000000205', 'b3400000-0000-4000-8000-000000000401',
   'Cadena KMC 8v', 'product', 2, 16000, 32000, 'none'),
  ('b3400000-0000-4000-8000-000000000551', 'b3400000-0000-4000-8000-000000000001',
   'b3400000-0000-4000-8000-000000000206', 'b3400000-0000-4000-8000-000000000401',
   'Cadena KMC 8v', 'product', 1, 16000, 16000, 'none'),
  ('b3400000-0000-4000-8000-000000000561', 'b3400000-0000-4000-8000-000000000001',
   'b3400000-0000-4000-8000-000000000207', 'b3400000-0000-4000-8000-000000000401',
   'Cadena KMC 8v', 'product', 1, 16000, 16000, 'none');

-- Un presupuesto nuevo parte pendiente; el rechazo se anota después.
update public.mechanic_jobs set quotation_status = 'rejected'
 where id = 'b3400000-0000-4000-8000-000000000204';

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3400000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b3400000-0000-4000-8000-000000000011', true);

create temp table stock as
select * from public.mechanic_job_line_stock_v1('b3400000-0000-4000-8000-000000000201');

select is((select count(*)::int from stock), 3, 'una fila por repuesto del catálogo; el servicio no');
select is((select on_hand::int || ':' || other_jobs_quantity::int || ':' || available::int from stock
            where item_id = 'b3400000-0000-4000-8000-000000000501'),
          '6:2:4', 'la cadena: 6 en stock y dos trabajos que siguen adelante la apartan');
select is((select other_job_numbers from stock where item_id = 'b3400000-0000-4000-8000-000000000501'),
          array['PG-B34-6', 'PG-B34-7'],
          'el del sí anotado y el servicio; no el pendiente en recepción ni el entregado');
select is((select on_hand::int || ':' || other_jobs_quantity::int || ':' || available::int from stock
            where item_id = 'b3400000-0000-4000-8000-000000000502'),
          '1:1:0', 'las pastillas: 1 en stock y la aparta el presupuesto que está en el taller');
select is((select other_job_numbers from stock where item_id = 'b3400000-0000-4000-8000-000000000502'),
          array['PG-B34-2'], 'y dice cuál: el rechazado no aparta');
select is((select on_hand::int || ':' || available::int from stock
            where item_id = 'b3400000-0000-4000-8000-000000000503'),
          '0:0', 'el eje: sin stock');

select is((select bool_and(not job_holds) from stock), true,
          'un presupuesto pendiente en recepción no aparta sus repuestos');
select is((select bool_and(job_holds) from public.mechanic_job_line_stock_v1('b3400000-0000-4000-8000-000000000202')),
          true, 'uno en el taller sí, aunque el sí no esté anotado');
select is((select bool_and(job_holds) from public.mechanic_job_line_stock_v1('b3400000-0000-4000-8000-000000000206')),
          true, 'uno en recepción con el sí anotado, también');
select is((select bool_and(job_holds) from public.mechanic_job_line_stock_v1('b3400000-0000-4000-8000-000000000207')),
          true, 'y un servicio, siempre');
select is((select count(*)::int from public.mechanic_job_line_stock_v1('b3400000-0000-4000-8000-000000000204')
            where job_holds),
          0, 'el rechazado no aparta');

-- Otro taller no lee.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b3400000-0000-4000-8000-000000000012"}', true);
select set_config('request.jwt.claim.sub', 'b3400000-0000-4000-8000-000000000012', true);
select is((select count(*)::int from public.mechanic_job_line_stock_v1('b3400000-0000-4000-8000-000000000201')),
          0, 'otro taller no lee el stock de un trabajo ajeno');

-- Sólo lee: nada quedó apartado como candado.
select is((select count(*)::int from public.workshop_inventory_commitments
            where tenant_id = 'b3400000-0000-4000-8000-000000000001'),
          0, 'no escribe apartados que frenen una venta');

select * from finish();
rollback;
