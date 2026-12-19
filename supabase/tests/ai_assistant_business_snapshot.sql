begin;

select no_plan();

-- El resumen del negocio del asistente (20261206234000) y lo que pide
-- atención (20261206234500). El taller cuenta como la tabla «Trabajos
-- activos» del ERP: workshop_active_jobs_internal_v1 es
-- isMechanicJobOperationallyActive en SQL, y cada caso de abajo es una rama de
-- esa regla. Si la regla de la app cambia, cambia aquí en la misma tarea.
--
-- El dueño, 2026-12-06: el asistente decía 17 trabajos «abiertos» y 12
-- «esperando aprobación» con 14 en su tabla.

select has_function('public', 'assistant_get_business_snapshot_v2',
  array['text'], 'business snapshot v2 exists');
select ok((select function.prosecdef
    and function.proconfig @> array[
      'search_path=pg_catalog, public, pg_temp',
      'statement_timeout=4500ms'
    ]::text[]
  from pg_proc function
  join pg_namespace namespace on namespace.oid = function.pronamespace
  where namespace.nspname = 'public'
    and function.proname = 'assistant_get_business_snapshot_v2'),
  'snapshot fixes search_path and a database-side timeout');
select ok(has_function_privilege('authenticated',
    'public.assistant_get_business_snapshot_v2(text)', 'EXECUTE')
    and not has_function_privilege('anon',
      'public.assistant_get_business_snapshot_v2(text)', 'EXECUTE')
    and not has_function_privilege('service_role',
      'public.assistant_get_business_snapshot_v2(text)', 'EXECUTE'),
  'snapshot is caller-JWT only');
select ok(not has_function_privilege('authenticated',
    'public.workshop_active_jobs_internal_v1(uuid)', 'EXECUTE')
    and not has_function_privilege('anon',
      'public.workshop_active_jobs_internal_v1(uuid)', 'EXECUTE')
    and not has_function_privilege('service_role',
      'public.workshop_active_jobs_internal_v1(uuid)', 'EXECUTE'),
  'the tenant-parameterized rule is never callable from outside');

-- Las filas de prueba entran sin disparadores: la regla sólo lee, y así cada
-- trabajo queda exactamente en el estado que su caso describe.
set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
values
  ('a1720000-0000-4000-8000-000000000001', 'Snapshot tenant A',
   'snapshot-a@example.invalid', 'America/Santiago', true),
  ('a1720000-0000-4000-8000-000000000002', 'Snapshot tenant B',
   'snapshot-b@example.invalid', 'America/Santiago', true);

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('a1720000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'snapshot-cashier@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb,
   now(), now()),
  ('a1720000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'snapshot-mechanic-b@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb,
   now(), now()),
  ('a1720000-0000-4000-8000-000000000013', 'authenticated', 'authenticated',
   'snapshot-mechanic-a@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb,
   now(), now());

insert into public.user_profiles (user_id, tenant_id, role, permissions)
values
  ('a1720000-0000-4000-8000-000000000011',
   'a1720000-0000-4000-8000-000000000001', 'cashier', '{}'::jsonb),
  ('a1720000-0000-4000-8000-000000000012',
   'a1720000-0000-4000-8000-000000000002', 'mechanic', '{}'::jsonb),
  ('a1720000-0000-4000-8000-000000000013',
   'a1720000-0000-4000-8000-000000000001', 'mechanic', '{}'::jsonb);

insert into public.customers (id, tenant_id, name, is_active) values
  ('a1720000-0000-4000-8000-000000000101',
   'a1720000-0000-4000-8000-000000000001', 'Nombre que nunca debe salir', true),
  ('a1720000-0000-4000-8000-000000000102',
   'a1720000-0000-4000-8000-000000000001', 'Test cliente', true),
  ('a1720000-0000-4000-8000-000000000103',
   'a1720000-0000-4000-8000-000000000001', 'Testarossa Ruiz', true),
  ('a1720000-0000-4000-8000-000000000104',
   'a1720000-0000-4000-8000-000000000002', 'Cliente del otro taller', true);

