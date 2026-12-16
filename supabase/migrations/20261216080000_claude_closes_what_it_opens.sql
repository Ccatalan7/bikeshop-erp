-- Claude cierra lo que abre, y al cliente no le llega un mensaje de más.
--
-- Plan «Claude en la operación», módulo 1 (docs/architecture/claude-en-la-operacion.md).
-- Medido el 2026-12-16 con 60 días de chats reales:
--
-- * De 14 tareas de Claude abiertas, 11 ya estaban contestadas: sólo se
--   cerraban solas las de un pago o un adicional. Una tarea vieja abierta
--   además tapa lo nuevo: el 2026-12-15 un cliente volvió a preguntar y Claude
--   no avisó, porque «ya la cubre la tarea pendiente».
-- * 15 de 48 avisos de «lista» llegaron dos veces: la persona lo dijo con el
--   botón del chat y minutos después el ERP lo repitió.
-- * A un cliente que acababa de escribir «iré a sernac» el ERP le pidió una
--   reseña en Google una hora y media después.
--
-- Qué cambia:
-- * Una tarea de contestar se cierra cuando una persona del taller escribe en
--   ese chat después de lo que Claude leyó; una de mandar el presupuesto, cuando
--   sale; y las dos, si la bici se entregó después. Lo demás, y todo reclamo,
--   espera a una persona.
-- * El aviso de «lista» que una persona ya mandó con su botón cuenta como el
--   aviso: queda registrado con su hora y su mensaje, y los recordatorios de
--   retiro se cuentan desde ahí.
-- * Con un reclamo después de la entrega no se pide reseña.
--
-- Interruptor de los dos últimos: `company_settings.customer_message_restraint_mode`
-- (`off`, `shadow`, `on`; sin fila, `shadow`: anota y no cambia nada).

begin;

set local lock_timeout = '5s';

do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.signature, ', ') into v_changed
  from (values
    ('public.chat_review_task_done_reason_internal(public.chat_review_actions)', 'b6ed5f6aa1afa34da95bb4f072399ed1'),
    ('public.chat_review_settle_internal(uuid,uuid,uuid)', '1a7998afca86ab0bc56c9111197b2561'),
    ('public.process_whatsapp_review_requests_v1(timestamptz)', '4b7a293df69fee336158f95c47bdc62e'),
    ('public.process_workshop_customer_notices_v1(timestamptz)', '9d2f40669ddd5e329f5fd31e2ab8e071')
  ) as expected(signature, body)
  left join pg_proc p on p.oid = to_regprocedure(expected.signature)
  where md5(p.prosrc) is distinct from expected.body;
  if v_changed is not null then
    raise exception 'Estas funciones cambiaron desde que se escribió la migración: %', v_changed;
  end if;
end;
$guard$;

-- 1. Con qué se cierra una tarea -------------------------------------------

create function public.chat_review_task_closes_with_internal(p_payload jsonb)
returns text
language sql
immutable
set search_path to 'pg_catalog'
as $function$
  -- El título empieza con un verbo (lo exige la instrucción de Claude). Sólo
  -- se cierran solas las que el ERP puede ver hechas: contestar y mandar el
  -- presupuesto. «Avisar cuando llegue», «corregir la ficha» o una tarea que
  -- además pide otra cosa esperan a una persona. Un reclamo también, aunque
  -- alguien haya escrito: contestarlo no es resolverlo.
  select case
    when title || detail ~ '(reclam|sernac|devoluci|reembols)' or title ~ 'garant'
      then 'person'
    when title ~ ' y (corregir|cambiar|agregar|cargar|arreglar|anotar|registrar|cotizar) '
      then 'person'
    when title ~ '^(responder|contestar|confirmar|contactar|aclarar) ' then 'reply'
    when title ~ '^(armar|rearmar|rehacer|ajustar|mandar|enviar|reenviar) '
     and title ~ 'presupuesto' then 'quote'
    else 'person'
  end
  from (
    select lower(btrim(coalesce(p_payload->>'tarea_titulo', ''))) || ' ' as title,
           lower(coalesce(p_payload->>'tarea_detalle', '')) as detail
  ) task;
$function$;

create function public.chat_review_other_task_done_internal(
  p_action public.chat_review_actions)
returns text
language plpgsql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_closes_with text := public.chat_review_task_closes_with_internal(p_action.payload);
  v_review public.chat_reviews%rowtype;
  v_read_at timestamptz;
