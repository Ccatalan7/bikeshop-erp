-- Verifica 20261218192000_an_expense_knows_its_supplier.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Las piezas existen y son internas.
select 1 / (to_regclass('public.expense_supplier_links') is not null
            and not exists (
              select 1
                from unnest(array['expense_supplier_name_key_internal(text)', 'expense_supplier_match_internal(uuid,text,uuid)',
                                  'expense_only_supplier_attached_internal(public.expenses,public.expenses)',
                                  'link_expense_supplier_internal(uuid,uuid,uuid,text,uuid)',
                                  'link_existing_expense_suppliers_internal(uuid)']) f
                cross join unnest(array['anon', 'authenticated', 'service_role']) r
               where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')))::integer as internas;

-- Los tres lugares que cambiaron dicen lo nuevo.
select 1 / (position('expense_only_supplier_attached_internal' in pg_get_functiondef('public.process_expense_change()'::regprocedure)) > 0
            and position('expense_only_supplier_attached_internal' in pg_get_functiondef('public.complete_expense_row_trace()'::regprocedure)) > 0
            and position('expense_supplier_match_internal' in pg_get_functiondef(
                  'public.apply_bank_reconciliation_actions_without_terminal_settlements(uuid,bigint,text,jsonb)'::regprocedure)) > 0
            and position('supplier_id' in pg_get_functiondef('public.expense_accounting_trace_snapshot(jsonb)'::regprocedure)) > 0)::integer
       as piezas_vivas;

-- Ningún gasto atado quedó con una línea sin contraparte en el asiento del gasto o de sus pagos.
select 1 / (not exists (
  select 1
    from public.expense_supplier_links link
    join public.expenses expense on expense.id = link.expense_id and expense.tenant_id = link.tenant_id
    join public.journal_entries entry
      on entry.tenant_id = expense.tenant_id
     and ((entry.source_module = 'expenses' and entry.source_reference in (expense.expense_number, expense.id::text))
       or (entry.source_module = 'expense_payments'
           and entry.source_reference in (select payment.id::text from public.expense_payments payment where payment.expense_id = expense.id)))
    join public.journal_lines line on line.entry_id = entry.id
   where line.counterparty_party_id is null))::integer as contraparte_completa;

-- Ningún trabajador quedó como proveedor de un gasto atado.
select 1 / (not exists (
  select 1 from public.expense_supplier_links link
   where public.expense_supplier_match_internal(link.tenant_id, link.matched_name, null) is distinct from link.supplier_id))::integer
       as sin_trabajadores;

-- Cada gasto atado tiene un solo asiento contabilizado del gasto.
select 1 / (not exists (
  select 1 from public.expense_supplier_links link
    join public.expenses expense on expense.id = link.expense_id
   where (select count(*) from public.journal_entries entry
           where entry.tenant_id = expense.tenant_id and entry.source_module = 'expenses'
             and entry.source_reference in (expense.expense_number, expense.id::text)) <> 1))::integer as un_asiento;
