-- Ninguna de las cinco depende del idioma de la base para separar los miles.
select 1 / (case when count(*) = 5
    and bool_and(p.prosrc !~ '[09]G[09]')
    and bool_and(p.prosrc ~ '''FM999,999(,999,990)?''\), '','', ''\.''\)')
  then 1 else 0 end) as con_punto
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in (
    'create_expense_erp_notification',
    'create_online_order_erp_notification',
    'create_online_order_paid_erp_notification',
    'create_sales_payment_erp_notification',
    'assistant_reference_rows_internal_v1'
  );

-- Y así se lee.
select 1 / (case when replace(to_char(round(1234567.4), 'FM999,999,999,990'), ',', '.') = '1.234.567' then 1 else 0 end) as se_lee;
