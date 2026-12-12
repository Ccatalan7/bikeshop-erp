-- «Facturar presupuesto» de un servicio que cambió después del sí
-- (20261212183000): pasa y el evento anota changed_after_approval, como
-- facturar como venta desde B1.3. Sin cambio, anota false. Una conversión sin
-- ninguna aprobación con foto sigue rechazada. Datos sintéticos, con rollback.
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(9);

insert into public.tenants(id, shop_name) values (
  'c1212000-0000-4000-8000-000000000001', 'Facturar con cambio'
);
insert into auth.users(
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  'c1212000-0000-4000-8000-000000000099', 'authenticated', 'authenticated',
  'facturar-cambio@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb,
  now(), now()
);
insert into public.user_profiles(user_id, tenant_id, role) values (
  'c1212000-0000-4000-8000-000000000099',
  'c1212000-0000-4000-8000-000000000001',
  'admin'
);
select set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', 'c1212000-0000-4000-8000-000000000099',
    'role', 'authenticated'
  )::text,
  true
);
select set_config(
  'request.jwt.claim.sub', 'c1212000-0000-4000-8000-000000000099', true
);

insert into public.customers(id, tenant_id, name) values (
  'c1212000-0000-4000-8000-000000000011',
  'c1212000-0000-4000-8000-000000000001',
  'Cliente Cambio'
);
insert into public.bikes(id, tenant_id, customer_id, brand, model) values
  ('c1212000-0000-4000-8000-000000000031', 'c1212000-0000-4000-8000-000000000001',
   'c1212000-0000-4000-8000-000000000011', 'Apollo', 'Slant'),
  ('c1212000-0000-4000-8000-000000000032', 'c1212000-0000-4000-8000-000000000001',
   'c1212000-0000-4000-8000-000000000011', 'Oxford', 'Beast'),
  ('c1212000-0000-4000-8000-000000000033', 'c1212000-0000-4000-8000-000000000001',
   'c1212000-0000-4000-8000-000000000011', 'Oxford', 'Sin aprobar');

insert into public.mechanic_jobs(
  id, tenant_id, customer_id, job_number, job_type,
  quotation_status, quotation_valid_until, status
) values
  ('c1212000-0000-4000-8000-000000000071', 'c1212000-0000-4000-8000-000000000001',
   'c1212000-0000-4000-8000-000000000011', 'PG-CAMBIO-1', 'quotation',
   'pending', clock_timestamp() + interval '7 days', 'PRESUPUESTO'),
  ('c1212000-0000-4000-8000-000000000072', 'c1212000-0000-4000-8000-000000000001',
   'c1212000-0000-4000-8000-000000000011', 'PG-CAMBIO-2', 'quotation',
   'pending', clock_timestamp() + interval '7 days', 'PRESUPUESTO'),
  ('c1212000-0000-4000-8000-000000000073', 'c1212000-0000-4000-8000-000000000001',
   'c1212000-0000-4000-8000-000000000011', 'PG-CAMBIO-3', 'quotation',
   'pending', clock_timestamp() + interval '7 days', 'PRESUPUESTO');
insert into public.mechanic_job_items(
  tenant_id, job_id, product_name, item_type, quantity, unit_price,
  total_price, location_key
) values
  ('c1212000-0000-4000-8000-000000000001', 'c1212000-0000-4000-8000-000000000071',
   'Diagnóstico completo', 'service', 1, 67000, 67000, 'none'),
  ('c1212000-0000-4000-8000-000000000001', 'c1212000-0000-4000-8000-000000000072',
   'Revisión completa', 'service', 1, 52000, 52000, 'none'),
  ('c1212000-0000-4000-8000-000000000001', 'c1212000-0000-4000-8000-000000000073',
   'Revisión', 'service', 1, 10000, 10000, 'none');

select public.transition_mechanic_job_quotation(
  'c1212000-0000-4000-8000-000000000071', 'approved', 'Aprobado por WhatsApp',
  'c1212000-0000-4000-8000-000000000101'
);
select public.transition_mechanic_job_quotation(
  'c1212000-0000-4000-8000-000000000072', 'approved', 'Aprobado en persona',
  'c1212000-0000-4000-8000-000000000102'
);

-- Después del sí se agrega una línea, como los $6.000 de PG-00745.
select lives_ok(
  $$insert into public.mechanic_job_items(
      tenant_id, job_id, product_name, item_type, quantity, unit_price,
      total_price, location_key)
    values ('c1212000-0000-4000-8000-000000000001',
      'c1212000-0000-4000-8000-000000000071', 'Ruedas de apoyo', 'service',
      1, 6000, 6000, 'none')$$,
  'un presupuesto aprobado acepta una línea nueva'
);

select lives_ok(
  $$select public.convert_mechanic_job_to_billable(
      'c1212000-0000-4000-8000-000000000071', 'service', null, true,
      'c1212000-0000-4000-8000-000000000031', null,
      'c1212000-0000-4000-8000-000000000201')$$,
  'facturar un presupuesto que cambió después del sí ya no se rechaza'
);
select is(
  (select workflow_kind || ':' || (invoice_id is not null)::text
     from public.mechanic_jobs
    where id = 'c1212000-0000-4000-8000-000000000071'),
  'service:true',
  'queda como servicio, con su factura'
);
select is(
  (select (metadata->>'changed_after_approval')::boolean
     from public.mechanic_job_mode_events
    where job_id = 'c1212000-0000-4000-8000-000000000071'
      and event_type = 'converted_to_billable'),
  true,
  'el evento anota que lo facturado cambió después del sí'
);
select ok(
  (select metadata ? 'quotation_snapshot'
          and metadata->>'quotation_snapshot_hash' is not null
          and metadata ? 'quotation_approval_event_id'
     from public.mechanic_job_mode_events
    where job_id = 'c1212000-0000-4000-8000-000000000071'
      and event_type = 'converted_to_billable'),
  'y conserva la foto aprobada, su hash y el evento del sí'
);

select lives_ok(
  $$select public.convert_mechanic_job_to_billable(
      'c1212000-0000-4000-8000-000000000072', 'service', null, true,
      'c1212000-0000-4000-8000-000000000032', null,
      'c1212000-0000-4000-8000-000000000202')$$,
  'sin cambios también se factura'
);
select is(
  (select (metadata->>'changed_after_approval')::boolean
     from public.mechanic_job_mode_events
    where job_id = 'c1212000-0000-4000-8000-000000000072'
      and event_type = 'converted_to_billable'),
  false,
  'y anota que no cambió'
);

-- Sin aprobación no hay conversión: eso no cambia.
select throws_ok(
  $$select public.convert_mechanic_job_to_billable(
      'c1212000-0000-4000-8000-000000000073', 'service', null, true,
      'c1212000-0000-4000-8000-000000000033', null,
      'c1212000-0000-4000-8000-000000000203')$$,
  '23514',
  'La cotización debe estar aprobada antes de convertirse.',
  'un presupuesto sin aprobar sigue sin facturarse'
);
select is(
  (select count(*)::integer from public.mechanic_job_mode_events
    where tenant_id = 'c1212000-0000-4000-8000-000000000001'
      and event_type = 'converted_to_billable'),
  2,
  'sólo las dos aprobadas dejaron su evento de conversión'
);

select * from finish();
rollback;
