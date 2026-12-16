-- Vuelta atrás de 20261216080000_claude_closes_what_it_opens: los cuatro cuerpos
-- anteriores y sin las cinco funciones nuevas. Lo ya cerrado queda cerrado.
begin;
set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.chat_review_task_done_reason_internal(p_action chat_review_actions)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_job public.mechanic_jobs%rowtype;
  v_invoice public.sales_invoices%rowtype;
  v_first_at timestamptz;
  v_amount numeric;
  v_line jsonb;
  v_used uuid[] := '{}';
  v_item_id uuid;
  v_tokens text[];
begin
  if p_action.kind <> 'task' or p_action.job_id is null then
    return null;
  end if;
  select * into v_job
    from public.mechanic_jobs job
   where job.tenant_id = p_action.tenant_id
     and job.id = p_action.job_id
     and job.deleted_at is null;
  if not found then
    return null;
  end if;
  select min(m.created_at) into v_first_at
    from public.messages m
   where m.tenant_id = p_action.tenant_id
     and m.id = any (p_action.evidence_message_ids);
  if v_first_at is null then
    return null;
  end if;

  if p_action.payload->>'tarea_tipo' = 'pago' then
    if v_job.invoice_id is null then
      return null;
    end if;
    select * into v_invoice
      from public.sales_invoices invoice
     where invoice.tenant_id = v_job.tenant_id
       and invoice.id = v_job.invoice_id;
    if not found or v_invoice.voided_at is not null then
      return null;
    end if;
    -- Pagada entera, o con un pago por ese monto registrado cerca del aviso
    -- del cliente o después (la gente avisa después de transferir, y a veces
    -- el taller lo registra antes de que avise).
    if coalesce(v_invoice.total, 0) > 0
       and coalesce(v_invoice.balance, 0) <= 0 then
      return 'already_paid';
    end if;
    v_amount := case
      when coalesce(p_action.payload->>'monto', '') ~ '^\d{1,9}(\.\d{1,2})?$'
      then (p_action.payload->>'monto')::numeric end;
    if exists (
      select 1
        from public.sales_payments payment
       where payment.tenant_id = v_job.tenant_id
         and payment.invoice_id = v_job.invoice_id
         and payment.deleted_at is null
         and payment.created_at >= v_first_at - interval '12 hours'
         and (coalesce(v_amount, 0) <= 0
              or abs(payment.amount - v_amount) < 1)
    ) then
      return 'already_paid';
    end if;
    return null;
  end if;

  if jsonb_typeof(p_action.payload->'lineas') = 'array'
     and jsonb_array_length(p_action.payload->'lineas') > 0 then
    -- Cada línea acordada tiene la suya en el trabajo: mismo precio, alguna
    -- palabra del nombre, y agregada o cambiada desde esa conversación. Una
    -- línea que estaba de antes con el mismo precio no cuenta.
    for v_line in
      select value from jsonb_array_elements(p_action.payload->'lineas')
    loop
      select array_agg(distinct case when length(word) > 4
                                then regexp_replace(word, 's$', '')
                                else word end)
        into v_tokens
        from regexp_split_to_table(
               regexp_replace(
                 public.unaccent(lower(coalesce(v_line->>'nombre', ''))),
                 '[^a-z0-9]+', ' ', 'g'), '\s+') word
       where length(word) >= 4;
      if coalesce(cardinality(v_tokens), 0) = 0 then
        return null;
      end if;
      select item.id into v_item_id
        from public.mechanic_job_items item
       where item.tenant_id = v_job.tenant_id
         and item.job_id = v_job.id
         and not (item.id = any (v_used))
         and abs(item.unit_price - (v_line->>'precio')::numeric) < 1
         and greatest(item.created_at, coalesce(item.updated_at, item.created_at))
               >= v_first_at - interval '1 hour'
         and exists (
           select 1
             from unnest(v_tokens) token
            where public.unaccent(lower(item.product_name))
                    like '%' || token || '%'
         )
       order by item.created_at
       limit 1;
      if v_item_id is null then
        return null;
      end if;
      v_used := v_used || v_item_id;
      v_item_id := null;
    end loop;
    return 'already_added';
  end if;

  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.chat_review_settle_internal(p_tenant_id uuid, p_conversation_id uuid DEFAULT NULL::uuid, p_job_id uuid DEFAULT NULL::uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_id uuid;
  v_before text;
  v_changed integer := 0;
begin
  for v_id, v_before in
    select action.id, action.state
      from public.chat_review_actions action
     where action.tenant_id = p_tenant_id
       and (p_conversation_id is null
            or action.conversation_id = p_conversation_id)
       and (p_job_id is null or action.job_id = p_job_id)
       and action.created_at > clock_timestamp() - interval '60 days'
       and (action.state = 'proposed'
            or (action.state = 'applied'
                and action.kind = 'task'
                and action.result->>'task_id' is not null
                and action.result->>'closed_reason' is null
                and action.result->>'lines_added_at' is null
                and (action.payload->>'tarea_tipo' = 'pago'
                     or action.payload->'lineas' is not null)))
     order by action.created_at
     limit 300
  loop
    if public.chat_review_settle_action_internal(v_id)
         is distinct from v_before then
      v_changed := v_changed + 1;
    end if;
  end loop;
  return v_changed;
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_whatsapp_review_requests_v1(p_now timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'extensions'
AS $function$
declare
  v_local_hour integer := extract(hour from (p_now at time zone 'America/Santiago'))::integer;
  v_row record;
  v_phone text;
  v_place text;
  v_channel uuid;
  v_reason text;
  v_name text;
  v_greeting text;
  v_link text;
  v_template text;
  v_caption text;
  v_components jsonb;
  v_binding jsonb;
  v_conversation uuid;
  v_result jsonb;
  v_message uuid;
  v_job public.mechanic_jobs%rowtype;
  v_item text;
  v_sent integer := 0;
  v_skipped integer := 0;
begin
  -- Nadie recibe un pedido de reseña de noche: lo que llega fuera de la
  -- ventana espera a la siguiente pasada dentro de ella (la entrega sigue
  -- vigente 3 días).
  if v_local_hour < 10 or v_local_hour >= 20 then
    return jsonb_build_object('sent', 0, 'skipped', 0, 'outside_hours', true);
  end if;

  for v_row in
    select e.id as event_id, e.tenant_id, e.job_id, e.actor_id,
           j.status as job_status, j.customer_id,
           c.name as customer_name, c.greeting_style as customer_greeting_style,
           c.greeting_custom_name as customer_greeting_custom_name, c.phone as customer_phone
      from public.mechanic_job_delivery_events e
      join public.company_settings s
        on s.tenant_id = e.tenant_id
       and s.key = 'whatsapp_review_request_enabled'
       and s.value = 'true'
      join public.mechanic_jobs j
        on j.id = e.job_id and j.tenant_id = e.tenant_id
      left join public.customers c
        on c.id = j.customer_id and c.tenant_id = j.tenant_id
     where e.event_kind = 'delivered'
       and e.source = 'status_transition'
       and e.occurred_at > p_now - interval '3 days'
       and e.occurred_at <= p_now - interval '3 hours'
       and not exists (
         select 1 from public.whatsapp_review_requests r
          where r.tenant_id = e.tenant_id and r.job_id = e.job_id)
     order by e.occurred_at
     limit 20
  loop
    v_reason := null;
    v_message := null;
    v_phone := public.normalize_whatsapp_phone(v_row.customer_phone);
    v_name := nullif(btrim(coalesce(v_row.customer_name, '')), '');
    v_greeting := public.contact_greeting_name_internal(
      v_row.customer_name, v_row.customer_greeting_style, v_row.customer_greeting_custom_name);

    select nullif(btrim(value), '') into v_place
      from public.website_settings
     where tenant_id = v_row.tenant_id and key = 'google_maps_place_id';
    select id into v_channel
      from public.whatsapp_channels
     where tenant_id = v_row.tenant_id and is_active
     order by created_at
     limit 1;

    if v_row.job_status is distinct from 'ENTREGADO' then
      v_reason := 'job_not_delivered';
    elsif v_row.customer_id is null or v_name is null then
      v_reason := 'no_customer';
    elsif v_phone is null or v_phone !~ '^569[0-9]{8}$' then
      v_reason := 'no_mobile';
    elsif v_row.actor_id is null then
      v_reason := 'no_actor';
    elsif exists (
      select 1 from public.whatsapp_review_requests r
       where r.tenant_id = v_row.tenant_id
         and r.status = 'sent'
         and r.created_at > p_now - interval '365 days'
         and (r.customer_id = v_row.customer_id or r.phone = v_phone)) then
      v_reason := 'asked_this_year';
    elsif v_place is null or v_place !~ '^[A-Za-z0-9_-]{10,}$' then
      v_reason := 'no_review_link';
    elsif v_channel is null then
      v_reason := 'no_channel';
    end if;

    if v_reason is null then
      -- El lugar va sin codificar en el botón: el patrón de arriba sólo deja
      -- letras, números, guion y guion bajo.
      if public.whatsapp_template_approved_internal(v_row.tenant_id, 'resena_google_v3') then
        -- Trato humano (2026-11-08): nombra la bici en vez de la tienda.
        select * into v_job
          from public.mechanic_jobs job
         where job.id = v_row.job_id and job.tenant_id = v_row.tenant_id;
        v_item := public.workshop_notice_item_internal(v_job);
        v_template := 'resena_google_v3';
        v_caption := format(
          'Hola %s, ojalá estés disfrutando tu %s. Si quedaste conforme con el servicio, una reseña en Google nos ayuda mucho.',
          v_greeting, v_item);
        v_components := jsonb_build_array(
          jsonb_build_object(
            'type', 'body',
            'parameters', jsonb_build_array(
              jsonb_build_object('type', 'text', 'text', v_greeting),
              jsonb_build_object('type', 'text', 'text', v_item))),
          jsonb_build_object(
            'type', 'button',
            'sub_type', 'url',
            'index', '0',
            'parameters', jsonb_build_array(jsonb_build_object('type', 'text', 'text', v_place))));
      elsif public.whatsapp_template_approved_internal(v_row.tenant_id, 'resena_google_v2') then
        v_template := 'resena_google_v2';
        v_caption := format(
          'Hola %s, gracias por elegir Viñabike. Si te gustó el servicio, una reseña en Google nos ayuda mucho.',
          v_greeting);
        v_components := jsonb_build_array(
          jsonb_build_object(
            'type', 'body',
            'parameters', jsonb_build_array(jsonb_build_object('type', 'text', 'text', v_greeting))),
          jsonb_build_object(
            'type', 'button',
            'sub_type', 'url',
            'index', '0',
            'parameters', jsonb_build_array(jsonb_build_object('type', 'text', 'text', v_place))));
      else
        v_template := 'resena_google_v1';
        v_link := 'https://search.google.com/local/writereview?placeid=' || v_place;
        v_caption := format(
          'Hola %s, ya entregamos tu bicicleta en Viñabike. ¿Cómo te fue con el servicio? Puedes contarnos con una reseña en Google: %s Gracias por preferirnos.',
          v_greeting, v_link);
        v_components := jsonb_build_array(jsonb_build_object(
          'type', 'body',
          'parameters', jsonb_build_array(
            jsonb_build_object('type', 'text', 'text', v_greeting),
            jsonb_build_object('type', 'text', 'text', v_link))));
      end if;

      begin
        -- Como quien entregó la bici: la cola, la conversación y la bandeja
        -- aplican sus reglas de equipo y de tienda a esa persona.
        perform set_config('request.jwt.claims', jsonb_build_object(
          'sub', v_row.actor_id, 'role', 'authenticated')::text, true);
        perform set_config('request.jwt.claim.sub', v_row.actor_id::text, true);

        v_binding := public.ensure_whatsapp_conversation_binding(
          p_tenant_id => v_row.tenant_id,
          p_channel_id => v_channel,
          p_wa_id => v_phone,
          p_phone_number => v_phone,
          p_contact_name => v_name,
          p_customer_id => v_row.customer_id,
          p_context_type => 'job',
          p_context_id => v_row.job_id,
          p_conversation_id => null);
        v_conversation := (v_binding->>'conversation_id')::uuid;

        -- El texto es el cuerpo aprobado de la plantilla con sus parámetros;
        -- el envío lo acorta al nombre de pila igual que en las demás
        -- plantillas (`template_purpose`).
        v_result := public.enqueue_whatsapp_message_v1(jsonb_build_object(
          'conversationId', v_conversation,
          'phoneNumber', v_phone,
          'contactName', v_name,
          'customerId', v_row.customer_id,
          'contextType', 'job',
          'contextId', v_row.job_id,
          'type', 'template',
          'templateName', v_template,
          'templateLanguage', 'es_CL',
          'caption', v_caption,
          'templateComponents', v_components,
          'metadata', jsonb_build_object(
            'source', 'review_request',
            'client_message_id', 'review-request:' || v_row.job_id,
            'greeting_name_source', 'contact_preference',
            'template_purpose', 'google_review_request',
            'template_name', v_template,
            'template_language', 'es_CL',
            'message_category', 'utility',
            'job_id', v_row.job_id)));
        v_message := nullif(v_result->>'message_id', '')::uuid;
        if v_message is null then
          v_reason := 'send_not_accepted';
        end if;
      exception when others then
        v_reason := left('send_failed: ' || sqlerrm, 240);
      end;
      perform set_config('request.jwt.claims', '', true);
      perform set_config('request.jwt.claim.sub', '', true);
    end if;

    insert into public.whatsapp_review_requests(
      tenant_id, job_id, delivery_event_id, customer_id, phone, actor_id,
      status, reason, message_id)
    values (
      v_row.tenant_id, v_row.job_id, v_row.event_id, v_row.customer_id, v_phone,
      v_row.actor_id,
      case when v_reason is null then 'sent' else 'skipped' end,
      v_reason, v_message)
    on conflict (tenant_id, job_id) do nothing;

    if v_reason is null then
      v_sent := v_sent + 1;
    else
      v_skipped := v_skipped + 1;
    end if;
  end loop;

  return jsonb_build_object('sent', v_sent, 'skipped', v_skipped);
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
$function$;

drop function if exists public.workshop_notice_told_by_person_internal(uuid, timestamptz);
drop function if exists public.customer_complained_internal(uuid, uuid, timestamptz, timestamptz);
drop function if exists public.customer_message_restraint_mode_internal(uuid);
drop function if exists public.chat_review_other_task_done_internal(public.chat_review_actions);
drop function if exists public.chat_review_task_closes_with_internal(jsonb);

notify pgrst, 'reload schema';
commit;
