-- B6.2: cada recordatorio de retiro se mira solo (corrige 20261209100000).
--
-- Con la primera versión, el de los 10 días salía sólo si había salido (o
-- quedado en sombra) el de los 3, y el de 30 sólo después del de 10. Dos
-- casos quedaban sin recordatorio justo cuando más falta hace:
-- - el cliente escribió «paso el viernes» el día 2, el de los 3 días se
--   calló por eso, y la bici seguía en el local el día 10;
-- - una bici lista desde antes de que existieran los recordatorios.
-- Cada vez se juzga sola: la bici sigue en Para retirar y el cliente no
-- escribió en los últimos 3 días.
--
-- Leído al aplicar la primera (2026-12-09 07:23): ningún recordatorio por
-- venir, porque ninguna bici avisada como lista en 31 días sigue sin retirar
-- y ningún presupuesto de los últimos 4 días sigue pendiente.

create or replace function public.workshop_notice_reminders_due_internal(
  p_tenant_id uuid,
  p_since timestamptz,
  p_until timestamptz
)
returns table (
  tenant_id uuid,
  kind text,
  occurrence smallint,
  source_id uuid,
  job_id uuid,
  due_at timestamptz
)
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  -- Los recordatorios que vencen entre [p_since] y [p_until] y todavía no
  -- tienen su fila. Un trabajo que ya siguió de largo no entra: no hay nada
  -- que recordar. Cada vez se mira sola: la de los 10 días no espera a que
  -- haya salido la de los 3. La misma lista arma los recordatorios y le dice
  -- a la pasada cuándo volver (`workshop_notices_next_due_internal`).
  with tenant as (
    select tenant.id as tenant_id, settings.started_at
      from public.tenants tenant
      cross join lateral public.workshop_notice_settings_internal(tenant.id) settings
     where (p_tenant_id is null or tenant.id = p_tenant_id)
       and settings.started_at is not null
       and settings.whatsapp_enabled
       and public.workshop_notice_reminders_mode_internal(tenant.id) <> 'off'
  ), plan(kind, occurrence, source_kind, after) as (
    values ('quote_reminder', 1::smallint, 'quote_ready', interval '2 days'),
           ('pickup_reminder', 1::smallint, 'ready', interval '3 days'),
           ('pickup_reminder', 2::smallint, 'ready', interval '10 days'),
           ('pickup_reminder', 3::smallint, 'ready', interval '30 days')
  )
  select source.tenant_id, plan.kind, plan.occurrence, source.id, source.job_id,
         source.sent_at + plan.after
    from tenant
    join public.workshop_customer_notices source on source.tenant_id = tenant.tenant_id
    join plan on plan.source_kind = source.kind
    join public.mechanic_jobs job on job.id = source.job_id and job.tenant_id = source.tenant_id
   where source.channel = 'whatsapp'
     and source.state = 'sent'
     and source.occurrence = 1
     and source.sent_at >= tenant.started_at
     and source.sent_at + plan.after > p_since
     and source.sent_at + plan.after <= p_until
     and not exists (
       select 1 from public.workshop_customer_notices done
        where done.tenant_id = source.tenant_id
          and done.job_id = source.job_id
          and done.kind = plan.kind
          and done.channel = 'whatsapp'
          and done.occurrence = plan.occurrence)
     and public.workshop_notice_stale_reason_internal(plan.kind, job) is null;
$$;

revoke all on function public.workshop_notice_reminders_due_internal(uuid, timestamptz, timestamptz)
  from public, anon, authenticated;
