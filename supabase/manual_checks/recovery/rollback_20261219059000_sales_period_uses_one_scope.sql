-- Vuelta atrás de 20261219059000_sales_period_uses_one_scope.sql

begin;
set local lock_timeout = '5s';

do $sync$
declare
  signature constant regprocedure :=
    'public.assistant_analyze_sales_period_v2(text,text,text,text,text,text)'::regprocedure;
  definition text := pg_get_functiondef(signature);
  before_sql constant text := $from$      case
        when public.sales_invoice_state_internal(invoice.status, invoice.voided_at) = 'cancelled' then 'cancelled'
        when public.sales_invoice_state_internal(invoice.status, invoice.voided_at) = 'paid'
          or coalesce(invoice.balance, 0) <= 0 then 'paid'
        else 'open' end normalized_status
    from public.sales_invoices invoice
    where invoice.tenant_id = v_authority.tenant_id
      and public.sales_invoice_state_internal(invoice.status, invoice.voided_at) <> 'draft'$from$;
  after_sql constant text := $to$      case
        when lower(coalesce(invoice.status, '')) in (
          'cancelled','cancelado','cancelada','anulado','anulada'
        ) then 'cancelled'
        when lower(coalesce(invoice.status, '')) in ('paid','pagado','pagada')
          or coalesce(invoice.balance, 0) <= 0 then 'paid'
        else 'open' end normalized_status
    from public.sales_invoices invoice
    where invoice.tenant_id = v_authority.tenant_id
      and lower(coalesce(invoice.status, '')) not in ('draft','borrador')$to$;
begin
  if length(definition) - length(replace(definition, before_sql, '')) = length(before_sql)
     and strpos(definition, after_sql) = 0 then
    execute replace(definition, before_sql, after_sql);
  elsif strpos(definition, before_sql) > 0
     or length(definition) - length(replace(definition, after_sql, '')) <> length(after_sql) then
    raise exception 'Cambió %, revisar antes de continuar', signature;
  end if;
end;
$sync$;

commit;
