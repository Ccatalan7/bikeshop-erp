-- B2.1 del plan del ciclo del trabajo (R-27): los trabajos de un chat en una
-- sola lectura. Hoy el chat lee sólo su vínculo principal, que en 79 de 99
-- chats de WhatsApp es el cliente; sus trabajos quedan en
-- `conversation_contexts` como datos de búsqueda, y el nombre del vínculo se
-- arma con la página cargada («Trabajo ce919e58» si el trabajo no está ahí).
--
-- `conversation_jobs_v1` devuelve, por chat:
--   * los trabajos vinculados en `conversation_contexts`, en cualquier etapa;
--   * los trabajos abiertos del cliente del chat que todavía no están
--     vinculados (al 2026-12-07 eran 4, de un solo cliente): una lectura no
--     esconde datos.
-- Cada fila trae el número, el estado con su etapa (B0.1), la bici, el
-- cliente, la aprobación vigente (B1.1), el total, lo pagado y el saldo con la misma
-- regla de la tabla del taller: la factura si existe; si no, el total del
-- trabajo, pagado entero sólo si el trabajo está marcado pagado.
--
-- Sólo lee: es `security invoker`, así que cada tabla responde con su RLS, y
-- el chat tiene que ser del taller de quien llama. Nada visible cambia con
-- esta migración: la franja del chat que la usa llega con B2.2.

