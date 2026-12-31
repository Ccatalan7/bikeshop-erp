-- Vuelta atrás de 20261231530000_two_dead_job_writers_leave.sql: las dos funciones, tal como estaban.
begin;

CREATE OR REPLACE FUNCTION public.migrate_job_statuses()
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_count int := 0;
  v_job record;
  v_status_id uuid;
begin
  -- First, seed job statuses for all existing tenants that don't have them
  for v_job in (select distinct tenant_id from mechanic_jobs) loop
    perform public.seed_job_statuses_for_tenant(v_job.tenant_id);
  end loop;

  -- Now update all mechanic_jobs to set status_id based on status text
  for v_job in (
    select id, tenant_id, status from mechanic_jobs where status_id is null
  ) loop
    select id into v_status_id
    from job_statuses
    where tenant_id = v_job.tenant_id
      and code = v_job.status
    limit 1;

    if v_status_id is not null then
      update mechanic_jobs set status_id = v_status_id where id = v_job.id;
      v_count := v_count + 1;
    end if;
  end loop;

  return format('✓ Migrated %s jobs to use status_id', v_count);
end;
$function$;
revoke all on function public.migrate_job_statuses() from public, anon, authenticated;
grant execute on function public.migrate_job_statuses() to service_role;

CREATE OR REPLACE FUNCTION public.mark_whatsapp_job_quote_sent(p_job_id uuid, p_external_message_id text DEFAULT NULL::text, p_payload jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_job record;
  v_status_id uuid;
begin
  select * into v_job
  from public.mechanic_jobs
  where id = p_job_id;

  if not found then
    raise exception 'Job not found: %', p_job_id;
  end if;

  select id into v_status_id
  from public.job_statuses
  where tenant_id = v_job.tenant_id
    and code = 'ESPERANDO_APROBACION'
    and is_active = true
  order by sort_order
  limit 1;

  update public.mechanic_jobs
  set status = coalesce(
        case
          when v_status_id is not null then 'ESPERANDO_APROBACION'
          else status
        end,
        status
      ),
      status_id = coalesce(v_status_id, status_id),
      diagnostic_sent_at = coalesce(diagnostic_sent_at, now()),
      requires_approval = true,
      updated_at = now()
  where id = p_job_id;

  perform public.log_mechanic_job_timeline(
    p_job_id,
    'whatsapp_quote_sent',
    null,
    p_external_message_id,
    'Quote sent to customer via WhatsApp'
  );

  return jsonb_build_object(
    'job_id', p_job_id,
    'status_code', case when v_status_id is not null then 'ESPERANDO_APROBACION' else v_job.status end,
    'diagnostic_sent_at', now(),
    'external_message_id', p_external_message_id,
    'payload', p_payload
  );
end;
$function$;
revoke all on function public.mark_whatsapp_job_quote_sent(uuid,text,jsonb) from public, anon, authenticated;

commit;
