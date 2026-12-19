-- El resumen, la otra base, la comparación y el gráfico de ventas deben
-- usar las mismas facturas, 20261219059000. Todo sintético.
begin;
select no_plan();

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('ce590000-0000-4000-8000-000000000001', 'Prueba de ventas', 'periodo@example.invalid', 'America/Santiago', true);
set local session_replication_role = replica;
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('ce590000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'periodo@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('ce590000-0000-4000-8000-000000000011', 'ce590000-0000-4000-8000-000000000001', 'admin', '{}', true);

-- Algunas enviadas tienen pagos. Una factura conserva «confirmed» pero
-- está anulada por fecha y otra ya no tiene saldo.
insert into public.sales_invoices (tenant_id, invoice_number, date, status, voided_at, subtotal, total, paid_amount, balance)
select 'ce590000-0000-4000-8000-000000000001', v.number,
       timestamptz '2024-04-22 12:00-04' - make_interval(days => v.days_ago), v.status,
       case when v.voided then timestamptz '2024-04-22 14:00-04' end, v.total, v.total, v.paid, v.total - v.paid
  from (values
    ('P-1',  0, 'confirmed', false, 13,  5),
    ('P-2',  0, 'overdue',   false, 19,  4),
    ('P-3',  0, 'paid',      false, 23, 23),
    ('P-4',  0, 'confirmed', false, 29, 29),
    ('P-5',  0, 'sent',      false, 67,  2),
    ('P-6',  0, 'sent',      false, 59, 59),
    ('P-7',  0, 'draft',     false, 31,  0),
    ('P-8',  0, 'cancelled', false, 37,  7),
    ('P-9',  0, 'confirmed', true,  41, 41),
    ('P-A',  7, 'confirmed', false, 43,  8),
    ('P-B',  7, 'sent',      false, 61, 61),
    ('P-C',  7, 'cancelled', false, 47,  4),
    ('P-D', 14, 'paid',      false, 53, 53)
  ) v(number, days_ago, status, voided, total, paid);
insert into public.sales_payments (tenant_id, payment_method_id, invoice_id, invoice_reference, amount, date, deleted_at)
select i.tenant_id, 'ce590000-0000-4000-8000-000000000031', i.id, i.invoice_number, i.paid_amount,
       i.date, case when extra.deleted then i.date + interval '1 hour' end
  from public.sales_invoices i cross join (values (false), (true)) extra(deleted)
 where i.tenant_id = 'ce590000-0000-4000-8000-000000000001' and i.paid_amount > 0;
set local session_replication_role = origin;
select set_config('request.jwt.claims', '{"sub":"ce590000-0000-4000-8000-000000000011","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'ce590000-0000-4000-8000-000000000011', true);
set local role authenticated;

-- Al pedir cobros sin estado siguen contando los pagos vigentes de
-- documentos anulados. Al pedir ventas sólo figuran si se pide cancelled.
create temp table expected_sales on commit drop as
select v.*, public.assistant_analyze_sales_period_v3(
    basis, 'absolute', null, '2024-04-22', '2024-04-22', state) #> '{items,0}' as item
  from (values
    ('issued',    'any',       4,  84, 109, 43),
    ('issued',    'open',      2,  32,   9, 43),
    ('issued',    'paid',      2,  52,  52,  0),
    ('issued',    'cancelled', 2,  78,  48, 47),
    ('collected', 'any',       6, 109,  84, 12),
    ('collected', 'open',      2,   9,  32,  8),
    ('collected', 'paid',      2,  52,  52,  0),
    ('collected', 'cancelled', 2,  48,  78,  4)
  ) v(basis, state, invoices, amount, other, previous);

select ok(item @> jsonb_build_object('invoiceCount', invoices, 'totalAmount', amount,
          'otherBasisTotalAmount', other, 'previousTotalAmount', previous,
          'chartPoints', jsonb_build_array('2024-04-22|' || amount)),
          basis || ' / ' || state || ' coincide en resumen, gráfico, comparación y otra base')
  from expected_sales order by basis, state;
select is(item ->> 'highestInvoiceNumber', 'P-4', 'el máximo de ventas tampoco considera las enviadas')
  from expected_sales where basis = 'issued' and state = 'any';

reset role;
select * from finish();
rollback;
