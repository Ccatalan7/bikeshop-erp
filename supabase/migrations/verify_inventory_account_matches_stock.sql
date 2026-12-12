-- Read-back for 20261212100000_inventory_account_matches_stock.sql.

-- El taller con tarjeta de costo tiene su regularización cerrada.
select 1 / (case when exists (
    select 1
      from public.inventory_accounting_operations operation
     where operation.document_type = 'inventory_regularization'
       and operation.outcome = 'completed'
  ) and not exists (
    select 1
      from public.inventory_accounting_operations operation
     where operation.document_type = 'inventory_regularization'
       and operation.outcome <> 'completed'
  ) then 1 else 0 end) as regularization_completed;

-- Cada tarjeta termina en el stock de su ficha (el grupo unido, entero).
select 1 / (case when not exists (
    with last_row as (
      select distinct on (ledger.tenant_id, ledger.root_product_id)
             ledger.tenant_id, ledger.root_product_id, ledger.stock_after
        from public.product_cost_ledger ledger
       order by ledger.tenant_id, ledger.root_product_id, ledger.seq desc
    ), members as (
      select ledger.tenant_id, ledger.root_product_id,
             array_agg(distinct ledger.product_id) || ledger.root_product_id as ids
        from public.product_cost_ledger ledger
       group by ledger.tenant_id, ledger.root_product_id
    )
    select 1
      from last_row
      join members using (tenant_id, root_product_id)
      join public.inventory_accounting_operations operation
        on operation.tenant_id = last_row.tenant_id
       and operation.document_type = 'inventory_regularization'
     where last_row.stock_after <> (
       select coalesce(sum(product.stock_quantity), 0)
         from public.products product
        where product.tenant_id = last_row.tenant_id
          and product.id = any(members.ids)
     )
  ) then 1 else 0 end) as every_card_ends_in_its_stock;

-- 1105 vale lo mismo que la bodega a costo promedio, en cada taller regularizado.
select 1 / (case when not exists (
    select 1
      from public.inventory_accounting_operations operation
     where operation.document_type = 'inventory_regularization'
       and abs(
         (select coalesce(sum(line.debit_amount - line.credit_amount), 0)
            from public.journal_lines line
            join public.journal_entries entry
              on entry.id = line.entry_id
             and entry.tenant_id = line.tenant_id
           where line.tenant_id = operation.tenant_id
             and line.account_code = '1105'
             and entry.status = 'posted')
         -
         (select coalesce(sum(last_row.value_after), 0)
            from (
              select distinct on (ledger.root_product_id) ledger.value_after
                from public.product_cost_ledger ledger
               where ledger.tenant_id = operation.tenant_id
               order by ledger.root_product_id, ledger.seq desc
            ) last_row)
       ) > 1
  ) then 1 else 0 end) as account_1105_equals_stock_value;

-- Los asientos de la regularización cuadran.
select 1 / (case when not exists (
    select 1
      from public.journal_entries entry
      left join public.journal_lines line
        on line.entry_id = entry.id
       and line.tenant_id = entry.tenant_id
     where entry.source_module = 'inventory_regularization'
     group by entry.id, entry.total_debit, entry.total_credit
    having abs(coalesce(sum(line.debit_amount), 0) - coalesce(sum(line.credit_amount), 0)) > 0.01
        or abs(coalesce(sum(line.debit_amount), 0) - entry.total_debit) > 0.01
  ) then 1 else 0 end) as regularization_entries_balance;
