-- B6.1 y B6.2 del ciclo del trabajo (docs/architecture/ciclo-del-trabajo-por-etapas.md):
-- «Puede retirarla» y los recordatorios.
--
-- «Puede retirarla» (`released`) sale al pasar a Retiro sin servicio, como
-- «lista para retiro» al pasar a Terminado, con `taller_puede_retirar_v1`: el
-- mapa del taller, el horario y «Ver mi trabajo». Va también por correo.
--
-- Los recordatorios salen solos, sólo por WhatsApp:
-- - `quote_reminder`, a los 2 días de enviado el presupuesto, si el cliente no
--   respondió en ese chat, el presupuesto sigue por decidir y el trabajo no
--   entró al taller (`taller_presupuesto_recordatorio_v1`, con «Revisar y
--   aprobar»);
-- - `pickup_reminder`, a los 3, 10 y 30 días de «lista para retiro», si la
--   bici sigue en Para retirar y el cliente no escribió en los últimos 3 días
--   (`taller_retiro_recordatorio_v1`, con el mapa). El de 10 días sale sólo si
--   salió el de 3, y el de 30 sólo si salió el de 10.
--
-- Medido al 2026-12-09: de 24 presupuestos enviados por WhatsApp, 16 tuvieron
-- respuesta del cliente en el chat antes de 2 días. En 90 días (al 2026-12-07)
-- 27 de 142 bicis terminadas esperaron 3 días o más, 6 diez y 2 treinta.
--
-- Un recordatorio vencido se anota en la hora abierta siguiente del taller
-- (`business_hours_json`, sin feriados), para que llegue cuando alguien puede
-- contestar. Parten en sombra (riguroso, nunca rígido): se anotan con motivo
-- `shadow` y no salen hasta que `company_settings.workshop_notice_reminders_mode`
-- diga `on`; `off` los apaga. La revisión de la sombra es la del 2026-12-14.
--
-- Una fila por trabajo, tipo y canal pasa a ser por trabajo, tipo, canal y
-- vez (`occurrence`): los tres recordatorios de retiro son tres filas. Lo de
-- antes queda en la vez 1, y el `on conflict` de la encolada sigue igual.

do $guard$
declare
  v_expected constant jsonb := jsonb_build_object(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamp with time zone,boolean)',
      '7ffc8c3efb8d2af520ab1de36cf74506',
    'public.process_workshop_customer_notices_v1(timestamp with time zone)',
      'ebb06cb2568f19ff4e40baef126dcee7',
    'public.workshop_notice_stale_reason_internal(text,public.mechanic_jobs)',
      'a5be2f53e2f119042d3b7018b8713b5f',
    'public.workshop_notice_template_v2_internal(uuid,text,text,boolean)',
      'feee7c8091552ef4d4d8629ccc7a4e16',
    'public.workshop_notice_delay_internal(text)',
      '2f15e2061cdf78e77a39bd7d3897723a',
    'public.workshop_notice_rearms_internal(text,text,text,timestamp with time zone,timestamp with time zone)',
      '3392e442acf09ca257aaf56198997c12',
    'public.workshop_customer_notice_overview_v1(uuid)',
      '2f47893437f95cc874e66ae20e3c91cd',
    'public.update_workshop_customer_notice_settings_v1(uuid,jsonb)',
      '1b5ce6123b89aba6022acc3713138643',
    'public.chat_review_job_card_internal(public.mechanic_jobs)',
      '8d6739c0f7ee6eee299d99fa061aab70');
  v_key text;
  v_md5 text;
begin
  for v_key in select jsonb_object_keys(v_expected)
  loop
    select md5(p.prosrc) into v_md5 from pg_catalog.pg_proc p where p.oid = v_key::regprocedure;
    if v_md5 is distinct from v_expected ->> v_key then
      raise exception 'B6.1/B6.2: % cambió desde que se leyó (md5 %)', v_key, v_md5;
    end if;
  end loop;
end
$guard$;

alter table public.workshop_customer_notices
  add column occurrence smallint not null default 1;

alter table public.workshop_customer_notices
  drop constraint workshop_customer_notices_once,
  add constraint workshop_customer_notices_once
    unique (tenant_id, job_id, kind, channel, occurrence),
  add constraint workshop_customer_notices_occurrence
    check (occurrence between 1 and 20),
  drop constraint workshop_customer_notices_kind,
  add constraint workshop_customer_notices_kind
    check (kind = any (array['received', 'quote_ready', 'ready', 'delivered',
                             'released', 'quote_reminder', 'pickup_reminder']));

comment on column public.workshop_customer_notices.occurrence is
  'La vez de un aviso que se repite en un trabajo: el recordatorio de retiro sale a los 3, 10 y 30 días (vez 1, 2 y 3). Los demás avisos son la vez 1.';

-- ---------------------------------------------------------------------------
-- Lo nuevo
-- ---------------------------------------------------------------------------

