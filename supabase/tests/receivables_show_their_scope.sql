-- Deuda asentada y tarjeta de Facturas, 20261219058000. Todo sintético.
begin;
select no_plan();

select ok(has_function_privilege('authenticated', p.oid, 'execute')
          and not has_function_privilege('anon', p.oid, 'execute')
          and not has_function_privilege('service_role', p.oid, 'execute'),
          'misma puerta de entrada que v3')
  from pg_proc p where p.oid = 'public.assistant_analyze_cash_and_receivables_v4(text,integer)'::regprocedure;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('ce580000-0000-4000-8000-000000000001', 'Prueba A', 'saldo-a@example.invalid', 'America/Santiago', true),
  ('ce580000-0000-4000-8000-000000000002', 'Prueba B', 'saldo-b@example.invalid', 'America/Santiago', true);

-- La prueba de lectura necesita saldos sintéticos sin asientos ni stock.
set local session_replication_role = replica;
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('ce580000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'saldo-a@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('ce580000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'saldo-caja@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('ce580000-0000-4000-8000-000000000011', 'ce580000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('ce580000-0000-4000-8000-000000000012', 'ce580000-0000-4000-8000-000000000001', 'cashier', '{}', true);

insert into public.sales_invoices (tenant_id, invoice_number, status, subtotal, total, paid_amount, balance) values
  ('ce580000-0000-4000-8000-000000000001', 'S-A1', 'draft',     14, 14,  0, 14),
  ('ce580000-0000-4000-8000-000000000001', 'S-A2', 'cancelled', 15, 15,  0, 15),
  ('ce580000-0000-4000-8000-000000000001', 'S-A3', 'sent',      16, 16, 16,  0),
  ('ce580000-0000-4000-8000-000000000002', 'S-B1', 'sent',      17, 17,  0, 17),
  ('ce580000-0000-4000-8000-000000000002', 'S-B2', 'confirmed', 18, 18,  0, 18);
set local session_replication_role = origin;

select set_config('request.jwt.claims', '{"sub":"ce580000-0000-4000-8000-000000000012","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'ce580000-0000-4000-8000-000000000012', true);
set local role authenticated;
select throws_ok($$select public.assistant_analyze_cash_and_receivables_v4('today', 1)$$,
  '42501', 'AI tool is not available', 'la sesión sin permiso de contabilidad no ve los saldos');
reset role;

select set_config('request.jwt.claims', '{"sub":"ce580000-0000-4000-8000-000000000011","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'ce580000-0000-4000-8000-000000000011', true);
set local role authenticated;
select throws_ok($$select public.assistant_analyze_cash_and_receivables_v4(null, 1)$$,
  '22023', null, 'falta el horizonte');
select throws_ok($$select public.assistant_analyze_cash_and_receivables_v4('today', null)$$,
  '22023', null, 'falta el límite');
select throws_ok($$select public.assistant_analyze_cash_and_receivables_v4('today', 9)$$,
  '22023', null, 'v3 sigue validando el tamaño de la página');

select ok(public.assistant_analyze_cash_and_receivables_v4('today', 1) #> '{items,0}'
    @> '{"receivablesSourceStatus":"verifiedEmpty","sentInvoiceCount":0,"sentBalance":0,
         "invoiceListCount":0,"invoiceListBalance":0}'::jsonb,
  'sin borradores, anuladas, saldos en cero ni facturas de otro taller');
reset role;

set local session_replication_role = replica;
insert into public.sales_invoices (tenant_id, invoice_number, status, subtotal, total, paid_amount, balance) values
  ('ce580000-0000-4000-8000-000000000001', 'S-A4', 'sent', 41, 41, 4, 37),
  ('ce580000-0000-4000-8000-000000000001', 'S-A5', 'sent',  9,  9, 0,  9);
set local session_replication_role = origin;
set local role authenticated;

select ok(public.assistant_analyze_cash_and_receivables_v4('today', 1) #> '{items,0}'
    @> '{"receivablesSourceStatus":"verifiedEmpty","receivablesTotal":0,"openInvoiceCount":0,
         "sentInvoiceCount":2,"sentBalance":46,"invoiceListCount":2,"invoiceListBalance":46}'::jsonb,
  'puede haber enviadas pendientes aunque no haya deuda asentada');
reset role;

set local session_replication_role = replica;
insert into public.sales_invoices (id, tenant_id, invoice_number, status, due_date, subtotal, total, paid_amount, balance) values
  ('ce580000-0000-4000-8000-000000000021', 'ce580000-0000-4000-8000-000000000001', 'S-A6', 'confirmed', now() + interval '60 days', 88, 88,  8, 80),
  ('ce580000-0000-4000-8000-000000000022', 'ce580000-0000-4000-8000-000000000001', 'S-A7', 'overdue',   now() - interval '10 days', 19, 19,  0, 19),
  ('ce580000-0000-4000-8000-000000000023', 'ce580000-0000-4000-8000-000000000001', 'S-A8', 'paid',      null,                     29, 29, 29,  0);
-- En S-A6 el saldo guardado es 80, pero los dos abonos vigentes dejan 71.
insert into public.sales_payments (tenant_id, payment_method_id, invoice_id, invoice_reference, amount, date, deleted_at)
select 'ce580000-0000-4000-8000-000000000001', 'ce580000-0000-4000-8000-000000000031',
       i.id, i.invoice_number, v.amount, now(), v.deleted_at
  from (values ('S-A6', 12, null), ('S-A6', 5, null), ('S-A6', 20, now()), ('S-A8', 29, null)) v(number, amount, deleted_at)
  join public.sales_invoices i on i.invoice_number = v.number and i.tenant_id = 'ce580000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
set local role authenticated;

create temp table result on commit drop as
select public.assistant_analyze_cash_and_receivables_v4('today', 1) v4,
       public.assistant_analyze_cash_and_receivables_v3('today', 1) v3;
select ok(v4 #> '{items,0}' @> '{"openInvoiceCount":2,"receivablesTotal":90,
           "sentInvoiceCount":2,"sentBalance":46,"invoiceListCount":4,"invoiceListBalance":145}'::jsonb,
  'el resumen cuenta todo el taller, incluso fuera de plazo, y separa los saldos guardados de los recalculados')
  from result;
select ok(v4 @> '{"hasMore":true,"resultCount":2}'::jsonb and v4 #>> '{items,1,invoiceNumber}' = 'S-A7',
  'el límite sólo corta el detalle de la deuda asentada') from result;
select is(jsonb_set(v4, '{items,0}', (v4 #> '{items,0}') -
          array['sentInvoiceCount','sentBalance','invoiceListCount','invoiceListBalance']),
          v3, 'sólo se agregan cuatro campos al resumen') from result;
reset role;
select * from finish();
rollback;
