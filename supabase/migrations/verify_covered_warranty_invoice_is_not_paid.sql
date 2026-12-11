-- Read-back for 20261211055500_covered_warranty_invoice_is_not_paid.sql.

select 1 / count(*)::integer as settlement_knows_covered_warranties
from pg_proc
where oid = 'public.recalculate_sales_invoice_settlement(uuid)'::regprocedure
  and pg_get_functiondef(oid) like '%and not v_unpaid_warranty%';

-- Ninguna garantía cubierta en $0 y sin pagos dice «pagada».
select 1 / (case when count(*) = 0 then 1 else 0 end) as no_unpaid_covered_warranty_marked_paid
from public.sales_invoices invoice
join public.mechanic_jobs job
  on job.invoice_id = invoice.id and job.tenant_id = invoice.tenant_id
where job.job_type = 'warranty'
  and job.warranty_outcome = 'covered'
  and lower(invoice.status) in ('paid', 'pagado', 'pagada')
  and coalesce(invoice.total, 0) = 0
  and coalesce(invoice.paid_amount, 0) = 0;
