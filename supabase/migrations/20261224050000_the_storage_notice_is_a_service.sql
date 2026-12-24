-- El aviso de que empieza el bodegaje, con otra plantilla. Meta aprobó la v1 y la dejó como
-- publicidad (2026-12-23): un mensaje así cuesta más, no le llega a quien ya recibió mucha
-- publicidad, y aquí un aviso sale sólo como servicio (20261107140000). La v2 dice lo mismo
-- atado al trabajo y a lo que el cliente aceptó.
--
-- El manual dice además qué se hace con quien no acepta mientras la recepción está apagada:
-- el asistente contestó «eso lo decide el dueño».
--
-- Y el bodegaje que alguien agrega en la entrega no sale como «Trabajo realizado»: la línea
-- pasa de la factura al trabajo, y de ahí al comprobante y al correo.

begin;

set local lock_timeout = '5s';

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
    when 'maintenance_reminder' then array['taller_mantencion_v1']
    when 'part_ordered' then array['taller_repuesto_pedido_v1']
    when 'part_late' then array['taller_repuesto_atraso_v1']
    when 'reception_copy' then array['taller_recepcion_firmada_v1']
    when 'storage_notice' then array['taller_bodegaje_aviso_v2']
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
  v_change_text text;
  v_change_amount text;
  v_ask_on date;
  v_part_on date;
  v_part_said text;
  v_reception public.mechanic_job_reception_documents%rowtype;
  v_signed boolean;
  v_free_until date;
  v_storage jsonb;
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
  if v_reason is null and v_notice.kind in ('quote_reminder', 'pickup_reminder', 'storage_notice') then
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
    -- La recepción con su PDF (20261224020000): con el botón que la acepta, o firmada si ya
    -- firmó en el taller. Mientras alguien la tiene abierta para firmar, espera unos minutos.
    if v_notice.kind = 'received' and v_template is not null
       and public.workshop_notice_documents_enabled_internal(v_notice.tenant_id)
       and public.job_reception_applies_internal(v_job) then
      select document.* into v_reception
        from public.mechanic_job_reception_documents document
       where document.tenant_id = v_job.tenant_id and document.job_id = v_job.id
       order by document.version desc limit 1;
      v_signed := exists (select 1 from public.mechanic_job_reception_acceptances acceptance
                           where acceptance.tenant_id = v_job.tenant_id and acceptance.job_id = v_job.id);
      if v_reception.id is not null and not v_signed and v_reception.created_by is not null
         and v_notice.requested_at is null and v_reception.created_at > p_now - interval '10 minutes' then
        update public.workshop_customer_notices
           set available_at = least(v_reception.created_at + interval '10 minutes', expires_at - interval '1 minute'),
               updated_at = clock_timestamp()
         where id = v_notice.id;
        return 'pending';
      end if;
      if public.workshop_notice_template_usable_internal(v_notice.tenant_id,
           case when v_signed then 'taller_recepcion_firmada_v1' else 'taller_recepcion_pdf_v1' end) then
        v_template := case when v_signed then 'taller_recepcion_firmada_v1' else 'taller_recepcion_pdf_v1' end;
        v_reception := public.job_reception_current_internal(v_job, v_notice.actor_id);
      else
        v_reception := null;
      end if;
    elsif v_notice.kind = 'reception_copy' and v_template is not null then
      select document.* into v_reception
        from public.mechanic_job_reception_documents document
       where document.id = v_notice.source_id and document.tenant_id = v_notice.tenant_id;
    end if;
    -- «Lista» dice hasta cuándo es sin costo a quien aceptó sus condiciones.
    if v_template = 'taller_lista_v4' then
      select public.job_pickup_free_until_internal(v_job.tenant_id, p_now, (document.document #>> '{terms,free_days}')::integer)
        into v_free_until
        from public.mechanic_job_reception_documents document
       where document.tenant_id = v_job.tenant_id and document.job_id = v_job.id
         and (document.document #>> '{terms,daily_amount}')::integer > 0
         and exists (select 1 from public.mechanic_job_reception_acceptances acceptance where acceptance.document_id = document.id)
       order by document.version desc limit 1;
      if v_free_until is not null and public.workshop_notice_template_usable_internal(v_notice.tenant_id, 'taller_lista_v5') then
        v_template := 'taller_lista_v5';
      end if;
    end if;
    -- El comprobante le pregunta si quiere que le avisen cuando le toque la
    -- próxima mantención (20261218015000), donde está encendido.
    if v_template = 'taller_entregada_pdf_v2' then
      v_ask_on := public.maintenance_question_internal(v_notice, v_job);
      if v_ask_on is not null then
        v_template := 'taller_entregada_pdf_v3';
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

  if v_reason is null and v_template in ('taller_lista_v2', 'taller_lista_v3', 'taller_lista_v4', 'taller_lista_v5',
                                         'taller_puede_retirar_v1', 'taller_retiro_recordatorio_v1') then
    v_location := public.workshop_notice_location_internal(v_notice.tenant_id);
    v_hours := coalesce(public.workshop_notice_hours_internal(v_notice.tenant_id),
      'en nuestro horario de atención');
    if v_location is null then
      v_reason := 'no_store_location';
    end if;
  elsif v_reason is null and v_template = 'taller_mantencion_v1' then
    v_hours := coalesce(public.workshop_notice_hours_internal(v_notice.tenant_id),
      'en nuestro horario de atención');
  end if;

  if v_reason is null
     and v_template in ('taller_entregada_v1', 'taller_entregada_v2', 'taller_entregada_pdf_v1',
                        'taller_entregada_pdf_v2', 'taller_entregada_pdf_v3') then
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
                         'taller_lista_v5', 'taller_recepcion_firmada_v1',
                         'taller_entregada_pdf_v3',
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
  elsif v_reason is null and v_template in ('taller_entregada_pdf_v1', 'taller_entregada_pdf_v2',
                                            'taller_entregada_pdf_v3') then
    v_document_token := public.workshop_notice_document_token_internal(v_notice, 'delivery');
  elsif v_reason is null and v_template in ('taller_recepcion_pdf_v1', 'taller_recepcion_firmada_v1') then
    if v_reception.id is null then
      v_reason := 'no_reception';
    else
      v_document_token := public.job_reception_document_token_internal(v_reception, v_notice.id);
    end if;
  elsif v_reason is null and v_template = 'taller_bodegaje_aviso_v2' then
    v_storage := public.job_storage_internal(v_job, p_now);
    if v_storage is null or (v_storage->>'days')::integer > 0 then
      v_reason := 'job_moved_on';
    end if;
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
    if v_template = 'taller_recepcion_pdf_v1' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, ya tenemos tu %s en el taller. Arriba va el comprobante, con el estado en que llegó y las condiciones del servicio: plazo de retiro, bodegaje y garantía. Revísalo con calma y, si tienes alguna duda, la vemos por aquí.',
        v_greeting, v_item);
    elsif v_template = 'taller_recepcion_firmada_v1' then
      v_params := array[v_greeting, v_item];
      v_caption := format(
        'Hola %s, ya tenemos tu %s en el taller. Arriba va tu copia del comprobante que firmaste, con el estado en que llegó y las condiciones del servicio. Te iremos contando por aquí cómo va el trabajo y, si tienes alguna duda, la vemos en este mismo chat.',
        v_greeting, v_item);
    elsif v_template = 'taller_lista_v5' then
      v_params := array[v_greeting, v_item, v_hours,
        extract(day from v_free_until)::integer || ' de ' || public.month_name_internal(v_free_until)];
      v_caption := format(
        'Hola %s, terminamos el trabajo en tu %s y ya está todo listo para el retiro. Puedes pasar %s. El retiro es sin costo hasta el %s. Si necesitas coordinarlo, avísanos por aquí.',
        v_params[1], v_params[2], v_params[3], v_params[4]);
    elsif v_template = 'taller_bodegaje_aviso_v2' then
      v_free_until := (v_storage->>'free_until')::date;
      v_params := array[v_greeting, v_item, v_job.job_number,
        'list' || public.job_item_ending_internal(v_job, v_item, (
          select count(*)::integer from public.mechanic_job_bikes job_bike
           where job_bike.tenant_id = v_job.tenant_id and job_bike.job_id = v_job.id)),
        extract(day from v_free_until)::integer || ' de ' || public.month_name_internal(v_free_until),
        extract(day from v_free_until + 1)::integer
          || case when extract(month from v_free_until + 1) <> extract(month from v_free_until)
               then ' de ' || public.month_name_internal(v_free_until + 1) else '' end,
        public.workshop_notice_money_internal((v_storage->>'daily_amount')::numeric)];
      v_caption := format(
        'Hola %s, tu %s (trabajo %s) sigue %s para el retiro. Según las condiciones que aceptaste, el retiro es sin costo hasta el %s y desde el %s se aplica el bodegaje, %s por día. Si necesitas más tiempo, cuéntanos y lo conversamos.',
        v_params[1], v_params[2], v_params[3], v_params[4], v_params[5], v_params[6], v_params[7]);
    elsif v_template = 'taller_recibida_v3' then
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
    elsif v_template = 'taller_entregada_pdf_v3' then
      v_params := array[v_greeting, v_item, v_until, public.month_name_internal(v_ask_on)];
      v_caption := format(
        E'Hola %s, gracias por dejar tu %s en nuestras manos. Te dejamos el comprobante del trabajo: el servicio tiene garantía hasta el %s, así que si antes de esa fecha algo no funciona como debería, escríbenos por aquí y lo revisamos.\n\n¿Quieres que te avisemos en %s, cuando le toque la próxima mantención?',
        v_greeting, v_item, v_until, public.month_name_internal(v_ask_on));
    elsif v_template = 'taller_mantencion_v1' then
      v_params := array[v_greeting, v_item, public.maintenance_last_time_internal(v_job), v_hours];
      v_caption := format(
        'Hola %s, nos pediste que te avisáramos cuando a tu %s le tocara mantención, y ya llegó la fecha. %s. Puedes traerla %s. Si prefieres otro momento, respóndenos por aquí.',
        v_greeting, v_item, public.maintenance_last_time_internal(v_job), v_hours);
    elsif v_template in ('taller_repuesto_pedido_v1', 'taller_repuesto_atraso_v1') then
      -- La fecha de ahora, no la de cuando se armó el aviso.
      select due.promised_on, due.said into v_part_on, v_part_said
        from public.job_parts_tell_due_internal(v_notice.tenant_id, p_now, v_job.id) due;
      v_params := array[v_greeting, v_item, v_part_said,
        public.customer_day_internal(v_part_on, public.tenant_business_date(v_notice.tenant_id, p_now))];
      v_caption := format(case v_template
        when 'taller_repuesto_pedido_v1' then
          'Hola %s, para seguir con tu %s estamos esperando %s. Ya hicimos el pedido y llega a más tardar el %s. Apenas terminemos te avisamos por aquí.'
        else
          'Hola %s, tenemos un atraso con tu %s: seguimos esperando %s. La nueva fecha es a más tardar el %s. Disculpa la espera; apenas terminemos te avisamos por aquí.'
        end, v_params[1], v_params[2], v_params[3], v_params[4]);
      if v_part_on is null then
        v_reason := 'job_moved_on';
      end if;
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
        -- En el que pregunta, «Sí, avísame» va primero.
        'index', case when v_template = 'taller_entregada_pdf_v3' then '1' else '0' end,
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
      -- «Acepto las condiciones» acepta la versión que va en este mismo mensaje.
      if v_template = 'taller_recepcion_pdf_v1' then
        v_request := v_request || jsonb_build_object(
          'actionType', 'accept_reception',
          'actionKind', 'job',
          'actionTargetId', v_job.id,
          -- Reenviado con otra versión, el mensaje anterior sigue aceptando la suya.
          'metadata', v_request->'metadata' || jsonb_build_object('reception_document_id', v_reception.id));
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
           reason = null, updated_at = clock_timestamp(),
           -- Lo que se le preguntó, tal cual, y para cuándo: es lo que acepta
           -- al tocar «Sí, avísame».
           details = case
             -- Qué versión de la recepción llevaba: es la que acepta su botón.
             when v_reception.id is not null then coalesce(details, '{}'::jsonb)
               || jsonb_build_object('reception_document_id', v_reception.id)
             when v_template = 'taller_lista_v5' then coalesce(details, '{}'::jsonb)
               || jsonb_build_object('free_until', v_free_until)
             -- Para cuándo se le dijo: si cambia, se le avisa.
             when v_part_on is not null then coalesce(details, '{}'::jsonb)
               || jsonb_build_object('promised_on', v_part_on, 'part', v_part_said)
             when v_ask_on is null then details
             else coalesce(details, '{}'::jsonb) || jsonb_build_object(
               'maintenance_on', v_ask_on, 'maintenance_question', v_caption) end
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

CREATE OR REPLACE FUNCTION public.shop_manual_terms_internal(p_tenant_id uuid)
 RETURNS TABLE(fact_key text, area text, title text, body text, why text, keywords text[], note text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with said as (
    select (terms->>'free_days')::integer as free, (terms->>'daily_amount')::integer as daily, (terms->>'cap_amount')::integer as cap,
           (terms->>'service_warranty_days')::integer as service, (terms->>'parts_warranty_months')::integer as parts
      from public.workshop_reception_terms_internal(p_tenant_id) terms
  ), words as (
    select said.*,
           case said.service when 1 then '1 día' else said.service || ' días' end as service_words,
           case said.parts when 1 then '1 mes' else said.parts || ' meses' end as parts_words,
           -- Los plazos en una frase, como en el documento.
           'retirarla es sin costo hasta ' || case said.free when 1 then '1 día' else said.free || ' días' end
             || ' después del aviso de que está lista'
             || case when said.daily > 0 then '; después, ' || public.workshop_notice_money_internal(said.daily) || ' por día'
                  || case when said.cap > 0 then ', con tope de ' || public.workshop_notice_money_internal(said.cap) else '' end
                else '' end as pickup,
           (select lower(btrim(setting.value)) = 'on' from public.company_settings setting
             where setting.tenant_id = p_tenant_id and setting.key = 'workshop_reception_mode') as is_on
      from said
  )
  select 'garantia', 'clientes', 'Qué garantía tiene lo que hace el taller',
         case when words.service > 0 or words.parts > 0 then concat_ws(E'\n',
           concat_ws(' y ', case when words.service > 0 then words.service_words || ' por el trabajo' end,
                            case when words.parts > 0 then words.parts_words || ' por los repuestos nuevos que puso el taller' end)
             || ', desde el día en que se entrega. Es sin perjuicio de la garantía legal.',
           'Cada entrega conserva la garantía con que salió: hasta cuándo dura lo dice su comprobante.') end,
         'Los plazos se cambian en Taller › Avisos y garantía.',
         array['garantía', 'cuánto dura', 'volvió', 'reclamo', 'falló', 'salió malo', 'repuesto malo', 'comprobante'],
         'los plazos de Avisos y garantía'
    from words
  union all
  select 'condiciones_recepcion', 'recepcion', 'Con qué condiciones se deja una bici',
         case when words.is_on then concat_ws(E'\n',
           'Al dejarla, el cliente acepta el retiro, el bodegaje y la garantía: ' || words.pickup || '.',
           'Le llega el documento por WhatsApp con el botón «Acepto las condiciones». En el mesón también puede firmar en el celular, en «Condiciones y firma».',
           'Si no quiere firmar, la bici se recibe igual y el trabajo sigue. Puede aceptar después, al aprobar el presupuesto.',
           case when words.daily > 0 then 'El bodegaje no se cobra solo: en la entrega se ven los días y el monto, y quien entrega decide si lo agrega a la factura. A quien no aceptó no se le cobra.' end,
           'Las bicis que ya estaban en el taller cuando se encendió no entran.',
           'El documento se ve y se manda de nuevo desde el trabajo: Estado › «Pasos del trabajo» › «Recepción».')
         else concat_ws(E'\n',
           'Los documentos con condiciones y firma están hechos y todavía apagados: se encienden en Taller › Avisos y garantía, «Recepción con condiciones». Mientras tanto nadie firma ni se cobra bodegaje.',
           'Cuando se enciendan, el cliente las acepta por WhatsApp o con su firma en el celular: ' || words.pickup || '.',
           'Si no las acepta, la bici se recibe igual y el trabajo sigue; a ese cliente no se le cobra bodegaje.') end,
         'Los plazos se cambian en Taller › Avisos y garantía. Un cobro que nadie aceptó antes no se puede hacer.',
         array['condiciones', 'firma', 'firmar', 'no quiere firmar', 'aceptar', 'recepción', 'bodegaje', 'guardar', 'retirar', 'hasta cuándo', 'plazo', 'documento', 'dejar la bici', 'abandonada'],
         'los plazos de Avisos y garantía'
    from words;
$function$;

CREATE OR REPLACE FUNCTION public.job_delivery_document_projection_internal(p_document_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object(
    'id', document.id,
    'job_id', document.job_id,
    'job_number', document.job_number,
    'delivered_at', document.delivered_at,
    'service_warranty_days', document.service_warranty_days,
    'service_warranty_expires_at',
      coalesce(warranty.warranty_expires_at, document.service_warranty_expires_at),
    'service_warranty_days_remaining', greatest(
      ceil(extract(epoch from (
        coalesce(warranty.warranty_expires_at, document.service_warranty_expires_at)
        - clock_timestamp()
      )) / 86400.0),
      0
    )::integer,
    'parts_warranty_months', document.parts_warranty_months,
    'parts_warranty_expires_at', document.parts_warranty_expires_at,
    'parts_warranty_days_remaining', greatest(
      ceil(extract(epoch from (document.parts_warranty_expires_at - clock_timestamp())) / 86400.0),
      0
    )::integer,
    'invoice_id', job.invoice_id,
    'bike_image_url', public.job_bike_image_internal(job),
    'snapshot', (document.snapshot - 'client_request' - 'diagnosis' - 'work_performed')
      || jsonb_build_object(
        'bikes', coalesce((
          select jsonb_agg((bike.value - 'work_requested' - 'work_performed') || jsonb_build_object(
                   'brand', null,
                   'model', public.bike_name_for_customer_internal(bike.value->>'brand', bike.value->>'model'))
                 order by bike.ordinality)
            from jsonb_array_elements(case when jsonb_typeof(document.snapshot->'bikes') = 'array' then document.snapshot->'bikes' else '[]' end)
                   with ordinality bike), '[]'::jsonb),
        'lines', coalesce((
          -- El bodegaje es un cobro, no un trabajo hecho: va en la factura.
          select jsonb_agg(line.value - 'catalog_name' - 'before' order by line.ordinality)
            from jsonb_array_elements(case when jsonb_typeof(document.snapshot->'lines') = 'array' then document.snapshot->'lines' else '[]' end)
                   with ordinality line
           where lower(btrim(coalesce(line.value->>'name', ''))) <> 'bodegaje'), '[]'::jsonb),
        -- Sin bicicleta, el componente: «Rueda», y no lo que se anotó de ella.
        'subject_notes', (
          select upper(left(item.name, 1)) || substr(item.name, 2)
            from (select nullif(public.workshop_notice_item_internal(job), 'componente') as name) item)),
    -- El membrete y la dirección de la tienda, de la misma regla que la
    -- oferta de una cotización: lo que la tienda ya publica.
    'storefront', public.storefront_identity_internal(document.tenant_id)
      || jsonb_strip_nulls(jsonb_build_object('storeUrl', (
           select nullif(btrim(setting.value), '')
             from public.website_settings setting
            where setting.tenant_id = document.tenant_id
              and setting.key = 'store_url'
         )))
  )
    from public.mechanic_job_delivery_documents document
    join public.mechanic_jobs job
      on job.id = document.job_id
     and job.tenant_id = document.tenant_id
    left join public.mechanic_job_service_warranty_view warranty
      on warranty.job_id = document.job_id
     and warranty.tenant_id = document.tenant_id
   where document.id = p_document_id;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notice_email_payload_internal(p_notice_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_notice public.workshop_customer_notices%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_tenant public.tenants%rowtype;
  v_settings public.transactional_email_settings%rowtype;
  v_document public.mechanic_job_delivery_documents%rowtype;
  v_store text;
  v_link text;
  v_has_parts boolean := false;
begin
  select * into v_notice from public.workshop_customer_notices where id = p_notice_id;
  select * into v_job from public.mechanic_jobs
   where id = v_notice.job_id and tenant_id = v_notice.tenant_id;
  select * into v_customer from public.customers
   where id = v_job.customer_id and tenant_id = v_job.tenant_id;
  select * into v_tenant from public.tenants where id = v_notice.tenant_id;
  select * into v_settings from public.transactional_email_settings where tenant_id = v_notice.tenant_id;
  v_store := public.workshop_notice_store_url_internal(v_notice.tenant_id);
  v_link := public.workshop_notice_link_internal(v_job, v_notice.kind, v_notice.actor_id);
  if v_notice.kind = 'delivered' then
    select * into v_document from public.mechanic_job_delivery_documents
     where tenant_id = v_job.tenant_id and job_id = v_job.id;
    v_has_parts := coalesce((
      select bool_or(line->>'kind' = 'part')
        from jsonb_array_elements(coalesce(v_document.snapshot->'lines', '[]'::jsonb)) line
    ), false);
  end if;

  return jsonb_build_object(
    'noticeId', v_notice.id,
    'kind', v_notice.kind,
    'recipient', v_notice.recipient,
    'sender', jsonb_strip_nulls(jsonb_build_object(
      'enabled', coalesce(v_settings.enabled, false) and v_settings.delivery_mode = 'send',
      'name', v_settings.from_name,
      'email', v_settings.from_email,
      'replyTo', v_settings.reply_to_email
    )),
    'store', jsonb_strip_nulls(jsonb_build_object(
      'name', v_tenant.shop_name,
      'logoUrl', case
        when v_tenant.logo_url ~* '^https://[^[:space:]]+$' then v_tenant.logo_url
        else (
          select setting.value from public.website_settings setting
           where setting.tenant_id = v_notice.tenant_id
             and setting.key = 'company_logo_url'
             and setting.value ~* '^https://[^[:space:]]+$'
           limit 1
        )
      end,
      'storeUrl', v_store,
      'timezone', coalesce(v_tenant.timezone, 'America/Santiago'),
      'brandColor', (
        select case
          when setting.value ~ '^#[0-9A-Fa-f]{6}$' then upper(setting.value)
          when setting.value ~ '^[0-9]{1,10}$'
            then '#' || upper(lpad(to_hex(setting.value::bigint & 16777215), 6, '0'))
        end
          from public.website_settings setting
         where setting.tenant_id = v_notice.tenant_id and setting.key = 'theme_primary_color'
         limit 1
      )
    )),
    'job', jsonb_strip_nulls(jsonb_build_object(
      'number', v_job.job_number,
      -- El saludo que eligió el cliente (20261121200000); el nombre entero
      -- queda para un correo anterior al cambio.
      'customerName', nullif(btrim(v_customer.name), ''),
      'customerGreeting', public.customer_greeting_internal(v_customer),
      'item', public.workshop_notice_item_internal(v_job),
      'intake', coalesce(v_job.intake_kind, 'bike'),
      -- Qué se le hace, con los nombres de los papeles; al recibirla todavía no se sabe.
      'work', case when v_notice.kind in ('quote_ready', 'ready') then
        nullif(array_to_string(public.job_paper_names_internal(v_job.tenant_id, v_job.id), ' · '), '') end,
      'receivedAt', coalesce(v_job.arrival_date, v_job.created_at),
      'total', case
        when v_notice.kind = 'quote_ready' and coalesce(v_job.total_cost, 0) > 0 then v_job.total_cost
      end
    )),
    'delivery', case when v_notice.kind = 'delivered' and v_document.id is not null then
      jsonb_strip_nulls(jsonb_build_object(
        'deliveredAt', v_document.delivered_at,
        'workPerformed', (
          select string_agg(one.name, ' · ' order by one.ord)
            from (select line.value->>'name' as name, min(line.ordinality) as ord
                    from jsonb_array_elements(coalesce(v_document.snapshot->'lines', '[]'::jsonb)) with ordinality line
                   where lower(btrim(coalesce(line.value->>'name', ''))) <> 'bodegaje'
                   group by 1) one),
        'serviceWarrantyUntil', case
          when v_document.service_warranty_days > 0 then v_document.service_warranty_expires_at
        end,
        'partsWarrantyUntil', case
          when v_has_parts and v_document.parts_warranty_months > 0 then v_document.parts_warranty_expires_at
        end
      ))
    end,
    'link', v_link,
    'linkKind', case when v_link like '%/cuenta/vincular#c=%' then 'claim' else 'portal' end,
    'preferencesLink', case when v_store is null then null else v_store || '/cuenta/perfil' end
  );
end;
$function$;

select tenant.id as taller, public.refresh_shop_manual_terms_internal(tenant.id) as fichas
  from public.tenants tenant
 where tenant.is_active and exists (select 1 from public.shop_manual_entries entry where entry.tenant_id = tenant.id);

commit;
