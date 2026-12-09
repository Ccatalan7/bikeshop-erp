begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(25);

insert into public.tenants(id, shop_name)
values ('99500000-0000-4000-8000-000000000001', 'Workshop Archive Test');

insert into auth.users(
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  '99500000-0000-4000-8000-000000000099',
  'authenticated', 'authenticated', 'job-archive@example.invalid', '', now(),
  '{}', '{}', now(), now()
);

delete from public.user_profiles
where user_id = '99500000-0000-4000-8000-000000000099';

insert into public.user_profiles(
  user_id, tenant_id, role, permissions, is_active
) values (
  '99500000-0000-4000-8000-000000000099',
  '99500000-0000-4000-8000-000000000001',
  'admin', '{}'::jsonb, true
);

insert into public.customers(id, tenant_id, name)
values (
  '99500000-0000-4000-8000-000000000010',
  '99500000-0000-4000-8000-000000000001',
  'Archive Customer'
);

insert into public.bikes(id, tenant_id, customer_id, brand, model)
values (
  '99500000-0000-4000-8000-000000000020',
  '99500000-0000-4000-8000-000000000001',
  '99500000-0000-4000-8000-000000000010',
  'Test', 'Archive Bike'
);

insert into public.mechanic_jobs(
  id, tenant_id, job_number, customer_id, bike_id,
  status, job_type, workflow_kind, intake_kind, quotation_status
) values (
  '99500000-0000-4000-8000-000000000030',
  '99500000-0000-4000-8000-000000000001',
  'PG-ARCHIVE-001',
  '99500000-0000-4000-8000-000000000010',
  '99500000-0000-4000-8000-000000000020',
  'PENDIENTE', 'quotation', 'quotation', 'bike', 'pending'
);

insert into public.mechanic_job_bikes(
  id, tenant_id, job_id, bike_id, order_index
) values (
  '99500000-0000-4000-8000-000000000040',
  '99500000-0000-4000-8000-000000000001',
  '99500000-0000-4000-8000-000000000030',
  '99500000-0000-4000-8000-000000000020', 0
);

insert into public.mechanic_job_items(
  id, tenant_id, job_id, product_name, item_type, quantity, unit_price,
  total_price
) values (
  '99500000-0000-4000-8000-000000000050',
  '99500000-0000-4000-8000-000000000001',
  '99500000-0000-4000-8000-000000000030',
  'Archive service', 'service', 1, 10000, 10000
);

-- Lo que el trabajo dejó en la memoria de su bici (2026-12-09): el
-- diagnóstico, un freno que reemplazó a otro y el estado de cada sistema;
-- al lado, lo que no salió de este trabajo y tiene que quedarse.
insert into public.bike_component_lifecycles(
  id, tenant_id, bike_id, system_key, component_slot_key, location_key,
  component_label, status, installed_at, removed_at, removal_reason, source
) values
  ('99500000-0000-4000-8000-000000000101',
   '99500000-0000-4000-8000-000000000001',
   '99500000-0000-4000-8000-000000000020',
   'front_brake', 'brake_pads', 'front', 'Pastillas de antes',
   'superseded', now() - interval '90 days', now() - interval '1 day',
   'replaced', 'bike_intake'),
  ('99500000-0000-4000-8000-000000000102',
   '99500000-0000-4000-8000-000000000001',
   '99500000-0000-4000-8000-000000000020',
   'front_brake', 'brake_pads', 'front', 'Pastillas del trabajo',
   'installed', now() - interval '1 day', null, null, 'job_item_sync');
update public.bike_component_lifecycles
set job_id = '99500000-0000-4000-8000-000000000030',
    job_bike_id = '99500000-0000-4000-8000-000000000040'
where id = '99500000-0000-4000-8000-000000000102';

insert into public.bike_interventions(
  id, tenant_id, bike_id, job_id, job_bike_id, from_lifecycle_id,
  to_lifecycle_id, system_key, component_slot_key, location_key,
  intervention_type, title, performed_at, source
) values (
  '99500000-0000-4000-8000-000000000103',
  '99500000-0000-4000-8000-000000000001',
  '99500000-0000-4000-8000-000000000020',
  '99500000-0000-4000-8000-000000000030',
  '99500000-0000-4000-8000-000000000040',
  '99500000-0000-4000-8000-000000000101',
  '99500000-0000-4000-8000-000000000102',
  'front_brake', 'brake_pads', 'front', 'replacement', 'Cambio de pastillas',
  now() - interval '1 day', 'job_item_sync'
);

