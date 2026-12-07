-- Volver atrás de 20261207121000_conversation_job_events_skip_corrected_backfill.sql (B2.3).
-- Definición de producción leída con pg_get_functiondef el 2026-12-07 antes de
-- desplegarla: vuelve a dar línea a un relleno corregido. Se copia a una
-- migración nueva y se despliega con su --verify.

CREATE OR REPLACE FUNCTION public.conversation_job_events_v1(p_conversation_id uuid, p_since timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS TABLE(event_id text, job_id uuid, job_number text, kind text, label text, amount numeric, occurred_at timestamp with time zone)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with chat_jobs as (
    select jobs.job_id, jobs.job_number
    from public.conversation_jobs_v1(p_conversation_id) jobs
  ),
  tenant as (
    select public.user_tenant_id() as id
  ),
  events as (
    -- Presupuesto enviado.
    select
      'quote:' || notice.id::text as event_id,
      notice.job_id,
      'quote_sent'::text as kind,
      null::text as label,
      case
        when card.metadata->>'amount' ~ '^[0-9]+(\.[0-9]+)?$'
          then (card.metadata->>'amount')::numeric
      end as amount,
      notice.sent_at as occurred_at
    from public.workshop_customer_notices notice
    join chat_jobs on chat_jobs.job_id = notice.job_id
    join tenant on tenant.id = notice.tenant_id
    left join public.messages card
      on card.id = notice.message_id
     and card.tenant_id = notice.tenant_id
    where notice.kind = 'quote_ready'
      and notice.state = 'sent'
      and notice.sent_at is not null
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
  order by recent.occurred_at
$function$
;
