-- B6.1 del ciclo del trabajo: «lista para retiro» sale al pasar a Terminado
-- (docs/architecture/ciclo-del-trabajo-por-etapas.md).
--
-- Hasta aquí el aviso de la bici lista salía al pasar a un estado que termina
-- el trabajo, a `FINALIZADO` o a `PROBADO`. El dueño: «probado es que
-- nosotros hacemos control de calidad y probamos las bicicletas antes de
-- entregarlas (muchas veces)»; en las etapas Probado está con En Curso, en el
-- taller. Desde aquí el momento es entrar a la etapa Para retirar (Terminado,
-- o un estado que termina el trabajo), nunca Retiro sin servicio, que no es
-- «lista» y espera su propio aviso.
--
-- En 90 días hubo 5 pasos a Probado y 142 a Terminado; 3 avisos salieron de
-- Probado. Uno de ellos, PG-00674, mostró el otro error: el aviso se omitió
-- porque el trabajo volvió a En Curso al minuto (`job_moved_on`), y como hay
-- una fila por trabajo, tipo y canal, el Terminado del día siguiente ya no
-- avisó. Un falso comienzo ya no bloquea el momento de verdad: la fila
-- omitida por `job_moved_on` se rearma con el momento nuevo («lista» y
-- «entregada»; la recepción pasa una vez y el presupuesto tiene su propio
-- camino). Lo que salió, o se omitió por otra razón, sigue valiendo una vez.

create or replace function public.workshop_notice_ready_status_internal(
  p_tenant_id uuid,
  p_status_id uuid,
  p_code text,
  p_stage text,
  p_triggers_completion boolean
)
returns boolean
language sql
stable
set search_path = pg_catalog, public
as $$
  -- La bici está lista para retirar: un estado que termina el trabajo, o la
  -- etapa Para retirar, salvo Retiro sin servicio.
  select coalesce(p_triggers_completion, false)
      or upper(btrim(coalesce(p_code, ''))) = 'FINALIZADO'
      or (
        upper(btrim(coalesce(p_code, ''))) <> 'RETIRO_SIN_SERVICIO'
        and coalesce(
              p_stage,
              (select status.stage
                 from public.job_statuses status
                where status.id = p_status_id
                  and status.tenant_id = p_tenant_id)
            ) = 'para_retirar'
      );
$$;

revoke all on function public.workshop_notice_ready_status_internal(uuid, uuid, text, text, boolean)
  from public, anon, authenticated;

create or replace function public.workshop_notice_rearms_internal(
  p_kind text,
  p_state text,
  p_reason text,
  p_old_source_at timestamptz,
  p_new_source_at timestamptz
)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  -- Un aviso omitido porque el trabajo siguió de largo se vuelve a armar
  -- cuando el mismo momento pasa de nuevo, más tarde.
  select p_kind in ('ready', 'delivered')
     and p_state = 'skipped'
     and p_reason = 'job_moved_on'
     and p_old_source_at < p_new_source_at;
$$;

revoke all on function public.workshop_notice_rearms_internal(text, text, text, timestamptz, timestamptz)
  from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.workshop_notice_stale_reason_internal(p_kind text, p_job mechanic_jobs)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_status text := upper(btrim(coalesce(p_job.status, '')));
  v_completion boolean := false;
  v_delivery boolean := false;
begin
  if p_job.id is null or p_job.deleted_at is not null then
    return 'job_deleted';
  end if;
  select coalesce(status.triggers_completion, false), coalesce(status.triggers_delivery, false)
    into v_completion, v_delivery
    from public.job_statuses status
   where status.id = p_job.status_id
     and status.tenant_id = p_job.tenant_id;
  v_completion := public.workshop_notice_ready_status_internal(
    p_job.tenant_id, p_job.status_id, v_status, null, v_completion);
  v_delivery := coalesce(v_delivery, false) or v_status = 'ENTREGADO';

  if p_kind = 'received' then
    if v_delivery or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'quote_ready' then
    -- Un trabajo en `quotation` decide su presupuesto en `quotation_status`;
    -- `approved_by_customer` se marca recién al pasar a `service`.
    if v_status <> 'ESPERANDO_APROBACION'
       or p_job.approved_by_customer is true
       or coalesce(p_job.quotation_status, '') in ('approved', 'rejected', 'expired') then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'ready' then
    if v_delivery or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') then
      return 'already_delivered';
    end if;
    if not v_completion then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'delivered' then
    if not v_delivery then
      return 'job_moved_on';
    end if;
  end if;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notice_enqueue_internal(p_tenant_id uuid, p_job_id uuid, p_kind text, p_source_id uuid, p_source_at timestamp with time zone, p_actor uuid, p_email boolean, p_whatsapp boolean)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_preference public.customer_workshop_notice_preferences%rowtype;
  v_email text;
  v_phone text;
  v_count integer := 0;
  v_channel text;
  v_recipient text;
  v_reason text;
  v_inserted integer;
