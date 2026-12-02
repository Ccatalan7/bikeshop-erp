-- El presupuesto por WhatsApp se aprueba en dos toques (dueño, 2026-12-02).
--
-- Con la v2, «Aprobar presupuesto» aprobaba al primer toque: «algunos
-- aprietan el mensaje para ver el presupuesto y sin querer marcan
-- aprobado… eso puede generar mucha desconfianza», y muchos terminaban
-- escribiendo que necesitaban revisarlo primero. El dueño pidió que la
-- aprobación siga en el chat, «pero mejor diseñada», y aprobó el lienzo
-- «Presupuesto por WhatsApp» («ok me parece bien»):
--
-- 1. `taller_presupuesto_pdf_v3`: el PDF arriba, la bici y el total en el
--    texto, y los botones «Revisar y aprobar» y «Tengo una consulta».
-- 2. «Revisar y aprobar» (`review_quote`) no toca el trabajo: manda el
--    resumen de las líneas con «Sí, apruebo», «Todavía no» y «Tengo una
--    consulta» (una tarjeta `confirm_quote` hija de la anterior).
-- 3. Sólo «Sí, apruebo» (`approve_quote` sobre el resumen) aprueba, y
--    contesta «Listo, …: quedó aprobado el presupuesto de $…». «Todavía no»
--    (`defer_quote`) contesta y deja el resumen abierto.
--
-- Sale sólo donde `company_settings.workshop_quote_review_step` lo enciende:
-- `on` para todos, o una lista de números para probar (el dueño lo prueba
-- primero en su teléfono). Sin esa clave, o mientras Meta no apruebe la v3,
-- todo sigue como antes. Las tarjetas v1 y v2 ya enviadas no cambian.

do $$
declare
  v_expected jsonb := jsonb_build_object(
    'apply_whatsapp_job_action', '9a9078c2e53817f4b349d02557a4c811',
    'whatsapp_card_reply_internal', 'd12a7dc5f24592c135f51df6aac8022c',
    'whatsapp_card_question_reply_v1', '458495c92f3e69797911d5a0bb6ce9d0',
    'workshop_notice_dispatch_whatsapp_internal', '825faa85d2be13ce46e3af1c42b75d95');
  v_name text;
begin
  -- Los cuerpos que se reemplazan son los de 20261108220000 y
  -- 20261121200000. Si alguien los cambió, se revisan antes de pisarlos.
  for v_name in select jsonb_object_keys(v_expected) loop
    if (select md5(p.prosrc)
          from pg_proc p
          join pg_namespace n on n.oid = p.pronamespace
         where n.nspname = 'public' and p.proname = v_name)
       is distinct from v_expected->>v_name then
      raise exception '% cambió desde su última migración; revisarla antes de reemplazarla', v_name;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 1. Dónde está encendido
-- ---------------------------------------------------------------------------

-- `company_settings.workshop_quote_review_step`: `on` lo enciende para todos;
-- si no, es la lista de números que lo prueban, separados por coma (cada
-- número se escribe como sea: «+56 9 1234 5678»). Sin la clave, apagado.
create or replace function public.workshop_quote_review_step_internal(
  p_tenant_id uuid,
  p_phone text
)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce((
    select case
      when lower(btrim(coalesce(setting.value, ''))) in ('on', 'true', 'todos') then true
      else public.normalize_whatsapp_phone(p_phone) = any (
        select public.normalize_whatsapp_phone(btrim(phone.value))
          from unnest(regexp_split_to_array(coalesce(setting.value, ''), '[,;\n]+'))
               as phone(value)
         where btrim(phone.value) <> '')
    end
      from public.company_settings setting
     where setting.tenant_id = p_tenant_id
       and setting.key = 'workshop_quote_review_step'
     order by setting.updated_at desc nulls last
     limit 1), false);
$$;

