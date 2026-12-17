-- El pago de una venta de mostrador se corrige como el de cualquier venta; el
-- de la tienda en línea, no (20261218007000).
begin;

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(7);

insert into public.tenants (id, shop_name) values
  ('9a250000-0000-4000-8000-000000000001', 'Taller con mostrador');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create temp table medios on commit drop as
select (array_agg(id order by id) filter (where code = 'cash'))[1] as efectivo,
       (array_agg(id order by id) filter (where code = 'transfer'))[1] as transferencia
  from public.payment_methods where tenant_id = '9a250000-0000-4000-8000-000000000001';

insert into public.sales_invoices (
  id, tenant_id, invoice_number, customer_name, status, source,
  subtotal, net_amount, iva_amount, total, paid_amount, balance, tax_treatment
)
select ('9a250000-0000-4000-8000-00000000002' || n)::uuid, '9a250000-0000-4000-8000-000000000001',
       'FV-MESON-' || n, 'Cliente Mostrador', 'confirmed', origen, 9000, 9000, 0, 9000, 0, 9000, 'no_tax'
  from (values (1, 'quick_sale'), (2, 'pos'), (3, 'ecommerce')) v(n, origen);
insert into public.sales_payments (
  id, tenant_id, invoice_id, invoice_reference, payment_method_id, idempotency_key, amount, date)
select ('9a250000-0000-4000-8000-00000000003' || n)::uuid, '9a250000-0000-4000-8000-000000000001',
       ('9a250000-0000-4000-8000-00000000002' || n)::uuid, 'FV-MESON-' || n, transferencia,
       'meson-' || n, 9000, '2026-11-07T15:00:00Z'
  from medios cross join (values (1), (2), (3)) v(n);

insert into auth.users (
  id, aud, role, email, encrypted_password, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values (
  '9a250000-0000-4000-8000-000000000099', 'authenticated', 'authenticated', 'corrige-meson@example.invalid', '',
  '{}'::jsonb,
  '{"account_type":"public_store_customer","customer_tenant_id":"9a250000-0000-4000-8000-000000000001"}'::jsonb,
  now(), now());
insert into public.user_profiles (user_id, tenant_id, role) values
  ('9a250000-0000-4000-8000-000000000099', '9a250000-0000-4000-8000-000000000001', 'admin');

select set_config('request.jwt.claims', '{"sub":"9a250000-0000-4000-8000-000000000099","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', '9a250000-0000-4000-8000-000000000099', true);

create function pg_temp.corrige(p_n integer, p_clave text) returns text language sql as $$
  select format('select public.correct_sales_payment(%L, %L, %L, %L, 9000, %L, null, null, %L)',
                payment.id, payment.updated_at, p_clave, medios.efectivo, payment.date,
                'La cartola no muestra la transferencia')
    from public.sales_payments payment, medios
   where payment.id = ('9a250000-0000-4000-8000-00000000003' || p_n)::uuid
$$;
create function pg_temp.medio(p_n integer) returns text language sql as $$
  select m.code from public.sales_payments p join public.payment_methods m on m.id = p.payment_method_id
   where p.id = ('9a250000-0000-4000-8000-00000000003' || p_n)::uuid
$$;

select lives_ok(pg_temp.corrige(1, 'meson:1'), 'la venta rápida se corrige');
select is(pg_temp.medio(1), 'cash', 'y queda en efectivo');
select is(
  (select l.account_code from public.journal_entries e join public.journal_lines l on l.entry_id = e.id and l.debit_amount > 0
    where e.source_module = 'sales_payments' and e.status = 'posted'
      and e.source_reference = '9a250000-0000-4000-8000-000000000031'),
  (select a.code from public.accounts a join public.payment_methods m on m.account_id = a.id join medios on medios.efectivo = m.id),
  'con su asiento en la caja');
select lives_ok(pg_temp.corrige(2, 'meson:2'), 'la del punto de venta también');
select is(
  (select jsonb_agg(jsonb_build_object('origen', source, 'cerrado', source_managed) order by source)
     from public.sales_payment_edit_events where tenant_id = '9a250000-0000-4000-8000-000000000001'),
  '[{"origen":"pos","cerrado":false},{"origen":"quick_sale","cerrado":false}]'::jsonb,
  'el rastro dice de dónde salió la venta');
select throws_like(pg_temp.corrige(3, 'meson:3'), '%notes-only%',
  'el cobro de la tienda en línea sigue teniendo otro dueño');
select is(pg_temp.medio(3), 'transfer', 'y no se mueve');

select * from finish();
rollback;
