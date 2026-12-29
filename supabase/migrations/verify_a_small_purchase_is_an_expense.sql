-- Las descripciones dicen dónde queda una compra chica (20261229235000).
select 1/(case when obj_description('public.expenses'::regclass, 'pg_class') like '%compras chicas de repuestos%'
  and obj_description('public.purchase_payments'::regclass, 'pg_class') like '%expense_payments%'
  and obj_description('public.expense_payments'::regclass, 'pg_class') like '%purchase_payments%'
  and obj_description('public.purchase_invoices'::regclass, 'pg_class') like '%expenses%' then 1 else 0 end) as se_miran_las_dos;
