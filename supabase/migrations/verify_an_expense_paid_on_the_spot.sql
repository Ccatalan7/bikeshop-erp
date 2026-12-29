-- Las descripciones dicen dónde está el pago de un gasto (20261229235500).
select 1/(case when obj_description('public.expenses'::regclass, 'pg_class') like '%amount_paid, paid_at%'
  and obj_description('public.expense_payments'::regclass, 'pg_class') like '%No están todos%'
  and obj_description('public.purchase_payments'::regclass, 'pg_class') like '%se mira también expenses%' then 1 else 0 end) as se_sabe_donde_esta_el_pago;
-- Y es cierto: hay gastos pagados sin fila propia, y todos dicen cuánto y cuándo.
select 1/(case when not exists (select from public.expenses e
  where e.posting_status = 'posted' and e.payment_status = 'paid'
    and not exists (select from public.expense_payments p where p.expense_id = e.id)
    and (e.paid_at is null or e.amount_paid is distinct from e.total_amount)) then 1 else 0 end) as lo_dicen_todos;
