-- El siguiente paso de un trabajo viejo sin estado elegido (flujo del
-- trabajo, bloque 1, 2026-12-14).
--
-- Leído en vivo después de 20261215003000: un trabajo de abril figura
-- Terminado sólo en el texto de su estado (`mechanic_jobs.status`), sin el
-- estado elegido (`status_id`). Sin la etapa, el botón le proponía
-- «Diagnosticar». La etapa sale ahora del código, como en el resto de la base
-- (`job_status_default_stage`). Hay otros cinco trabajos viejos con el texto
-- distinto al estado elegido: el botón usa el elegido, que es el que muestra
-- la pantalla, y quedan anotados para revisarlos aparte.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

do $guard$
begin
  if md5((select prosrc from pg_proc
           where oid = 'public.mechanic_job_step_facts_internal(uuid,uuid[])'::regprocedure))
     <> '381fed8483704c69257c6e0cc8765507' then
    raise exception 'Cambió desde que se leyó: mechanic_job_step_facts_internal';
  end if;
end;
$guard$;

create or replace function public.mechanic_job_step_facts_internal(
  p_tenant_id uuid,
  p_job_ids uuid[]
)
returns table (
  job_id uuid,
  status_id uuid,
  status_code text,
  stage text,
  workflow_kind text,
  intake_kind text,
  quotation_status text,
  total numeric,
  approval_id uuid,
  approved_total numeric,
  invoice_id uuid,
  balance numeric,
  quote_sent_at timestamptz,
  quote_total numeric,
  can_message boolean,
  covered_warranty boolean
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select
    job.id,
    job.status_id,
    coalesce(upper(btrim(status.code)), upper(btrim(job.status))),
    -- Un trabajo viejo sin estado elegido toma la etapa de su código.
    coalesce(status.stage,
      public.job_status_default_stage(upper(btrim(job.status)))),
    job.workflow_kind,
    job.intake_kind,
    job.quotation_status,
    coalesce(job.total_cost, 0),
    approval.id,
    approval.approved_total,
    invoice.id,
    case
      when invoice.id is not null
        then greatest(coalesce(invoice.total, 0) - coalesce(invoice.paid_amount, 0), 0)
      when coalesce(job.is_paid, false) then 0
      when job.workflow_kind = 'quotation'
        and coalesce(job.quotation_status, 'pending') in ('rejected', 'expired') then 0
      else coalesce(job.total_cost, 0)
    end,
    quote.sent_at,
    quote.total,
    coalesce(
      public.normalize_whatsapp_phone(customer.phone) ~ '^569[0-9]{8}$'
      and customer.is_active is true
      and coalesce(preference.whatsapp_enabled, true)
      and exists (
        select 1 from public.whatsapp_channels channel
        where channel.tenant_id = job.tenant_id and channel.is_active), false),
    job.workflow_kind = 'warranty'
      and coalesce(job.warranty_outcome, '') = 'covered'
  from public.mechanic_jobs job
  left join public.job_statuses status
    on status.id = job.status_id
   and status.tenant_id = job.tenant_id
  left join public.customers customer
    on customer.id = job.customer_id
   and customer.tenant_id = job.tenant_id
  left join public.customer_workshop_notice_preferences preference
    on preference.tenant_id = job.tenant_id
   and preference.customer_id = job.customer_id
  left join public.sales_invoices invoice
    on invoice.id = job.invoice_id
   and invoice.tenant_id = job.tenant_id
   and lower(coalesce(invoice.status, '')) not in ('cancelled', 'cancelado')
  left join lateral (
    select a.id, a.approved_total
    from public.mechanic_job_approvals a
    where a.tenant_id = job.tenant_id
      and a.job_id = job.id
      and a.undone_at is null
    order by a.approved_at desc, a.created_at desc
    limit 1
  ) approval on true
  left join lateral (
    -- El último presupuesto que salió, por WhatsApp o correo. El total es el
    -- que vio el cliente: el de su última tarjeta de WhatsApp.
    select max(sent.at) as sent_at,
           (array_agg(sent.amount order by sent.at desc)
              filter (where sent.amount is not null))[1] as total
    from (
      select notice.sent_at as at,
             case when message.metadata ->> 'amount' ~ '^[0-9]+([.][0-9]+)?$'
               then (message.metadata ->> 'amount')::numeric end as amount
      from public.workshop_customer_notices notice
      left join public.messages message
        on message.id = notice.message_id
       and message.tenant_id = notice.tenant_id
      where notice.tenant_id = job.tenant_id
        and notice.job_id = job.id
        and notice.kind = 'quote_ready'
        and notice.state = 'sent'
        -- Uno que WhatsApp devolvió no le llegó a nadie.
        and coalesce(message.external_status, '') <> 'failed'
    ) sent
  ) quote on true
  where job.tenant_id = p_tenant_id
    and job.id = any (p_job_ids)
    and job.deleted_at is null;
$$;

revoke all on function public.mechanic_job_step_facts_internal(uuid, uuid[])
  from public, anon, authenticated, service_role;

commit;
