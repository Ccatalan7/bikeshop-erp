-- Un solo camino para enviar el presupuesto del taller (dueño, 2026-12-03).
--
-- Un mecánico avisó que «varios clientes dicen que tienen problemas al abrir
-- los presupuestos» y que había dos formas de mandarlos. El dueño: «tiene que
-- quedar unificado… no puede ser que una u otra forma sean distintas».
--
-- Las dos formas eran distintas de verdad. Al poner «Esperando aprobación»
-- salía solo, cinco minutos después, el aviso con el PDF y sus botones. Desde
-- el chat, «Solicitudes al cliente › Aprobación de presupuesto» mandaba una
-- tarjeta con «Por favor revisa y responde el presupuesto de PG-…» y los
-- botones «Rechazar» y «Aprobar»: sin PDF, sin líneas y sin total. En las tres
-- semanas anteriores salieron 16 avisos con PDF y 13 de esas tarjetas; 5
-- fallaron porque el cliente no había escrito en 24 horas (131047: una
-- tarjeta no es una plantilla), y en 4 de las 8 que llegaron el cliente
-- escribió que no podía leerlo o que no le aparecía ningún archivo. Dos
-- aprobaron sin haber visto nada. Como el aviso tarda cinco minutos y en el
-- chat no se ve nada mientras tanto, el mecánico mandaba la tarjeta encima.
--
-- El segundo reclamo: un cliente preguntó si le cobraban dos veces el mismo
-- servicio. Eran dos enrayados, uno por rueda, y el PDF no decía la rueda.
--
-- Desde ahora:
--
-- 1. `send_job_quote_v1` es la única orden para enviar un presupuesto a pedido
--    de una persona. Deja el mismo aviso `quote_ready` que el cambio de estado
--    y lo despacha al tiro, con la misma plantilla, el mismo PDF y los mismos
--    botones. Si el aviso automático estaba esperando sus cinco minutos, sale
--    ése; si ya salió, sale de nuevo con el presupuesto como está ahora (y la
--    tarjeta anterior queda reemplazada). No depende de que el trabajo esté en
--    «Esperando aprobación» ni de la hora, y como es una plantilla llega
--    aunque el cliente no haya escrito en 24 horas.
-- 2. whatsapp-send ya no arma la tarjeta sin detalle: una versión anterior de
--    la app que todavía la pide recibe este mismo envío.
-- 3. Cada línea dice su rueda o su lado donde el cliente la lee: el PDF del
--    presupuesto, el comprobante de entrega y el resumen de «Revisar y
--    aprobar». Sale de lo que el mecánico ya marca en la línea.
-- 4. El PDF nombra el botón del mensaje con que viaja.

do $$
declare
  v_expected jsonb := jsonb_build_object(
    'job_delivery_document_snapshot_internal', '1433449c9a08f9663a14380b19a867f9',
    'job_quote_document_projection_internal', '97431c8f75dc8c0fc4bf6d9e7b7843a9',
    'workshop_notice_dispatch_whatsapp_internal', '1320b42a3c50e06718ef02b1516808a0',
    'workshop_notice_document_v1', '67639bb942d18a9a51095ef0ed01f477',
    'workshop_quote_review_summary_internal', '43f180583b4fa21f315d8e9ba0f91b73');
  v_name text;
begin
  -- Los cuerpos que se reemplazan son los de 20261104210000, 20261107130000,
  -- 20261122030000, 20261202200000 y 20261202220000. Si alguien los cambió,
  -- se revisan antes de pisarlos.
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
-- 1. Quién pidió el envío
-- ---------------------------------------------------------------------------

-- Un aviso que una persona pidió enviar lleva quién y cuándo. Sin esos datos
-- es el aviso automático del cambio de estado.
alter table public.workshop_customer_notices
  add column if not exists requested_by uuid,
  add column if not exists requested_at timestamptz;

comment on column public.workshop_customer_notices.requested_by is
  'Quien pidió enviar este aviso ahora («Enviar presupuesto»). Null: salió solo por el cambio de estado.';
comment on column public.workshop_customer_notices.requested_at is
  'Cuándo se pidió enviarlo. Con este dato el aviso no espera el horario ni que el trabajo esté en «Esperando aprobación».';

-- ---------------------------------------------------------------------------
-- 2. La rueda o el lado de una línea
-- ---------------------------------------------------------------------------

