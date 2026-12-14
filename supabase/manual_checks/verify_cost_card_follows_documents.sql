-- Read-back de 20261214130000_cost_card_follows_documents: una fila con 1.
-- Falla si una compra entra a otro costo que el de su documento, si la bodega
-- y la cuenta 1105 no calzan o si el cierre de la madrugada no está puesto.
select 1 / (case when
    -- Cada compra en la tarjeta, al precio de su línea por lo que cobra su
    -- documento.
    not exists (
      select 1
        from public.product_cost_ledger ledger
        join public.purchase_invoices invoice
          on invoice.tenant_id = ledger.tenant_id
         and invoice.id = ledger.document_id
       where ledger.movement_type = 'purchase_invoice'
         and ledger.cost_source = 'purchase'
         and exists (
           select 1 from public.purchase_invoice_lines line
            where line.tenant_id = ledger.tenant_id
              and line.purchase_invoice_id = invoice.id
              and line.product_id = ledger.product_id
         )
         and abs(
           ledger.unit_cost - (
             select sum(line.net_amount) / nullif(sum(line.quantity), 0)
               from public.purchase_invoice_lines line
              where line.tenant_id = ledger.tenant_id
                and line.purchase_invoice_id = invoice.id
                and line.product_id = ledger.product_id
           ) * invoice.subtotal / (
             select nullif(sum(line.net_amount), 0)
               from public.purchase_invoice_lines line
              where line.tenant_id = ledger.tenant_id
                and line.purchase_invoice_id = invoice.id
                and line.line_kind = 'item'
                and line.net_amount > 0
           )
         ) > 0.01
    )
    -- La bodega y la cuenta, en los talleres con su regularización.
    and not exists (
      select 1
        from (
          select distinct operation.tenant_id
            from public.inventory_accounting_operations operation
           where operation.document_type = 'inventory_regularization'
        ) tenant
       where abs(
         (select coalesce(sum(last_row.value_after), 0)
            from (
              select distinct on (ledger.root_product_id) ledger.value_after
                from public.product_cost_ledger ledger
               where ledger.tenant_id = tenant.tenant_id
               order by ledger.root_product_id, ledger.seq desc
            ) last_row)
         - (select coalesce(sum(line.debit_amount - line.credit_amount), 0)
              from public.journal_lines line
              join public.journal_entries entry
                on entry.id = line.entry_id
               and entry.tenant_id = line.tenant_id
             where line.tenant_id = tenant.tenant_id
               and line.account_code = '1105'
               and entry.status = 'posted')
       ) >= 1
    )
    and to_regprocedure('private.inventory_account_gaps_v1(uuid)') is not null
    and to_regprocedure('private.settle_inventory_cost_v1(uuid)') is not null
    and exists (
      select 1 from pg_trigger
       where tgname = 'zz_product_cost_ledger_receipt' and tgenabled = 'O'
    )
    and exists (
      select 1 from cron.job
       where jobname = 'vinabike_inventory_cost_settlement' and active
    )
  then 1 else 0 end) as cost_card_follows_documents;
