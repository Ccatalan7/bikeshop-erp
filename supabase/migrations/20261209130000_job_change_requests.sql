-- B3.3 del ciclo del trabajo (docs/architecture/ciclo-del-trabajo-por-etapas.md):
-- «Pedir aprobación» y «Notificar» un cambio después del sí.
--
-- La barra «Aprobado · Actual · +$X» (B3.2) tenía una sola salida, «Registrar
-- aprobación», para un sí que el taller ya tenía en persona o por teléfono.
-- Ahora tiene las otras dos del lienzo aprobado:
-- - «Pedir aprobación» manda `taller_cambio_aprobacion_v1`: qué se encontró,
--   como lo escribe quien atiende, y lo que cuesta. «Sí, háganlo» anota el sí
--   al cambio con el total que vio el cliente (`whatsapp_button`, scope
--   `change`); «No, gracias» deja como no aceptadas las líneas nuevas que el
--   aviso nombraba, si nadie las cambió después (B3.1), y la bici guarda lo
--   no aceptado en su ficha (B6.4).
-- - «Notificar» manda `taller_cambio_aviso_v1`: lo que se hizo y el total
--   nuevo. El taller lo autoriza y el sí queda anotado como autorización del
--   taller, con el aviso como prueba.
--
-- Los dos los pide una persona: salen en el momento, sin el horario de los
-- avisos solos, y si Meta todavía no aprueba la plantilla no quedan
-- esperando: se dice y se registra el sí a mano. Cada pedido es una fila del
-- aviso (`occurrence`), con lo que se escribió en `details`.
--
-- La barra lee antes `mechanic_job_change_context_v1`: el saludo y la bici
-- como los escribe la plantilla (la vista previa es el mensaje que sale), el
-- camino que usó el taller la última vez con el cliente (el botón lleno), el
-- pedido que espera respuesta y, si algo impide mandarlo, por qué.

do $guard$
declare
  v_expected constant jsonb := jsonb_build_object(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamp with time zone,boolean)',
      'a73e08879470d7ab971adefff582a7ff',
    'public.workshop_notice_stale_reason_internal(text,public.mechanic_jobs)',
      'a88dbefca4e77ae135abd5fd5dd9d075',
    'public.workshop_notice_template_v2_internal(uuid,text,text,boolean)',
      '61422ad62d7c39bee1192634c506e616',
    'public.apply_whatsapp_job_action(uuid,text,text,jsonb,text,bigint)',
      '828b8f431e4734d6aeac8d931831860b',
    'public.whatsapp_card_reply_internal(uuid,uuid,uuid,text,uuid,text,text)',
      '202197253a967aa97783f523af3e8231',
    'public.chat_review_job_card_internal(public.mechanic_jobs)',
      '803f46e1e693b4941d84a6b5d32f3853');
  v_key text;
  v_md5 text;
begin
  for v_key in select jsonb_object_keys(v_expected)
  loop
    select md5(p.prosrc) into v_md5 from pg_catalog.pg_proc p where p.oid = v_key::regprocedure;
    if v_md5 is distinct from v_expected ->> v_key then
      raise exception 'B3.3: % cambió desde que se leyó (md5 %)', v_key, v_md5;
    end if;
  end loop;
end
$guard$;

alter table public.workshop_customer_notices
  add column details jsonb;

alter table public.workshop_customer_notices
  add constraint workshop_customer_notices_details
    check (details is null or jsonb_typeof(details) = 'object'),
  drop constraint workshop_customer_notices_kind,
  add constraint workshop_customer_notices_kind
    check (kind = any (array['received', 'quote_ready', 'ready', 'delivered',
                             'released', 'quote_reminder', 'pickup_reminder',
                             'change_approval', 'change_notice']));

comment on column public.workshop_customer_notices.details is
  'Lo que escribió quien pidió un aviso de cambio (B3.3): description, amount (lo que sube), total, approved_total, lines (las líneas por aprobar, con su versión) y operation_key.';

create function public.job_change_request_refusal_internal(p_reason text, p_detail text default null)
returns jsonb
language sql
immutable
set search_path = pg_catalog, pg_temp
as $$
  select jsonb_build_object(
    'ok', false,
    'accepted', false,
    'retry_safe', false,
    'reason', p_reason,
    'message', case p_reason
      when 'job_not_found' then 'Trabajo no encontrado.'
      when 'job_closed' then 'Trabajo entregado o cancelado.'
      when 'no_approval' then 'Sin aprobación registrada.'
      when 'no_increase' then 'El total no subió desde la aprobación.'
      when 'no_description' then 'Falta el detalle del cambio.'
      when 'description_too_long' then 'Detalle del cambio: hasta 160 caracteres.'
      when 'no_customer' then 'Trabajo sin cliente activo.'
      when 'no_mobile' then 'Cliente sin celular para WhatsApp.'
      when 'template_not_approved' then 'Mensaje en revisión en Meta. Mientras tanto, Registrar aprobación.'
      when 'no_actor' then 'Usuario sin permiso para WhatsApp.'
      when 'no_channel' then 'WhatsApp del taller sin conectar.'
      when 'send_failed' then 'WhatsApp no aceptó el envío.'
      else 'No salió el aviso del cambio.'
    end)
    || case when p_detail is null then '{}'::jsonb
            else jsonb_build_object('detail', left(p_detail, 280)) end;
$$;

