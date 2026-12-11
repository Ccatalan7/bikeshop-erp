-- Una garantía aceptada cuando el trabajo ya está Terminado se puede entregar.
--
-- Su factura interna queda en $0. Hasta el 2026-12-11 el recálculo la marcaba
-- «pagada» (crédito 0 >= total 0) y la guardia de garantías leía ese estado
-- como un pago: el trabajo quedaba trabado en Terminado (PG-00749).

begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(9);

insert into public.tenants(id, shop_name) values
  ('99621100-0000-4000-8000-000000000001', 'Warranty Delivery Tenant');
insert into auth.users(
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  '99621100-0000-4000-8000-000000000099',
  'authenticated', 'authenticated', 'warranty-delivery@example.invalid', '',
  now(), '{}'::jsonb,
  jsonb_build_object(
    'account_type', 'public_store_customer',
    'customer_tenant_id', '99621100-0000-4000-8000-000000000001'
  ),
  now(), now()
);
insert into public.user_profiles(user_id, tenant_id, role) values (
  '99621100-0000-4000-8000-000000000099',
  '99621100-0000-4000-8000-000000000001',
  'admin'
);
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', '99621100-0000-4000-8000-000000000099',
  'role', 'authenticated'
)::text, true);
select set_config('request.jwt.claim.sub',
  '99621100-0000-4000-8000-000000000099', true);

insert into public.customers(id, tenant_id, name) values
  ('99621100-0000-4000-8000-000000000011',
   '99621100-0000-4000-8000-000000000001', 'Cliente de la garantía');
insert into public.bikes(id, tenant_id, customer_id, brand, model) values
  ('99621100-0000-4000-8000-000000000021',
   '99621100-0000-4000-8000-000000000001',
   '99621100-0000-4000-8000-000000000011', 'Marca', 'Modelo');
insert into public.job_statuses(
  id, tenant_id, name, code, color, phase, sort_order,
  triggers_completion, triggers_delivery
) values
  ('99621100-0000-4000-8000-000000000031',
   '99621100-0000-4000-8000-000000000001',
   'QA Pendiente', 'QA_PENDING', '#64748B', 'todo', 90, false, false),
  ('99621100-0000-4000-8000-000000000032',
   '99621100-0000-4000-8000-000000000001',
   'QA Terminado', 'QA_DONE', '#059669', 'complete', 91, true, false),
  ('99621100-0000-4000-8000-000000000033',
   '99621100-0000-4000-8000-000000000001',
   'QA Entregado', 'QA_DELIVERED', '#0891B2', 'complete', 92, true, true);

insert into public.mechanic_jobs(
  id, tenant_id, customer_id, bike_id, job_number, job_type, workflow_kind,
  intake_kind, status, status_id
) values
  ('99621100-0000-4000-8000-000000000051',
   '99621100-0000-4000-8000-000000000001',
   '99621100-0000-4000-8000-000000000011',
   '99621100-0000-4000-8000-000000000021',
   'QA-ORIGINAL', 'service', 'service', 'bike',
   'QA_PENDING', '99621100-0000-4000-8000-000000000031'),
  ('99621100-0000-4000-8000-000000000052',
   '99621100-0000-4000-8000-000000000001',
   '99621100-0000-4000-8000-000000000011',
   '99621100-0000-4000-8000-000000000021',
   'QA-GARANTIA', 'warranty', 'warranty', 'bike',
   'QA_PENDING', '99621100-0000-4000-8000-000000000031');

insert into public.mechanic_job_items(
  id, tenant_id, job_id, product_name, item_type, quantity, unit_price,
  total_price
) values (
  '99621100-0000-4000-8000-000000000061',
  '99621100-0000-4000-8000-000000000001',
  '99621100-0000-4000-8000-000000000052',
  'Centrado de rueda', 'adhoc', 1, 8000, 8000
);

select public.transition_mechanic_job_status(
  '99621100-0000-4000-8000-000000000051',
  '99621100-0000-4000-8000-000000000033', 'qa-original-entregado');
select public.register_mechanic_job_warranty_claim(
  '99621100-0000-4000-8000-000000000052',
  '99621100-0000-4000-8000-000000000051', 'qa-garantia-registro');
select public.transition_mechanic_job_status(
  '99621100-0000-4000-8000-000000000052',
  '99621100-0000-4000-8000-000000000032', 'qa-garantia-terminada');

-- El orden del caso real: primero Terminado, después «cubierta».
select lives_ok(
  $$select public.decide_mechanic_job_warranty_claim(
    '99621100-0000-4000-8000-000000000052', 'covered', null,
    'qa-garantia-cubierta')$$,
  'a warranty already finished can be covered'
);
select is(
  (select invoice.total from public.sales_invoices invoice
    join public.mechanic_jobs job on job.invoice_id = invoice.id
   where job.id = '99621100-0000-4000-8000-000000000052'),
  0::numeric,
  'the covered warranty owns a zero invoice'
);
select is(
  (select invoice.status from public.sales_invoices invoice
    join public.mechanic_jobs job on job.invoice_id = invoice.id
   where job.id = '99621100-0000-4000-8000-000000000052'),
  'confirmed',
  'nobody paid the covered warranty: its invoice is confirmed, not paid'
);
select is(
  (select is_paid from public.mechanic_jobs
    where id = '99621100-0000-4000-8000-000000000052'),
  false,
  'the warranty job is not marked paid'
);

-- Un respaldo que ya quedó «pagado» vuelve solo con el recálculo.
select set_config('app.syncing_job_to_invoice', 'true', true);
update public.sales_invoices set status = 'paid'
 where id = (select invoice_id from public.mechanic_jobs
              where id = '99621100-0000-4000-8000-000000000052');
select set_config('app.syncing_job_to_invoice', '', true);
select public.recalculate_sales_invoice_settlement(
  (select invoice_id from public.mechanic_jobs
    where id = '99621100-0000-4000-8000-000000000052'));
select is(
  (select invoice.status from public.sales_invoices invoice
    join public.mechanic_jobs job on job.invoice_id = invoice.id
   where job.id = '99621100-0000-4000-8000-000000000052'),
  'confirmed',
  'a covered warranty already marked paid heals on recalculation'
);

select lives_ok(
  $$select public.transition_mechanic_job_status(
    '99621100-0000-4000-8000-000000000052',
    '99621100-0000-4000-8000-000000000033', 'qa-garantia-entregada')$$,
  'a warranty covered after finishing can be delivered'
);
select is(
  (select status from public.mechanic_jobs
    where id = '99621100-0000-4000-8000-000000000052'),
  'QA_DELIVERED',
  'the covered warranty ends delivered'
);
select is(
  (select count(*)::integer from public.journal_entries
    where tenant_id = '99621100-0000-4000-8000-000000000001'),
  0,
  'a labor-only covered warranty posts nothing'
);

-- Lo que no cambia: otra factura en $0 sigue quedando saldada.
insert into public.sales_invoices(
  id, tenant_id, invoice_number, customer_id, status,
  subtotal, net_amount, total, paid_amount, balance, items
) values (
  '99621100-0000-4000-8000-000000000071',
  '99621100-0000-4000-8000-000000000001', 'QA-CERO',
  '99621100-0000-4000-8000-000000000011', 'confirmed', 0, 0, 0, 0, 0,
  '[]'::jsonb);
select public.recalculate_sales_invoice_settlement(
  '99621100-0000-4000-8000-000000000071');
select is(
  (select status from public.sales_invoices
    where id = '99621100-0000-4000-8000-000000000071'),
  'paid',
  'an ordinary zero invoice still settles as before'
);

select * from finish();
rollback;
