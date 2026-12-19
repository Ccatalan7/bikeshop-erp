-- Compra enviada no es deuda y el gasto pagado al momento está completo (20261219030000).
select 1 / case when public.purchase_invoice_is_posted_internal('confirmed')
    and public.purchase_invoice_is_posted_internal('received')
    and public.purchase_invoice_is_posted_internal('paid')
    and not public.purchase_invoice_is_posted_internal('sent')
    and not public.purchase_invoice_is_posted_internal('draft')
    and not public.purchase_invoice_is_posted_internal('cancelled')
  then 1 else 0 end as posted_states;
select 1 / case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace
      and proname in ('bills_ahead_internal', 'business_cut_internal', 'assistant_search_purchase_invoices_v1')
      and prosrc ~ 'purchase_invoice_is_posted_internal') = 3
  then 1 else 0 end as the_three_readers_use_it;
select 1 / case when not exists (
    select 1 from public.supplier_economic_read_model model
      join public.expenses expense on expense.id = model.source_document_id and expense.tenant_id = model.tenant_id
     where model.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
       and model.metadata->>'payment_ledger_coverage' = 'legacy_projection'
       and expense.amount_paid > 0
       and not exists (select 1 from public.expense_payments payment where payment.expense_id = expense.id)
       and exists (select 1 from public.journal_entries entry join public.journal_lines line on line.entry_id = entry.id
                    where entry.tenant_id = expense.tenant_id and entry.source_document_type = 'expense'
                      and entry.source_document_id = expense.id and entry.status = 'posted'
                      and line.account_id = expense.payment_account_id and line.credit_amount = expense.amount_paid))
  then 1 else 0 end as direct_payments_are_complete;