-- Lo que el mecánico marcó en la línea, cuando al cliente le sirve leerlo:
--
-- * Un servicio de rueda guarda su rueda en `which_wheel`: la pregunta el
--   asistente del servicio. Sale siempre.
-- * Un repuesto guarda su lado en `location_key`, y sólo se le ofrecen los
--   lados en que de verdad puede ir. Sale siempre.
-- * Un servicio sin esa pregunta guarda el lado del chip de la línea, que se
--   ofrece en todo servicio. En los 90 días anteriores, 4 de 31 líneas así
--   eran un servicio de toda la bici marcado «delantero» («Mantención Full»,
--   «Armado de bicicleta»): leído por el cliente sería un error. Ese lado
--   sale sólo cuando el presupuesto repite la línea (`p_repeated`), que es
--   cuando hace falta para distinguirlas: dos «Regulación de frenos».
create or replace function public.job_line_side_internal(
  p_item_type text,
  p_location_key text,
  p_config jsonb,
  p_repeated boolean default false
)
returns text
language sql
immutable
set search_path = pg_catalog, pg_temp
as $$
  select case
    when p_item_type = 'service' and p_config->>'which_wheel' = 'front' then 'front_wheel'
    when p_item_type = 'service' and p_config->>'which_wheel' = 'rear' then 'rear_wheel'
    when p_item_type = 'service' and p_config->>'which_wheel' = 'both' then 'both_wheels'
    when p_location_key in ('front', 'rear', 'left', 'right')
         and (coalesce(p_item_type, '') <> 'service' or p_repeated is true)
      then p_location_key
  end;
$$;

