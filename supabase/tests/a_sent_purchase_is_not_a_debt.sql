-- Compra enviada no es deuda, y el gasto pagado al registrarlo está completo
-- (20261219030000). Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.
begin;
select plan(5);

select is((select string_agg(s || ' ' || public.purchase_invoice_is_posted_internal(s), ', ' order by s)
    from unnest(array['cancelled', 'confirmed', 'draft', 'paid', 'received', 'sent']) s),
  'cancelled false, confirmed true, draft false, paid true, received true, sent false',
  'en el libro está lo que asienta el disparador de compras');
select is((select count(*)::int from pg_proc where pronamespace = 'public'::regnamespace
    and proname in ('bills_ahead_all_internal', 'business_cut_internal', 'assistant_search_purchase_invoices_v1')
    and prosrc ~ 'purchase_invoice_is_posted_internal'), 3,
  'lo por pagar, lo comprado y el asistente usan esa lista');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('e19c0000-0000-4000-8000-000000000001', 'Taller Deudas', 'deudas@example.invalid', 'America/Santiago', true);
set local session_replication_role = replica;
insert into public.accounts (id, tenant_id, code, name, type, category, is_active) values
  ('e19c0000-0000-4000-8000-000000000010', 'e19c0000-0000-4000-8000-000000000001', '1101-9', 'Caja Prueba', 'asset', 'currentAsset', true);
insert into public.suppliers (id, tenant_id, name) values
  ('e19c0000-0000-4000-8000-000000000020', 'e19c0000-0000-4000-8000-000000000001', 'Proveedor Prueba');
insert into public.expenses (id, tenant_id, expense_number, supplier_id, supplier_name, issue_date,
  posting_status, payment_status, approval_status, total_amount, subtotal, amount_paid, balance, payment_account_id)
select v.id::uuid, 'e19c0000-0000-4000-8000-000000000001', v.number, 'e19c0000-0000-4000-8000-000000000020', 'Proveedor Prueba',
       '2026-12-01 12:00-03', 'posted', 'paid', 'approved', 5000, 5000, 5000, 0, 'e19c0000-0000-4000-8000-000000000010'
  from (values ('e19c0000-0000-4000-8000-000000000031', 'GTO-DEU-1'),
               ('e19c0000-0000-4000-8000-000000000032', 'GTO-DEU-2')) v(id, number);
-- Sólo el primero tiene el asiento que saca la plata de la caja.
insert into public.journal_entries (id, tenant_id, entry_number, entry_date, description, type, source_module,
  source_document_type, source_document_id, status, total_debit, total_credit) values
  ('e19c0000-0000-4000-8000-000000000041', 'e19c0000-0000-4000-8000-000000000001', 'PR-DEU-1', '2026-12-01', 'Prueba',
   'expense', 'expenses', 'expense', 'e19c0000-0000-4000-8000-000000000031', 'posted', 5000, 5000);
insert into public.journal_lines (tenant_id, entry_id, account_id, account_code, account_name, description, debit_amount, credit_amount) values
  ('e19c0000-0000-4000-8000-000000000001', 'e19c0000-0000-4000-8000-000000000041',
   'e19c0000-0000-4000-8000-000000000010', '1101-9', 'Caja Prueba', 'Prueba', 0, 5000);
set local session_replication_role = origin;

select is((select data_quality_status from public.supplier_economic_read_model
    where source_document_id = 'e19c0000-0000-4000-8000-000000000031'), 'complete',
  'pagado al registrarlo, con su asiento, está completo');
select is((select metadata->>'payment_ledger_coverage' from public.supplier_economic_read_model
    where source_document_id = 'e19c0000-0000-4000-8000-000000000031'), 'complete', 'y su pago no falta');
select is((select data_quality_status from public.supplier_economic_read_model
    where source_document_id = 'e19c0000-0000-4000-8000-000000000032'), 'needs_review',
  'dice pagado sin pago ni asiento: se sigue revisando');

select * from finish();
rollback;
