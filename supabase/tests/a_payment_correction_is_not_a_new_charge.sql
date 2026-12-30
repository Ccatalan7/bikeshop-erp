-- Corregir un pago ya hecho no pide que el trabajo siga igual; cobrar sí
-- (20261218003000). Con la factura confirmada, lo que tiene que calzar es
-- cuánto se cobra (20261231320000).
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(7);

insert into public.tenants (id, shop_name) values
  ('9a240000-0000-4000-8000-000000000001', 'Taller que corrige pagos');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create temp table medios on commit drop as
select (array_agg(id order by id) filter (where code = 'cash'))[1] as efectivo,
       (array_agg(id order by id) filter (where code = 'transfer'))[1] as transferencia
  from public.payment_methods where tenant_id = '9a240000-0000-4000-8000-000000000001';

insert into public.customers (id, tenant_id, name) values
  ('9a240000-0000-4000-8000-000000000010', '9a240000-0000-4000-8000-000000000001', 'Clienta de prueba');
insert into public.sales_invoices (
  id, tenant_id, invoice_number, customer_id, customer_name, status, source,
  subtotal, net_amount, iva_amount, total, paid_amount, balance, tax_treatment
) values (
  '9a240000-0000-4000-8000-000000000020', '9a240000-0000-4000-8000-000000000001',
  'FV-CORRIGE-1', '9a240000-0000-4000-8000-000000000010', 'Clienta de prueba', 'confirmed',
  'manual_sale', 40000, 40000, 0, 40000, 0, 40000, 'no_tax');
insert into public.sales_payments (
  id, tenant_id, invoice_id, invoice_reference, payment_method_id, idempotency_key, amount, date)
select '9a240000-0000-4000-8000-000000000021', '9a240000-0000-4000-8000-000000000001',
       '9a240000-0000-4000-8000-000000000020', 'FV-CORRIGE-1', efectivo, 'corrige-1', 30000, '2026-03-02T15:00:00Z'
  from medios;

insert into auth.users (
  id, aud, role, email, encrypted_password, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  '9a240000-0000-4000-8000-000000000099', 'authenticated', 'authenticated', 'corrige-pagos@example.invalid', '',
  '{}'::jsonb,
  '{"account_type":"public_store_customer","customer_tenant_id":"9a240000-0000-4000-8000-000000000001"}'::jsonb,
  now(), now());
insert into public.user_profiles (user_id, tenant_id, role) values
  ('9a240000-0000-4000-8000-000000000099', '9a240000-0000-4000-8000-000000000001', 'admin');

-- El trabajo de esa venta, que después cambió.
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, invoice_id, diagnosis, total_cost, final_cost)
values ('9a240000-0000-4000-8000-000000000030', '9a240000-0000-4000-8000-000000000001',
        '9a240000-0000-4000-8000-000000000010', 'PG-CORRIGE-1', '9a240000-0000-4000-8000-000000000020',
        'Cambió después de cobrado', 55000, 55000);
set local session_replication_role = origin;

select set_config('request.jwt.claims', '{"sub":"9a240000-0000-4000-8000-000000000099","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '9a240000-0000-4000-8000-000000000099', true);

create function pg_temp.corrige(p_clave text, p_medio uuid, p_monto numeric) returns text language sql as $$
  select format('select public.correct_sales_payment(%L, %L, %L, %L, %s, %L, null, null, %L)',
                id, updated_at, p_clave, p_medio, p_monto, date, 'Lo dice la cartola del banco')
    from public.sales_payments where id = '9a240000-0000-4000-8000-000000000021'
$$;

select throws_like(
  $$insert into public.sales_payments (tenant_id, invoice_id, payment_method_id, idempotency_key, amount, date)
    select '9a240000-0000-4000-8000-000000000001', '9a240000-0000-4000-8000-000000000020', efectivo, 'corrige-nuevo', 5000, now() from medios$$,
  '%y el trabajo PG-CORRIGE-1,%No se registró ningún pago%', 'cobrar sobre un trabajo que suma otra cosa sigue sin poderse');
select lives_ok((select pg_temp.corrige('corrige:medio', transferencia, 30000) from medios),
  'decir que fue transferencia, sí');
select is(
  (select jsonb_build_object('medio', m.code, 'monto', p.amount::integer) from public.sales_payments p
     join public.payment_methods m on m.id = p.payment_method_id where p.id = '9a240000-0000-4000-8000-000000000021'),
  '{"medio":"transfer","monto":30000}'::jsonb, 'y queda así');
select is(
  (select a.code from public.journal_entries e join public.journal_lines l on l.entry_id = e.id and l.debit_amount > 0
     join public.accounts a on a.id = l.account_id
    where e.source_module = 'sales_payments' and e.status = 'posted'
      and e.source_reference = '9a240000-0000-4000-8000-000000000021'),
  (select a.code from public.accounts a join public.payment_methods m on m.account_id = a.id
     join medios on medios.transferencia = m.id),
  'con su asiento en la cuenta del banco');
select lives_ok((select pg_temp.corrige('corrige:baja', transferencia, 12000) from medios),
  'bajar un monto mal anotado tampoco cobra nada');
select throws_like((select pg_temp.corrige('corrige:sube', transferencia, 25000) from medios),
  '%y el trabajo PG-CORRIGE-1,%No se registró ningún pago%', 'subirlo sí es cobrar');
select is((select amount::integer from public.sales_payments where id = '9a240000-0000-4000-8000-000000000021'), 12000,
  'y lo negado no deja nada a medias');

select * from finish();
rollback;