begin
  select * into v_job
    from public.mechanic_jobs job
   where job.id = p_job_id and job.tenant_id = p_tenant_id;
  -- Avisa lo que el taller recibió: una bici o un componente, en cualquier
  -- modo. Casi todo trabajo vive en `quotation` hasta facturarse; una
  -- cotización suelta (`unspecified`) y una venta (`none`) no reciben nada.
  if not found
     or v_job.intake_kind not in ('bike', 'component')
     or v_job.workflow_kind = 'sale' then
    return 0;
  end if;
  select * into v_customer
    from public.customers customer
   where customer.id = v_job.customer_id
     and customer.tenant_id = p_tenant_id;
  if found then
    v_email := lower(btrim(v_customer.email));
    if v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
      v_email := null;
    end if;
    v_phone := public.normalize_whatsapp_phone(v_customer.phone);
    if v_phone !~ '^569[0-9]{8}$' then
      v_phone := null;
    end if;
    select * into v_preference
      from public.customer_workshop_notice_preferences preference
     where preference.tenant_id = p_tenant_id
       and preference.customer_id = v_customer.id;
  end if;

  foreach v_channel in array array_remove(array[
    case when p_email then 'email' end,
    case when p_whatsapp then 'whatsapp' end
  ], null)
  loop
    v_recipient := case v_channel when 'email' then v_email else v_phone end;
    v_reason := case
      when v_customer.id is null or v_customer.is_active is not true then 'no_customer'
      when v_recipient is null then case v_channel when 'email' then 'no_email' else 'no_mobile' end
      when v_channel = 'email' and v_preference.email_enabled is false then 'customer_opted_out'
      when v_channel = 'whatsapp' and v_preference.whatsapp_enabled is false then 'customer_opted_out'
    end;
    insert into public.workshop_customer_notices as notice (
      tenant_id, job_id, customer_id, kind, channel, source_id, source_at, actor_id,
      recipient, state, reason, available_at, expires_at
    ) values (
      p_tenant_id, p_job_id, v_customer.id, p_kind, v_channel, p_source_id, p_source_at, p_actor,
      v_recipient,
      case when v_reason is null then 'pending' else 'skipped' end,
      v_reason,
      p_source_at + public.workshop_notice_delay_internal(p_kind),
      p_source_at + public.workshop_notice_lifetime_internal(p_kind)
    )
    on conflict on constraint workshop_customer_notices_once do update
      set customer_id = excluded.customer_id,
          source_id = excluded.source_id,
          source_at = excluded.source_at,
          actor_id = excluded.actor_id,
          recipient = excluded.recipient,
          state = excluded.state,
          reason = excluded.reason,
          template_name = null,
          attempt_count = 0,
          available_at = excluded.available_at,
          expires_at = excluded.expires_at,
          lease_owner = null,
          lease_until = null,
          provider_message_id = null,
          message_id = null,
          sent_at = null,
          updated_at = clock_timestamp()
      -- Sólo se rearma un falso comienzo: lo que salió, o se omitió por otra
      -- razón, sigue valiendo una vez por trabajo (B6.1).
      where public.workshop_notice_rearms_internal(
        notice.kind, notice.state, notice.reason, notice.source_at, excluded.source_at);
    get diagnostics v_inserted = row_count;
    v_count := v_count + v_inserted;
  end loop;
  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_workshop_customer_notices_v1(p_now timestamp with time zone DEFAULT clock_timestamp())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare
  v_local_hour integer := extract(hour from (p_now at time zone 'America/Santiago'))::integer;
  v_in_hours boolean := v_local_hour >= 9 and v_local_hour < 21;
  v_tenant record;
  v_source record;
  v_notice record;
  v_state text;
  v_created integer := 0;
  v_sent integer := 0;
  v_skipped integer := 0;
  v_waiting integer := 0;