insert into public.bike_observations(
  id, tenant_id, bike_id, job_id, job_bike_id, system_key, location_key,
  observation_kind, observation_key, title, status_value, observed_at, source
) values
  ('99500000-0000-4000-8000-000000000104',
   '99500000-0000-4000-8000-000000000001',
   '99500000-0000-4000-8000-000000000020',
   '99500000-0000-4000-8000-000000000030',
   '99500000-0000-4000-8000-000000000040',
   'drivetrain', 'center', 'condition_assessment', 'chain_wear',
   'Cadena gastada', 'critical', now() - interval '1 day',
   'job_diagnosis_sync'),
  ('99500000-0000-4000-8000-000000000105',
   '99500000-0000-4000-8000-000000000001',
   '99500000-0000-4000-8000-000000000020',
   null, null,
   'drivetrain', 'center', 'condition_assessment', 'chain_wear',
   'Cadena con desgaste', 'attention', now() - interval '30 days',
   'manual');

insert into public.bike_system_states(
  id, tenant_id, bike_id, job_id, job_bike_id, system_key, location_key,
  overall_status, last_reviewed_at, payload
) values
  ('99500000-0000-4000-8000-000000000106',
   '99500000-0000-4000-8000-000000000001',
   '99500000-0000-4000-8000-000000000020',
   '99500000-0000-4000-8000-000000000030',
   '99500000-0000-4000-8000-000000000040',
   'drivetrain', 'center', 'critical', now() - interval '1 day',
   '{"source": "job_diagnosis_sync"}'),
  ('99500000-0000-4000-8000-000000000107',
   '99500000-0000-4000-8000-000000000001',
   '99500000-0000-4000-8000-000000000020',
   '99500000-0000-4000-8000-000000000030',
   '99500000-0000-4000-8000-000000000040',
   'front_brake', 'front', 'ok', now() - interval '1 day',
   '{"source": "job_item_sync"}');

insert into public.bike_events(
  id, tenant_id, bike_id, job_id, event_type, event_category, title, source
) values (
  '99500000-0000-4000-8000-000000000108',
  '99500000-0000-4000-8000-000000000001',
  '99500000-0000-4000-8000-000000000020',
  '99500000-0000-4000-8000-000000000030',
  'job_created', 'visit', 'Ingreso PG-ARCHIVE-001', 'job_lifecycle'
);

select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '99500000-0000-4000-8000-000000000099',
    'role', 'authenticated'
  )::text,
  true
);
select set_config(
  'request.jwt.claim.sub',
  '99500000-0000-4000-8000-000000000099',
  true
);

select throws_ok($$
  update public.mechanic_jobs
  set deleted_at = clock_timestamp(),
      deleted_by = '99500000-0000-4000-8000-000000000099',
      archive_reason = 'Bypass',
      archive_operation_id = gen_random_uuid()
  where id = '99500000-0000-4000-8000-000000000030'
$$, '42501',
  'Esta versión del ERP no puede eliminar trabajos de forma auditada. Actualiza la aplicación e inténtalo nuevamente.',
  'direct or old-client archive updates cannot bypass the audited command'
);

create temporary table archive_result as
select public.set_mechanic_job_archived(
  '99500000-0000-4000-8000-000000000030',
  true,
  'Trabajo creado para una prueba',
  'archive-test-001'
) as payload;

select ok(
  (select deleted_at is not null from public.mechanic_jobs
   where id = '99500000-0000-4000-8000-000000000030'),
  'archive removes the job from active operation'
);