-- ---------------------------------------------------------------------------
-- 2. El resumen que se confirma
-- ---------------------------------------------------------------------------

-- Una línea por trabajo, con lo que el cliente necesita para saber qué
-- aprueba: el nombre de la línea, qué rueda o qué lado cuando la línea lo
-- dice (la rueda de un servicio sale de su configuración, el lado de un
-- repuesto de la línea), la medida de la rueda y el precio. Las notas del
-- mecánico no salen: son internas. Si el resumen se alarga, lo que falta
-- queda en el PDF.
create or replace function public.workshop_quote_review_summary_internal(
  p_job public.mechanic_jobs,
  p_first text
)
returns text
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_item record;
  v_lines text[] := array[]::text[];
  v_used integer := 0;
  v_more integer := 0;
  v_line text;
  v_name text;
  v_quantity text;
  v_side text;
  v_size text;
  v_detail text;
  v_discount numeric := round(coalesce(p_job.discount_amount, 0));
  v_ready text;
  v_text text;
begin
  for v_item in
    select item.product_name, item.item_type, item.quantity, item.total_price,
           item.location_key, coalesce(item.service_configuration_data, '{}'::jsonb) as config
      from public.mechanic_job_items item
     where item.job_id = p_job.id
       and item.tenant_id = p_job.tenant_id
     order by item.created_at, item.id
  loop
    v_name := nullif(btrim(regexp_replace(coalesce(v_item.product_name, ''), '\s+', ' ', 'g')), '');
    continue when v_name is null;
    v_quantity := case
      when coalesce(v_item.quantity, 1) = 1 then ''
      else replace(rtrim(rtrim(to_char(v_item.quantity, 'FM999990.99'), '0'), '.'), '.', ',') || ' × '
    end;
    v_side := case
      when v_item.item_type = 'service' and v_item.config->>'which_wheel' = 'front' then ', rueda delantera'
      when v_item.item_type = 'service' and v_item.config->>'which_wheel' = 'rear' then ', rueda trasera'
      when coalesce(v_item.item_type, '') <> 'service' and v_item.location_key = 'front' then ' (lado delantero)'
      when coalesce(v_item.item_type, '') <> 'service' and v_item.location_key = 'rear' then ' (lado trasero)'
      else ''
    end;
    v_size := case
      when v_item.config->>'wheel_size' ~ '^v_[0-9]+(_[0-9]+)?$'
        then replace(substr(v_item.config->>'wheel_size', 3), '_', ',') || '"'
      when lower(coalesce(v_item.config->>'wheel_size', '')) = 'v_700c' then '700c'
    end;
    v_detail := concat_ws(', ', v_size,
      case when v_item.config->>'hole_count' ~ '^[0-9]+$' then (v_item.config->>'hole_count') || 'H' end);
    v_line := '• ' || v_quantity || v_name || v_side
      || case when v_detail <> '' then ' (' || v_detail || ')' else '' end
      || ': ' || public.workshop_notice_money_internal(v_item.total_price);
    if v_used + length(v_line) > 700 then
      v_more := v_more + 1;
    else
      v_lines := v_lines || v_line;
      v_used := v_used + length(v_line) + 1;
    end if;
  end loop;

  if v_more > 0 then
    v_lines := v_lines || ('• ' || v_more
      || case when v_more = 1 then ' trabajo más' else ' trabajos más' end
      || ', en el PDF');
  end if;

  if p_job.deadline is not null and p_job.deadline > clock_timestamp() then
    v_ready := case when p_job.intake_kind = 'component' then 'Listo' else 'Lista' end
      || ' aprox. el '
      || (array['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'])[
           extract(isodow from (p_job.deadline at time zone 'America/Santiago'))::integer]
      || ' ' || public.workshop_notice_date_internal(p_job.deadline) || '.';
  end if;

  v_text := 'Este es el resumen antes de aprobar, ' || p_first || ':'
    || E'\n\n' || array_to_string(v_lines, E'\n')
    || E'\n\n'
    || case when v_discount > 0
         then 'Descuento: -' || public.workshop_notice_money_internal(v_discount) || E'\n'
         else '' end
    || 'Total: ' || public.workshop_notice_money_internal(
         public.workshop_notice_quote_total_internal(p_job))
    || coalesce(E'\n' || v_ready, '')
    || E'\n\n' || '¿Confirmas que apruebas el presupuesto?';
  return v_text;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Mandar el resumen, a nombre de quien atiende el trabajo
