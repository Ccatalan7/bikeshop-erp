-- Sólo lectura. Ninguna de las dos listas cuenta una factura enviada como deuda.
select 1 / (
    prosrc like '%b.status in (''confirmed'',''overdue'',''paid'')) as collectible%'
    and prosrc not like '%(''sent'',''confirmed'',''overdue'',''paid'')%'
    and not prosecdef
  )::integer as invoices_owe_what_is_posted
from pg_proc
where oid = to_regprocedure('public.sales_invoice_page_v1(jsonb)');

select 1 / (
    prosrc like '%where state in (''confirmed'',''overdue'') and balance>0.5%'
    and prosrc not like '%state in (''sent'',%'
    and not prosecdef
  )::integer as customers_owe_what_is_posted
from pg_proc
where oid = to_regprocedure('public.customer_directory_page_v1(jsonb)');
