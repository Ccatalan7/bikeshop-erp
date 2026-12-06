-- Read-back de 20261206153000: en las tres compras, los asientos de pago
-- vivos (sin reversar, más sus reversos) suman exactamente lo pagado, los
-- reversos llevan la fecha de su original y cada asiento cuadra.
with invoice as (
  select pi.id, pi.tenant_id, pi.invoice_number, pi.paid_amount
  from public.purchase_invoices pi
  where pi.invoice_number in ('138518', 'AE010625', 'FC-00015')
), entry as (
  select invoice.invoice_number, e.id, e.entry_date, e.reversal_of_id,
         (select sum(l.debit_amount) from public.journal_lines l
          where l.entry_id = e.id and l.tenant_id = e.tenant_id) as debit,
         (select sum(l.credit_amount) from public.journal_lines l
          where l.entry_id = e.id and l.tenant_id = e.tenant_id) as credit,
         (select sum(l.debit_amount - l.credit_amount) from public.journal_lines l
          where l.entry_id = e.id and l.tenant_id = e.tenant_id
            and l.account_code = '2101') as ap_net
  from invoice
  join public.journal_entries e
    on e.tenant_id = invoice.tenant_id
   and e.source_module = 'purchase_payments'
   and lower(e.status) = 'posted'
   and (
     e.source_reference = invoice.invoice_number
     or e.source_document_id in (
       select p.id from public.purchase_payments p
       where p.tenant_id = invoice.tenant_id and p.invoice_id = invoice.id
     )
     or e.reversal_of_id in (
       select o.id from public.journal_entries o
       where o.tenant_id = invoice.tenant_id
         and o.source_module = 'purchase_payments'
         and o.source_reference = invoice.invoice_number
     )
   )
)
select 1 / (
  (select count(*) from invoice) = 3
  and not exists (
    select 1 from invoice
    where abs(invoice.paid_amount - coalesce((
      select sum(entry.ap_net) from entry
      where entry.invoice_number = invoice.invoice_number), 0)) > 0.5
  )
  and not exists (select 1 from entry where abs(entry.debit - entry.credit) > 0.5)
  and (select count(*) from entry where entry.reversal_of_id is not null) = 2
  and not exists (
    select 1 from entry r join public.journal_entries o on o.id = r.reversal_of_id
    where r.entry_date <> o.entry_date
  )
)::integer as supplier_payments_match;