begin
  if v_closes_with = 'person' then
    return null;
  end if;
  -- Cuenta lo que pasó después de lo que Claude leyó: lo anterior ya lo sabía
  -- cuando dejó la tarea. (Con la hora del mensaje citado, el «nos vemos» que
  -- cerró una conversación diez días antes daba por hecho un seguimiento.)
  select * into v_review
    from public.chat_reviews review
   where review.tenant_id = p_action.tenant_id
     and review.id = p_action.review_id;
  if not found then
    return null;
  end if;
  v_read_at := coalesce(v_review.started_at, v_review.dispatched_at);

  if v_closes_with = 'reply' and exists (
    select 1
      from public.messages m
     where m.tenant_id = p_action.tenant_id
       and m.conversation_id = p_action.conversation_id
       and m.message_direction = 'outbound'
       and m.message_sequence > v_review.to_sequence
       and not public.chat_after_hours_is_automatic_internal(m.metadata)
       and coalesce(m.external_status, '') <> 'failed'
       and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
  ) then
    return 'answered';
  end if;

  if p_action.job_id is null then
    return null;
  end if;

  -- Salió con «Enviar presupuesto», o alguien adjuntó el PDF en el chat.
  if v_closes_with = 'quote' and (
    exists (
      select 1
        from public.mechanic_job_quote_versions version
       where version.tenant_id = p_action.tenant_id
         and version.job_id = p_action.job_id
         and version.last_sent_at > v_read_at
    ) or exists (
      select 1
        from public.messages m
       where m.tenant_id = p_action.tenant_id
         and m.conversation_id = p_action.conversation_id
         and m.message_direction = 'outbound'
         and m.type = 'file'
         and m.content ilike 'presupuesto%'
         and m.message_sequence > v_review.to_sequence
         and not public.chat_after_hours_is_automatic_internal(m.metadata)
         and coalesce(m.external_status, '') <> 'failed'
         and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
    )
  ) then
    return 'quote_sent';
  end if;

  -- Vino a buscarla: lo que se le debía contestar se vio en el mesón.
  if exists (
    select 1
      from public.mechanic_job_delivery_events event
     where event.tenant_id = p_action.tenant_id
       and event.job_id = p_action.job_id
       and event.event_kind = 'delivered'
       and event.occurred_at > v_read_at
  ) then
    return 'job_delivered';
  end if;
  return null;
