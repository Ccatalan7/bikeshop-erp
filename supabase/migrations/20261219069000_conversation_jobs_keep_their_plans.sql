-- Las dos lecturas son estables y se ejecutan con RLS como quien consulta.
-- En PostgreSQL 17 su SET impide incorporar el SQL al llamador. RETURN QUERY
-- guarda los planes por conexión incluso al pedir los trabajos desde los hechos.
-- Se conservan la firma, las concesiones, las políticas y el orden de cada lectura.
-- Prueba: conversation_jobs_keep_their_plans.sql
-- Recuperación: rollback_20261219069000_conversation_jobs_keep_their_plans.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

do $guard$
begin
  if exists (
    select from (values
    ('public.conversation_jobs_v1(uuid)','766c313fdb182a31968571f610091d6a','8bf0ef0e1ebd3c5621a30928090a4354'),
    ('public.conversation_job_events_v1(uuid,timestamptz)','0c6db9ccdbd0d0edd7c56b507c76278f','4c8b2c2910c3ccead6f5a75437826d58')
    ) expected(signature, before_hash, after_hash)
    join pg_proc p on p.oid=expected.signature::regprocedure
    where md5(p.prosrc) not in (expected.before_hash,expected.after_hash)
       or p.prosecdef or p.provolatile<>'s'
       or p.proconfig is distinct from array['search_path=public, pg_temp']
  ) then
    raise exception 'Las lecturas de trabajos del chat cambiaron. Revisar antes de continuar.';
  end if;
end
$guard$;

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
language plpgsql
stable
security invoker
set search_path = public, pg_temp
as $$
#variable_conflict use_column
begin
  return query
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
  limit 50;
end;
$$;

create or replace function public.conversation_job_events_v1(
  p_conversation_id uuid,
  p_since timestamptz default null
)
returns table (
  event_id text,
  job_id uuid,
  job_number text,
  kind text,
  label text,
  amount numeric,
  occurred_at timestamptz
)
language plpgsql
stable
security invoker
set search_path = public, pg_temp
as $$
#variable_conflict use_column
begin
  return query
  with chat_jobs as (
    select jobs.job_id, jobs.job_number
    from public.conversation_jobs_v1(p_conversation_id) jobs
  ),
  tenant as (
    select public.user_tenant_id() as id
  ),
  -- Leer las tarjetas sólo después de acotar los avisos. De otro modo
  -- el optimizador puede revisar los permisos de cada mensaje de
  -- presupuesto del taller antes de cruzar sus trabajos con los del chat.
  quote_notices as materialized (
    select n.id, n.tenant_id, n.job_id, n.sent_at, n.message_id
    from public.workshop_customer_notices n
    join chat_jobs on chat_jobs.job_id = n.job_id
    join tenant on tenant.id = n.tenant_id
    where n.kind = 'quote_ready'
      and n.state = 'sent'
      and n.sent_at is not null
      and (p_since is null or n.sent_at >= p_since)
  ),
  events as (
    -- Presupuesto enviado.
    select
      'quote:' || notice.id::text as event_id,
      notice.job_id,
      'quote_sent'::text as kind,
      null::text as label,
      case
        when card.raw_amount ~ '^[0-9]+(\.[0-9]+)?$'
          then (card.raw_amount)::numeric
      end as amount,
      notice.sent_at as occurred_at
    from quote_notices notice
    -- El ID es único. Conservar el hecho aun sin tarjeta visible por RLS.
    left join lateral (
      select m.metadata->>'amount' as raw_amount
      from public.messages m
      where m.id = notice.message_id and m.tenant_id = notice.tenant_id
      limit 1
    ) card on true
    union all
    -- Aprobado, con su canal y su monto.
    select
      'approval:' || approval.id::text,
      approval.job_id,
      case when approval.scope = 'change' then 'change_approved' else 'approved' end,
      public.mechanic_job_approval_channel_label(approval.channel),
      approval.approved_total,
      approval.approved_at
    from public.mechanic_job_approvals approval
    join chat_jobs on chat_jobs.job_id = approval.job_id
    join tenant on tenant.id = approval.tenant_id
    where not (coalesce(approval.evidence->>'backfill', '') = 'true'
               and approval.undone_at is not null)
    union all
    -- La aprobación deshecha queda como su propia línea.
    select
      'approval_undone:' || approval.id::text,
      approval.job_id,
      'approval_undone',
      public.mechanic_job_approval_channel_label(approval.channel),
      approval.approved_total,
      approval.undone_at
    from public.mechanic_job_approvals approval
    join chat_jobs on chat_jobs.job_id = approval.job_id
    join tenant on tenant.id = approval.tenant_id
    where approval.undone_at is not null
      and coalesce(approval.evidence->>'backfill', '') <> 'true'
    union all
    -- Cambio de estado, con el nombre del estado del taller.
    select
      'status:' || timeline.id::text,
      timeline.job_id,
      'status',
      coalesce(status.name, nullif(btrim(timeline.new_value::text), '')),
      null::numeric,
      timeline.created_at
    from public.mechanic_job_timeline timeline
    join chat_jobs on chat_jobs.job_id = timeline.job_id
    join tenant on tenant.id = timeline.tenant_id
    left join public.job_statuses status
      on status.tenant_id = timeline.tenant_id
     and status.code = nullif(btrim(timeline.new_value::text), '')
    where timeline.event_type = 'status_changed'
  )
  -- Los 300 más nuevos, en el orden en que pasaron.
  select recent.*
  from (
    select
      events.event_id,
      events.job_id,
      chat_jobs.job_number,
      events.kind,
      events.label,
      events.amount,
      events.occurred_at
    from events
    join chat_jobs on chat_jobs.job_id = events.job_id
    where events.occurred_at is not null
      and (p_since is null or events.occurred_at >= p_since)
    order by events.occurred_at desc
    limit 300
  ) recent
  order by recent.occurred_at;
end;
$$;

commit;