-- ---------------------------------------------------------------------------

-- Va dentro de la ventana de 24 horas que abre el toque del cliente, así que
-- es un mensaje normal: no necesita plantilla. whatsapp-send verifica el
-- trabajo, pone las claves de «Sí, apruebo» (`approve_quote`) y «Todavía no»
-- (`defer_quote`) y deja la tarjeta `confirm_quote` con la de la plantilla
-- como madre (`parent_card_message_id`).
create or replace function public.whatsapp_quote_confirmation_internal(
  p_tenant_id uuid,
  p_conversation_id uuid,
  p_customer_id uuid,
  p_phone text,
  p_job_id uuid,
  p_parent_message_id uuid,
  p_key text
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_first text;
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
    'type', 'interactive',
    'text', public.workshop_quote_review_summary_internal(v_job, v_first),
    'actionType', 'confirm_quote',
    'actionKind', 'job',
    'actionTargetId', v_job.id,
    'amount', public.workshop_notice_quote_total_internal(v_job),
    'metadata', jsonb_build_object(
      'source', 'workshop_quote_confirmation',
      'client_message_id', p_key,
      'card_kind', 'quote_confirmation',
      'parent_card_message_id', p_parent_message_id,
      'job_id', v_job.id)));
  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
  return nullif(v_result->>'message_id', '')::uuid;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Las funciones que cambian, sobre su cuerpo vivo