insert into public.bikes (id, tenant_id, customer_id, brand, model, serial_number) values
  ('a1720000-0000-4000-8000-000000000501',
   'a1720000-0000-4000-8000-000000000001',
   'a1720000-0000-4000-8000-000000000101', 'Trek', 'Marlin', 'SN-1'),
  ('a1720000-0000-4000-8000-000000000502',
   'a1720000-0000-4000-8000-000000000001',
   'a1720000-0000-4000-8000-000000000101', 'Giant', 'Talon', 'SN-2'),
  ('a1720000-0000-4000-8000-000000000503',
   'a1720000-0000-4000-8000-000000000001',
   'a1720000-0000-4000-8000-000000000101', 'Test', 'Bike', 'SN-3');

insert into public.job_statuses (id, tenant_id, name, code, phase, triggers_delivery)
values
  ('a1720000-0000-4000-8000-000000000601',
   'a1720000-0000-4000-8000-000000000001', 'Entregado', 'ENTREGADO',
   'complete', true),
  ('a1720000-0000-4000-8000-000000000602',
   'a1720000-0000-4000-8000-000000000001', 'En revisión', 'EN_REVISION',
   'in_progress', false);

insert into public.sales_invoices (id, tenant_id, invoice_number, customer_id, status, total, paid_amount)
values
  ('a1720000-0000-4000-8000-000000000701',
   'a1720000-0000-4000-8000-000000000001', 'FV-SNAP-1',
   'a1720000-0000-4000-8000-000000000101', 'paid', 50000, 50000),
  ('a1720000-0000-4000-8000-000000000702',
   'a1720000-0000-4000-8000-000000000001', 'FV-SNAP-2',
   'a1720000-0000-4000-8000-000000000101', 'sent', 30000, 10000),
  ('a1720000-0000-4000-8000-000000000703',
   'a1720000-0000-4000-8000-000000000001', 'FV-SNAP-3',
   'a1720000-0000-4000-8000-000000000101', 'pagada', 20000, 20000);

insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, status, status_id,
  workflow_kind, intake_kind, priority, deadline, total_cost, invoice_id,
  is_invoiced, is_paid, is_warranty_job, quotation_status,
  quotation_valid_until, notes, client_request, deleted_at
) values
  -- Activos: en curso, urgente y atrasado, con dos bicicletas.
  ('a1720000-0000-4000-8000-000000000301', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-01', 'a1720000-0000-4000-8000-000000000101',
   'a1720000-0000-4000-8000-000000000501', 'EN_CURSO', null, 'service', 'bike',
   'URGENTE', now() - interval '2 days', 40000, null, false, false, false,
   null, null, null, 'Texto privado', null),
  -- Terminado, esperando que lo retiren: sigue en la tabla.
  ('a1720000-0000-4000-8000-000000000302', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-02', 'a1720000-0000-4000-8000-000000000101',
   'a1720000-0000-4000-8000-000000000502', 'FINALIZADO', null, 'service', 'bike',
   'NORMAL', now(), 25000, null, false, false, false, null, null, null, null, null),
  -- Entregado y pagado: sale de la tabla.
  ('a1720000-0000-4000-8000-000000000303', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-03', 'a1720000-0000-4000-8000-000000000101',
   'a1720000-0000-4000-8000-000000000501', 'ENTREGADO', null, 'service', 'bike',
   'NORMAL', now() - interval '1 day', 50000, 'a1720000-0000-4000-8000-000000000701', true, true,
   false, null, null, null, null, null),
  -- Entregado sin pagar del todo: sigue en la tabla y suma por cobrar.
  ('a1720000-0000-4000-8000-000000000304', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-04', 'a1720000-0000-4000-8000-000000000101',
   'a1720000-0000-4000-8000-000000000502', 'ENTREGADO', null, 'service', 'bike',
   'NORMAL', null, 99999, 'a1720000-0000-4000-8000-000000000702', true, false,
   false, null, null, null, null, null),
  -- Entregado por su estado propio y pagado con el alias «pagada»: sale.
  ('a1720000-0000-4000-8000-000000000305', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-05', 'a1720000-0000-4000-8000-000000000101',
   'a1720000-0000-4000-8000-000000000501', 'EN_CURSO',
   'a1720000-0000-4000-8000-000000000601', 'service', 'bike', 'NORMAL', null,
   20000, 'a1720000-0000-4000-8000-000000000703', true, false, false, null,
   null, null, null, null),
  -- Cancelado: sale.
  ('a1720000-0000-4000-8000-000000000306', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-06', 'a1720000-0000-4000-8000-000000000101',
   'a1720000-0000-4000-8000-000000000501', 'CANCELADO', null, 'service', 'bike',
   'NORMAL', null, 10000, null, false, false, false, null, null, null, null, null),
  -- De prueba por el cliente, por la bicicleta y por las notas: salen.
  ('a1720000-0000-4000-8000-000000000307', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-07', 'a1720000-0000-4000-8000-000000000102', null, 'EN_CURSO', null,
   'service', 'component', 'NORMAL', null, 10000, null, false, false, false,
   null, null, null, null, null),
  ('a1720000-0000-4000-8000-000000000308', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-08', 'a1720000-0000-4000-8000-000000000101',
   'a1720000-0000-4000-8000-000000000503', 'EN_CURSO', null, 'service', 'bike',
   'NORMAL', now() - interval '1 day', 10000, null, false, false, false, null, null, null, null, null),
  ('a1720000-0000-4000-8000-000000000309', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-09', 'a1720000-0000-4000-8000-000000000101', null, 'EN_CURSO', null,
   'service', 'component', 'NORMAL', null, 10000, null, false, false, false,
   null, null, '[TEST] fixture', null, null),
  -- «Testarossa» no es un cliente de prueba: el prefijo es la palabra «test».
  ('a1720000-0000-4000-8000-000000000310', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-10', 'a1720000-0000-4000-8000-000000000103', null, 'EN_CURSO', null,
   'service', 'component', 'NORMAL', null, 12000, null, false, false, false,
   null, null, null, null, null),
  -- Presupuesto con la bici en el taller, pendiente y con la validez vencida:
  -- un presupuesto no vence por fecha en la tabla.
  ('a1720000-0000-4000-8000-000000000311', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-11', 'a1720000-0000-4000-8000-000000000101',
   'a1720000-0000-4000-8000-000000000501', 'PENDIENTE', null, 'quotation', 'bike',
   'NORMAL', null, 60000, null, false, false, false, 'pending',
   now() - interval '3 days', null, null, null),
  -- Cotizaciones: pendiente vigente (entra), pendiente vencida (sale),
  -- rechazada (sale) y aprobada con la fecha pasada (entra).
  ('a1720000-0000-4000-8000-000000000312', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-12', 'a1720000-0000-4000-8000-000000000101', null, 'PENDIENTE', null,
   'quotation', 'unspecified', 'NORMAL', null, 15000, null, false, false, false,
   'pending', now() + interval '3 days', null, null, null),
  ('a1720000-0000-4000-8000-000000000313', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-13', 'a1720000-0000-4000-8000-000000000101', null, 'PENDIENTE', null,
   'quotation', 'unspecified', 'NORMAL', null, 7000, null, false, false, false,
   'pending', now() - interval '1 day', null, null, null),
  ('a1720000-0000-4000-8000-000000000314', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-14', 'a1720000-0000-4000-8000-000000000101', null, 'PENDIENTE', null,
   'quotation', 'unspecified', 'NORMAL', null, 9000, null, false, false, false,
   'rejected', null, null, null, null),
  ('a1720000-0000-4000-8000-000000000315', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-15', 'a1720000-0000-4000-8000-000000000101', null, 'PENDIENTE', null,
   'quotation', 'unspecified', 'NORMAL', null, 5000, null, false, false, false,
   'approved', now() - interval '5 days', null, null, null),
  -- Ventas: sin pagar (entra) y pagada (sale).
  ('a1720000-0000-4000-8000-000000000316', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-16', 'a1720000-0000-4000-8000-000000000101', null, 'EN_CURSO', null,
   'sale', 'none', 'NORMAL', null, 8000, null, false, false, false, null, null,
   null, null, null),
  ('a1720000-0000-4000-8000-000000000317', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-17', 'a1720000-0000-4000-8000-000000000101', null, 'EN_CURSO', null,
   'sale', 'none', 'NORMAL', null, 8000, null, false, true, false, null, null,
   null, null, null),
  -- Garantías: en revisión (entra y cuenta como garantía) y entregada en $0
  -- (terminada: sale).
  ('a1720000-0000-4000-8000-000000000318', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-18', 'a1720000-0000-4000-8000-000000000101',
   'a1720000-0000-4000-8000-000000000502', 'EN_CURSO',
   'a1720000-0000-4000-8000-000000000602', 'warranty', 'bike', 'NORMAL', null,
   0, null, false, false, true, null, null, null, null, null),
  ('a1720000-0000-4000-8000-000000000319', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-19', 'a1720000-0000-4000-8000-000000000101',
   'a1720000-0000-4000-8000-000000000501', 'ENTREGADO', null, 'warranty', 'bike',
   'NORMAL', null, 0, null, false, false, true, null, null, null, null, null),
  -- Borrado: sale.
  ('a1720000-0000-4000-8000-000000000320', 'a1720000-0000-4000-8000-000000000001',
   'PG-SNAP-20', 'a1720000-0000-4000-8000-000000000101', null, 'EN_CURSO', null,
   'service', 'component', 'NORMAL', null, 10000, null, false, false, false,
   null, null, null, null, now()),
  -- Un trabajo activo del otro taller nunca se cuenta aquí.
  ('a1720000-0000-4000-8000-000000000321', 'a1720000-0000-4000-8000-000000000002',
   'PG-SNAP-21', 'a1720000-0000-4000-8000-000000000104', null, 'EN_CURSO', null,
   'service', 'component', 'NORMAL', null, 70000, null, false, false, false,
   null, null, null, null, null);