end;
$function$;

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
  if p_action.kind <> 'task' then
    return null;
  end if;
  -- Lo que no es un pago ni lleva líneas (contestar, mandar el presupuesto)
  -- se da por hecho con lo que muestran el chat y el trabajo (20261216080000).
  if coalesce(p_action.payload->>'tarea_tipo', 'otra')
       not in ('pago', 'adicional')
     and (jsonb_typeof(p_action.payload->'lineas') is distinct from 'array'
          or p_action.payload->'lineas' = '[]'::jsonb) then
    return public.chat_review_other_task_done_internal(p_action);
  end if;
  if p_action.job_id is null then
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
                and (coalesce(action.payload->>'tarea_tipo', 'otra')
                       in ('pago', 'otra')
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

-- 2. Un mensaje de más no sale ----------------------------------------------

create function public.customer_message_restraint_mode_internal(p_tenant_id uuid)
returns text
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  -- Sin fila, en sombra: una regla nueva anota antes de actuar.
  select coalesce((
    select lower(btrim(setting.value))
      from public.company_settings setting
     where setting.tenant_id = p_tenant_id
       and setting.key = 'customer_message_restraint_mode'
       and lower(btrim(setting.value)) in ('shadow', 'on', 'off')
  ), 'shadow');
$function$;

create function public.customer_complained_internal(
  p_tenant_id uuid, p_customer_id uuid, p_since timestamptz, p_until timestamptz)
returns boolean
language sql
stable security definer
set search_path to 'public', 'pg_temp'
as $function$
  -- Palabras de reclamo en lo que escribió el cliente desde [p_since]. Se mira
  -- desde la entrega: antes, «no frena» o «se pinchó» es lo que vino a
  -- arreglar. De más sólo cuesta una reseña que no se pide; de menos,
  -- pedírsela a quien está molesto. «No hay problema» no es un reclamo.
  select exists (
    select 1
      from public.whatsapp_conversation_bindings binding
      join public.messages m
        on m.tenant_id = binding.tenant_id
       and m.conversation_id = binding.conversation_id
     where binding.tenant_id = p_tenant_id
       and binding.customer_id = p_customer_id
       and m.message_direction = 'inbound'
       and m.created_at > p_since
       and m.created_at <= p_until
       and regexp_replace(
             lower(public.unaccent(coalesce(m.content, ''))),
             '(no (hay|hubo|tengo|tuve|esta|estaba) (con |ningun |mayor )?|sin |ningun )problemas?',
             '', 'g')
           ~ ('(sernac|reclam|estaf|injust|pesim|decepcion|desperfecto|devuelv|devolucion'
              || '|mi plata|no arreglaron|empeor|estoy molest'
              || '|no (me |la |se )?(funcion|anda|frena|sirv|carga|pasan? los cambios)'
              || '|qued(o|aron) (super |muy |re |mas |bien )?mal[ao]?s?\y'
              || '|sigue (igual|mal|sonando|fallando|suelt|con)'
              || '|se (solto|salio|rompio|quebro|tranc|enred|pincho)'
              || '|\yproblemas?\y)')
  );
$function$;

create function public.workshop_notice_told_by_person_internal(
  p_notice_id uuid, p_now timestamptz)
returns boolean
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_notice public.workshop_customer_notices%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_mode text;
  v_message public.messages%rowtype;
begin
  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.id = p_notice_id
     and notice.kind = 'ready'
     and notice.channel = 'whatsapp'
     and notice.state = 'pending'
     and notice.requested_at is null
   for update skip locked;
  if not found then
    return false;
  end if;
  v_mode := public.customer_message_restraint_mode_internal(v_notice.tenant_id);
  if v_mode = 'off' then
    return false;
  end if;

  select * into v_job
    from public.mechanic_jobs job
   where job.id = v_notice.job_id
     and job.tenant_id = v_notice.tenant_id;
  if not found
     or v_job.customer_id is null
     or public.workshop_notice_stale_reason_internal('ready', v_job) is not null then
    return false;
  end if;
  -- El botón del chat no dice de qué trabajo habla: con dos bicis del mismo
  -- cliente en el taller, el aviso del ERP sale igual.
  if exists (
    select 1
      from public.mechanic_jobs other
      left join public.job_statuses status
        on status.id = other.status_id and status.tenant_id = other.tenant_id
     where other.tenant_id = v_job.tenant_id
       and other.customer_id = v_job.customer_id
       and other.id <> v_job.id
       and other.deleted_at is null
       and not coalesce(status.triggers_delivery, false)
       and upper(btrim(coalesce(other.status, '')))
             not in ('ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO')
  ) then
    return false;
  end if;

  select m.* into v_message
    from public.whatsapp_conversation_bindings binding
    join public.messages m
      on m.tenant_id = binding.tenant_id
     and m.conversation_id = binding.conversation_id
   where binding.tenant_id = v_notice.tenant_id
     and binding.customer_id = v_job.customer_id
     and m.message_direction = 'outbound'
     and m.metadata->>'template_name' = 'bicicleta_lista_retiro'
     and not public.chat_after_hours_is_automatic_internal(m.metadata)
     and m.created_at > v_notice.source_at - interval '24 hours'
     and m.created_at <= p_now
     and coalesce(m.external_status, '') <> 'failed'
     and coalesce(m.metadata->>'whatsapp_status', '') <> 'failed'
   order by m.created_at desc
   limit 1;
  if v_message.id is null then
    return false;
  end if;

  if v_mode = 'shadow' then
    update public.workshop_customer_notices notice
       set details = coalesce(notice.details, '{}'::jsonb)
             || jsonb_build_object('told_by_person', v_message.id)
     where notice.id = v_notice.id
       and not coalesce(notice.details, '{}'::jsonb) ? 'told_by_person';
    return false;
  end if;

  update public.workshop_customer_notices notice
     set state = 'sent',
         reason = 'told_by_person',
         template_name = 'bicicleta_lista_retiro',
         message_id = v_message.id,
         sent_at = v_message.created_at,
         updated_at = clock_timestamp()
   where notice.id = v_notice.id;
  return true;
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
  v_note text;
begin
  -- Nadie recibe un pedido de reseña de noche: lo que llega fuera de la
  -- ventana espera a la siguiente pasada dentro de ella (la entrega sigue
  -- vigente 3 días).
  if v_local_hour < 10 or v_local_hour >= 20 then
    return jsonb_build_object('sent', 0, 'skipped', 0, 'outside_hours', true);
  end if;

  for v_row in
    select e.id as event_id, e.tenant_id, e.job_id, e.actor_id,
           e.occurred_at as delivered_at,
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

    -- A quien reclamó no se le pide una reseña (20261216080000).
    v_note := null;
    if v_reason is null
       and public.customer_message_restraint_mode_internal(v_row.tenant_id) <> 'off'
       and public.customer_complained_internal(
             v_row.tenant_id, v_row.customer_id, v_row.delivered_at, p_now) then
      if public.customer_message_restraint_mode_internal(v_row.tenant_id) = 'on' then
        v_reason := 'open_complaint';
      else
        v_note := 'shadow: open_complaint';
      end if;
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
      coalesce(v_reason, v_note), v_message)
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
      -- Si una persona ya le dijo que está lista, ese mensaje es el aviso
      -- (20261216080000).
      if public.workshop_notice_told_by_person_internal(v_notice.id, p_now) then
        v_sent := v_sent + 1;
        continue;
      end if;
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

revoke all on function public.chat_review_task_closes_with_internal(jsonb) from public, anon, authenticated;
revoke all on function public.chat_review_other_task_done_internal(public.chat_review_actions) from public, anon, authenticated;
revoke all on function public.customer_message_restraint_mode_internal(uuid) from public, anon, authenticated;
revoke all on function public.customer_complained_internal(uuid, uuid, timestamptz, timestamptz) from public, anon, authenticated;
revoke all on function public.workshop_notice_told_by_person_internal(uuid, timestamptz) from public, anon, authenticated;
grant execute on function public.chat_review_task_closes_with_internal(jsonb) to service_role;
grant execute on function public.chat_review_other_task_done_internal(public.chat_review_actions) to service_role;
grant execute on function public.customer_message_restraint_mode_internal(uuid) to service_role;
grant execute on function public.customer_complained_internal(uuid, uuid, timestamptz, timestamptz) to service_role;
grant execute on function public.workshop_notice_told_by_person_internal(uuid, timestamptz) to service_role;

notify pgrst, 'reload schema';

commit;