begin
  for v_tenant in
    select tenant.id as tenant_id, settings.started_at, settings.email_enabled, settings.whatsapp_enabled
      from public.tenants tenant
      cross join lateral public.workshop_notice_settings_internal(tenant.id) settings
     where settings.started_at is not null
  loop
    for v_source in
      select 'received'::text as kind, creation.job_id, creation.id as source_id,
             creation.completed_at as source_at, creation.created_by as actor_id
        from public.mechanic_job_creations creation
       where creation.tenant_id = v_tenant.tenant_id
         and creation.job_id is not null
         and creation.completed_at >= v_tenant.started_at
         and creation.completed_at > p_now - interval '12 hours'
         and creation.completed_at <= p_now
      union all
      select case
               when transition.to_status = 'ESPERANDO_APROBACION' then 'quote_ready'
               else 'ready'
             end,
             transition.job_id, transition.id, transition.occurred_at, transition.actor_user_id
        from public.mechanic_job_status_transitions transition
       where transition.tenant_id = v_tenant.tenant_id
         and transition.occurred_at >= v_tenant.started_at
         and transition.occurred_at > p_now - interval '12 hours'
         and transition.occurred_at <= p_now
         and transition.from_status is distinct from transition.to_status
         and (
           transition.to_status = 'ESPERANDO_APROBACION'
           or (
             public.workshop_notice_ready_status_internal(
               transition.tenant_id, transition.to_status_id, transition.to_status,
               transition.to_stage, transition.to_triggers_completion)
             and not transition.to_triggers_delivery
           )
         )
      union all
      select 'delivered', delivery.job_id, delivery.id, delivery.occurred_at, delivery.actor_id
        from public.mechanic_job_delivery_events delivery
       where delivery.tenant_id = v_tenant.tenant_id
         and delivery.event_kind = 'delivered'
         and delivery.source = 'status_transition'
         and delivery.occurred_at >= v_tenant.started_at
         and delivery.occurred_at > p_now - interval '12 hours'
         and delivery.occurred_at <= p_now
    loop
      -- Lo ya anotado se salta sin escribir.
      continue when not (v_tenant.email_enabled or v_tenant.whatsapp_enabled)
        or (
          select count(*) from public.workshop_customer_notices notice
           where notice.tenant_id = v_tenant.tenant_id
             and notice.job_id = v_source.job_id
             and notice.kind = v_source.kind
             -- Un aviso omitido porque el trabajo siguió de largo no cuenta
             -- cuando el momento vuelve a pasar después (B6.1).
             and not public.workshop_notice_rearms_internal(
               notice.kind, notice.state, notice.reason, notice.source_at, v_source.source_at)
        ) >= (v_tenant.email_enabled::integer + v_tenant.whatsapp_enabled::integer);
      v_created := v_created + public.workshop_notice_enqueue_internal(
        v_tenant.tenant_id, v_source.job_id, v_source.kind, v_source.source_id,
        v_source.source_at, v_source.actor_id, v_tenant.email_enabled, v_tenant.whatsapp_enabled);
    end loop;

    -- WhatsApp apagado (o sin canal): lo que estaba por salir no sale.
    if not v_tenant.whatsapp_enabled then
      with off as (
        update public.workshop_customer_notices notice
           set state = 'skipped', reason = 'channel_off', updated_at = clock_timestamp()
         where notice.tenant_id = v_tenant.tenant_id
           and notice.channel = 'whatsapp'
           and notice.state = 'pending'
        returning 1
      )
      select v_skipped + count(*) into v_skipped from off;
      continue;
    end if;

    for v_notice in
      select notice.id
        from public.workshop_customer_notices notice
       where notice.tenant_id = v_tenant.tenant_id
         and notice.channel = 'whatsapp'
         and notice.state = 'pending'
         and notice.available_at <= p_now
       order by notice.available_at
       limit 50
    loop
      v_state := public.workshop_notice_dispatch_whatsapp_internal(v_notice.id, p_now, v_in_hours);
      if v_state = 'sent' then
        v_sent := v_sent + 1;
      elsif v_state in ('skipped', 'failed') then
        v_skipped := v_skipped + 1;
      elsif v_state = 'pending' then
        v_waiting := v_waiting + 1;
      end if;
    end loop;
  end loop;

  return jsonb_build_object(
    'created', v_created,
    'whatsapp_sent', v_sent,
    'skipped', v_skipped,
    'waiting', v_waiting,
    'in_hours', v_in_hours);
end;
$function$;