create function public.workshop_notice_reminders_mode_internal(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  -- Sin fila, en sombra: una regla nueva anota antes de actuar.
  select coalesce((
    select lower(btrim(setting.value))
      from public.company_settings setting
     where setting.tenant_id = p_tenant_id
       and setting.key = 'workshop_notice_reminders_mode'
       and lower(btrim(setting.value)) in ('shadow', 'on', 'off')
  ), 'shadow');
$$;

create function public.workshop_notice_open_slot_internal(p_tenant_id uuid, p_at timestamptz)
returns timestamptz
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_raw text;
  v_periods jsonb;
  v_period jsonb;
  v_local timestamp := p_at at time zone 'America/Santiago';
  v_day date;
  v_opens time;
  v_closes time;
  v_best time;
begin
  -- La primera hora abierta del taller desde [p_at], en los 14 días
  -- siguientes y sin feriados. Sin horario publicado, [p_at] tal cual: el
  -- despacho igual espera las 9 de la mañana.
  select setting.value into v_raw
    from public.website_settings setting
   where setting.tenant_id = p_tenant_id
     and setting.key = 'business_hours_json';
  begin
    v_periods := v_raw::jsonb -> 'periods';
  exception when others then
    return p_at;
  end;
  if v_periods is null or jsonb_typeof(v_periods) <> 'array' or jsonb_array_length(v_periods) = 0 then
    return p_at;
  end if;

  for v_offset in 0..14 loop
    v_day := v_local::date + v_offset;
    continue when exists (
      select 1 from public.chile_public_holidays holiday where holiday.holiday_date = v_day);
    v_best := null;
    for v_period in select value from jsonb_array_elements(v_periods)
    loop
      -- Los días de Google: 0 es domingo.
      continue when (v_period #>> '{open,day}') is distinct from extract(dow from v_day)::integer::text
        or coalesce(v_period #>> '{open,time}', '') !~ '^([01][0-9]|2[0-3])[0-5][0-9]$'
        or coalesce(v_period #>> '{close,time}', '') !~ '^([01][0-9]|2[0-3])[0-5][0-9]$';
      v_opens := make_time(substr(v_period #>> '{open,time}', 1, 2)::integer,
                           substr(v_period #>> '{open,time}', 3, 2)::integer, 0);
      v_closes := make_time(substr(v_period #>> '{close,time}', 1, 2)::integer,
                            substr(v_period #>> '{close,time}', 3, 2)::integer, 0);
      if v_offset = 0 then
        continue when v_local::time >= v_closes;
        v_opens := greatest(v_opens, v_local::time);
      end if;
      v_best := least(coalesce(v_best, v_opens), v_opens);
    end loop;
    if v_best is not null then
      return (v_day + v_best) at time zone 'America/Santiago';
    end if;
  end loop;
  return p_at;
end;
$$;

create function public.workshop_notice_reminder_hold_internal(
  p_tenant_id uuid,
  p_kind text,
  p_source_id uuid,
  p_now timestamptz
)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  -- Por qué un recordatorio no sale aunque el trabajo siga esperando: el
  -- cliente contestó el presupuesto en el chat, escribió en los últimos 3
  -- días sobre el retiro, o ya no recibe avisos por WhatsApp.
  select case
    when source.id is null or source.state <> 'sent' then 'source_missing'
    when customer.id is null or customer.is_active is not true then 'no_customer'
    when public.normalize_whatsapp_phone(customer.phone) !~ '^569[0-9]{8}$'
      or public.normalize_whatsapp_phone(customer.phone) is null then 'no_mobile'
    when exists (
      select 1 from public.customer_workshop_notice_preferences preference
       where preference.tenant_id = p_tenant_id
         and preference.customer_id = customer.id
         and preference.whatsapp_enabled is false) then 'customer_opted_out'
    when p_kind = 'quote_reminder' and exists (
      select 1 from public.messages reply
       where reply.tenant_id = p_tenant_id
         and reply.conversation_id = sent.conversation_id
         and reply.message_direction = 'inbound'
         and reply.created_at > source.sent_at) then 'customer_replied'
    when p_kind = 'pickup_reminder' and exists (
      select 1 from public.messages reply
       where reply.tenant_id = p_tenant_id
         and reply.conversation_id = sent.conversation_id
         and reply.message_direction = 'inbound'
         and reply.created_at > p_now - interval '3 days') then 'customer_in_contact'
  end
    from (select 1) as one
    left join public.workshop_customer_notices source
      on source.id = p_source_id and source.tenant_id = p_tenant_id
    left join public.messages sent
      on sent.id = source.message_id and sent.tenant_id = p_tenant_id
    left join public.customers customer
      on customer.id = source.customer_id and customer.tenant_id = p_tenant_id;
$$;

create function public.workshop_notice_reminders_due_internal(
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
  -- que recordar. La misma lista arma los recordatorios y le dice a la pasada
  -- cuándo volver (`workshop_notices_next_due_internal`).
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
     and (plan.occurrence = 1 or exists (
       select 1 from public.workshop_customer_notices previous
        where previous.tenant_id = source.tenant_id
          and previous.job_id = source.job_id
          and previous.kind = plan.kind
          and previous.channel = 'whatsapp'
          and previous.occurrence = plan.occurrence - 1
          and (previous.state = 'sent' or previous.reason = 'shadow')))
     and public.workshop_notice_stale_reason_internal(plan.kind, job) is null;
$$;

create function public.workshop_notice_remind_internal(p_tenant_id uuid, p_now timestamptz)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_mode text := public.workshop_notice_reminders_mode_internal(p_tenant_id);
  v_due record;
  v_source public.workshop_customer_notices%rowtype;
  v_reason text;
  v_phone text;
  v_available timestamptz;
  v_count integer := 0;
  v_inserted integer;
begin
  -- Cada recordatorio vencido en las últimas 12 horas queda con su fila: el
  -- que sale (`pending`), el de la sombra (`shadow`) o el que se calla, con
  -- su motivo. Así no vuelve a vencer en la pasada siguiente.
  for v_due in
    select due.*
      from public.workshop_notice_reminders_due_internal(
             p_tenant_id, p_now - interval '12 hours', p_now) due
     order by due.due_at
  loop
    select * into v_source
      from public.workshop_customer_notices source
     where source.id = v_due.source_id and source.tenant_id = p_tenant_id;
    v_reason := public.workshop_notice_reminder_hold_internal(
      p_tenant_id, v_due.kind, v_due.source_id, p_now);
    select public.normalize_whatsapp_phone(customer.phone) into v_phone
      from public.customers customer
     where customer.id = v_source.customer_id and customer.tenant_id = p_tenant_id;
    v_available := public.workshop_notice_open_slot_internal(p_tenant_id, greatest(v_due.due_at, p_now));
    insert into public.workshop_customer_notices (
      tenant_id, job_id, customer_id, kind, channel, occurrence, source_id, source_at, actor_id,
      recipient, state, reason, available_at, expires_at
    ) values (
      p_tenant_id, v_due.job_id, v_source.customer_id, v_due.kind, 'whatsapp', v_due.occurrence,
      v_source.id, v_due.due_at, v_source.actor_id,
      case when v_phone ~ '^569[0-9]{8}$' then v_phone end,
      case when v_reason is null and v_mode = 'on' then 'pending' else 'skipped' end,
      coalesce(v_reason, case when v_mode = 'on' then null else 'shadow' end),
      v_available,
      v_available + public.workshop_notice_lifetime_internal(v_due.kind)
    )
    on conflict on constraint workshop_customer_notices_once do nothing;
    get diagnostics v_inserted = row_count;
    v_count := v_count + v_inserted;
  end loop;
  return v_count;
end;
$$;

-- ---------------------------------------------------------------------------
-- Lo que cambia
-- ---------------------------------------------------------------------------

create or replace function public.workshop_notice_delay_internal(p_kind text)
returns interval
language sql
immutable
set search_path = pg_catalog, pg_temp
as $$
  select case p_kind
    when 'received' then interval '2 minutes'
    when 'quote_ready' then interval '5 minutes'
    when 'ready' then interval '10 minutes'
    when 'delivered' then interval '2 minutes'
    -- Como «lista»: si la retiran en el momento, no hace falta.
    when 'released' then interval '10 minutes'
  end;
$$;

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
  select p_kind in ('ready', 'delivered', 'released')
     and p_state = 'skipped'
     and p_reason = 'job_moved_on'
     and p_old_source_at < p_new_source_at;
$$;

-- Cuándo deja de valer cada aviso, con los tres nuevos.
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
  elsif p_kind = 'released' then
    -- «Puede retirarla» (B6.1): mientras siga en Retiro sin servicio.
    if v_delivery then
      return 'already_delivered';
    end if;
    if v_status <> 'RETIRO_SIN_SERVICIO' then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'quote_reminder' then
    -- El presupuesto sigue por decidir y el trabajo no entró al taller: uno
    -- que ya se está trabajando tiene su sí, aunque no esté anotado.
    if p_job.approved_by_customer is true
       or coalesce(p_job.quotation_status, '') in ('approved', 'rejected', 'expired')
       or p_job.quotation_valid_until < clock_timestamp()
       or v_delivery
       or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO')
       or coalesce((
            select status.stage
              from public.job_statuses status
             where status.id = p_job.status_id
               and status.tenant_id = p_job.tenant_id
          ), '') not in ('recepcion', 'con_cliente') then
      return 'job_moved_on';
    end if;
  elsif p_kind = 'pickup_reminder' then
    if v_delivery or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') then
      return 'already_delivered';
    end if;
    if not v_completion then
      return 'job_moved_on';
    end if;
  end if;
  return null;
end;
$function$
;

-- La plantilla de cada aviso nuevo; las dos con mapa necesitan el punto del taller.
CREATE OR REPLACE FUNCTION public.workshop_notice_template_v2_internal(p_tenant_id uuid, p_kind text, p_intake_kind text, p_document_ready boolean)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_choices text[] := case p_kind
    when 'received' then array['taller_recibida_v3', 'taller_recibida_v2', 'taller_recibida_v1']
    when 'quote_ready' then array['taller_presupuesto_pdf_v2', 'taller_presupuesto_pdf_v1',
                                  'taller_presupuesto_v2', 'taller_presupuesto_v1',
                                  'seguimiento_presupuesto_bicicleta']
    when 'ready' then array['taller_lista_v4', 'taller_lista_v3', 'taller_lista_v2',
                            'taller_lista_v1', 'bicicleta_lista_retiro']
    when 'delivered' then array['taller_entregada_pdf_v2', 'taller_entregada_pdf_v1',
                                'taller_entregada_v2', 'taller_entregada_v1']
    when 'released' then array['taller_puede_retirar_v1']
    when 'quote_reminder' then array['taller_presupuesto_recordatorio_v1']
    when 'pickup_reminder' then array['taller_retiro_recordatorio_v1']
  end;
  v_name text;
begin
  foreach v_name in array coalesce(v_choices, array[]::text[])
  loop
    -- El PDF, sólo cuando el trabajo puede llevarlo.
    continue when v_name in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2',
                             'taller_entregada_pdf_v1', 'taller_entregada_pdf_v2')
      and p_document_ready is not true;
    -- El mapa necesita el punto del taller.
    continue when v_name in ('taller_lista_v2', 'taller_lista_v3', 'taller_lista_v4',
                             'taller_puede_retirar_v1', 'taller_retiro_recordatorio_v1')
      and public.workshop_notice_location_internal(p_tenant_id) is null;
    -- «tu bicicleta está lista»: sólo cuando lo que dejó es una bici.
    continue when v_name = 'bicicleta_lista_retiro'
      and coalesce(p_intake_kind, 'bike') = 'component';
    if public.workshop_notice_template_usable_internal(p_tenant_id, v_name) then
      return v_name;
    end if;
  end loop;
  return null;
end;
$function$
;

-- El despacho: los tres textos nuevos, con el mapa, el botón y el resumen.
CREATE OR REPLACE FUNCTION public.workshop_notice_dispatch_whatsapp_internal(p_notice_id uuid, p_now timestamp with time zone, p_in_hours boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_notice public.workshop_customer_notices%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_reason text;
  v_template text;
  v_actor uuid;
  v_channel uuid;
  v_link text;
  v_code text;
  v_location jsonb;
  v_hours text;
  v_name text;
  v_greeting text;
  v_item text;
  v_number text;
  v_until text;
  v_params text[];
  v_caption text;
  v_components jsonb;
  v_binding jsonb;
  v_conversation uuid;
  v_result jsonb;
  v_message uuid;
  v_document_ready boolean := false;
  v_document_token text;
  v_total numeric;
  v_amount text;
  v_request jsonb;
  v_session_claims text;
  v_session_sub text;
begin
  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.id = p_notice_id
     and notice.channel = 'whatsapp'
     and notice.state = 'pending'
   for update skip locked;
  if not found then
    return null;
  end if;

  select * into v_job
    from public.mechanic_jobs job
   where job.id = v_notice.job_id and job.tenant_id = v_notice.tenant_id;
  v_reason := public.workshop_notice_stale_reason_internal(v_notice.kind, v_job);
  -- Un recordatorio se calla si el cliente escribió o dejó de recibir
  -- avisos después de armarlo (B6.2).
  if v_reason is null and v_notice.kind in ('quote_reminder', 'pickup_reminder') then
    v_reason := public.workshop_notice_reminder_hold_internal(
      v_notice.tenant_id, v_notice.kind, v_notice.source_id, p_now);
  end if;
  -- «Enviar presupuesto» (2026-12-03): lo pidió una persona, así que no
  -- depende de que el trabajo esté en «Esperando aprobación». Sí de que el
  -- presupuesto siga por decidir.
  if v_reason = 'job_moved_on' and v_notice.kind = 'quote_ready'
     and v_notice.requested_at is not null
     and v_job.approved_by_customer is not true
     and coalesce(v_job.quotation_status, '') not in ('approved', 'rejected', 'expired') then
    v_reason := null;
  end if;
  if v_reason is null then
    v_document_ready := public.workshop_notice_document_ready_internal(v_notice.kind, v_job);
    v_template := public.workshop_notice_template_v2_internal(
      v_notice.tenant_id, v_notice.kind, v_job.intake_kind, v_document_ready);
    -- El presupuesto en dos toques (2026-12-02), sólo donde está encendido
    -- y una vez que Meta aprobó la plantilla.
    if v_template in ('taller_presupuesto_pdf_v2', 'taller_presupuesto_pdf_v1')
       and public.workshop_quote_review_step_internal(v_notice.tenant_id, v_notice.recipient) then
      -- La v4 dice dónde está el PDF (dueño, 2026-12-02); mientras Meta la
      -- revisa, sale la v3.
      if public.workshop_notice_template_usable_internal(
           v_notice.tenant_id, 'taller_presupuesto_pdf_v4') then
        v_template := 'taller_presupuesto_pdf_v4';
      elsif public.workshop_notice_template_usable_internal(
           v_notice.tenant_id, 'taller_presupuesto_pdf_v3') then
        v_template := 'taller_presupuesto_pdf_v3';
      end if;
    end if;
  end if;

  if v_reason is null and p_now >= v_notice.expires_at then
    v_reason := case when v_template is null then 'template_not_approved' else 'expired' end;
  end if;
  if v_reason is not null then
    update public.workshop_customer_notices
       set state = 'skipped', reason = v_reason, updated_at = clock_timestamp()
     where id = v_notice.id;
    return 'skipped';
  end if;
  -- De noche, o sin plantilla aprobada todavía: espera la siguiente pasada.
  -- Lo que pidió una persona sale a la hora que lo pide.
  if (not p_in_hours and v_notice.requested_at is null) or v_template is null then
    return 'pending';
  end if;

  select * into v_customer
    from public.customers customer
   where customer.id = v_job.customer_id and customer.tenant_id = v_job.tenant_id;
  v_name := nullif(btrim(coalesce(v_customer.name, '')), '');
  v_greeting := public.customer_greeting_internal(v_customer);
  v_actor := public.workshop_notice_actor_internal(v_notice.tenant_id, v_notice.actor_id, v_job.created_by);
  select channel.id into v_channel
    from public.whatsapp_channels channel
   where channel.tenant_id = v_notice.tenant_id and channel.is_active
   order by channel.created_at
   limit 1;

  v_reason := case
    when v_name is null then 'no_customer'
    when v_actor is null then 'no_actor'
    when v_channel is null then 'no_channel'
  end;

  if v_reason is null then
    v_number := coalesce(nullif(btrim(v_job.job_number), ''), 'de taller');
    v_item := public.workshop_notice_item_internal(v_job);
  end if;

  if v_reason is null and v_template in ('taller_lista_v2', 'taller_lista_v3', 'taller_lista_v4',
                                         'taller_puede_retirar_v1', 'taller_retiro_recordatorio_v1') then
    v_location := public.workshop_notice_location_internal(v_notice.tenant_id);
    v_hours := coalesce(public.workshop_notice_hours_internal(v_notice.tenant_id),
      'en nuestro horario de atención');
    if v_location is null then
      v_reason := 'no_store_location';
    end if;
  end if;

  if v_reason is null
     and v_template in ('taller_entregada_v1', 'taller_entregada_v2', 'taller_entregada_pdf_v1',
                        'taller_entregada_pdf_v2') then
    select public.workshop_notice_date_internal(document.service_warranty_expires_at)
      into v_until
      from public.mechanic_job_delivery_documents document
     where document.tenant_id = v_job.tenant_id and document.job_id = v_job.id;
    if v_until is null then
      select public.workshop_notice_date_internal(event.warranty_expires_at)
        into v_until
        from public.mechanic_job_delivery_events event
       where event.id = v_notice.source_id;
    end if;
    if v_until is null then
      v_reason := 'no_warranty';
    end if;
  end if;

  -- El link o el código, al final: cada uno deja un código de cuenta nuevo,
  -- y un aviso que no sale no debe dejar códigos sueltos.
  if v_reason is null then
    if v_template in ('taller_recibida_v1', 'taller_presupuesto_v1', 'taller_lista_v1', 'taller_entregada_v1') then
      v_link := public.workshop_notice_link_internal(v_job, v_notice.kind, v_actor);
      if v_link is null then
        v_reason := 'no_store_url';
      end if;
    elsif v_template in ('taller_recibida_v2', 'taller_presupuesto_v2', 'taller_lista_v2',
                         'taller_lista_v3', 'taller_entregada_v2', 'taller_entregada_pdf_v1',
                         'taller_recibida_v3', 'taller_lista_v4', 'taller_entregada_pdf_v2',
                         'taller_puede_retirar_v1', 'taller_retiro_recordatorio_v1') then
      v_code := public.workshop_notice_claim_code_internal(v_job, v_notice.kind, v_actor);
      if v_code is null then
        v_reason := 'no_customer';
      end if;
    end if;
  end if;

  -- El PDF: el código de un solo uso con que la tienda lo dibuja al enviar.
  if v_reason is null and v_template in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2',
                                         'taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4') then
    v_total := public.workshop_notice_quote_total_internal(v_job);
    v_amount := public.workshop_notice_money_internal(v_total);
    v_document_token := public.workshop_notice_document_token_internal(v_notice, 'quote');
  elsif v_reason is null and v_template in ('taller_entregada_pdf_v1', 'taller_entregada_pdf_v2') then
    v_document_token := public.workshop_notice_document_token_internal(v_notice, 'delivery');
  elsif v_reason is null and v_template = 'taller_presupuesto_recordatorio_v1' then
    -- El recordatorio no dice el monto; la tarjeta del resumen sí lo lleva.
    v_total := public.workshop_notice_quote_total_internal(v_job);
  end if;

  if v_reason is null then
    -- Trato humano (2026-11-08): la bici o el componente en vez del número
    -- de trabajo, y el presupuesto sin el monto, que va en el PDF.
    if v_template = 'taller_recibida_v3' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, ya tenemos tu %s en el taller. Te iremos contando por aquí cómo va el trabajo, y si te surge cualquier duda, respóndenos en este mismo chat.',
        v_greeting, v_item);
    elsif v_template = 'taller_presupuesto_pdf_v4' then
      v_params := array[v_greeting, v_item, v_amount];
      v_caption := format(
        'Hola %s, en la parte de arriba de este mensaje te dejamos el presupuesto para tu %s: %s. Al tocar el PDF verás el detalle de cada trabajo. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos.',
        v_greeting, v_item, v_amount);
    elsif v_template = 'taller_presupuesto_pdf_v3' then
      v_params := array[v_greeting, v_item, v_amount];
      v_caption := format(
        'Hola %s, te dejamos el presupuesto para tu %s: %s, con el detalle de cada trabajo en el PDF. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos.',
        v_greeting, v_item, v_amount);
    elsif v_template = 'taller_presupuesto_pdf_v2' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, te dejamos el presupuesto para tu %s en el PDF adjunto. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos. Si está todo en orden, puedes aprobarlo directamente desde este mensaje.',
        v_greeting, v_item);
    elsif v_template = 'taller_lista_v4' then
      v_params := array[v_greeting, v_item, v_hours];
      v_caption := format(
        'Hola %s, terminamos el trabajo en tu %s y ya está todo listo para el retiro. Puedes pasar %s. Si necesitas coordinar el retiro, avísanos por aquí.',
        v_greeting, v_item, v_hours);
    elsif v_template = 'taller_puede_retirar_v1' then
      v_params := array[v_greeting, v_item, v_hours];
      v_caption := format(
        'Hola %s, tu %s ya está disponible para el retiro en el taller. Puedes pasar %s. Si necesitas coordinar el retiro, avísanos por aquí.',
        v_greeting, v_item, v_hours);
    elsif v_template = 'taller_presupuesto_recordatorio_v1' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, te escribimos por el presupuesto de tu %s que te enviamos hace unos días y que todavía está pendiente. Si tienes dudas o quieres ajustar algo, lo conversamos por aquí.',
        v_greeting, v_item);
    elsif v_template = 'taller_retiro_recordatorio_v1' then
      v_params := array[v_greeting, v_item, v_hours];
      v_caption := format(
        'Hola %s, te recordamos que el trabajo de tu %s está terminado y listo para el retiro. Puedes pasar %s. Si necesitas coordinar el retiro, avísanos por aquí.',
        v_greeting, v_item, v_hours);
    elsif v_template = 'taller_entregada_pdf_v2' then
      v_params := array[v_greeting, v_item, v_until];
      v_caption := format(
        'Hola %s, gracias por dejar tu %s en nuestras manos. Te dejamos el comprobante del trabajo: el servicio tiene garantía hasta el %s, así que si antes de esa fecha algo no funciona como debería, escríbenos por aquí y lo revisamos.',
        v_greeting, v_item, v_until);
    elsif v_template = 'taller_presupuesto_pdf_v1' then
      v_params := array[v_greeting, v_number, v_amount];
      v_caption := format(
        'Hola %s, te enviamos el presupuesto de tu trabajo %s por %s. ¿Lo apruebas?',
        v_greeting, v_number, v_amount);
    elsif v_template = 'taller_entregada_pdf_v1' then
      v_params := array[v_greeting, v_number, v_until];
      v_caption := format(
        'Hola %s, tu trabajo %s quedó entregado. Te dejamos tu comprobante; la garantía del servicio vale hasta el %s. Gracias por confiar en Viñabike.',
        v_greeting, v_number, v_until);
    elsif v_template = 'taller_recibida_v2' then
      v_params := array[v_greeting, v_item, v_number];
      v_caption := format(
        'Hola %s, recibimos tu %s. Tu número de trabajo es %s y te avisaremos por aquí cuando esté listo.',
        v_greeting, v_item, v_number);
    elsif v_template = 'taller_presupuesto_v2' then
      v_params := array[v_greeting, v_number];
      v_caption := format(
        'Hola %s, el presupuesto de tu trabajo %s está listo. Revísalo y respóndenos por aquí para aprobarlo o hacer una consulta.',
        v_greeting, v_number);
    elsif v_template = 'taller_lista_v3' then
      v_params := array[v_greeting, v_number, v_hours];
      v_caption := format(
        'Hola %s, tu trabajo %s está listo. Puedes retirarlo %s. Si necesitas coordinar el retiro, respóndenos por aquí.',
        v_greeting, v_number, v_hours);
    elsif v_template = 'taller_lista_v2' then
      v_params := array[v_greeting, v_number, v_hours];
      v_caption := format(
        'Hola %s, tu trabajo %s está listo para retirar. Te esperamos %s. Si necesitas coordinar el retiro, respóndenos por aquí.',
        v_greeting, v_number, v_hours);
    elsif v_template = 'taller_entregada_v2' then
      v_params := array[v_greeting, v_number, v_until];
      v_caption := format(
        'Hola %s, tu trabajo %s quedó entregado. La garantía del servicio vale hasta el %s. Gracias por confiar en Viñabike.',
        v_greeting, v_number, v_until);
    elsif v_template = 'taller_recibida_v1' then
      v_params := array[v_greeting, v_item, v_number, v_link];
      v_caption := format(
        'Hola %s, recibimos tu %s en Viñabike. Tu número de trabajo es %s y aquí puedes seguir su estado: %s Te avisaremos por este medio cuando esté listo.',
        v_greeting, v_item, v_number, v_link);
    elsif v_template = 'taller_presupuesto_v1' then
      v_params := array[v_greeting, v_number, v_link];
      v_caption := format(
        'Hola %s, el presupuesto de tu trabajo %s está listo. Puedes verlo aquí: %s Para aprobarlo o hacer una consulta, responde este mensaje.',
        v_greeting, v_number, v_link);
    elsif v_template = 'taller_lista_v1' then
      v_params := array[v_greeting, v_number, v_link];
      v_caption := format(
        'Hola %s, tu trabajo %s está listo para retirar en Viñabike. El detalle está aquí: %s Si necesitas coordinar el retiro, responde este mensaje.',
        v_greeting, v_number, v_link);
    elsif v_template = 'taller_entregada_v1' then
      v_params := array[v_greeting, v_number, v_until, v_link];
      v_caption := format(
        'Hola %s, gracias por retirar tu trabajo %s. La garantía del servicio vale hasta el %s y tu comprobante está aquí: %s Gracias por confiar en Viñabike.',
        v_greeting, v_number, v_until, v_link);
    elsif v_template = 'seguimiento_presupuesto_bicicleta' then
      v_params := array[v_greeting, 'Viñabike'];
      v_caption := format(
        'Hola %s, necesitamos tu respuesta sobre un presupuesto o aprobación pendiente en %s. Responde este mensaje para continuar.',
        v_greeting, 'Viñabike');
    elsif v_template = 'bicicleta_lista_retiro' then
      v_params := array[v_greeting, 'Viñabike'];
      v_caption := format(
        'Hola %s, tu bicicleta está lista para retiro en %s. Responde este mensaje si necesitas coordinar algo.',
        v_greeting, 'Viñabike');
    end if;

    v_components := jsonb_build_array(jsonb_build_object(
      'type', 'body',
      'parameters', (
        select jsonb_agg(jsonb_build_object('type', 'text', 'text', value) order by ord)
          from unnest(v_params) with ordinality as param(value, ord)
      )));
    if v_location is not null then
      v_components := jsonb_build_array(jsonb_build_object(
        'type', 'header',
        'parameters', jsonb_build_array(jsonb_build_object(
          'type', 'location', 'location', v_location)))) || v_components;
    end if;
    if v_code is not null then
      v_components := v_components || jsonb_build_array(jsonb_build_object(
        'type', 'button',
        'sub_type', 'url',
        'index', '0',
        'parameters', jsonb_build_array(jsonb_build_object('type', 'text', 'text', v_code))));
    end if;
  end if;

  if v_reason is null then
    -- La sesión de quien llamó se guarda y vuelve tal como estaba.
    v_session_claims := current_setting('request.jwt.claims', true);
    v_session_sub := current_setting('request.jwt.claim.sub', true);
    begin
      -- Como quien hizo el cambio: la cola, la conversación y la bandeja
      -- aplican sus reglas de equipo y de tienda a esa persona.
      perform set_config('request.jwt.claims', jsonb_build_object(
        'sub', v_actor, 'role', 'authenticated')::text, true);
      perform set_config('request.jwt.claim.sub', v_actor::text, true);

      v_binding := public.ensure_whatsapp_conversation_binding(
        p_tenant_id => v_notice.tenant_id,
        p_channel_id => v_channel,
        p_wa_id => v_notice.recipient,
        p_phone_number => v_notice.recipient,
        p_contact_name => v_name,
        p_customer_id => v_customer.id,
        p_context_type => 'job',
        p_context_id => v_job.id,
        p_conversation_id => null);
      v_conversation := (v_binding->>'conversation_id')::uuid;

      v_request := jsonb_build_object(
        'conversationId', v_conversation,
        'phoneNumber', v_notice.recipient,
        'contactName', v_name,
        'customerId', v_customer.id,
        'contextType', 'job',
        'contextId', v_job.id,
        'type', 'template',
        'templateName', v_template,
        'templateLanguage', 'es_CL',
        'caption', v_caption,
        'templateComponents', v_components,
        'metadata', jsonb_build_object(
          'source', 'workshop_notice',
          -- Un reenvío es otro mensaje: lleva su número de intento para
          -- no chocar con la clave del anterior.
          'client_message_id', 'workshop-notice:' || v_notice.id
            || case when v_notice.attempt_count > 0
                 then ':' || v_notice.attempt_count else '' end,
          'greeting_name_source', 'contact_preference',
          'template_purpose', 'workshop_' || v_notice.kind,
          'template_name', v_template,
          'template_language', 'es_CL',
          'message_category', 'utility',
          'workshop_notice_id', v_notice.id,
          'job_id', v_job.id));
      if v_document_token is not null then
        v_request := v_request || jsonb_build_object('templateDocumentToken', v_document_token);
      end if;
      -- «Aprobar presupuesto» aprueba de verdad: whatsapp-send verifica el
      -- trabajo, pone la clave de un solo uso en la respuesta rápida y deja
      -- la tarjeta del presupuesto en la conversación
      -- (`apply_whatsapp_job_action`).
      -- En la v3, «Revisar y aprobar» pide el resumen (`review_quote`).
      -- El recordatorio del presupuesto lleva el mismo «Revisar y aprobar».
      if v_template in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2',
                        'taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4',
                        'taller_presupuesto_recordatorio_v1') then
        v_request := v_request || jsonb_build_object(
          'actionType', case when v_template in ('taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4',
                                                 'taller_presupuesto_recordatorio_v1')
            then 'review_quote' else 'approve_quote' end,
          'actionKind', 'job',
          'actionTargetId', v_job.id,
          'amount', v_total);
      end if;
      v_result := public.enqueue_whatsapp_message_v1(v_request);
      v_message := nullif(v_result->>'message_id', '')::uuid;
      if v_message is null then
        v_reason := 'send_not_accepted';
      end if;
    exception when others then
      v_reason := left('send_failed: ' || sqlerrm, 280);
    end;
    perform set_config('request.jwt.claims', coalesce(v_session_claims, ''), true);
    perform set_config('request.jwt.claim.sub', coalesce(v_session_sub, ''), true);
  end if;

  if v_message is not null then
    update public.workshop_customer_notices
       set state = 'sent', sent_at = clock_timestamp(), template_name = v_template,
           message_id = v_message, attempt_count = attempt_count + 1,
           reason = null, updated_at = clock_timestamp()
     where id = v_notice.id;
    return 'sent';
  end if;

  update public.workshop_customer_notices
     set state = case when v_reason like 'send_%' then 'failed' else 'skipped' end,
         reason = v_reason, template_name = v_template,
         attempt_count = attempt_count + 1, updated_at = clock_timestamp()
   where id = v_notice.id;
  return case when v_reason like 'send_%' then 'failed' else 'skipped' end;
end;
$function$
;

-- La pasada: Retiro sin servicio avisa, y los recordatorios vencidos se arman.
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
               when upper(btrim(transition.to_status)) = 'RETIRO_SIN_SERVICIO' then 'released'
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
           or upper(btrim(coalesce(transition.to_status, ''))) = 'RETIRO_SIN_SERVICIO'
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

    -- Los recordatorios que vencieron (B6.2). En sombra se anotan sin salir.
    if v_tenant.whatsapp_enabled then
      v_created := v_created + public.workshop_notice_remind_internal(v_tenant.tenant_id, p_now);
    end if;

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
$function$
;

-- La página de avisos lee en qué modo están los recordatorios.
CREATE OR REPLACE FUNCTION public.workshop_customer_notice_overview_v1(p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_settings record;
begin
  if not public.messaging_is_staff_in_tenant(p_tenant_id) then
    raise exception 'workshop_notices_not_allowed' using errcode = '42501';
  end if;
  select * into v_settings from public.workshop_notice_settings_internal(p_tenant_id);
  return jsonb_build_object(
    'started_at', v_settings.started_at,
    'can_edit', public.can_edit_tenant_settings(p_tenant_id),
    'email_switch', coalesce((
      select btrim(setting.value) <> 'false' from public.company_settings setting
       where setting.tenant_id = p_tenant_id and setting.key = 'workshop_notices_email_enabled'
    ), true),
    'whatsapp_switch', coalesce((
      select btrim(setting.value) <> 'false' from public.company_settings setting
       where setting.tenant_id = p_tenant_id and setting.key = 'workshop_notices_whatsapp_enabled'
    ), true),
    'email_ready', exists (
      select 1 from public.transactional_email_settings email
       where email.tenant_id = p_tenant_id and email.enabled
         and email.delivery_mode = 'send' and email.from_email is not null),
    'reminders_mode', public.workshop_notice_reminders_mode_internal(p_tenant_id),
    'whatsapp_ready', exists (
      select 1 from public.whatsapp_channels channel
       where channel.tenant_id = p_tenant_id and channel.is_active),
    'counts', coalesce((
      select jsonb_agg(jsonb_build_object(
               'kind', kind, 'channel', channel, 'state', state, 'reason', reason, 'count', total)
             order by kind, channel, state, reason)
        from (
          select notice.kind, notice.channel, notice.state, notice.reason, count(*) as total
            from public.workshop_customer_notices notice
           where notice.tenant_id = p_tenant_id
             and notice.created_at > clock_timestamp() - interval '30 days'
           group by 1, 2, 3, 4
        ) grouped
    ), '[]'::jsonb),
    'last_sent_at', (
      select max(notice.sent_at) from public.workshop_customer_notices notice
       where notice.tenant_id = p_tenant_id and notice.state = 'sent'),
    'templates', coalesce((
      select jsonb_agg(jsonb_build_object(
               'name', review.template_name, 'status', review.status,
               'category', review.category,
               'rejected_reason', review.rejected_reason, 'checked_at', review.checked_at)
             order by review.template_name)
        from public.whatsapp_template_reviews review
       where review.tenant_id = p_tenant_id
         and review.template_language = 'es_CL'
         and (left(review.template_name, 7) = 'taller_'
              or review.template_name in ('seguimiento_presupuesto_bicicleta', 'bicicleta_lista_retiro'))
    ), '[]'::jsonb),
    'warranty', (
      select jsonb_build_object('service_days', policy.service_days, 'parts_months', policy.parts_months)
        from public.workshop_warranty_policy_v1(p_tenant_id) policy
    )
  );
end;
$function$
;

-- Y la que la guarda acepta el modo.
CREATE OR REPLACE FUNCTION public.update_workshop_customer_notice_settings_v1(p_tenant_id uuid, p_settings jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_service integer;
  v_parts integer;
  v_key text;
  v_value text;
begin
  if not public.can_edit_tenant_settings(p_tenant_id) then
    raise exception 'workshop_notices_not_allowed' using errcode = '42501';
  end if;
  if p_settings is null or jsonb_typeof(p_settings) <> 'object' then
    raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'settings';
  end if;

  if p_settings ? 'email_enabled' then
    if jsonb_typeof(p_settings->'email_enabled') <> 'boolean' then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'email_enabled';
    end if;
  end if;
  if p_settings ? 'whatsapp_enabled' then
    if jsonb_typeof(p_settings->'whatsapp_enabled') <> 'boolean' then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'whatsapp_enabled';
    end if;
  end if;
  if p_settings ? 'reminders_mode' then
    if jsonb_typeof(p_settings->'reminders_mode') <> 'string'
       or p_settings->>'reminders_mode' not in ('shadow', 'on', 'off') then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'reminders_mode';
    end if;
  end if;
  if p_settings ? 'service_warranty_days' then
    if jsonb_typeof(p_settings->'service_warranty_days') <> 'number'
       or (p_settings->>'service_warranty_days') !~ '^[0-9]{1,3}$' then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'service_warranty_days';
    end if;
    v_service := (p_settings->>'service_warranty_days')::integer;
    if v_service not between 0 and 365 then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'service_warranty_days';
    end if;
  end if;
  if p_settings ? 'parts_warranty_months' then
    if jsonb_typeof(p_settings->'parts_warranty_months') <> 'number'
       or (p_settings->>'parts_warranty_months') !~ '^[0-9]{1,2}$' then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'parts_warranty_months';
    end if;
    v_parts := (p_settings->>'parts_warranty_months')::integer;
    if v_parts not between 0 and 24 then
      raise exception 'workshop_notices_invalid' using errcode = '22023', detail = 'parts_warranty_months';
    end if;
  end if;

  for v_key, v_value in
    select key, value from (values
      ('workshop_notices_email_enabled', p_settings->>'email_enabled'),
      ('workshop_notices_whatsapp_enabled', p_settings->>'whatsapp_enabled'),
      ('workshop_service_warranty_days', v_service::text),
      ('workshop_parts_warranty_months', v_parts::text),
      ('workshop_notice_reminders_mode', p_settings->>'reminders_mode')
    ) pair(key, value)
     where value is not null
  loop
    insert into public.company_settings (tenant_id, key, value, updated_at)
    values (p_tenant_id, v_key, v_value, clock_timestamp())
    on conflict (tenant_id, key) do update
       set value = excluded.value, updated_at = excluded.updated_at;
  end loop;

  -- Una tienda que los enciende por primera vez avisa desde ahora, nunca por
  -- lo de antes.
  if (p_settings->>'email_enabled' = 'true' or p_settings->>'whatsapp_enabled' = 'true') then
    insert into public.company_settings (tenant_id, key, value, updated_at)
    values (p_tenant_id, 'workshop_notices_started_at',
            to_char(clock_timestamp() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
            clock_timestamp())
    on conflict (tenant_id, key) do nothing;
  end if;

  return public.workshop_customer_notice_overview_v1(p_tenant_id);
end;
$function$
;

-- La pasada vuelve cuando vence un recordatorio, sin que nadie escriba nada.
create or replace function public.workshop_notices_next_due_internal(p_now timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select least(
    (select min(case
                  when notice.requested_at is not null then greatest(notice.available_at, p_now)
                  else least(
                    public.workshop_notice_hours_at_internal(greatest(notice.available_at, p_now)),
                    greatest(notice.expires_at, p_now))
                end)
       from public.workshop_customer_notices notice
      where notice.channel = 'whatsapp'
        and notice.state = 'pending'),
    (select min(due.due_at)
       from public.workshop_notice_reminders_due_internal(
              null, p_now - interval '12 hours', 'infinity') due));
$$;

-- La revisión de Claude nombra los avisos nuevos y no ve lo anotado en sombra.
do $chat$
declare
  v_def text := pg_get_functiondef('public.chat_review_job_card_internal(public.mechanic_jobs)'::regprocedure);
  v_new text := v_def;
  v_pair text[];
begin
  foreach v_pair slice 1 in array array[
    array[
      $old$                 when 'delivered' then 'bici entregada, con su garantía'
                 else notice.kind end,$old$,
      $new$                 when 'delivered' then 'bici entregada, con su garantía'
                 when 'released' then 'puede retirarla, sin servicio'
                 when 'quote_reminder' then 'recordatorio del presupuesto'
                 when 'pickup_reminder' then 'recordatorio de retiro'
                 else notice.kind end,$new$],
    array[
      $old$         and notice.channel = 'whatsapp'
    ),$old$,
      $new$         and notice.channel = 'whatsapp'
         -- Lo anotado en sombra no salió ni iba a salir.
         and notice.reason is distinct from 'shadow'
    ),$new$]]
  loop
    if (length(v_new) - length(replace(v_new, v_pair[1], ''))) <> length(v_pair[1]) then
      raise exception 'chat_review_job_card_internal: «%» no calza una vez', left(v_pair[1], 60);
    end if;
    v_new := replace(v_new, v_pair[1], v_pair[2]);
  end loop;
  execute v_new;
end
$chat$;

revoke all on function public.workshop_notice_reminders_mode_internal(uuid)
  from public, anon, authenticated;
revoke all on function public.workshop_notice_open_slot_internal(uuid, timestamptz)
  from public, anon, authenticated;
revoke all on function public.workshop_notice_reminder_hold_internal(uuid, text, uuid, timestamptz)
  from public, anon, authenticated;
revoke all on function public.workshop_notice_reminders_due_internal(uuid, timestamptz, timestamptz)
  from public, anon, authenticated;
revoke all on function public.workshop_notice_remind_internal(uuid, timestamptz)
  from public, anon, authenticated;
