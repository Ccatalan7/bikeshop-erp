-- Lo que debe un cliente es uno solo, también para quien repasa los chats (2026-12-29, R-235).
--
-- El repaso de chats sumaba el saldo de toda factura sin fecha de anulación: contaba las anuladas que sólo lo
-- dicen en su estado (36) y las enviadas sin asiento. A Claude le llegaba que 28
-- clientes debían; deben 11. En la ficha del trabajo, una factura anulada salía «emitida, con saldo».
-- Desde ahora las tres lecturas usan la regla de venta de siempre (`sales_invoice_state_internal`).
--
-- De paso, `supplier_credit_sums_internal` pregunta el taller una vez y no por fila (R-134).
--
-- Cada función se toma viva y se le cambia sólo su frase: si la frase no está exactamente una vez, se detiene.
begin;
set local lock_timeout = '5s';

create function pg_temp.swap(p_function regprocedure, p_old text, p_new text) returns void language plpgsql as $$
declare
  source text := pg_get_functiondef(p_function);
begin
  if (length(source) - length(replace(source, p_old, ''))) / length(p_old) <> 1 then
    raise exception '% no trae una sola vez: %', p_function, p_old;
  end if;
  execute replace(source, p_old, p_new);
end
$$;

select pg_temp.swap('public.redeem_chat_review(uuid,text)',
  $q$and invoice.voided_at is null
                    and invoice.status <> 'draft'$q$,
  $q$and public.sales_invoice_is_sale_internal(invoice.status, invoice.voided_at)$q$);

select pg_temp.swap('public.chat_review_job_card_internal(public.mechanic_jobs)',
  $q$when invoice.voided_at is not null then 'anulada'$q$,
  $q$when public.sales_invoice_state_internal(invoice.status, invoice.voided_at) = 'cancelled' then 'anulada'$q$);
select pg_temp.swap('public.chat_review_job_card_internal(public.mechanic_jobs)',
  $q$when invoice.status = 'draft' then 'borrador'$q$,
  $q$when public.sales_invoice_state_internal(invoice.status, invoice.voided_at) = 'draft' then 'borrador'$q$);
select pg_temp.swap('public.chat_review_job_card_internal(public.mechanic_jobs)',
  $q$'saldo', invoice.balance,$q$,
  $q$'saldo', case when public.sales_invoice_state_internal(invoice.status, invoice.voided_at) <> 'cancelled'
                  then invoice.balance end,$q$);

select pg_temp.swap('public.chat_review_lookup(uuid,text,jsonb)',
  $q$when coalesce(job.is_paid, false) then 'pagado'$q$,
  $q$when coalesce(job.is_paid, false) then 'pagado'
                          when exists (
                            select 1 from public.sales_invoices void
                             where void.id = job.invoice_id and void.tenant_id = job.tenant_id
                               and public.sales_invoice_state_internal(void.status, void.voided_at) = 'cancelled')
                            then 'factura anulada'$q$);
select pg_temp.swap('public.chat_review_lookup(uuid,text,jsonb)',
  $q$and i.voided_at is null$q$,
  $q$and public.sales_invoice_state_internal(i.status, i.voided_at) <> 'cancelled'$q$);
select pg_temp.swap('public.chat_review_lookup(uuid,text,jsonb)',
  $q$'saldo', nullif(sale.balance, 0),$q$,
  $q$'saldo', case when public.sales_invoice_is_sale_internal(sale.status, sale.voided_at)
                          then nullif(sale.balance, 0) end,$q$);

select pg_temp.swap('public.supplier_credit_sums_internal(uuid)',
  $q$a.tenant_id = public.user_tenant_id()$q$, $q$a.tenant_id = (select public.user_tenant_id())$q$);

commit;
