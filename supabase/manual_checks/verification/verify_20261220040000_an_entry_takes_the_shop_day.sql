-- Sólo lectura. Un 1 confirma la regla, sus permisos y las 31 funciones que la usan.
with f(signature, after_md5) as (values
  ('private.apply_inventory_stock_adjustment_v1(uuid,uuid,integer,text,text,text,timestamp with time zone,text)','d3baad677e4fe90faed1ddea1c62f7e7'),
  ('private.settle_inventory_cost_v1(uuid)','acf689d0a391f097ec60b5f6675d9a48'),
  ('public.apply_payroll_payment_workspace_v2(uuid,text,bigint,jsonb)','7f5fc1cbc491e33afe23486ec047f299'),
  ('public.apply_sales_deposits_internal(uuid,uuid)','ead7cd27f49e143bf658b6b366b79bf2'),
  ('public.convert_product_inventory_to_non_stock(uuid,text,text,text)','43635c64f8b88f664fbe777399d4c726'),
  ('public.create_employee_advance_allocation_journal_entry(uuid)','a10e41183254315d55a7f97bba88abb2'),
  ('public.create_employee_advance_journal_entry(uuid)','c6f602821ae51692010721226c635997'),
  ('public.create_expense_journal_entry_untraced(uuid)','1d73f6bdb302bfc2adb1e3db7cf81375'),
  ('public.create_expense_payment_journal_entry_untraced(uuid)','78f94785f6d21aa0c2281c3ccab2bc52'),
  ('public.create_payroll_advance_allocation_reversal_journal(uuid)','ed030a62397d9982700ce82d2b370dda'),
  ('public.create_payroll_expense_payment_reversal_journal(uuid)','3d2d359e59d08e893bddcf396a74d55f'),
  ('public.create_purchase_credit_note(uuid,jsonb,timestamp with time zone,text,text,text,text)','8086ae988feacc867c52854e724b28f5'),
  ('public.create_purchase_invoice_journal_entry(purchase_invoices)','de8ebdea8db73e2556cf7b23624156af'),
  ('public.create_purchase_payment_journal_entry(uuid)','9459a51ae5662d0e67e651815d0f18fd'),
  ('public.create_purchase_supplier_refund(uuid,timestamp with time zone,uuid,numeric,text,text,text)','6eedf717687859ff3272ebcaec59912b'),
  ('public.create_sales_credit_note(uuid,jsonb,timestamp with time zone,text,text,text)','7f899e225041aa6d3ce7f5749f5253dd'),
  ('public.create_sales_customer_refund(uuid,timestamp with time zone,uuid,numeric,text,text,text)','ae5bcb42a95f889d8fdb44a2591816df'),
  ('public.create_sales_invoice_journal_entry(sales_invoices)','55dcf3399d984646f97c36ef78542781'),
  ('public.create_sales_payment_journal_entry(sales_payments)','8c9ab289277107efc65d8cca94a7c96e'),
  ('public.create_service_warranty_cost_journal(sales_invoices)','b6270cb3a7079b67dcb055b9369088f6'),
  ('public.finalize_direct_product_stock_trace()','251230c042355f7ad8bc62c108328942'),
  ('public.post_physical_return_inventory_journal(uuid)','b993dbfc240c37d298f33336f8208d86'),
  ('public.resolve_purchase_receipt_with_documented_loss(uuid,jsonb,timestamp with time zone,text,text)','30c983bdf2df23453eb33bfa5128a2a5'),
  ('public.resolve_sales_return_quarantine(uuid,text,timestamp with time zone,text,text,text)','ca6c7fb6db975617468db72bbc676bc5'),
  ('public.restore_product_conversion_state(uuid,text,boolean,text)','72fdbb7912ce8c9109ac3c20f749aad2'),
  ('public.void_purchase_credit_note(uuid,text,text)','5cfec9666759e1be8c226668e3995f13'),
  ('public.void_purchase_receipt_documented_loss(uuid,text,text)','eae0c2620fb971dbc86cad91fe67a6fa'),
  ('public.void_purchase_supplier_refund(uuid,text,text)','1b43bf6dfa83f82bdbcac84024ec5451'),
  ('public.void_sales_credit_note(uuid,text,text)','fbc15d1dbe2f64322d1d2888e73a75c1'),
  ('public.void_sales_customer_refund(uuid,text,text)','bc48f36a51909faeb6f84bfcfa1c6af5'),
  ('public.void_sales_return_quarantine_resolution(uuid,text,text)','76213c509b830da0cd0e754715187d5e')
)
select 1 / (
  not exists (select from f where not exists (
    select from pg_proc p where p.oid = to_regprocedure(f.signature) and md5(p.prosrc) = f.after_md5))
  and (select p.prosecdef and not has_function_privilege('anon', p.oid, 'execute')
              and not has_function_privilege('authenticated', p.oid, 'execute')
         from pg_proc p where p.oid = 'public.accounting_day_internal(uuid,timestamptz)'::regprocedure)
  -- De noche sigue siendo hoy, y un día escrito no se corre.
  and (select bool_and(public.accounting_day_internal(t.id, (date '2026-12-31' + time '23:30') at time zone public.workshop_time_zone_internal(t.id)) = date '2026-12-31'
                   and public.accounting_day_internal(t.id, timestamptz '2027-01-01 00:00+00') = date '2027-01-01')
         from public.tenants t where t.is_active)
)::integer as el_asiento_lleva_el_dia_del_taller;