-- Con qué nombre se compara una línea con las demás de su trabajo.
create or replace function public.job_line_name_key_internal(p_name text)
returns text
language sql
immutable
set search_path = pg_catalog, pg_temp
as $$
  select lower(btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g')));
$$;

-- Lo que lee el cliente bajo el nombre de la línea: «Rueda trasera · 26" ·
-- 32H», «Delantero». Las mismas palabras que el chip de la línea en el
-- trabajo. Null cuando la línea no dice nada.
create or replace function public.job_line_customer_detail_internal(
  p_item_type text,
  p_location_key text,
  p_config jsonb,
  p_repeated boolean default false
)
returns text
language sql
immutable
set search_path = pg_catalog, public, pg_temp
as $$
  select nullif(concat_ws(' · ',
    case public.job_line_side_internal(p_item_type, p_location_key, p_config, p_repeated)
      when 'front_wheel' then 'Rueda delantera'
      when 'rear_wheel' then 'Rueda trasera'
      when 'both_wheels' then 'Ambas ruedas'
      when 'front' then 'Delantero'
      when 'rear' then 'Trasero'
      when 'left' then 'Izquierdo'
      when 'right' then 'Derecho'
    end,
    case
      when p_config->>'wheel_size' ~ '^v_[0-9]+(_[0-9]+)?$'
        then replace(substr(p_config->>'wheel_size', 3), '_', ',') || '"'
      when lower(coalesce(p_config->>'wheel_size', '')) = 'v_700c' then '700c'
    end,
    case when p_config->>'hole_count' ~ '^[0-9]+$' then (p_config->>'hole_count') || 'H' end
  ), '');
$$;

-- ---------------------------------------------------------------------------
-- 3. Por qué no salió, en palabras del taller
-- ---------------------------------------------------------------------------

create or replace function public.job_quote_send_refusal_internal(
  p_reason text,
  p_detail text default null
)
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
$$;

-- ---------------------------------------------------------------------------
-- 4. La única orden para enviar un presupuesto a pedido de una persona
-- ---------------------------------------------------------------------------

-- Deja el aviso `quote_ready` de WhatsApp del trabajo y lo despacha en la
-- misma transacción, con lo mismo que manda el cambio de estado
-- (`workshop_notice_dispatch_whatsapp_internal`): la plantilla aprobada, el
-- PDF y los botones. Hay una sola fila por trabajo y canal: si estaba
-- esperando, sale ésa; si ya salió, se vuelve a armar y sale de nuevo.
--
-- `p_conversation_id` es el chat desde donde se pide. El presupuesto va al
-- número de ese chat, que tiene que ser del cliente del trabajo; sin chat, al
-- celular de la ficha.
--
-- Contesta como la cola de WhatsApp cuando acepta un mensaje, para que la app
-- lo lea igual; si no puede salir, `ok: false` con el motivo en palabras del
-- taller. La preferencia de avisos del cliente no se mira: apaga los avisos
-- automáticos, y esto lo pide una persona en la conversación.
create or replace function public.send_job_quote_v1(
  p_job_id uuid,
  p_conversation_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_tenant uuid := public.user_tenant_id();
  v_claims text := current_setting('request.jwt.claims', true);
  v_sub text := current_setting('request.jwt.claim.sub', true);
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

  -- El despacho firma como quien lo pidió y deja la sesión sin firma: se
  -- devuelve la de quien llamó.
  v_state := public.workshop_notice_dispatch_whatsapp_internal(v_notice.id, v_now, true);
  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);

  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.id = v_notice.id;

  if v_state = 'sent' and v_notice.message_id is not null then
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
$$;

-- ---------------------------------------------------------------------------
-- 5. Las funciones que cambian, sobre su cuerpo vivo
-- ---------------------------------------------------------------------------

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

CREATE OR REPLACE FUNCTION public.workshop_notice_document_v1(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_hash text;
  v_row public.workshop_notice_document_tokens%rowtype;
  v_order_token public.supplier_order_document_tokens%rowtype;
  v_notice public.workshop_customer_notices%rowtype;
  v_document_id uuid;
  v_quote jsonb;
  v_order jsonb;
begin
  if coalesce(p_token, '') !~ '^[A-Za-z0-9_-]{43}$' then
    return null;
  end if;
  v_hash := encode(extensions.digest(convert_to(p_token, 'UTF8'), 'sha256'), 'hex');

  select * into v_row
    from public.workshop_notice_document_tokens token
   where token.token_sha256 = v_hash
   for update;
  if not found then
    -- El pedido de la mañana a un proveedor.
    select * into v_order_token
      from public.supplier_order_document_tokens token
     where token.token_sha256 = v_hash
     for update;
    if not found or v_order_token.expires_at <= clock_timestamp() or v_order_token.reads >= 10 then
      return null;
    end if;
    update public.supplier_order_document_tokens
       set reads = reads + 1, last_read_at = clock_timestamp()
     where id = v_order_token.id;
    v_order := public.purchase_order_document_projection_internal(
      v_order_token.purchase_invoice_id, v_order_token.tenant_id, v_order_token.created_at);
    if v_order is null or jsonb_array_length(v_order -> 'lines') = 0 then
      return null;
    end if;
    return jsonb_build_object('kind', 'supplier_order', 'document', v_order);
  end if;

  if v_row.expires_at <= clock_timestamp() or v_row.reads >= 10 then
    return null;
  end if;
  update public.workshop_notice_document_tokens
     set reads = reads + 1, last_read_at = clock_timestamp()
   where id = v_row.id;

  if v_row.kind = 'delivery' then
    select document.id into v_document_id
      from public.mechanic_job_delivery_documents document
     where document.tenant_id = v_row.tenant_id
       and document.job_id = v_row.job_id;
    if v_document_id is null then
      return null;
    end if;
    return jsonb_build_object(
      'kind', 'delivery',
      'document', public.job_delivery_document_projection_internal(v_document_id));
  end if;

  select * into v_notice
    from public.workshop_customer_notices notice
   where notice.id = v_row.notice_id
     and notice.tenant_id = v_row.tenant_id;
  v_quote := public.job_quote_document_projection_internal(v_row.job_id, v_row.tenant_id);
  if v_quote is null then
    return null;
  end if;
  return jsonb_build_object(
    'kind', 'quote',
    'document', v_quote || jsonb_build_object(
      'issued_at', coalesce(v_notice.source_at, v_row.created_at),
      -- El botón con que este aviso se aprueba, para que el PDF lo nombre.
      'approve_button', case
        when v_notice.template_name in ('taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4')
          then 'Revisar y aprobar'
        when v_notice.template_name in ('taller_presupuesto_pdf_v1', 'taller_presupuesto_pdf_v2')
          then 'Aprobar presupuesto'
      end));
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
$function$;

-- ---------------------------------------------------------------------------
-- 6. Permisos: las internas, cerradas; la orden, para el equipo
-- ---------------------------------------------------------------------------

revoke all on function public.job_line_side_internal(text, text, jsonb, boolean)
  from public, anon, authenticated, service_role;
revoke all on function public.job_line_name_key_internal(text)
  from public, anon, authenticated, service_role;
revoke all on function public.job_line_customer_detail_internal(text, text, jsonb, boolean)
  from public, anon, authenticated, service_role;
revoke all on function public.job_quote_send_refusal_internal(text, text)
  from public, anon, authenticated, service_role;
revoke all on function public.workshop_quote_review_summary_internal(public.mechanic_jobs, text)
  from public, anon, authenticated, service_role;
revoke all on function public.job_quote_document_projection_internal(uuid, uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.job_delivery_document_snapshot_internal(uuid, uuid)
  from public, anon, authenticated, service_role;
revoke all on function public.workshop_notice_dispatch_whatsapp_internal(uuid, timestamptz, boolean)
  from public, anon, authenticated, service_role;

revoke all on function public.send_job_quote_v1(uuid, uuid)
  from public, anon, service_role;
grant execute on function public.send_job_quote_v1(uuid, uuid) to authenticated;

comment on function public.send_job_quote_v1(uuid, uuid) is
  'La única orden para enviar el presupuesto de un trabajo a pedido de una persona: deja el aviso quote_ready de WhatsApp y lo despacha al tiro con la misma plantilla, PDF y botones que el cambio de estado. Reenvía si ya había salido (no antes de 2 minutos).';
