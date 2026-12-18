-- Una factura enviada no es una venta (20261218040000).
select public.sales_invoice_state_internal('sent', null) as enviada,
       public.sales_invoice_state_internal('confirmed', null) as confirmada;
select 1 / case when public.sales_invoice_state_internal('sent', null) = 'draft'
    and public.sales_invoice_state_internal('Emitida', null) = 'draft'
    and public.sales_invoice_state_internal('enviado', null) = 'draft'
    and not public.sales_invoice_is_sale_internal('sent', null)
    and public.sales_invoice_is_sale_internal('confirmed', null)
    and public.sales_invoice_is_sale_internal('vencida', null)
    and public.sales_invoice_is_sale_internal('paid', null)
    and not public.sales_invoice_is_sale_internal('paid', now())
  then 1 else 0 end as a_sent_invoice_is_not_a_sale;
-- La regla y el libro dicen lo mismo: toda factura que cuenta como venta y
-- tiene monto tiene su asiento vivo, y ninguna que no cuenta lo tiene.
select 1 / case when not exists (
    select 1 from public.sales_invoices invoice
     where invoice.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
       and (public.sales_invoice_is_sale_internal(invoice.status, invoice.voided_at) and invoice.total > 0)
         is distinct from exists (
           select 1 from public.journal_entries entry
            where entry.tenant_id = invoice.tenant_id
              and entry.source_document_type = 'sales_invoice'
              and entry.source_document_id = invoice.id
              and lower(entry.status) = 'posted'))
  then 1 else 0 end as the_rule_and_the_ledger_agree;
-- Las lecturas de ventas siguen contestando.
select 1 / case when (select count(*) from public.product_units_sold_internal_v1('5443b130-cc28-45af-a420-cd500b288890', 90)) > 0
    and public.business_result_internal('5443b130-cc28-45af-a420-cd500b288890', 3, now()) is not null
  then 1 else 0 end as sales_readers_answer;
