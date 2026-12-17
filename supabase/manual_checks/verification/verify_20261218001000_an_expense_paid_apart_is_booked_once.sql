-- Ningún gasto con su pago aparte descuenta además la cuenta (20261218001000).
select 1 / case when pg_get_functiondef('public.create_expense_journal_entry_untraced(uuid)'::regprocedure) like '%from public.expense_payments payment%'
  then 1 else 0 end as regla;

select 1 / case when not exists (
    select 1 from public.expenses x
      join public.journal_entries e on e.tenant_id = x.tenant_id and e.source_module = 'expenses' and e.source_reference = x.expense_number and e.status = 'posted'
      join public.journal_lines l on l.tenant_id = e.tenant_id and l.entry_id = e.id and l.credit_amount > 0
      join public.accounts a on a.tenant_id = l.tenant_id and a.id = l.account_id and a.type = 'asset'
     where exists (select 1 from public.expense_payments p where p.tenant_id = x.tenant_id and p.expense_id = x.id))
  then 1 else 0 end as ninguno_dos_veces;