create function public.request_mechanic_job_change_v1(
  p_job_id uuid,
  p_kind text,
  p_description text,
  p_operation_key text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_kind text := lower(btrim(coalesce(p_kind, '')));
  v_notice_kind text;
  v_description text := btrim(regexp_replace(coalesce(p_description, ''), '[[:space:]]+', ' ', 'g'));
  v_key text := nullif(btrim(coalesce(p_operation_key, '')), '');
  v_tenant uuid;
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_phone text;
  v_approved numeric;
  v_total numeric;
  v_lines jsonb;
  v_notice public.workshop_customer_notices%rowtype;
  v_now timestamptz := clock_timestamp();
  v_actor uuid := auth.uid();
  v_state text;
  v_approval jsonb;
begin
  if v_kind not in ('approval', 'notice') then
    raise exception 'Un cambio se pide (approval) o se cuenta (notice).' using errcode = '22023';
  end if;
  v_notice_kind := 'change_' || v_kind;

  select job.tenant_id into v_tenant
    from public.mechanic_jobs job
   where job.id = p_job_id and job.deleted_at is null;
  if v_tenant is null then
    return public.job_change_request_refusal_internal('job_not_found');
  end if;
  perform public.assert_workshop_rpc_tenant(v_tenant);

  -- La misma orden dos veces es un solo mensaje.
  if v_key is not null then
    select * into v_notice
      from public.workshop_customer_notices notice
     where notice.tenant_id = v_tenant
       and notice.job_id = p_job_id
       and notice.kind in ('change_approval', 'change_notice')
       and notice.details ->> 'operation_key' = v_key
     limit 1;
    if found then
      return jsonb_build_object(
        'ok', v_notice.state = 'sent', 'accepted', v_notice.state = 'sent', 'duplicate', true,
        'notice_id', v_notice.id, 'message_id', v_notice.message_id,
        'state', v_notice.state, 'reason', v_notice.reason);
    end if;
  end if;

  select * into v_job
    from public.mechanic_jobs job
   where job.id = p_job_id and job.tenant_id = v_tenant
   for update;
  if public.workshop_notice_stale_reason_internal(v_notice_kind, v_job) is not null then
    return public.job_change_request_refusal_internal('job_closed');
  end if;
  if length(v_description) < 3 then
    return public.job_change_request_refusal_internal('no_description');
  end if;
  if length(v_description) > 160 then
    return public.job_change_request_refusal_internal('description_too_long');
  end if;

  select * into v_customer
    from public.customers customer
   where customer.id = v_job.customer_id and customer.tenant_id = v_tenant;
  if v_customer.id is null or v_customer.is_active is not true
     or nullif(btrim(coalesce(v_customer.name, '')), '') is null then
    return public.job_change_request_refusal_internal('no_customer');
  end if;
  v_phone := public.normalize_whatsapp_phone(v_customer.phone);
  if v_phone is null or v_phone !~ '^569[0-9]{8}$' then
    return public.job_change_request_refusal_internal('no_mobile');
  end if;

  select approval.approved_total into v_approved
    from public.mechanic_job_approvals approval
   where approval.tenant_id = v_tenant
     and approval.job_id = v_job.id
     and approval.undone_at is null
   order by approval.approved_at desc, approval.created_at desc
   limit 1;
  if v_approved is null then
    return public.job_change_request_refusal_internal('no_approval');
  end if;
  v_total := public.workshop_notice_quote_total_internal(v_job);
  if v_kind = 'approval' and v_total - v_approved < 1 then
    return public.job_change_request_refusal_internal('no_increase');
  end if;

  -- Las líneas que el cliente todavía no aprobó, tal como están ahora:
  -- «No, gracias» deja como no aceptadas sólo las nuevas, y sólo si nadie
  -- las cambió después.
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', line.item_id,
           'state', line.state,
           'name', line.product_name,
           'total', line.total_price,
           'version', item.updated_at)
         order by item.created_at, item.id), '[]'::jsonb)
    into v_lines
    from public.mechanic_job_line_approvals_v1(v_job.id) line
    join public.mechanic_job_items item
      on item.id = line.item_id and item.tenant_id = v_tenant
   where line.state in ('pending', 'changed');

  insert into public.workshop_customer_notices (
    tenant_id, job_id, customer_id, kind, channel, occurrence, source_id, source_at, actor_id,
    recipient, state, available_at, expires_at, requested_by, requested_at, details
  ) values (
    v_tenant, v_job.id, v_customer.id, v_notice_kind, 'whatsapp',
    coalesce((
      select max(previous.occurrence)
        from public.workshop_customer_notices previous
       where previous.tenant_id = v_tenant
         and previous.job_id = v_job.id
         and previous.kind = v_notice_kind
         and previous.channel = 'whatsapp'), 0) + 1,
    gen_random_uuid(), v_now, v_actor, v_phone, 'pending', v_now,
    v_now + public.workshop_notice_lifetime_internal(v_notice_kind), v_actor, v_now,
    jsonb_strip_nulls(jsonb_build_object(
      'operation_key', v_key,
      'description', v_description,
      'amount', v_total - v_approved,
      'total', v_total,
      'approved_total', v_approved,
      'lines', v_lines))
  )
  returning * into v_notice;

  -- El despacho firma como quien lo pidió y devuelve la sesión como la
  -- encontró.
  v_state := public.workshop_notice_dispatch_whatsapp_internal(v_notice.id, v_now, true);
  select * into v_notice from public.workshop_customer_notices notice where notice.id = v_notice.id;

  if v_state = 'pending' then
    -- Sin la plantilla aprobada no sale después: lo pidió una persona ahora.
    update public.workshop_customer_notices
       set state = 'skipped', reason = 'template_not_approved', updated_at = clock_timestamp()
     where id = v_notice.id;
    return public.job_change_request_refusal_internal('template_not_approved');
  end if;
  if v_state is distinct from 'sent' or v_notice.message_id is null then
    return public.job_change_request_refusal_internal(
      case
        when coalesce(v_notice.reason, '') like 'send_%' then 'send_failed'
        else coalesce(v_notice.reason, 'send_failed')
      end,
      v_notice.reason);
  end if;

  -- «Notificar» resuelve la diferencia: lo autorizó el taller y el cliente
  -- quedó avisado.
  if v_kind = 'notice' then
    v_approval := public.register_mechanic_job_approval_internal(
      v_job.id, 'workshop', 'change', v_total,
      jsonb_build_object('workshop_notice_id', v_notice.id, 'message_id', v_notice.message_id),
      left('Avisado por WhatsApp: ' || v_description, 500), v_actor, null,
      'change-notice:' || v_notice.id, true);
  end if;

  return jsonb_build_object(
    'ok', true,
    'accepted', true,
    'duplicate', false,
    'kind', v_kind,
    'notice_id', v_notice.id,
    'message_id', v_notice.message_id,
    'amount', v_total - v_approved,
    'total', v_total,
    'approval', v_approval);
end;
$$;

revoke all on function public.job_change_request_refusal_internal(text, text)
  from public, anon, authenticated;
revoke all on function public.request_mechanic_job_change_v1(uuid, text, text, text)
  from public, anon;
grant execute on function public.request_mechanic_job_change_v1(uuid, text, text, text)
  to authenticated;

-- Cuándo deja de valer un aviso de cambio.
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
  elsif p_kind in ('change_approval', 'change_notice') then
    -- Un cambio se pide o se cuenta mientras la bici sigue en el taller o
    -- esperando el retiro.
    if v_delivery or v_status in ('CANCELADO', 'RETIRO_SIN_SERVICIO') then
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

-- La plantilla de cada aviso de cambio.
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
    when 'change_approval' then array['taller_cambio_aprobacion_v1']
    when 'change_notice' then array['taller_cambio_aviso_v1']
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

