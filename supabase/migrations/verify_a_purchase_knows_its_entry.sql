select 1 / (case when
  not exists (select 1 from public.journal_entries entry where entry.source_module = 'purchase_payments' and entry.source_document_id is null)
  and not exists (select 1 from public.journal_entries entry
                    join public.purchase_payments payment on payment.id = entry.source_document_id
                    join public.purchase_invoices invoice on invoice.id = payment.invoice_id
                   where entry.source_module = 'purchase_payments'
                     and (entry.tenant_id <> payment.tenant_id or public.clp_round(entry.total_debit) <> public.clp_round(payment.amount)))
  and not exists (select 1 from public.purchase_invoices invoice
                   where invoice.status in ('confirmed', 'received', 'paid') and invoice.total > 0
                     and (select count(*) from public.journal_entries entry
                           where entry.source_module = 'purchase_invoices' and entry.source_document_id = invoice.id and entry.reversal_of_id is null) <> 1)
  and position('purchase_payment_old_entry_internal' in pg_get_functiondef('public.handle_purchase_payment_change()'::regprocedure)) > 0
  and position('OLD.tenant_id, OLD.id, OLD.invoice_number' in pg_get_functiondef('public.handle_purchase_invoice_change()'::regprocedure)) > 0
  and to_regprocedure('public.delete_purchase_invoice_journal_entry(uuid,text)') is null
  and to_regprocedure('public.reverse_purchase_invoice_journal_entry(uuid)') is null
  and not has_function_privilege('authenticated', 'public.delete_purchase_invoice_journal_entry(uuid,uuid,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.purchase_payment_old_entry_internal(uuid,uuid,text)', 'execute')
then 1 else 0 end) as a_purchase_knows_its_entry_verified;
