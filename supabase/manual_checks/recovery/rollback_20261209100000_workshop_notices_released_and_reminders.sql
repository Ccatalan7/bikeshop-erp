-- Vuelta atrás de 20261209100000_workshop_notices_released_and_reminders.sql.
--
-- Devuelve cada función a como estaba en producción el 2026-12-09 antes de la
-- migración (leídas con pg_get_functiondef), y borra las cinco nuevas. Deja la
-- columna `occurrence`, la regla única con ella y los tipos nuevos en la
-- regla de tipos: las filas que ya se anotaron siguen siendo válidas, y con
-- las funciones de antes ninguna se vuelve a armar ni sale (sin plantilla
-- elegida, un pendiente de un tipo nuevo se omite al vencer).
--
-- Se corre con scripts/db/query.sh production --write --file, con
-- VINABIKE_DB_WRITE_CONFIRM=production, en una transacción.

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
    continue when v_name in ('taller_lista_v2', 'taller_lista_v3', 'taller_lista_v4')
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
$function$;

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

  if v_reason is null and v_template in ('taller_lista_v2', 'taller_lista_v3', 'taller_lista_v4') then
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
                         'taller_recibida_v3', 'taller_lista_v4', 'taller_entregada_pdf_v2') then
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
      if v_template in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2',
                        'taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4') then
        v_request := v_request || jsonb_build_object(
          'actionType', case when v_template in ('taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4')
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
$function$;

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
      ('workshop_parts_warranty_months', v_parts::text)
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
$function$;

CREATE OR REPLACE FUNCTION public.chat_review_job_card_internal(p_job mechanic_jobs)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_strip_nulls(jsonb_build_object(
    'numero', p_job.job_number,
    'estado', p_job.status,
    'estado_desde', public.chat_review_stamp_internal(p_job.status_updated_at),
    'es_garantia', case
      when coalesce(p_job.is_warranty_job, false) or p_job.job_type = 'warranty'
      then true end,
    'bici', (
      select nullif(btrim(concat_ws(' ', bike.brand, bike.model)), '')
        from public.bikes bike
       where bike.tenant_id = p_job.tenant_id
         and bike.id = p_job.bike_id
    ),
    'mecanico', nullif(btrim(coalesce(p_job.assigned_technician_name, '')), ''),
    'pedido_del_cliente',
      nullif(left(btrim(coalesce(p_job.client_request, '')), 300), ''),
    'diagnostico', nullif(left(btrim(coalesce(p_job.diagnosis, '')), 300), ''),
    'notas', nullif(left(btrim(coalesce(p_job.notes, '')), 300), ''),
    'creado', public.chat_review_stamp_internal(p_job.created_at),
    'plazo', public.chat_review_stamp_internal(p_job.deadline),
    'terminado', public.chat_review_stamp_internal(p_job.completed_at),
    'entregado', public.chat_review_stamp_internal(p_job.delivered_at),
    'presupuesto', nullif(jsonb_strip_nulls(jsonb_build_object(
      'estado', p_job.quotation_status,
      'historia', (
        select jsonb_agg(event.item order by event.occurred_at)
          from (
            select e.occurred_at,
                   jsonb_strip_nulls(jsonb_build_object(
                     'cuando', public.chat_review_stamp_internal(e.occurred_at),
                     'paso', case e.event_type
                       when 'converted_to_billable' then 'se facturó'
                       else concat(coalesce(e.from_quotation_status, '—'),
                                   ' → ',
                                   coalesce(e.to_quotation_status, '—'))
                     end,
                     'quien', coalesce(
                       public.erp_actor_display_name(e.actor_id, e.tenant_id),
                       case when e.reason ilike '%por cliente%'
                         then 'el cliente, con el botón de WhatsApp' end),
                     'motivo', nullif(left(btrim(regexp_replace(
                       coalesce(e.reason, ''), '\s*\(wamid[^)]*\)?', '')), 140), '')
                   )) as item
              from public.mechanic_job_mode_events e
             where e.tenant_id = p_job.tenant_id
               and e.job_id = p_job.id
               and e.event_type in ('quotation_status_changed',
                                    'converted_to_billable')
             order by e.occurred_at desc
             limit 10
          ) event
      )
    )), '{}'::jsonb),
    'total', public.workshop_notice_quote_total_internal(p_job),
    'lineas', (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'nombre', left(regexp_replace(item.product_name, '\s+', ' ', 'g'), 120),
               'cantidad', item.quantity,
               'precio', item.unit_price,
               'total', item.total_price,
               'tipo', case item.item_type
                 when 'product' then 'producto'
                 when 'service' then 'servicio'
                 else 'libre' end,
               'lado', nullif(item.location_key, 'none'),
               'agregada', public.chat_review_stamp_internal(item.created_at),
               'cambiada', case
                 when item.updated_at > item.created_at + interval '1 minute'
                 then public.chat_review_stamp_internal(item.updated_at) end
             )) order by item.created_at, item.id)
        from public.mechanic_job_items item
       where item.tenant_id = p_job.tenant_id
         and item.job_id = p_job.id
    ),
    'cobro', coalesce((
      select jsonb_strip_nulls(jsonb_build_object(
               'factura', invoice.invoice_number,
               'estado', case
                 when invoice.voided_at is not null then 'anulada'
                 when invoice.status = 'paid' then 'pagada'
                 when invoice.status = 'draft' then 'borrador'
                 when coalesce(invoice.balance, 0) > 0 then 'emitida, con saldo'
                 else invoice.status end,
               'total', invoice.total,
               'pagado', invoice.paid_amount,
               'saldo', invoice.balance,
               'pagos', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                          'cuando', public.chat_review_stamp_internal(payment.created_at),
                          'monto', payment.amount,
                          'medio', method.name
                        )) order by payment.created_at, payment.id)
                   from public.sales_payments payment
                   left join public.payment_methods method
                     on method.id = payment.payment_method_id
                    and method.tenant_id = payment.tenant_id
                  where payment.tenant_id = invoice.tenant_id
                    and payment.invoice_id = invoice.id
                    and payment.deleted_at is null
               )
             ))
        from public.sales_invoices invoice
       where invoice.tenant_id = p_job.tenant_id
         and invoice.id = p_job.invoice_id
    ), jsonb_build_object(
      'estado', 'sin factura: todavía no se cobra',
      'pagos', '[]'::jsonb
    )),
    'estados', (
      select jsonb_agg(step.item order by step.occurred_at)
        from (
          select t.occurred_at,
                 jsonb_strip_nulls(jsonb_build_object(
                   'cuando', public.chat_review_stamp_internal(t.occurred_at),
                   'de', t.from_status,
                   'a', t.to_status,
                   'quien', public.erp_actor_display_name(
                     t.actor_user_id, t.tenant_id)
                 )) as item
            from public.mechanic_job_status_transitions t
           where t.tenant_id = p_job.tenant_id
             and t.job_id = p_job.id
           order by t.occurred_at desc
           limit 12
        ) step
    ),
    'avisos', (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'cuando', public.chat_review_stamp_internal(
                 coalesce(notice.sent_at, notice.created_at)),
               'aviso', case notice.kind
                 when 'received' then 'bici recibida'
                 when 'quote_ready' then 'presupuesto listo, con botones'
                 when 'ready' then 'bici lista para retiro'
                 when 'delivered' then 'bici entregada, con su garantía'
                 else notice.kind end,
               'estado', case notice.state
                 when 'sent' then 'enviado'
                 when 'skipped' then
                   'no se envió' || coalesce(' (' || notice.reason || ')', '')
                 else notice.state end
             )) order by notice.created_at, notice.id)
        from public.workshop_customer_notices notice
       where notice.tenant_id = p_job.tenant_id
         and notice.job_id = p_job.id
         and notice.channel = 'whatsapp'
    ),
    'garantia', (
      select jsonb_build_object(
               'estado', case warranty.warranty_state
                 when 'active' then 'vigente'
                 when 'expired' then 'vencida'
                 else warranty.warranty_state end,
               'vence', to_char(
                 warranty.warranty_expires_at at time zone 'America/Santiago',
                 'YYYY-MM-DD')
             )
        from public.mechanic_job_service_warranty_view warranty
       where warranty.tenant_id = p_job.tenant_id
         and warranty.job_id = p_job.id
         and warranty.warranty_expires_at is not null
       limit 1
    ),
    'repuestos_por_conseguir', (
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'que', left(coalesce(product.name, need.original_description), 120),
               'cantidad', need.quantity,
               'anotado', public.chat_review_stamp_internal(need.created_at)
             )) order by need.created_at, need.id)
        from public.supply_needs need
        left join public.products product
          on product.id = need.product_id
         and product.tenant_id = need.tenant_id
       where need.tenant_id = p_job.tenant_id
         and need.mechanic_job_id = p_job.id
         and need.cancelled_at is null
         and need.supply_state = 'open'
    )
  ));
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notice_delay_internal(p_kind text)
 RETURNS interval
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select case p_kind
    when 'received' then interval '2 minutes'
    when 'quote_ready' then interval '5 minutes'
    when 'ready' then interval '10 minutes'
    when 'delivered' then interval '2 minutes'
  end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notice_rearms_internal(p_kind text, p_state text, p_reason text, p_old_source_at timestamp with time zone, p_new_source_at timestamp with time zone)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  -- Un aviso omitido porque el trabajo siguió de largo se vuelve a armar
  -- cuando el mismo momento pasa de nuevo, más tarde.
  select p_kind in ('ready', 'delivered')
     and p_state = 'skipped'
     and p_reason = 'job_moved_on'
     and p_old_source_at < p_new_source_at;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notices_next_due_internal(p_now timestamp with time zone)
 RETURNS timestamp with time zone
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select min(case
               when notice.requested_at is not null then greatest(notice.available_at, p_now)
               else least(
                 public.workshop_notice_hours_at_internal(greatest(notice.available_at, p_now)),
                 greatest(notice.expires_at, p_now))
             end)
    from public.workshop_customer_notices notice
   where notice.channel = 'whatsapp'
     and notice.state = 'pending';
$function$;

drop function public.workshop_notice_remind_internal(uuid, timestamptz);
drop function public.workshop_notice_reminders_due_internal(uuid, timestamptz, timestamptz);
drop function public.workshop_notice_reminder_hold_internal(uuid, text, uuid, timestamptz);
drop function public.workshop_notice_open_slot_internal(uuid, timestamptz);
drop function public.workshop_notice_reminders_mode_internal(uuid);