-- El despacho: los dos textos del cambio, con lo que escribió quien lo pidió.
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
  v_change_text text;
  v_change_amount text;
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
  elsif v_reason is null and v_template in ('taller_cambio_aprobacion_v1', 'taller_cambio_aviso_v1') then
    -- Lo escribió quien pidió el cambio (B3.3): qué se encontró o se hizo,
    -- y la plata que se le dijo. El total con el cambio es el que aprueba
    -- «Sí, háganlo».
    v_change_text := nullif(btrim(coalesce(v_notice.details->>'description', '')), '');
    v_total := nullif(v_notice.details->>'total', '')::numeric;
    v_change_amount := public.workshop_notice_money_internal(case
      when v_template = 'taller_cambio_aprobacion_v1'
        then nullif(v_notice.details->>'amount', '')::numeric
      else v_total
    end);
    if v_change_text is null or v_total is null or v_change_amount is null then
      v_reason := 'no_change_details';
    end if;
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
    elsif v_template = 'taller_cambio_aprobacion_v1' then
      v_params := array[v_greeting, v_item, v_change_text, v_change_amount];
      v_caption := format(
        'Hola %s, durante el servicio de tu %s encontramos %s. Este cambio tiene un valor de %s y necesitamos tu confirmación antes de hacerlo.',
        v_greeting, v_item, v_change_text, v_change_amount);
    elsif v_template = 'taller_cambio_aviso_v1' then
      v_params := array[v_greeting, v_item, v_change_text, v_change_amount];
      v_caption := format(
        'Hola %s, hicimos un cambio en el servicio de tu %s y te lo contamos: %s. Con esto, el total queda en %s. Si tienes alguna duda, lo conversamos por aquí.',
        v_greeting, v_item, v_change_text, v_change_amount);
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
      -- «Sí, háganlo» y «No, gracias» llevan su clave (B3.3); el monto de la
      -- tarjeta es el total con el cambio, el que queda aprobado.
      if v_template = 'taller_cambio_aprobacion_v1' then
        v_request := v_request || jsonb_build_object(
          'actionType', 'approve_change',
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

-- Los toques «Sí, háganlo» y «No, gracias».
CREATE OR REPLACE FUNCTION public.apply_whatsapp_job_action(p_job_id uuid, p_action text, p_external_message_id text DEFAULT NULL::text, p_payload jsonb DEFAULT '{}'::jsonb, p_reply_to_external_message_id text DEFAULT NULL::text, p_action_revision_ms bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_action text := lower(btrim(coalesce(p_action, '')));
  v_event record;
  v_job record;
  v_outbound record;
  v_action_token text;
  v_sender_wa_id text;
  v_expected_token text;
  v_action_family text;
  v_terminal_status text;
  v_quotation_status text;
  v_reason text;
  v_operation_key uuid;
  v_transition_result jsonb;
  v_action_response jsonb;
  v_status_code text;
  v_status_id uuid;
  v_previous_status text;
  v_reply_id uuid;
  v_approval jsonb;
  v_change_notice public.workshop_customer_notices%rowtype;
  v_change_job public.mechanic_jobs%rowtype;
  v_change_result jsonb;
  v_line jsonb;
begin
  if nullif(btrim(coalesce(p_external_message_id, '')), '') is null then
    raise exception 'WhatsApp external_message_id is required'
      using errcode = '22023';
  end if;

  if v_action not in (
    'approve_quote', 'approve_budget', 'approve_estimate',
    'reject_quote', 'reject_budget', 'reject_estimate',
    'review_quote', 'defer_quote',
    'approve_change', 'decline_change',
    'confirm_delivery', 'cancel_delivery'
  ) then
    raise exception 'Unsupported WhatsApp job action: %', p_action
      using errcode = '22023';
  end if;

  -- Do not trust caller-supplied payload. Prove the operation from the raw,
  -- uniquely keyed event plus the canonical inbound message and binding.
  select
    event.id as event_id,
    event.tenant_id,
    event.channel_id,
    event.payload as event_payload,
    message.id as message_id,
    coalesce(message.metadata, '{}'::jsonb) as message_metadata,
    message.conversation_id,
    binding.id as binding_id,
    binding.customer_id,
    binding.external_wa_id,
    binding.external_phone_number,
    conversation.status as conversation_status,
    event.payload #>> '{message,context,id}' as reply_to_external_message_id
  into v_event
  from public.whatsapp_webhook_events event
  join public.messages message
    on message.external_provider = 'whatsapp'
   and message.external_message_id = p_external_message_id
   and message.message_direction = 'inbound'
   and message.tenant_id = event.tenant_id
  join public.conversations conversation
    on conversation.id = message.conversation_id
   and conversation.tenant_id = event.tenant_id
   and conversation.type = 'support'
  join public.whatsapp_conversation_bindings binding
    on binding.conversation_id = conversation.id
   and binding.channel_id = event.channel_id
   and binding.tenant_id = event.tenant_id
  join public.whatsapp_channels channel
    on channel.id = binding.channel_id
   and channel.tenant_id = binding.tenant_id
   and channel.is_active
  join public.customers customer
    on customer.id = binding.customer_id
   and customer.tenant_id = event.tenant_id
   and coalesce(customer.is_active, true)
  where event.event_key = 'message:' || p_external_message_id
    and event.event_type = 'message'
    and event.direction = 'inbound'
    and event.payload #>> '{message,id}' = p_external_message_id
  for update of event, message, conversation;

  if not found then
    raise exception 'WhatsApp message, binding, customer, and tenant are not linked'
      using errcode = '42501';
  end if;

  v_action_token := coalesce(
    v_event.event_payload #>> '{message,interactive,button_reply,id}',
    v_event.event_payload #>> '{message,interactive,list_reply,id}',
    v_event.event_payload #>> '{message,button,payload}'
  );
  if p_action_revision_ms is null or p_action_revision_ms <= 0
     or nullif(btrim(coalesce(p_reply_to_external_message_id, '')), '') is null then
    raise exception 'WhatsApp job action requires a bound request revision'
      using errcode = '42501';
  end if;

  v_expected_token := format(
    'job:%s:%s:%s',
    p_job_id,
    v_action,
    p_action_revision_ms
  );
  if v_action_token is distinct from v_expected_token then
    raise exception 'WhatsApp action token does not match the requested job action'
      using errcode = '42501';
  end if;

  if v_event.reply_to_external_message_id
       is distinct from p_reply_to_external_message_id then
    raise exception 'WhatsApp reply is not bound to the action request'
      using errcode = '42501';
  end if;

  v_sender_wa_id := nullif(
    v_event.event_payload #>> '{message,from}',
    ''
  );
  if v_sender_wa_id is null
     or (
       public.normalize_whatsapp_phone(v_sender_wa_id)
         is distinct from public.normalize_whatsapp_phone(v_event.external_wa_id)
       and public.normalize_whatsapp_phone(v_sender_wa_id)
         is distinct from public.normalize_whatsapp_phone(v_event.external_phone_number)
     ) then
    raise exception 'WhatsApp sender does not match the bound customer'
      using errcode = '42501';
  end if;

  -- The canonical inbound message carries the atomic automation receipt. A
  -- terminal replay returns before mutable current-state checks, preserving
  -- the exact committed result after a lost acknowledgement.
  if v_event.message_metadata #>> '{whatsapp_job_action,external_message_id}'
       = p_external_message_id
     and v_event.message_metadata #>> '{whatsapp_job_action,job_id}'
       = p_job_id::text
     and v_event.message_metadata #>> '{whatsapp_job_action,action}'
       = v_action
     and v_event.message_metadata #>> '{whatsapp_job_action,reply_to_external_message_id}'
       = p_reply_to_external_message_id
     and v_event.message_metadata #>> '{whatsapp_job_action,action_revision_ms}'
       = p_action_revision_ms::text then
    return coalesce(
      v_event.message_metadata #> '{whatsapp_job_action,response}',
      '{}'::jsonb
    ) || jsonb_build_object(
      'job_id', p_job_id,
      'action', v_action,
      'external_message_id', p_external_message_id,
      'message_id', v_event.message_id,
      'event_id', v_event.event_id,
      'duplicate', true
    );
  end if;

  if coalesce(v_event.conversation_status, '')
       not in ('pending', 'active') then
    raise exception 'WhatsApp action request conversation is closed'
      using errcode = '23514';
  end if;

  v_action_family := case
    when v_action in (
      'approve_quote', 'approve_budget', 'approve_estimate',
      'reject_quote', 'reject_budget', 'reject_estimate',
      'review_quote', 'defer_quote'
    ) then 'quote'
    when v_action in ('approve_change', 'decline_change') then 'change'
    else 'delivery'
  end;
  v_terminal_status := case
    when v_action in (
      'approve_quote', 'approve_budget', 'approve_estimate',
      'review_quote', 'defer_quote',
      'approve_change',
      'confirm_delivery'
    ) then 'accepted'
    else 'declined'
  end;

  -- The reply must point at the exact outbound card and its server nonce. It
  -- must also still be the latest pending request for this job/action family.
  select
    outbound.id,
    outbound.created_at,
    coalesce(outbound.metadata, '{}'::jsonb) as metadata
  into v_outbound
  from public.messages outbound
  where outbound.conversation_id = v_event.conversation_id
    and outbound.tenant_id = v_event.tenant_id
    and outbound.type = 'action_request'
    and outbound.message_direction = 'outbound'
    and outbound.external_provider = 'whatsapp'
    and coalesce(outbound.external_status, 'accepted') <> 'failed'
    and outbound.external_message_id = p_reply_to_external_message_id
    and coalesce(
      nullif(outbound.metadata->>'target_id', ''),
      nullif(outbound.metadata->>'jobId', '')
    ) = p_job_id::text
    and outbound.metadata->>'action_revision_ms' = p_action_revision_ms::text
    and (
      outbound.metadata->>'action_token' = v_action_token
      or outbound.metadata->>'action_reject_token' = v_action_token
    )
    and coalesce(outbound.metadata->'action_allowed_actions', '[]'::jsonb)
      @> jsonb_build_array(v_action)
  for update;

  if not found then
    raise exception 'WhatsApp action request does not match its outbound card'
      using errcode = '42501';
  end if;
  if lower(coalesce(v_outbound.metadata->>'status', 'pending')) <> 'pending' then
    -- Tocar otra vez el botón que ya se aplicó es la misma decisión, no un
    -- rechazo: se responde como repetida, con su recibo, sin tocar el trabajo.
    -- Sólo una respuesta real deja `responded_at`.
    if lower(v_outbound.metadata->>'status') = v_terminal_status
       and v_outbound.metadata ? 'responded_at' then
      v_action_response := jsonb_build_object(
        'job_id', p_job_id,
        'action', v_action,
        'external_message_id', p_external_message_id,
        'message_id', v_event.message_id,
        'event_id', v_event.event_id,
        'duplicate', true,
        'repeated_answer', true,
        'answered_by_external_message_id',
          v_outbound.metadata->>'response_external_message_id'
      );

      update public.messages
      set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
        'whatsapp_job_action', jsonb_build_object(
          'external_message_id', p_external_message_id,
          'reply_to_external_message_id', p_reply_to_external_message_id,
          'action_revision_ms', p_action_revision_ms,
          'job_id', p_job_id,
          'action', v_action,
          'applied_at', clock_timestamp(),
          'response', v_action_response
        )
      )
      where id = v_event.message_id;

      return v_action_response;
    end if;
    raise exception 'WhatsApp action request already has a terminal response'
      using errcode = '23514';
  end if;
  if exists (
    select 1
    from public.messages newer
    where newer.conversation_id = v_event.conversation_id
      and newer.tenant_id = v_event.tenant_id
      and newer.type = 'action_request'
      and newer.message_direction = 'outbound'
      and newer.external_provider = 'whatsapp'
      and coalesce(newer.external_status, 'accepted') <> 'failed'
      -- El resumen que pidió esta misma tarjeta no la reemplaza: «Revisar y
      -- aprobar» se puede tocar de nuevo y manda otro resumen.
      and not (
        v_action = 'review_quote'
        and newer.metadata->>'card_kind' = 'quote_confirmation'
      )
      and coalesce(
        nullif(newer.metadata->>'target_id', ''),
        nullif(newer.metadata->>'jobId', '')
      ) = p_job_id::text
      and case v_action_family
        when 'quote' then
          coalesce(newer.metadata->'action_allowed_actions', '[]'::jsonb)
            ?| array[
              'approve_quote', 'approve_budget', 'approve_estimate',
              'reject_quote', 'reject_budget', 'reject_estimate',
              'review_quote'
            ]
        when 'change' then
          coalesce(newer.metadata->'action_allowed_actions', '[]'::jsonb)
            ?| array['approve_change', 'decline_change']
        else
          coalesce(newer.metadata->'action_allowed_actions', '[]'::jsonb)
            ?| array['confirm_delivery', 'cancel_delivery']
      end
      and (newer.created_at, newer.id) > (v_outbound.created_at, v_outbound.id)
  ) then
    raise exception 'WhatsApp action request was superseded by a newer card'
      using errcode = '23514';
  end if;

  select
    job.id,
    job.tenant_id,
    job.customer_id,
    job.status,
    job.status_id,
    job.job_type,
    job.workflow_kind,
    job.quotation_status,
    job.quotation_valid_until
  into v_job
  from public.mechanic_jobs job
  where job.id = p_job_id
    and job.tenant_id = v_event.tenant_id
    and job.customer_id = v_event.customer_id
    and job.deleted_at is null
    and (
      exists (
        select 1
        from public.conversations conversation
        where conversation.id = v_event.conversation_id
          and conversation.tenant_id = job.tenant_id
          and conversation.context_type = 'job'
          and conversation.context_id = job.id
      )
      or exists (
        select 1
        from public.conversation_contexts context
        where context.conversation_id = v_event.conversation_id
          and context.tenant_id = job.tenant_id
          and context.context_type = 'job'
          and context.context_id = job.id
      )
    );

  if not found then
    raise exception 'WhatsApp message, customer, tenant, and job are not linked'
      using errcode = '42501';
  end if;

  -- El presupuesto en dos toques (dueño, 2026-12-02). «Revisar y aprobar»
  -- no toca el trabajo: manda el resumen con «Sí, apruebo», «Todavía no» y
  -- «Tengo una consulta». «Todavía no» tampoco: contesta y deja el resumen
  -- abierto, para aprobar después desde el mismo mensaje.
  if v_action in ('review_quote', 'defer_quote') then
    select
      job.id,
      job.tenant_id,
      job.customer_id,
      job.status,
      job.status_id,
      job.job_type,
      job.workflow_kind,
      job.quotation_status,
      job.quotation_valid_until
    into v_job
    from public.mechanic_jobs job
    where job.id = p_job_id
      and job.tenant_id = v_event.tenant_id
      and job.customer_id = v_event.customer_id
      and job.deleted_at is null
    for update;

    if v_job.workflow_kind <> 'quotation'
       or v_job.job_type <> 'quotation' then
      raise exception 'El trabajo no es una cotización.'
        using errcode = '23514';
    end if;
    if v_job.quotation_status is distinct from 'pending' then
      raise exception 'La cotización ya no está pendiente'
        using errcode = '23514';
    end if;
    if v_job.quotation_valid_until is not null
       and v_job.quotation_valid_until < clock_timestamp() then
      raise exception 'La cotización venció y requiere revisión del taller'
        using errcode = '23514';
    end if;

    if v_action = 'review_quote' then
      -- Sin el resumen el toque no sirve. Una falla pasajera al encolar sube
      -- tal cual y Meta lo vuelve a entregar; si falta un dato (el nombre del
      -- cliente, quien atiende el trabajo), es un rechazo que el taller ve.
      v_reply_id := public.whatsapp_quote_confirmation_internal(
        v_event.tenant_id, v_event.conversation_id, v_event.customer_id,
        v_event.external_wa_id, p_job_id, v_outbound.id,
        'quote-review:' || p_external_message_id);
      if v_reply_id is null then
        raise exception 'No se pudo preparar el resumen del presupuesto'
          using errcode = '23514';
      end if;
      update public.messages
      set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
        'reviewed_at', clock_timestamp(),
        'review_external_message_id', p_external_message_id,
        'review_message_id', v_reply_id
      )
      where id = v_outbound.id;
    else
      v_reply_id := public.whatsapp_card_reply_internal(
        v_event.tenant_id, v_event.conversation_id, v_event.customer_id,
        v_event.external_wa_id, p_job_id, 'quote_deferred',
        'card-reply:' || p_external_message_id);
      update public.messages
      set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
        'deferred_at', clock_timestamp(),
        'defer_external_message_id', p_external_message_id
      )
      where id = v_outbound.id;
    end if;

    v_action_response := jsonb_build_object(
      'job_id', p_job_id,
      'action', v_action,
      'quotation_status', v_job.quotation_status,
      'external_message_id', p_external_message_id,
      'message_id', v_event.message_id,
      'event_id', v_event.event_id,
      'reply_message_id', v_reply_id,
      'duplicate', false
    );

    update public.messages
    set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
      'whatsapp_job_action', jsonb_build_object(
        'external_message_id', p_external_message_id,
        'reply_to_external_message_id', p_reply_to_external_message_id,
        'action_revision_ms', p_action_revision_ms,
        'job_id', p_job_id,
        'action', v_action,
        'applied_at', clock_timestamp(),
        'response', v_action_response
      )
    )
    where id = v_event.message_id;

    return v_action_response;
  end if;

  -- Un cambio después de la aprobación (B3.3). «Sí, háganlo» anota el sí al
  -- cambio con el total que vio el cliente; «No, gracias» deja como no
  -- aceptadas las líneas nuevas que el aviso nombraba, tal como estaban
  -- cuando se pidió. Una que alguien cambió después se queda por aprobar.
  if v_action in ('approve_change', 'decline_change') then
    select * into v_change_notice
      from public.workshop_customer_notices notice
     where notice.tenant_id = v_event.tenant_id
       and notice.job_id = p_job_id
       and notice.kind = 'change_approval'
       and notice.id = nullif(v_outbound.metadata->>'workshop_notice_id', '')::uuid;
    if not found then
      raise exception 'WhatsApp change card has no change request'
        using errcode = '42501';
    end if;

    select * into v_change_job
      from public.mechanic_jobs job
     where job.id = p_job_id
       and job.tenant_id = v_event.tenant_id
       and job.deleted_at is null
     for update;
    if public.workshop_notice_stale_reason_internal('change_approval', v_change_job) is not null then
      raise exception 'El trabajo ya está entregado o cancelado'
        using errcode = '23514';
    end if;

    if v_action = 'approve_change' then
      v_approval := public.mechanic_job_register_messaging_approval_internal(
        p_job_id,
        'whatsapp_button',
        v_change_notice.details->>'total',
        jsonb_strip_nulls(jsonb_build_object(
          'inbound_message_id', v_event.message_id,
          'external_message_id', p_external_message_id,
          'card_message_id', v_outbound.id,
          'workshop_notice_id', v_change_notice.id,
          'change', v_change_notice.details->>'description')),
        'whatsapp-button:' || p_external_message_id
      );
      v_change_result := jsonb_build_object('approval', v_approval);
    else
      v_change_result := jsonb_build_object('declined', '[]'::jsonb);
      for v_line in
        select line.value
          from jsonb_array_elements(coalesce(v_change_notice.details->'lines', '[]'::jsonb)) line
         where line.value->>'state' = 'pending'
      loop
        begin
          v_change_result := jsonb_set(v_change_result, '{declined}',
            (v_change_result->'declined') || jsonb_build_array(
              public.decline_mechanic_job_line_internal(
                (v_line->>'id')::uuid,
                v_line->>'version',
                'No, gracias (WhatsApp)',
                'whatsapp_button',
                null,
                'whatsapp-change-decline:' || p_external_message_id || ':' || (v_line->>'id'))));
        exception when others then
          -- Una línea que cambió o se borró después del aviso se queda como
          -- está; el taller la ve en la barra.
          v_change_result := jsonb_set(v_change_result, '{declined}',
            (v_change_result->'declined') || jsonb_build_array(jsonb_build_object(
              'item_id', v_line->>'id', 'kept', left(sqlerrm, 200))));
        end;
      end loop;
    end if;

    v_action_response := jsonb_build_object(
      'job_id', p_job_id,
      'action', v_action,
      'external_message_id', p_external_message_id,
      'message_id', v_event.message_id,
      'event_id', v_event.event_id,
      'workshop_notice_id', v_change_notice.id,
      'duplicate', false
    ) || v_change_result;

    update public.messages
    set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
      'status', v_terminal_status,
      'responded_at', clock_timestamp(),
      'responded_via', 'whatsapp',
      'response_external_message_id', p_external_message_id
    )
    where id = v_outbound.id;

    update public.messages
    set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
      'whatsapp_job_action', jsonb_build_object(
        'external_message_id', p_external_message_id,
        'reply_to_external_message_id', p_reply_to_external_message_id,
        'action_revision_ms', p_action_revision_ms,
        'job_id', p_job_id,
        'action', v_action,
        'applied_at', clock_timestamp(),
        'response', v_action_response
      )
    )
    where id = v_event.message_id;

    perform public.whatsapp_card_reply_internal(
      v_event.tenant_id, v_event.conversation_id, v_event.customer_id,
      v_event.external_wa_id, p_job_id,
      case when v_action = 'approve_change' then 'change_approved' else 'change_declined' end,
      'card-reply:' || p_external_message_id);

    return v_action_response;
  end if;

  if v_action in (
    'approve_quote', 'approve_budget', 'approve_estimate',
    'reject_quote', 'reject_budget', 'reject_estimate'
  ) then
    -- Serialize quotation currency before entering its canonical command, then
    -- fail closed instead of using the command's privileged manual-expiry
    -- override reason.
    select
      job.id,
      job.tenant_id,
      job.customer_id,
      job.status,
      job.status_id,
      job.job_type,
      job.workflow_kind,
      job.quotation_status,
      job.quotation_valid_until
    into v_job
    from public.mechanic_jobs job
    where job.id = p_job_id
      and job.tenant_id = v_event.tenant_id
      and job.customer_id = v_event.customer_id
      and job.deleted_at is null
    for update;

    if v_job.workflow_kind <> 'quotation'
       or v_job.job_type <> 'quotation' then
      raise exception 'El trabajo no es una cotización.'
        using errcode = '23514';
    end if;
    if v_job.quotation_status is distinct from 'pending' then
      raise exception 'La cotización ya no está pendiente'
        using errcode = '23514';
    end if;
    if v_job.quotation_valid_until is not null
       and v_job.quotation_valid_until < clock_timestamp() then
      raise exception 'La cotización venció y requiere revisión del taller'
        using errcode = '23514';
    end if;

    v_quotation_status := case
      when v_action in (
        'approve_quote', 'approve_budget', 'approve_estimate'
      ) then 'approved'
      else 'rejected'
    end;
    v_reason := case v_quotation_status
      when 'approved' then 'Cotización aprobada por cliente vía WhatsApp ('
        || p_external_message_id || ')'
      else 'Cotización rechazada por cliente vía WhatsApp ('
        || p_external_message_id || ')'
    end;
    v_operation_key := md5(
      'whatsapp-job-quotation:' || p_external_message_id
    )::uuid;

    -- B1.2 (R-25): el sí del botón queda como hecho, con el monto que vio el
    -- cliente en la tarjeta. Si no se pudo anotar, la aprobación sigue igual.
    if v_quotation_status = 'approved' then
      v_approval := public.mechanic_job_register_messaging_approval_internal(
        p_job_id,
        'whatsapp_button',
        v_outbound.metadata->>'amount',
        jsonb_strip_nulls(jsonb_build_object(
          'inbound_message_id', v_event.message_id,
          'external_message_id', p_external_message_id,
          'card_message_id', v_outbound.id,
          'parent_card_message_id',
            nullif(v_outbound.metadata->>'parent_card_message_id', '')
        )),
        'whatsapp-button:' || p_external_message_id
      );
    end if;

    perform pg_catalog.set_config(
      'app.messaging_customer_quote_transition_tenant',
      v_event.tenant_id::text,
      true
    );
    v_transition_result := public.transition_mechanic_job_quotation(
      p_job_id,
      v_quotation_status,
      v_reason,
      v_operation_key
    );
    perform pg_catalog.set_config(
      'app.messaging_customer_quote_transition_tenant',
      '',
      true
    );

    v_action_response := jsonb_build_object(
      'job_id', p_job_id,
      'action', v_action,
      'quotation_status', v_quotation_status,
      'external_message_id', p_external_message_id,
      'message_id', v_event.message_id,
      'event_id', v_event.event_id,
      'operation_key', v_operation_key,
      'duplicate', false,
      'canonical_result', v_transition_result,
      'approval', v_approval
    );

    update public.messages
    set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
      'status', v_terminal_status,
      'responded_at', clock_timestamp(),
      'responded_via', 'whatsapp',
      'response_external_message_id', p_external_message_id
    )
    where id = v_outbound.id;

    update public.messages
    set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
      'whatsapp_job_action', jsonb_build_object(
        'external_message_id', p_external_message_id,
        'reply_to_external_message_id', p_reply_to_external_message_id,
        'action_revision_ms', p_action_revision_ms,
        'job_id', p_job_id,
        'action', v_action,
        'quotation_status', v_quotation_status,
        'operation_key', v_operation_key,
        'applied_at', clock_timestamp(),
        'response', v_action_response
      )
    )
    where id = v_event.message_id;

    -- El resumen aprueba también la tarjeta del presupuesto que lo pidió,
    -- para que el chat del ERP la muestre aprobada.
    if nullif(v_outbound.metadata->>'parent_card_message_id', '') is not null then
      update public.messages
      set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
        'status', v_terminal_status,
        'responded_at', clock_timestamp(),
        'responded_via', 'whatsapp',
        'response_external_message_id', p_external_message_id,
        'confirmed_by_message_id', v_outbound.id
      )
      where id = (v_outbound.metadata->>'parent_card_message_id')::uuid
        and tenant_id = v_event.tenant_id
        and conversation_id = v_event.conversation_id;
    end if;

    -- Lo primero que ve el cliente después de aprobar (dueño, 2026-11-08):
    -- un gracias con su bici, no un silencio. Va dentro de la ventana de
    -- 24 horas que abre su toque, así que es un mensaje normal.
    if v_quotation_status = 'approved' then
      perform public.whatsapp_card_reply_internal(
        v_event.tenant_id, v_event.conversation_id, v_event.customer_id,
        v_event.external_wa_id, p_job_id,
        case when v_outbound.metadata->>'card_kind' = 'quote_confirmation'
          then 'quote_approved_confirmed' else 'quote_approved' end,
        'card-reply:' || p_external_message_id);
    end if;

    return v_action_response;
  end if;

  -- A positive delivery acknowledgement uses the same audited canonical
  -- status command as Jobs Table. A negative reply records the customer
  -- decision but deliberately does not move the work backwards.
  v_previous_status := v_job.status;
  if v_action = 'confirm_delivery' then
    if not public.mechanic_job_resolves_completion(
      v_job.status,
      v_job.status_id
    ) then
      raise exception 'El trabajo aún no está terminado para confirmar entrega'
        using errcode = '23514';
    end if;

    v_status_code := 'ENTREGADO';
    select status.id
    into v_status_id
    from public.job_statuses status
    where status.tenant_id = v_event.tenant_id
      and upper(btrim(status.code)) = v_status_code
      and status.is_active
    order by status.sort_order
    limit 1;

    if v_status_id is null then
      raise exception 'Status % not found for tenant %',
        v_status_code, v_event.tenant_id;
    end if;

    v_transition_result := public.transition_mechanic_job_status(
      p_job_id,
      v_status_id,
      'whatsapp-job-status:' || p_external_message_id
    );
    v_status_code := coalesce(
      v_transition_result->>'status',
      v_status_code
    );
  else
    v_status_code := v_previous_status;
    v_status_id := v_job.status_id;
    v_transition_result := null;
  end if;

  v_action_response := jsonb_build_object(
    'job_id', p_job_id,
    'action', v_action,
    'previous_status', v_previous_status,
    'status_code', v_status_code,
    'status_id', v_status_id,
    'external_message_id', p_external_message_id,
    'message_id', v_event.message_id,
    'event_id', v_event.event_id,
    'duplicate', false,
    'canonical_result', v_transition_result
  );

  update public.messages
  set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
    'status', v_terminal_status,
    'responded_at', clock_timestamp(),
    'responded_via', 'whatsapp',
    'response_external_message_id', p_external_message_id
  )
  where id = v_outbound.id;

  update public.messages
  set metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
    'whatsapp_job_action', jsonb_build_object(
      'external_message_id', p_external_message_id,
      'reply_to_external_message_id', p_reply_to_external_message_id,
      'action_revision_ms', p_action_revision_ms,
      'job_id', p_job_id,
      'action', v_action,
      'previous_status', v_previous_status,
      'status_code', v_status_code,
      'applied_at', clock_timestamp(),
      'response', v_action_response
    )
  )
  where id = v_event.message_id;

  return v_action_response;