insert into public.mechanic_job_bikes (tenant_id, job_id, bike_id, order_index) values
  ('a1720000-0000-4000-8000-000000000001', 'a1720000-0000-4000-8000-000000000301',
   'a1720000-0000-4000-8000-000000000501', 0),
  ('a1720000-0000-4000-8000-000000000001', 'a1720000-0000-4000-8000-000000000301',
   'a1720000-0000-4000-8000-000000000502', 1),
  ('a1720000-0000-4000-8000-000000000001', 'a1720000-0000-4000-8000-000000000302',
   'a1720000-0000-4000-8000-000000000502', 0),
  ('a1720000-0000-4000-8000-000000000001', 'a1720000-0000-4000-8000-000000000304',
   'a1720000-0000-4000-8000-000000000502', 0),
  ('a1720000-0000-4000-8000-000000000001', 'a1720000-0000-4000-8000-000000000311',
   'a1720000-0000-4000-8000-000000000501', 0),
  ('a1720000-0000-4000-8000-000000000001', 'a1720000-0000-4000-8000-000000000318',
   'a1720000-0000-4000-8000-000000000502', 0),
  -- Las bicis de un trabajo que salió de la tabla no se cuentan.
  ('a1720000-0000-4000-8000-000000000001', 'a1720000-0000-4000-8000-000000000303',
   'a1720000-0000-4000-8000-000000000501', 0);

insert into public.products (
  id, tenant_id, name, sku, inventory_qty, stock_quantity, min_stock_level,
  track_stock, is_service, purchase_treatment, is_active
) values
  ('a1720000-0000-4000-8000-000000000201',
   'a1720000-0000-4000-8000-000000000001', 'Producto secreto sin stock',
   'SNAP-OUT', 0, 0, 2, true, false, 'inventory', true),
  ('a1720000-0000-4000-8000-000000000202',
   'a1720000-0000-4000-8000-000000000001', 'Producto secreto bajo',
   'SNAP-LOW', 1, 1, 2, true, false, 'inventory', true);

insert into public.smart_tasks (
  id, tenant_id, title, description, status, priority, due_date, assigned_to
) values
  ('a1720000-0000-4000-8000-000000000401',
   'a1720000-0000-4000-8000-000000000001', 'Tarea privada urgente',
   'Descripción privada', 'pending', 'urgent', now(),
   'a1720000-0000-4000-8000-000000000011'),
  ('a1720000-0000-4000-8000-000000000402',
   'a1720000-0000-4000-8000-000000000001', 'Tarea privada atrasada',
   null, 'in_progress', 'normal', now() - interval '2 days', null);

set local session_replication_role = origin;