-- ---------------------------------------------------------------------------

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
  if v_reason is null then
    v_document_ready := public.workshop_notice_document_ready_internal(v_notice.kind, v_job);
    v_template := public.workshop_notice_template_v2_internal(
      v_notice.tenant_id, v_notice.kind, v_job.intake_kind, v_document_ready);
    -- El presupuesto en dos toques (2026-12-02), sólo donde está encendido
    -- y una vez que Meta aprobó la plantilla.
    if v_template in ('taller_presupuesto_pdf_v2', 'taller_presupuesto_pdf_v1')
       and public.workshop_quote_review_step_internal(v_notice.tenant_id, v_notice.recipient)
       and public.workshop_notice_template_usable_internal(
         v_notice.tenant_id, 'taller_presupuesto_pdf_v3') then
      v_template := 'taller_presupuesto_pdf_v3';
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
  if not p_in_hours or v_template is null then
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
                                         'taller_presupuesto_pdf_v3') then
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
          'client_message_id', 'workshop-notice:' || v_notice.id,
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
                        'taller_presupuesto_pdf_v3') then
        v_request := v_request || jsonb_build_object(
          'actionType', case when v_template = 'taller_presupuesto_pdf_v3'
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
    perform set_config('request.jwt.claims', '', true);
    perform set_config('request.jwt.claim.sub', '', true);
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
begin
  if nullif(btrim(coalesce(p_external_message_id, '')), '') is null then
    raise exception 'WhatsApp external_message_id is required'
      using errcode = '22023';
  end if;

  if v_action not in (
    'approve_quote', 'approve_budget', 'approve_estimate',
    'reject_quote', 'reject_budget', 'reject_estimate',
    'review_quote', 'defer_quote',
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
    else 'delivery'
  end;
  v_terminal_status := case
    when v_action in (
      'approve_quote', 'approve_budget', 'approve_estimate',
      'review_quote', 'defer_quote',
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

CREATE OR REPLACE FUNCTION public.whatsapp_card_question_reply_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_message jsonb := new.metadata #> '{raw_payload,message}';
  v_card public.messages%rowtype;
  v_binding public.whatsapp_conversation_bindings%rowtype;
begin
  if coalesce(v_message #>> '{button,payload}', v_message #>> '{interactive,button_reply,id}')
       is distinct from 'respuesta:1'
     or nullif(v_message #>> '{context,id}', '') is null then
    return null;
  end if;
  select * into v_card
    from public.messages card
   where card.tenant_id = new.tenant_id
     and card.conversation_id = new.conversation_id
     and card.external_provider = 'whatsapp'
     and card.message_direction = 'outbound'
     and card.external_message_id = v_message #>> '{context,id}'
     and card.type = 'action_request'
     and (
       card.metadata->>'template_name' in (
         'taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2', 'taller_presupuesto_pdf_v3')
       or card.metadata->>'card_kind' = 'quote_confirmation'
     )
   limit 1;
  if v_card.id is null then
    return null;
  end if;
  select * into v_binding
    from public.whatsapp_conversation_bindings binding
   where binding.tenant_id = new.tenant_id
     and binding.conversation_id = new.conversation_id
   order by binding.created_at
   limit 1;
  if v_binding.id is null then
    return null;
  end if;
  perform public.whatsapp_card_reply_internal(
    new.tenant_id, new.conversation_id, v_binding.customer_id,
    v_binding.external_wa_id,
    nullif(coalesce(nullif(v_card.metadata->>'target_id', ''), v_card.metadata->>'jobId'), '')::uuid,
    'question', 'card-reply:' || new.external_message_id);
  return null;
exception when others then
  raise warning 'whatsapp_card_question_reply_v1: %', sqlerrm;
  return null;
end;
$function$
;

-- ---------------------------------------------------------------------------
-- 5. Permisos: las internas, cerradas; la acción, sólo para el servicio
-- ---------------------------------------------------------------------------

revoke all on function public.workshop_quote_review_step_internal(uuid, text)
  from public, anon, authenticated, service_role;
revoke all on function public.workshop_quote_review_summary_internal(public.mechanic_jobs, text)
  from public, anon, authenticated, service_role;
revoke all on function public.whatsapp_quote_confirmation_internal(uuid, uuid, uuid, text, uuid, uuid, text)
  from public, anon, authenticated, service_role;
revoke all on function public.workshop_notice_dispatch_whatsapp_internal(uuid, timestamptz, boolean)
  from public, anon, authenticated, service_role;
revoke all on function public.whatsapp_card_reply_internal(uuid, uuid, uuid, text, uuid, text, text)
  from public, anon, authenticated, service_role;
revoke all on function public.whatsapp_card_question_reply_v1()
  from public, anon, authenticated, service_role;
revoke all on function public.apply_whatsapp_job_action(uuid, text, text, jsonb, text, bigint)
  from public, anon, authenticated;
grant execute on function public.apply_whatsapp_job_action(uuid, text, text, jsonb, text, bigint)
  to service_role;

comment on function public.workshop_quote_review_step_internal(uuid, text) is
  'Si el presupuesto por WhatsApp va en dos toques (taller_presupuesto_pdf_v3) para ese número: company_settings.workshop_quote_review_step en on, o el número en su lista.';
comment on function public.workshop_quote_review_summary_internal(public.mechanic_jobs, text) is
  'El resumen que el cliente confirma después de «Revisar y aprobar»: una línea por trabajo con la rueda o el lado, la medida y el precio, el total y la fecha, sin notas internas.';
comment on function public.whatsapp_quote_confirmation_internal(uuid, uuid, uuid, text, uuid, uuid, text) is
  'Encola el resumen del presupuesto con «Sí, apruebo», «Todavía no» y «Tengo una consulta» (tarjeta confirm_quote, hija de la tarjeta de la plantilla).';