exception
  when others then
    perform pg_catalog.set_config(
      'app.messaging_customer_quote_transition_tenant',
      '',
      true
    );
    raise;
end;
$function$
;

-- Lo que el cliente lee después de tocar.
CREATE OR REPLACE FUNCTION public.whatsapp_card_reply_internal(p_tenant_id uuid, p_conversation_id uuid, p_customer_id uuid, p_phone text, p_job_id uuid, p_kind text, p_key text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_first text;
  v_item text;
  v_text text;
  v_actor uuid;
  v_claims text := current_setting('request.jwt.claims', true);
  v_sub text := current_setting('request.jwt.claim.sub', true);
  v_result jsonb;
begin
  select * into v_job
    from public.mechanic_jobs job
   where job.id = p_job_id and job.tenant_id = p_tenant_id;
  select * into v_customer
    from public.customers customer
   where customer.id = p_customer_id and customer.tenant_id = p_tenant_id;
  v_first := public.customer_greeting_internal(v_customer);
  v_actor := public.workshop_notice_actor_internal(p_tenant_id, null, v_job.created_by);
  if v_job.id is null or v_first is null or v_actor is null
     or nullif(btrim(coalesce(p_phone, '')), '') is null then
    return null;
  end if;
  v_item := public.workshop_notice_item_internal(v_job);
  v_text := case p_kind
    when 'quote_approved' then format(
      'Gracias, %s, quedó aprobado. Ya nos ponemos manos a la obra con tu %s y te avisamos por aquí apenas terminemos.',
      v_first, v_item)
    when 'question' then format(
      'Claro, %s. Cuéntanos tu consulta por aquí y te respondemos lo antes posible.',
      v_first)
    -- Los del presupuesto en dos toques, con el texto del lienzo aprobado
    -- (2026-12-02).
    when 'quote_approved_confirmed' then format(
      'Listo, %s: quedó aprobado el presupuesto de %s. Empezamos con tu %s y te avisamos por aquí apenas %s.',
      v_first,
      public.workshop_notice_money_internal(public.workshop_notice_quote_total_internal(v_job)),
      v_item,
      case when v_job.intake_kind = 'component' then 'terminemos' else 'esté lista' end)
    -- B3.3: la respuesta al sí o al no de un cambio.
    when 'change_approved' then format(
      'Listo, %s: lo agregamos al trabajo de tu %s. Te avisamos por aquí apenas %s.',
      v_first, v_item,
      case when v_job.intake_kind = 'component' then 'terminemos' else 'esté lista' end)
    when 'change_declined' then format(
      'Entendido, %s: no lo hacemos. Seguimos con lo que ya estaba aprobado y te avisamos por aquí apenas %s.',
      v_first,
      case when v_job.intake_kind = 'component' then 'terminemos' else 'esté lista' end)
    when 'quote_deferred' then format(
      'Sin problema, %s. El presupuesto queda guardado tal cual; cuando lo tengas claro, lo apruebas desde el mismo mensaje, y si algo no te calza, lo conversamos por aquí.',
      v_first)
  end;
  if v_text is null then
    return null;
  end if;

  begin
    perform set_config('request.jwt.claims', jsonb_build_object(
      'sub', v_actor, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_actor::text, true);
    v_result := public.enqueue_whatsapp_message_v1(jsonb_build_object(
      'conversationId', p_conversation_id,
      'phoneNumber', p_phone,
      'contactName', v_customer.name,
      'customerId', v_customer.id,
      'contextType', 'job',
      'contextId', v_job.id,
      'type', 'text',
      'text', v_text,
      'metadata', jsonb_build_object(
        'source', 'workshop_card_reply',
        'client_message_id', p_key,
        'card_reply_kind', p_kind,
        'job_id', v_job.id)));
    perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
    perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
    return nullif(v_result->>'message_id', '')::uuid;
  exception when others then
    -- Una respuesta de cortesía nunca deshace el toque que la pidió.
    raise warning 'whatsapp_card_reply_internal(%): %', p_kind, sqlerrm;
    return null;
  end;
end;
$function$
;

-- Lo que la barra «Aprobado · Actual» necesita para pedir o contar un cambio:
-- el saludo y la bici tal como los escribe la plantilla (la vista previa es
-- el mensaje que sale), lo aprobado y lo de hoy, el camino que usó el taller
-- la última vez con este cliente (el botón lleno), el pedido que todavía no
-- se contesta y, si algo impide mandarlo, por qué.
create function public.mechanic_job_change_context_v1(p_job_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_approval public.mechanic_job_approvals%rowtype;
  v_total numeric;
  v_phone text;
  v_blocked text;
  v_last text;
  v_pending timestamptz;
begin
  select job.tenant_id into v_tenant
    from public.mechanic_jobs job
   where job.id = p_job_id and job.deleted_at is null;
  if v_tenant is null then
    return null;
  end if;
  perform public.assert_workshop_rpc_tenant(v_tenant);

  select * into v_job
    from public.mechanic_jobs job
   where job.id = p_job_id and job.tenant_id = v_tenant;
  select * into v_customer
    from public.customers customer
   where customer.id = v_job.customer_id and customer.tenant_id = v_tenant;
  select * into v_approval
    from public.mechanic_job_approvals approval
   where approval.tenant_id = v_tenant
     and approval.job_id = v_job.id
     and approval.undone_at is null
   order by approval.approved_at desc, approval.created_at desc
   limit 1;
  v_total := public.workshop_notice_quote_total_internal(v_job);
  v_phone := public.normalize_whatsapp_phone(v_customer.phone);

  -- Las mismas razones, en el mismo orden, que `request_mechanic_job_change_v1`.
  v_blocked := case
    when public.workshop_notice_stale_reason_internal('change_approval', v_job) is not null
      then 'job_closed'
    when v_customer.id is null or v_customer.is_active is not true
         or nullif(btrim(coalesce(v_customer.name, '')), '') is null
      then 'no_customer'
    when v_phone is null or v_phone !~ '^569[0-9]{8}$'
      then 'no_mobile'
    when not exists (
      select 1 from public.whatsapp_channels channel
       where channel.tenant_id = v_tenant and channel.is_active)
      then 'no_channel'
  end;

  -- El último camino con este cliente: un pedido o un aviso que salieron, o
  -- un sí a un cambio registrado a mano.
  if v_customer.id is not null then
    select choice into v_last
      from (
        select case notice.kind when 'change_approval' then 'request' else 'notify' end as choice,
               coalesce(notice.sent_at, notice.requested_at, notice.created_at) as at
          from public.workshop_customer_notices notice
         where notice.tenant_id = v_tenant
           and notice.customer_id = v_customer.id
           and notice.kind in ('change_approval', 'change_notice')
           and notice.state = 'sent'
        union all
        select 'register', approval.approved_at
          from public.mechanic_job_approvals approval
          join public.mechanic_jobs job
            on job.id = approval.job_id and job.tenant_id = v_tenant
         where approval.tenant_id = v_tenant
           and job.customer_id = v_customer.id
           and approval.scope = 'change'
           and approval.undone_at is null
           and approval.channel in ('in_person', 'phone', 'workshop')
           and not (coalesce(approval.evidence, '{}'::jsonb) ? 'workshop_notice_id')
      ) choices
     order by choices.at desc
     limit 1;
  end if;

  -- Un pedido que salió después del último sí y todavía no se contesta.
  select coalesce(notice.sent_at, notice.requested_at) into v_pending
    from public.workshop_customer_notices notice
   where notice.tenant_id = v_tenant
     and notice.job_id = v_job.id
     and notice.kind = 'change_approval'
     and notice.state = 'sent'
     and coalesce(notice.sent_at, notice.requested_at)
         > coalesce(v_approval.approved_at, '-infinity'::timestamptz)
   order by notice.occurrence desc
   limit 1;

  return jsonb_build_object(
    'greeting', public.customer_greeting_internal(v_customer),
    'item', public.workshop_notice_item_internal(v_job),
    'approved_total', v_approval.approved_total,
    'total', v_total,
    'amount', v_total - v_approval.approved_total,
    'blocked', v_blocked,
    'templates', jsonb_build_object(
      'approval', public.workshop_notice_template_v2_internal(
        v_tenant, 'change_approval', v_job.intake_kind, false) is not null,
      'notice', public.workshop_notice_template_v2_internal(
        v_tenant, 'change_notice', v_job.intake_kind, false) is not null),
    'last_choice', v_last,
    'pending_request_at', v_pending);
end;
$$;

revoke all on function public.mechanic_job_change_context_v1(uuid) from public, anon;
grant execute on function public.mechanic_job_change_context_v1(uuid) to authenticated;

-- La revisión de Claude nombra los avisos de un cambio.
do $chat$
declare
  v_def text := pg_get_functiondef('public.chat_review_job_card_internal(public.mechanic_jobs)'::regprocedure);
  v_old text := $old$                 when 'pickup_reminder' then 'recordatorio de retiro'
                 else notice.kind end,$old$;
  v_new text := $new$                 when 'pickup_reminder' then 'recordatorio de retiro'
                 when 'change_approval' then 'pedido de aprobación de un cambio'
                 when 'change_notice' then 'aviso de un cambio, autorizado por el taller'
                 else notice.kind end,$new$;
begin
  if (length(v_def) - length(replace(v_def, v_old, ''))) <> length(v_old) then
    raise exception 'chat_review_job_card_internal: las etiquetas no calzan una vez';
  end if;
  execute replace(v_def, v_old, v_new);
end
$chat$;
