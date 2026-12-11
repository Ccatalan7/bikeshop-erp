-- El respaldo en $0 de una garantía cubierta nunca queda «pagado».
--
-- El recálculo marca pagada una factura con saldo 0 si su crédito alcanza el
-- total. Con total 0 eso se cumple sin un peso de por medio. En una garantía
-- aceptada cuando el trabajo ya estaba Terminado, la factura interna quedaba
-- «pagada» y `transition_mechanic_job_status` la leía como evidencia de pago:
-- el trabajo no se podía entregar. Aceptada antes de Terminado no pasaba,
-- porque ese camino confirma la factura dentro de otro disparador y no
-- recalcula. Cualquier otra factura en $0 sigue como estaba.

CREATE OR REPLACE FUNCTION public.recalculate_sales_invoice_settlement(p_invoice_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare v_invoice public.sales_invoices%rowtype;v_paid numeric;v_credit numeric;v_refunded numeric;v_net_paid numeric;v_effective numeric;v_balance numeric;v_customer_credit numeric;v_status text;v_unpaid_warranty boolean;
begin
 select * into v_invoice from public.sales_invoices where id=p_invoice_id for update;if not found then return;end if;
 select public.clp_round(coalesce(sum(amount),0))into v_paid from public.sales_payments where invoice_id=p_invoice_id and deleted_at is null;
 select public.clp_round(coalesce(sum(total_amount),0))into v_credit from public.sales_credit_notes where sales_invoice_id=p_invoice_id and status='posted';
 select public.clp_round(coalesce(sum(amount),0))into v_refunded from public.sales_customer_refunds where sales_invoice_id=p_invoice_id and status='posted';
 v_net_paid:=greatest(v_paid-v_refunded,0);v_effective:=greatest(public.clp_round(v_invoice.total)-v_credit,0);v_balance:=greatest(v_effective-v_net_paid,0);v_customer_credit:=greatest(v_net_paid-v_effective,0);
 -- El respaldo en $0 de una garantía cubierta no lo paga nadie. Con crédito
 -- 0 >= total 0 quedaba «pagada», y la guardia de garantías lee ese estado
 -- como un pago y rechaza la entrega del trabajo (PG-00749, 2026-12-09).
 v_unpaid_warranty:=v_paid=0 and v_credit=0 and public.clp_round(v_invoice.total)=0 and exists(select 1 from public.mechanic_jobs job where job.tenant_id=v_invoice.tenant_id and job.invoice_id=v_invoice.id and job.job_type='warranty'and job.warranty_outcome='covered');
 if lower(v_invoice.status)in('cancelled','cancelado','cancelada','anulado','anulada')then v_status:=v_invoice.status;
 elsif lower(v_invoice.status)in('draft','borrador')then v_status:=v_invoice.status;
 elsif v_balance=0 and(v_paid>0 or(v_credit>=public.clp_round(v_invoice.total)and not v_unpaid_warranty))then v_status:='paid';elsif v_net_paid>0 then v_status:='confirmed';else v_status:=case when lower(v_invoice.status)in('paid','pagado','pagada')then'confirmed'else v_invoice.status end;end if;
 update public.sales_invoices set paid_amount=v_paid,refunded_amount=v_refunded,credited_amount=v_credit,balance=v_balance,customer_credit_balance=v_customer_credit,status=v_status,updated_at=now()where id=p_invoice_id;
 perform public.sync_invoice_status_to_job(p_invoice_id);
end;$function$;

-- Las que ya quedaron así vuelven a «confirmada» por la misma regla.
do $repair$
declare
  v_invoice_id uuid;
begin
  for v_invoice_id in
    select invoice.id
      from public.sales_invoices invoice
      join public.mechanic_jobs job
        on job.invoice_id = invoice.id
       and job.tenant_id = invoice.tenant_id
     where job.job_type = 'warranty'
       and job.warranty_outcome = 'covered'
       and lower(invoice.status) in ('paid', 'pagado', 'pagada')
       and public.clp_round(invoice.total) = 0
       and coalesce(invoice.paid_amount, 0) = 0
  loop
    perform public.recalculate_sales_invoice_settlement(v_invoice_id);
  end loop;
end;
$repair$;