-- La regla, trabajo por trabajo.
select is(
  (select array_agg(job_number order by job_number)
     from public.workshop_active_jobs_internal_v1(
       'a1720000-0000-4000-8000-000000000001')),
  array['PG-SNAP-01', 'PG-SNAP-02', 'PG-SNAP-04', 'PG-SNAP-10', 'PG-SNAP-11',
        'PG-SNAP-12', 'PG-SNAP-15', 'PG-SNAP-16', 'PG-SNAP-18']::text[],
  'exactly the jobs the Trabajos activos table shows');

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'a1720000-0000-4000-8000-000000000011',
  'role', 'authenticated'
)::text, true);
select set_config('request.jwt.claim.sub',
  'a1720000-0000-4000-8000-000000000011', true);
set local role authenticated;

create temp table snapshot_a as
select public.assistant_get_business_snapshot_v2('today') payload;

select is((select payload->>'authorityTenantId' from snapshot_a),
  'a1720000-0000-4000-8000-000000000001',
  'snapshot derives its tenant from the caller');
select is((select payload->>'status' from snapshot_a), 'success',
  'closed three-source snapshot succeeds');
select is((select payload#>>'{items,0,source}' from snapshot_a),
  'workshop_jobs', 'workshop is the first stable source');
select is(
  (select jsonb_build_object(
      'active', item->'activeCount', 'bicycles', item->'bicycleCount',
      'items', item->'itemCount', 'warranties', item->'warrantyCount',
      'budgets', item->'budgetCount', 'quotations', item->'quotationCount',
      'sales', item->'saleCount')
     from snapshot_a, lateral (select payload#>'{items,0}' item) workshop),
  jsonb_build_object('active', 9, 'bicycles', 6, 'items', 1, 'warranties', 1,
    'budgets', 1, 'quotations', 2, 'sales', 1),
  'the workshop counts are the table strip');
select is(
  (select jsonb_build_object(
      'total', item->'totalAmount', 'paid', item->'paidAmount',
      'outstanding', item->'outstandingAmount', 'budgeted', item->'budgetAmount',
      'quoted', item->'quotationAmount')
     from snapshot_a, lateral (select payload#>'{items,0}' item) workshop),
  jsonb_build_object('total', 115000, 'paid', 10000, 'outstanding', 105000,
    'budgeted', 60000, 'quoted', 20000),
  'the money is the table strip: invoices when there are, job totals otherwise');
select is(
  (select array[(item->>'overdueCount')::int, (item->>'dueInHorizonCount')::int,
      (item->>'urgentCount')::int]
     from snapshot_a, lateral (select payload#>'{items,0}' item) workshop),
  array[1, 1, 1],
  'overdue, due and urgent are counted over the same active jobs');
select ok((select not (payload#>'{items,0}' ? 'awaitingApprovalCount')
    and not (payload#>'{items,0}' ? 'openCount')
  from snapshot_a),
  'the workshop carries no second job count and no approval count');
select is((select payload#>>'{items,1,assignedToMeCount}' from snapshot_a),
  '1', 'task snapshot counts only assignments to the caller');
select is((select payload#>>'{items,2,trackedItemCount}' from snapshot_a),
  '2', 'inventory snapshot counts reviewed tracked products');
select ok((select (select array_agg(key order by key)
      from jsonb_object_keys(payload#>'{items,1}') key) = array[
        'assignedToMeCount','dueInHorizonCount','horizon','openCount',
        'overdueCount','source','sourceStatus','urgentCount']::text[]
    and (select array_agg(key order by key)
      from jsonb_object_keys(payload#>'{items,2}') key) = array[
        'horizon','lowStockCount','outOfStockCount','source','sourceStatus',
        'trackedItemCount']::text[]
  from snapshot_a),
  'each source carries only its own figures');
select ok((select payload::text not like '%Nombre que nunca%'
    and payload::text not like '%Producto secreto%'
    and payload::text not like '%Texto privado%'
    and payload::text not like '%Tarea privada%'
    and payload::text not like '%PG-SNAP%'
  from snapshot_a),
  'snapshot exposes no names, job numbers or free text');

create temp table active_search as
select public.assistant_query_workshop_jobs_v3(null, 'any', 'active', 'any', 10) payload;
select is(
  (select array_agg(item->>'jobNumber' order by item->>'jobNumber')
     from active_search, lateral jsonb_array_elements(payload->'items') item),
  array['PG-SNAP-01', 'PG-SNAP-02', 'PG-SNAP-04', 'PG-SNAP-10', 'PG-SNAP-11',
        'PG-SNAP-12', 'PG-SNAP-15', 'PG-SNAP-16', 'PG-SNAP-18']::text[],
  'job search active is the same table');
select ok(
  (select count(*) from jsonb_array_elements(
     public.assistant_query_workshop_jobs_v3(null, 'any', 'open', 'any', 10)->'items') item
   where item->>'jobNumber' = 'PG-SNAP-07') = 1,
  'the stage statuses are unchanged and still include what the table hides');

-- Lo que pide atención: los trabajos de la tabla con el plazo vencido o del
-- día. Entra el terminado que espera retiro; no entran el de prueba ni el
-- entregado y pagado, aunque su plazo haya pasado.
create temp table attention_a as
select public.assistant_list_attention_items_v1('today') payload;
select is(
  (select array_agg(split_part(item->>'title', ' · ', 1) order by item->>'title')
     from attention_a, lateral jsonb_array_elements(payload->'items') item
    where item->>'source' = 'workshop'),
  array['PG-SNAP-01', 'PG-SNAP-02']::text[],
  'attention items are the table jobs whose deadline came');

select throws_ok(
  $$select public.assistant_get_business_snapshot_v2(null)$$,
  '22023', 'Invalid AI tool arguments', 'null snapshot horizon is rejected');
select throws_ok(
  $$select public.assistant_get_business_snapshot_v2('month')$$,
  '22023', 'Invalid AI tool arguments', 'unbounded snapshot horizon is rejected');
select throws_ok(
  $$select public.assistant_query_workshop_jobs_v3(null, 'any', 'activos', 'any', 10)$$,
  '22023', 'Invalid AI tool arguments', 'job search keeps a closed status list');
reset role;

-- Un mecánico ve las cifras, no la plata: igual que el resto del asistente,
-- la plata pide poder ver ventas.
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'a1720000-0000-4000-8000-000000000013',
  'role', 'authenticated'
)::text, true);
select set_config('request.jwt.claim.sub',
  'a1720000-0000-4000-8000-000000000013', true);
set local role authenticated;

create temp table snapshot_mechanic as
select public.assistant_get_business_snapshot_v2('today') payload;
select is((select (payload#>>'{items,0,activeCount}')::int from snapshot_mechanic), 9,
  'a mechanic sees the same active count');
-- La tabla como dato (R-138): las mismas filas que cuenta la franja, ninguna de prueba.
select is((select count(*)::integer from public.workshop_board_v1()), 9,
  'the board returns one row per active job');
select is((select count(*)::integer from public.workshop_board_v1() board
    join public.workshop_test_jobs_v1() test on test.job_id = board.job_id), 0,
  'and none of them is a test job');
select is((select string_agg(job_number, ', ') from public.workshop_board_v1()
    where (needs_diagnosis and total >= 1) or (quote_not_sent and last_sent_at is not null)
       or (waiting_approval and last_sent_at is null) or (quote_not_sent and waiting_approval)), null,
  'what is missing never contradicts itself');
select ok((select payload#>'{items,0,totalAmount}' = 'null'::jsonb
    and payload#>'{items,0,paidAmount}' = 'null'::jsonb
    and payload#>'{items,0,outstandingAmount}' = 'null'::jsonb
    and payload#>'{items,0,budgetAmount}' = 'null'::jsonb
    and payload#>'{items,0,quotationAmount}' = 'null'::jsonb
  from snapshot_mechanic),
  'money stays null for a caller without sales');
reset role;

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'a1720000-0000-4000-8000-000000000012',
  'role', 'authenticated'
)::text, true);
select set_config('request.jwt.claim.sub',
  'a1720000-0000-4000-8000-000000000012', true);
set local role authenticated;

create temp table snapshot_b as
select public.assistant_get_business_snapshot_v2('next_7_days') payload;
select is((select payload->>'authorityTenantId' from snapshot_b),
  'a1720000-0000-4000-8000-000000000002',
  'second role remains bound to its own tenant');
select is((select (payload#>>'{items,0,activeCount}')::int from snapshot_b), 1,
  'the other tenant counts only its own job');
select is((select count(*)::integer from public.workshop_board_v1()), 1,
  'and its board shows only that one');
select is((select payload#>>'{items,1,sourceStatus}' from snapshot_b), 'verifiedEmpty',
  'an empty source reports verifiedEmpty rather than unavailable');
reset role;

select * from finish();
rollback;
