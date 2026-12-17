-- Vuelta atrás de 20261217180000_the_quote_can_be_adjusted: sin la hoja de ajuste, con el
-- envío del presupuesto, el resumen para aprobar, el PDF y el nombre de la bici como estaban.
-- Lo que se ajustó se queda: las líneas ya salieron del trabajo y están pendientes en la
-- bicicleta. Las anotaciones del historial pasan a ser notas.

begin;

set local lock_timeout = '5s';

drop function public.adjust_job_quote_v1(uuid, jsonb, text, text, text, uuid, text);
drop function public.job_quote_adjust_v1(uuid, uuid, jsonb);
drop function public.job_quote_text_internal(public.mechanic_jobs, text, jsonb);

CREATE OR REPLACE FUNCTION public.send_job_quote_v1(p_job_id uuid, p_conversation_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_actor uuid := auth.uid();
  v_tenant uuid := public.user_tenant_id();
  v_now timestamptz := clock_timestamp();
  v_job public.mechanic_jobs%rowtype;
  v_customer public.customers%rowtype;
  v_binding public.whatsapp_conversation_bindings%rowtype;
  v_notice public.workshop_customer_notices%rowtype;
  v_phone text;
  v_resent boolean := false;
  v_state text;
  v_reason text;
begin
  if v_actor is null or v_tenant is null
     or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'Active messaging staff required' using errcode = '42501';
  end if;

  -- El trabajo queda tomado hasta terminar: dos toques seguidos no mandan
  -- dos presupuestos.
  select * into v_job
    from public.mechanic_jobs job
   where job.id = p_job_id
     and job.tenant_id = v_tenant
     and job.deleted_at is null
   for update;
  if not found then
    return public.job_quote_send_refusal_internal('job_not_found');
  end if;
  if v_job.workflow_kind is distinct from 'quotation'
     or v_job.job_type is distinct from 'quotation' then
    return public.job_quote_send_refusal_internal('not_a_quote');
  end if;
  if v_job.approved_by_customer is true or v_job.quotation_status = 'approved' then
    return public.job_quote_send_refusal_internal('quote_approved');
  end if;
  if v_job.quotation_status = 'rejected' then
    return public.job_quote_send_refusal_internal('quote_rejected');
  end if;
  if v_job.quotation_status = 'expired'
     or (v_job.quotation_valid_until is not null and v_job.quotation_valid_until <= v_now) then
    return public.job_quote_send_refusal_internal('quote_expired');
  end if;
  if v_job.quotation_status is distinct from 'pending' then
    return public.job_quote_send_refusal_internal('quote_not_pending');
  end if;
  if not exists (
    select 1 from public.mechanic_job_items item
     where item.job_id = v_job.id and item.tenant_id = v_tenant) then
    return public.job_quote_send_refusal_internal('no_lines');
  end if;
  if public.workshop_notice_quote_total_internal(v_job) <= 0 then
    return public.job_quote_send_refusal_internal('no_total');
  end if;

  select * into v_customer
    from public.customers customer
   where customer.id = v_job.customer_id
     and customer.tenant_id = v_tenant;
  if not found or v_customer.is_active is not true
     or nullif(btrim(coalesce(v_customer.name, '')), '') is null then
    return public.job_quote_send_refusal_internal('no_customer');
  end if;

  if p_conversation_id is not null then
    select * into v_binding
      from public.whatsapp_conversation_bindings binding
     where binding.tenant_id = v_tenant
       and binding.conversation_id = p_conversation_id
     order by binding.last_inbound_at desc nulls last, binding.created_at
     limit 1;
    if not found or v_binding.customer_id is distinct from v_customer.id then
      return public.job_quote_send_refusal_internal('conversation_mismatch');
    end if;
    v_phone := public.normalize_whatsapp_phone(v_binding.external_wa_id);
    if v_phone !~ '^[0-9]{8,15}$' then
      v_phone := null;
    end if;
  else
    v_phone := public.normalize_whatsapp_phone(v_customer.phone);
    if v_phone !~ '^569[0-9]{8}$' then
      v_phone := null;
    end if;
  end if;
  if v_phone is null then
    return public.job_quote_send_refusal_internal('no_mobile');
  end if;

  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.tenant_id = v_tenant
     and notice.job_id = v_job.id
     and notice.kind = 'quote_ready'
     and notice.channel = 'whatsapp'
   for update;
  if found then
    if v_notice.state = 'sent' and v_notice.sent_at > v_now - interval '2 minutes' then
      return public.job_quote_send_refusal_internal('sent_just_now');
    end if;
    v_resent := v_notice.state = 'sent';
    update public.workshop_customer_notices
       set state = 'pending',
           reason = null,
           sent_at = null,
           message_id = null,
           provider_message_id = null,
           lease_owner = null,
           lease_until = null,
           customer_id = v_customer.id,
           recipient = v_phone,
           actor_id = v_actor,
           requested_by = v_actor,
           requested_at = v_now,
           source_at = v_now,
           available_at = v_now,
           expires_at = v_now + public.workshop_notice_lifetime_internal('quote_ready'),
           updated_at = v_now
     where id = v_notice.id;
  else
    insert into public.workshop_customer_notices (
      tenant_id, job_id, customer_id, kind, channel, source_id, source_at, actor_id,
      recipient, state, available_at, expires_at, requested_by, requested_at
    ) values (
      v_tenant, v_job.id, v_customer.id, 'quote_ready', 'whatsapp', gen_random_uuid(), v_now,
      v_actor, v_phone, 'pending', v_now,
      v_now + public.workshop_notice_lifetime_internal('quote_ready'), v_actor, v_now
    )
    returning * into v_notice;
  end if;

  -- El despacho firma como quien lo pidió y devuelve la sesión como la
  -- encontró.
  v_state := public.workshop_notice_dispatch_whatsapp_internal(v_notice.id, v_now, true);

  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.id = v_notice.id;

  if v_state = 'sent' and v_notice.message_id is not null then
    -- Lo que salió deja el trabajo esperando la respuesta.
    perform public.mechanic_job_follow_step_internal(
      v_tenant, v_job.id, 'send_quote',
      'paso:send_quote:' || v_notice.id::text || ':'
        || floor(extract(epoch from v_now) * 1000)::bigint::text);
    return jsonb_build_object(
      'ok', true,
      'accepted', true,
      'queued', true,
      'retry_safe', false,
      'external_status', 'queued',
      'message_id', v_notice.message_id,
      'conversation_id', (
        select message.conversation_id
          from public.messages message
         where message.id = v_notice.message_id),
      'template_name', v_notice.template_name,
      'notice_id', v_notice.id,
      'resent', v_resent);
  end if;
  if v_state = 'pending' then
    return public.job_quote_send_refusal_internal('waiting_template');
  end if;
  v_reason := coalesce(v_notice.reason, 'not_sent');
  return public.job_quote_send_refusal_internal(
    case
      when v_reason like 'send_%' then 'send_failed'
      when v_reason = 'job_moved_on' then 'quote_not_pending'
      else v_reason
    end,
    v_reason);
end;
$function$;

CREATE OR REPLACE FUNCTION public.job_quote_send_refusal_internal(p_reason text, p_detail text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select jsonb_build_object(
    'ok', false,
    'accepted', false,
    'retry_safe', false,
    'reason', p_reason,
    'message', case p_reason
      when 'job_not_found' then 'No encontramos ese trabajo.'
      when 'not_a_quote' then 'Este trabajo ya no tiene un presupuesto por aprobar.'
      when 'quote_approved' then 'El presupuesto ya está aprobado.'
      when 'quote_rejected' then 'El cliente rechazó este presupuesto. Déjalo pendiente de nuevo antes de enviarlo.'
      when 'quote_expired' then 'El presupuesto venció. Extiende su vigencia antes de enviarlo.'
      when 'quote_not_pending' then 'El presupuesto ya no está pendiente.'
      when 'no_lines' then 'El presupuesto todavía no tiene trabajos ni repuestos.'
      when 'no_total' then 'El presupuesto suma $0. Revisa los precios antes de enviarlo.'
      when 'no_customer' then 'El trabajo no tiene un cliente activo con nombre.'
      when 'conversation_mismatch' then 'Este chat no es del cliente del trabajo.'
      when 'no_mobile' then 'El cliente no tiene un celular válido para WhatsApp.'
      when 'sent_just_now' then 'El presupuesto salió hace un momento. Si cambiaste algo, espera un par de minutos y envíalo de nuevo.'
      when 'template_not_approved' then 'Meta todavía no aprueba el mensaje del presupuesto. Saldrá solo apenas lo apruebe.'
      when 'waiting_template' then 'Meta todavía no aprueba el mensaje del presupuesto. Saldrá solo apenas lo apruebe.'
      when 'no_actor' then 'Tu usuario no puede enviar mensajes por WhatsApp.'
      when 'no_channel' then 'El taller no tiene un WhatsApp conectado.'
      when 'send_failed' then 'WhatsApp no aceptó el envío. Inténtalo de nuevo.'
      else 'No se pudo enviar el presupuesto.'
    end)
    || case when p_detail is null then '{}'::jsonb
            else jsonb_build_object('detail', left(p_detail, 280)) end;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_quote_review_summary_internal(p_job mechanic_jobs, p_first text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
           item.location_key, coalesce(item.service_configuration_data, '{}'::jsonb) as config,
           -- Otra línea del mismo trabajo se llama igual.
           count(*) over (
             partition by public.job_line_name_key_internal(item.product_name)) > 1 as repeated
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
    -- La rueda o el lado, como lo marcó el mecánico en la línea
    -- (`job_line_side_internal`, lo mismo que dice el PDF).
    v_side := case public.job_line_side_internal(
        v_item.item_type, v_item.location_key, v_item.config, v_item.repeated)
      when 'front_wheel' then ', rueda delantera'
      when 'rear_wheel' then ', rueda trasera'
      when 'both_wheels' then ', ambas ruedas'
      when 'front' then case when v_item.item_type = 'service'
        then ', delantero' else ' (lado delantero)' end
      when 'rear' then case when v_item.item_type = 'service'
        then ', trasero' else ' (lado trasero)' end
      when 'left' then ' (lado izquierdo)'
      when 'right' then ' (lado derecho)'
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
$function$;

CREATE OR REPLACE FUNCTION public.job_quote_document_projection_internal(p_job_id uuid, p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object(
    'job_id', job.id,
    'job_number', job.job_number,
    'valid_until', job.quotation_valid_until,
    'customer', jsonb_build_object('name', nullif(btrim(customer.name), '')),
    'item', public.workshop_notice_item_internal(job),
    'client_request', nullif(btrim(job.client_request), ''),
    'diagnosis', nullif(btrim(job.diagnosis), ''),
    'lines', coalesce((
      select jsonb_agg(jsonb_build_object(
          'kind', case item.item_type
            when 'service' then 'service'
            when 'product' then 'part'
            else 'other'
          end,
          'name', coalesce(nullif(btrim(item.product_name), ''), nullif(btrim(item.description), ''), 'Ítem'),
          'quantity', item.quantity,
          'unit_price', item.unit_price,
          'total', item.total_price)
          -- Qué rueda o qué lado, sólo cuando la línea lo dice: dos
          -- enrayados no son la misma línea.
          || jsonb_strip_nulls(jsonb_build_object(
               'detail', public.job_line_customer_detail_internal(
                 item.item_type, item.location_key, item.service_configuration_data,
                 item.same_name > 1)))
        order by item.created_at, item.id)
        from (
          select line.*,
                 -- Cuántas líneas del trabajo se llaman igual.
                 count(*) over (
                   partition by public.job_line_name_key_internal(
                     coalesce(nullif(btrim(line.product_name), ''), line.description))) as same_name
            from public.mechanic_job_items line
           where line.job_id = job.id
             and line.tenant_id = job.tenant_id
        ) item
    ), '[]'::jsonb),
    'subtotal', (
      select round(coalesce(sum(item.total_price), 0))
        from public.mechanic_job_items item
       where item.job_id = job.id
         and item.tenant_id = job.tenant_id
    ),
    'discount', round(coalesce(job.discount_amount, 0)),
    'total', public.workshop_notice_quote_total_internal(job),
    'storefront', public.storefront_identity_internal(job.tenant_id)
  )
    from public.mechanic_jobs job
    left join public.customers customer
      on customer.id = job.customer_id
     and customer.tenant_id = job.tenant_id
   where job.id = p_job_id
     and job.tenant_id = p_tenant_id
     and job.deleted_at is null;
$function$;

CREATE OR REPLACE FUNCTION public.job_delivery_document_snapshot_internal(p_tenant_id uuid, p_job_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object(
    'job_number', job.job_number,
    'customer', jsonb_build_object('name', nullif(trim(customer.name), '')),
    'client_request', nullif(trim(job.client_request), ''),
    'diagnosis', nullif(trim(job.diagnosis), ''),
    'work_performed', nullif(trim(job.work_performed), ''),
    'subject_notes', nullif(trim(job.subject_notes), ''),
    'bikes', coalesce(
      (
        select jsonb_agg(
          jsonb_build_object(
            'job_bike_id', job_bike.id,
            'brand', nullif(trim(bike.brand), ''),
            'model', nullif(trim(bike.model), ''),
            'year', bike.year,
            'color', nullif(trim(bike.color), ''),
            'serial_number', nullif(trim(bike.serial_number), ''),
            'work_requested', nullif(trim(job_bike.work_requested), ''),
            'work_performed', nullif(trim(job_bike.work_performed), '')
          )
          order by job_bike.order_index, job_bike.created_at
        )
          from public.mechanic_job_bikes job_bike
          left join public.bikes bike
            on bike.id = job_bike.bike_id
           and bike.tenant_id = job_bike.tenant_id
         where job_bike.tenant_id = job.tenant_id
           and job_bike.job_id = job.id
      ),
      (
        select jsonb_build_array(
          jsonb_build_object(
            'job_bike_id', null,
            'brand', nullif(trim(bike.brand), ''),
            'model', nullif(trim(bike.model), ''),
            'year', bike.year,
            'color', nullif(trim(bike.color), ''),
            'serial_number', nullif(trim(bike.serial_number), ''),
            'work_requested', nullif(trim(job.client_request), ''),
            'work_performed', nullif(trim(job.work_performed), '')
          )
        )
          from public.bikes bike
         where bike.id = job.bike_id
           and bike.tenant_id = job.tenant_id
      ),
      '[]'::jsonb
    ),
    'lines', coalesce(
      (
        select jsonb_agg(
          jsonb_build_object(
            'kind', case item.item_type
              when 'service' then 'service'
              when 'product' then 'part'
              else 'other'
            end,
            'name', coalesce(
              nullif(trim(item.product_name), ''),
              nullif(trim(item.description), '')
            ),
            'quantity', item.quantity,
            'job_bike_id', item.job_bike_id
          )
          -- Qué rueda o qué lado, como en el presupuesto.
          || jsonb_strip_nulls(jsonb_build_object(
               'detail', public.job_line_customer_detail_internal(
                 item.item_type, item.location_key, item.service_configuration_data,
                 item.same_name > 1)))
          order by item.created_at, item.id
        )
          from (
            select line.*,
                   count(*) over (
                     partition by line.job_bike_id, public.job_line_name_key_internal(
                       coalesce(nullif(trim(line.product_name), ''), line.description))) as same_name
              from public.mechanic_job_items line
             where line.tenant_id = job.tenant_id
               and line.job_id = job.id
          ) item
      ),
      '[]'::jsonb
    )
  )
    from public.mechanic_jobs job
    left join public.customers customer
      on customer.id = job.customer_id
     and customer.tenant_id = job.tenant_id
   where job.tenant_id = p_tenant_id
     and job.id = p_job_id;
$function$;

CREATE OR REPLACE FUNCTION public.workshop_notice_item_internal(p_job mechanic_jobs)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_item text;
begin
  select nullif(btrim(concat_ws(' ', nullif(btrim(bike.brand), ''), nullif(btrim(bike.model), ''))), '')
    into v_item
    from public.mechanic_job_bikes job_bike
    join public.bikes bike
      on bike.id = job_bike.bike_id
     and bike.tenant_id = job_bike.tenant_id
   where job_bike.tenant_id = p_job.tenant_id
     and job_bike.job_id = p_job.id
   order by job_bike.order_index, job_bike.created_at
   limit 1;
  if v_item is null and p_job.bike_id is not null then
    select nullif(btrim(concat_ws(' ', nullif(btrim(bike.brand), ''), nullif(btrim(bike.model), ''))), '')
      into v_item
      from public.bikes bike
     where bike.id = p_job.bike_id
       and bike.tenant_id = p_job.tenant_id;
  end if;
  if v_item is null and p_job.intake_kind = 'component' and p_job.subject_id is not null then
    select lower(nullif(btrim(subject.name), ''))
      into v_item
      from public.job_subjects subject
     where subject.id = p_job.subject_id
       and subject.tenant_id = p_job.tenant_id;
  end if;
  return coalesce(v_item, case when p_job.intake_kind = 'component' then 'componente' else 'bicicleta' end);
end;
$function$;

drop function public.job_quote_send_internal(uuid, uuid, text, text);
drop function public.job_quote_send_check_internal(public.mechanic_jobs, uuid, timestamptz);
drop function public.job_quote_state_refusal_internal(public.mechanic_jobs, timestamptz);
drop function public.job_quote_seen_internal(uuid, uuid);
drop function public.job_quote_out_internal(jsonb);
drop function public.job_quote_lines_internal(uuid, uuid);
drop function public.job_reason_is_safety_internal(text, text);
drop function public.job_side_for_customer_internal(text, text, text);
drop function public.job_line_says_side_internal(uuid, uuid, text, text, text, text, jsonb);
drop function public.job_line_sides_internal(boolean, text, text, boolean, numeric, text, jsonb);
drop function public.bike_name_for_customer_internal(text, text);

update public.mechanic_job_timeline set event_type = 'note_added', new_value = null where event_type = 'quote_adjusted';
alter table public.mechanic_job_timeline
  drop constraint mechanic_job_timeline_event_type_check,
  add constraint mechanic_job_timeline_event_type_check check (event_type in (
    'created', 'status_changed', 'assigned', 'diagnosis_added', 'parts_added', 'labor_added', 'photo_added',
    'note_added', 'approved', 'invoiced', 'paid', 'completed', 'delivered', 'approval_undone',
    'line_declined', 'line_restored'));

notify pgrst, 'reload schema';

commit;