-- La memoria que dejó el trabajo se va con él (2026-12-09).
select is(
  (select count(*)::integer from public.bike_observations
   where id = '99500000-0000-4000-8000-000000000104'),
  0,
  'archive forgets the diagnosis the job left on the bike'
);
select is(
  (select count(*)::integer from public.bike_observations
   where id = '99500000-0000-4000-8000-000000000105'),
  1,
  'archive keeps what the bike memory has from elsewhere'
);
select is(
  (select count(*)::integer from public.bike_interventions
   where id = '99500000-0000-4000-8000-000000000103')
  + (select count(*)::integer from public.bike_component_lifecycles
     where id = '99500000-0000-4000-8000-000000000102'),
  0,
  'archive forgets the part the job installed'
);
select ok(
  (select status = 'installed' and removed_at is null
   from public.bike_component_lifecycles
   where id = '99500000-0000-4000-8000-000000000101'),
  'archive installs again the part the job had replaced'
);
select ok(
  (select overall_status = 'attention' and job_id is null
   from public.bike_system_states
   where bike_id = '99500000-0000-4000-8000-000000000020'
     and system_key = 'drivetrain' and location_key = 'center'),
  'a system the job touched takes its state from what the bike has now'
);
select is(
  (select count(*)::integer from public.bike_system_states
   where bike_id = '99500000-0000-4000-8000-000000000020'
     and system_key = 'front_brake' and location_key = 'front'),
  0,
  'a system with nothing left loses the state the job wrote'
);
select is(
  (select count(*)::integer from public.bike_events
   where id = '99500000-0000-4000-8000-000000000108'),
  1,
  'archive keeps the bike history event'
);
select is(
  (select deleted_by from public.mechanic_jobs
   where id = '99500000-0000-4000-8000-000000000030'),
  '99500000-0000-4000-8000-000000000099'::uuid,
  'archive records the authenticated actor'
);
select is(
  (select archive_reason from public.mechanic_jobs
   where id = '99500000-0000-4000-8000-000000000030'),
  'Trabajo creado para una prueba',
  'archive records the mandatory reason'
);
select is(
  (select count(*)::integer from public.mechanic_job_archive_events
   where job_id = '99500000-0000-4000-8000-000000000030'),
  1,
  'archive appends one immutable event'
);
select is(
  (select count(*)::integer from public.mechanic_job_items
   where job_id = '99500000-0000-4000-8000-000000000030'),
  1,
  'archive preserves every job item'
);
select is(
  (select count(*)::integer from public.mechanic_job_bikes
   where job_id = '99500000-0000-4000-8000-000000000030'),
  1,
  'archive preserves every bicycle link'
);
select is(
  (select count(*)::integer from public.stock_movements
   where source_document_type = 'mechanic_job'
     and source_document_id = '99500000-0000-4000-8000-000000000030'),
  0,
  'archive does not invent inventory movement'
);
select is(
  (select count(*)::integer from public.journal_entries
   where source_document_type = 'mechanic_job'
     and source_document_id = '99500000-0000-4000-8000-000000000030'),
  0,
  'archive does not invent an accounting journal'
);
select is(
  (select operation.outcome
   from public.inventory_accounting_operations operation
   join public.mechanic_jobs job
     on job.archive_operation_id = operation.id
   where job.id = '99500000-0000-4000-8000-000000000030'),
  'completed',
  'archive central operation completes'
);
select is(
  (select count(*)::integer
   from public.inventory_accounting_checkpoints checkpoint
   where checkpoint.operation_id = (
     select archive_operation_id from public.mechanic_jobs
     where id = '99500000-0000-4000-8000-000000000030'
   )),
  6,
  'archive records all central checkpoints'
);
select is(
  (select (payload->>'archived')::boolean from archive_result),
  true,
  'archive returns a confirmed result'
);
select is(
  (public.set_mechanic_job_archived(
    '99500000-0000-4000-8000-000000000030',
    true,
    'Trabajo creado para una prueba',
    'archive-test-001'
  )->>'replayed')::boolean,
  true,
  'same idempotency key replays the committed archive'
);
select is(
  (select count(*)::integer from public.mechanic_job_archive_events
   where job_id = '99500000-0000-4000-8000-000000000030'),
  1,
  'archive replay creates no duplicate event'
);

create temporary table restore_result as
select public.set_mechanic_job_archived(
  '99500000-0000-4000-8000-000000000030',
  false,
  'El trabajo se eliminó por error',
  'restore-test-001'
) as payload;

select ok(
  (select deleted_at is null and deleted_by is null
   from public.mechanic_jobs
   where id = '99500000-0000-4000-8000-000000000030'),
  'restore returns the job to active operation'
);
select ok(
  (select archive_reason is null and archive_operation_id is null
   from public.mechanic_jobs
   where id = '99500000-0000-4000-8000-000000000030'),
  'restore clears the current archive projection'
);
select is(
  (select count(*)::integer from public.mechanic_job_archive_events
   where job_id = '99500000-0000-4000-8000-000000000030'),
  2,
  'restore appends a second event without rewriting the first'
);
select is(
  (select (payload->>'archived')::boolean from restore_result),
  false,
  'restore returns a confirmed result'
);

select * from finish();
rollback;