create or replace function public.conversation_jobs_v1(p_conversation_id uuid)
returns table (
  job_id uuid,
  job_number text,
  is_primary boolean,
  linked boolean,
  linked_at timestamptz,
  is_open boolean,
  status_id uuid,
  status_code text,
  status_name text,
  status_color text,
  stage text,
  bike_label text,
  bike_count integer,
  workflow_kind text,
  quotation_status text,
  job_total numeric,
  invoice_id uuid,
  invoice_number text,
  invoice_status text,
  total numeric,
  paid numeric,
  balance numeric,
  approval_id uuid,
  approval_scope text,
  approval_channel text,
  approved_total numeric,
  approved_at timestamptz,
  arrival_date timestamptz,
  updated_at timestamptz,
  customer_id uuid,
  customer_name text,
  customer_phone text
)
language sql
stable
security invoker
set search_path = public, pg_temp
as $$
  with conversation as (
    select c.id, c.tenant_id
    from public.conversations c
    where c.id = p_conversation_id
      and c.tenant_id = public.user_tenant_id()
  ),
  contexts as (
    select cc.context_type, cc.context_id, cc.is_primary, cc.added_at
    from public.conversation_contexts cc
    join conversation
      on conversation.id = cc.conversation_id
     and conversation.tenant_id = cc.tenant_id
  ),
  -- El cliente del chat: su vínculo principal; si no, el de la conexión de
  -- WhatsApp; si el principal es un trabajo, el cliente de ese trabajo.
  chat_customer as (
    select coalesce(
      (select ctx.context_id from contexts ctx
        where ctx.is_primary and ctx.context_type = 'customer'
        limit 1),
      (select binding.customer_id
         from public.whatsapp_conversation_bindings binding
         join conversation
           on conversation.id = binding.conversation_id
          and conversation.tenant_id = binding.tenant_id
        where binding.customer_id is not null
        limit 1),
      (select job.customer_id
         from contexts ctx
         join conversation on true
         join public.mechanic_jobs job
           on job.id = ctx.context_id
          and job.tenant_id = conversation.tenant_id
        where ctx.is_primary and ctx.context_type = 'job'
        limit 1)
    ) as customer_id
  ),
  linked_jobs as (
    select ctx.context_id as job_id,
           bool_or(coalesce(ctx.is_primary, false)) as is_primary,
           max(ctx.added_at) as linked_at
    from contexts ctx
    where ctx.context_type = 'job'
    group by ctx.context_id
  ),
  customer_open_jobs as (
    select job.id as job_id
    from public.mechanic_jobs job
    join conversation on conversation.tenant_id = job.tenant_id
    join chat_customer on chat_customer.customer_id = job.customer_id
    left join public.job_statuses status
      on status.id = job.status_id
     and status.tenant_id = job.tenant_id
    where job.deleted_at is null
      and coalesce(status.stage, '') <> 'cerrado'
      and not exists (
        select 1 from linked_jobs linked where linked.job_id = job.id
      )
  ),
  candidates as (
    select linked.job_id, linked.is_primary, true as linked, linked.linked_at
    from linked_jobs linked
    union all
    select open_job.job_id, false, false, null::timestamptz
    from customer_open_jobs open_job
  )
  select
    job.id,
    job.job_number,
    candidates.is_primary,
    candidates.linked,
    candidates.linked_at,
    coalesce(status.stage, '') <> 'cerrado',
    job.status_id,
    coalesce(status.code, job.status),
    status.name,
    status.color,
    status.stage,
    coalesce(
      nullif(btrim(coalesce(bike.brand, '') || ' ' || coalesce(bike.model, '')), ''),
      nullif(btrim(coalesce(first_bike.brand, '') || ' ' || coalesce(first_bike.model, '')), ''),
      nullif(btrim(coalesce(subject.name, '')), ''),
      nullif(btrim(coalesce(job.subject_notes, '')), '')
    ),
    greatest(
      coalesce(bikes.bike_count, 0),
      case when job.bike_id is not null then 1 else 0 end
    )::integer,
    job.workflow_kind,
    job.quotation_status,
    coalesce(job.total_cost, 0),
    invoice.id,
    invoice.invoice_number,
    invoice.status,
    amounts.total,
    amounts.paid,
    greatest(amounts.total - amounts.paid, 0),
    approval.id,
    approval.scope,
    approval.channel,
    approval.approved_total,
    approval.approved_at,
    job.arrival_date,
    job.updated_at,
    job.customer_id,
    customer.name,
    customer.phone
  from candidates
  join conversation on true
  join public.mechanic_jobs job
    on job.id = candidates.job_id
   and job.tenant_id = conversation.tenant_id
   and job.deleted_at is null
  left join public.job_statuses status
    on status.id = job.status_id
   and status.tenant_id = job.tenant_id
  left join public.customers customer
    on customer.id = job.customer_id
   and customer.tenant_id = job.tenant_id
  left join public.bikes bike
    on bike.id = job.bike_id
   and bike.tenant_id = job.tenant_id
  left join lateral (
    select count(*)::integer as bike_count,
           (array_agg(job_bike.bike_id order by job_bike.order_index, job_bike.created_at))[1]
             as first_bike_id
    from public.mechanic_job_bikes job_bike
    where job_bike.job_id = job.id
      and job_bike.tenant_id = job.tenant_id
  ) bikes on true
  left join public.bikes first_bike
    on bike.id is null
   and first_bike.id = bikes.first_bike_id
   and first_bike.tenant_id = job.tenant_id
  left join public.job_subjects subject
    on subject.id = job.subject_id
   and subject.tenant_id = job.tenant_id
  left join public.sales_invoices invoice
    on invoice.id = job.invoice_id
   and invoice.tenant_id = job.tenant_id
  cross join lateral (
    select
      coalesce(invoice.total, job.total_cost, 0) as total,
      coalesce(
        invoice.paid_amount,
        case
          when invoice.id is null and coalesce(job.is_paid, false)
            then coalesce(job.total_cost, 0)
          else 0
        end
      ) as paid
  ) amounts
  left join lateral (
    select a.id, a.scope, a.channel, a.approved_total, a.approved_at
    from public.mechanic_job_approvals a
    where a.tenant_id = job.tenant_id
      and a.job_id = job.id
      and a.undone_at is null
    order by a.approved_at desc, a.created_at desc
    limit 1
  ) approval on true
  order by
    candidates.is_primary desc,
    (coalesce(status.stage, '') <> 'cerrado') desc,
    job.updated_at desc nulls last
  limit 50
$$;

comment on function public.conversation_jobs_v1(uuid) is
  'Los trabajos de un chat (B2.1, R-27): los vinculados y los abiertos del cliente, con estado, etapa, bici, cliente, aprobación vigente, total, pagado y saldo como en la tabla del taller.';

revoke all on function public.conversation_jobs_v1(uuid) from public, anon;
grant execute on function public.conversation_jobs_v1(uuid) to authenticated;
