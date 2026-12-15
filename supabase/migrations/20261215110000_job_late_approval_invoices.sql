-- Flujo del trabajo, bloque 4, tramo 1b: la aprobación que llega tarde.
--
-- Desde el tramo 1 (20261215070000) «Terminar» deja la factura, y una
-- aprobación registrada en la app con el trabajo ya terminado la deja en ese
-- momento. Faltaban los dos caminos por los que aprueba el cliente mismo: el
-- botón de WhatsApp y el portal. Con ellos el trabajo quedaba aprobado y sin
-- factura hasta que alguien lo cobrara.
--
-- * `mechanic_job_invoice_late_approval_internal` es la única puerta: mira que
--   las puertas estén en `on`, que el trabajo esté en Terminado y sin factura,
--   y llama a la de siempre. La usan los tres caminos, cada uno al final de su
--   comando, cuando el presupuesto ya quedó aprobado. Un sí escrito en el chat
--   con el trabajo terminado lo registra una persona («Por WhatsApp»), que es
--   el camino de la app.
--   En el portal aprueba el cliente: la factura la hace el taller, no él.
-- * La factura al terminar se contabiliza sin pedirle permiso de contabilidad a
--   quien termina la bici.
-- * La respuesta automática a quien aprueba con el trabajo ya terminado no le
--   promete empezarlo.
--
-- Nada de esto frena una aprobación: la puerta no lanza, anota.

begin;

set local lock_timeout = '5s';

do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.signature, ', ') into v_changed
  from (values
    ('public.register_mechanic_job_approval_v1(uuid,text,text,text)', 'a65c23b637119f8ae98ebe78c41f48a7'),
    ('public.apply_whatsapp_job_action(uuid,text,text,jsonb,text,bigint)', '2d81d8258f399b86c9a1cb742aad46bb'),
    ('public.respond_to_action_request(uuid,text,text,jsonb)', 'a6c133dc18bcba292b66ff4d6d19a7d9'),
    ('public.mechanic_job_invoice_at_finish_internal(uuid,uuid,text)', 'b4954bf6ae104e148f6dbeaf9e87c774'),
    ('public.whatsapp_card_reply_internal(uuid,uuid,uuid,text,uuid,text,text)', 'a0d3ca0d61d9b19f304f1022fb11d4c8')
  ) as expected(signature, body)
  left join pg_proc p on p.oid = to_regprocedure(expected.signature)
  where md5(p.prosrc) is distinct from expected.body;
  if v_changed is not null then
    raise exception 'Cambió desde que se leyó: %', v_changed;
  end if;
end;
$guard$;

-- ---------------------------------------------------------------------------
-- 1. La puerta de una aprobación tardía
-- ---------------------------------------------------------------------------

create or replace function public.mechanic_job_invoice_late_approval_internal(
  p_tenant_id uuid,
  p_job_id uuid,
  p_key text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_claims text := current_setting('request.jwt.claims', true);
  v_sub text := current_setting('request.jwt.claim.sub', true);
  v_role text := current_setting('request.jwt.claim.role', true);
  v_by_customer boolean;
  v_result jsonb;
begin
  if public.job_accounting_gates_mode(p_tenant_id) <> 'on'
     or not exists (
       select 1
         from public.mechanic_jobs job
         join public.job_statuses status
           on status.id = job.status_id
          and status.tenant_id = job.tenant_id
        where job.id = p_job_id
          and job.tenant_id = p_tenant_id
          and job.deleted_at is null
          and job.invoice_id is null
          and upper(btrim(status.code)) = 'FINALIZADO') then
    return null;
  end if;

  -- Quien aprueba desde el portal es el cliente, con su propia sesión, y la
  -- factura es del taller: mientras se hace, la sesión es la del servicio.
  v_by_customer := auth.uid() is not null
    and public.user_tenant_id() is distinct from p_tenant_id;
  if v_by_customer then
    perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.jwt.claim.role', '', true);
  end if;
  begin
    v_result := public.mechanic_job_invoice_at_finish_internal(
      p_tenant_id, p_job_id, p_key || ':si-con-el-trabajo-terminado');
  exception when others then
    -- La puerta no lanza; si algo se escapa, la aprobación sigue igual.
    v_result := jsonb_build_object('result', 'error', 'error', left(sqlerrm, 300));
  end;
  if v_by_customer then
    perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
    perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
    perform set_config('request.jwt.claim.role', coalesce(v_role, ''), true);
  end if;
  return v_result;
end;
$$;

comment on function public.mechanic_job_invoice_late_approval_internal(uuid, uuid, text) is
  'Bloque 4 del flujo, tramo 1b: la factura de un trabajo ya terminado cuya aprobación llega después, por cualquier canal. Nula si no corresponde. La llama el comando que registra la aprobación, al final; nunca un disparador.';

revoke all on function public.mechanic_job_invoice_late_approval_internal(uuid, uuid, text)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. La factura al terminar, sin pedir permiso de contabilidad
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.mechanic_job_invoice_at_finish_internal(p_tenant_id uuid, p_job_id uuid, p_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_job public.mechanic_jobs%rowtype;
  v_action text;
  v_invoice_id uuid;
  v_target text;
  v_result text;
  v_error text;
begin
  select job.* into v_job
    from public.mechanic_jobs job
   where job.id = p_job_id
     and job.tenant_id = p_tenant_id
     and job.deleted_at is null;
  if not found then
    return null;
  end if;

  select gate.action into v_action
    from public.mechanic_job_accounting_gate_action(
      p_tenant_id, p_job_id, 'FINALIZADO') gate;
  if v_action is null then
    return null;
  end if;

  -- Sin el sí no se factura: el trabajo pasa igual y «Revisar» lo muestra.
  if v_action not in ('convertir', 'crear', 'confirmar') then
    return jsonb_build_object(
      'result', case v_action
        when 'revisar_sin_si' then 'sin_si'
        when 'ya_confirmada' then 'ya_confirmada'
        else 'nada'
      end,
      'action', v_action);
  end if;

  -- 1. El documento. Si no se puede, el trabajo queda sin factura y la
  -- razón queda en el registro del cambio.
  if v_action in ('convertir', 'crear') then
    begin
      if v_action = 'convertir' then
        -- Un sí anotado con la cotización todavía pendiente abre su puerta
        -- primero (B3.1: frenaba el cobro).
        if coalesce(v_job.quotation_status, 'pending') <> 'approved' then
          perform public.mechanic_job_approval_open_gate_internal(
            p_job_id, 'La factura nace al terminar');
        end if;
        v_target := case
          when v_job.intake_kind = 'component' then 'item_service'
          else 'service'
        end;
        perform public.convert_mechanic_job_to_billable_service_internal(
          p_job_id, v_target, 'La factura nace al terminar', true,
          null, null, md5(p_key || ':factura-al-terminar')::uuid);
      else
        perform public.create_billable_invoice_from_mechanic_job(p_job_id);
      end if;
    exception when others then
      return jsonb_build_object(
        'result', 'error', 'action', v_action, 'error', left(sqlerrm, 300));
    end;
  end if;

  select job.invoice_id into v_invoice_id
    from public.mechanic_jobs job
   where job.id = p_job_id
     and job.tenant_id = p_tenant_id;
  if v_invoice_id is null then
    return jsonb_build_object(
      'result', 'error', 'action', v_action,
      'error', 'El trabajo quedó sin factura.');
  end if;

  -- 2. La confirmación: sale el stock y queda el asiento, con la fecha de
  -- hoy (el asiento toma la de la factura). Si falla, queda el borrador.
  begin
    update public.sales_invoices invoice
       set status = 'confirmed',
           date = clock_timestamp(),
           due_date = clock_timestamp() + interval '30 days'
     where invoice.id = v_invoice_id
       and invoice.tenant_id = p_tenant_id
       and invoice.status in ('draft', 'sent');
    -- Por dentro: quien termina la bici, o el cliente que aprueba, no tiene
    -- por qué tener permiso de contabilidad.
    perform public.ensure_sales_invoice_journal_entry_internal(v_invoice_id);
    v_result := case v_action when 'confirmar' then 'confirmada' else 'facturada' end;
  exception when others then
    v_result := 'borrador';
    v_error := left(sqlerrm, 300);
  end;

  return jsonb_build_object(
    'result', v_result, 'action', v_action,
    'invoice_id', v_invoice_id, 'error', v_error);
end;
$function$;

-- ---------------------------------------------------------------------------
-- 3. Los tres caminos de la aprobación
-- ---------------------------------------------------------------------------

-- En la app: en persona, por teléfono, por WhatsApp escrito o el taller.
CREATE OR REPLACE FUNCTION public.register_mechanic_job_approval_v1(p_job_id uuid, p_channel text, p_note text DEFAULT NULL::text, p_operation_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_tenant uuid;
  v_channel text := lower(btrim(coalesce(p_channel, '')));
  v_scope text;
  v_result jsonb;
  v_gate jsonb;
begin
  if v_channel not in ('in_person', 'phone', 'whatsapp_text', 'workshop') then
    raise exception 'Desde el ERP la aprobación se registra en persona, por teléfono, por WhatsApp escrito o como autorización del taller.'
      using errcode = '22023';
  end if;
  select tenant_id into v_tenant
  from public.mechanic_jobs
  where id = p_job_id
    and deleted_at is null;
  if v_tenant is null then
    raise exception 'Trabajo no encontrado.' using errcode = 'P0002';
  end if;
  perform public.assert_workshop_rpc_tenant(v_tenant);

  -- Con un sí vigente, el nuevo es el sí a un cambio.
  v_scope := case
    when exists (
      select 1
      from public.mechanic_job_approvals approval
      where approval.tenant_id = v_tenant
        and approval.job_id = p_job_id
        and approval.undone_at is null
    ) then 'change'
    else 'quote'
  end;

  v_result := public.register_mechanic_job_approval_internal(
    p_job_id, v_channel, v_scope, null, '{}'::jsonb, p_note, auth.uid(),
    null, p_operation_key, true
  );
  -- Con el sí registrado, el presupuesto queda aprobado y se puede facturar
  -- (B1.3): aprobar ya no congela nada. Un cambio lo encuentra ya aprobado.
  if not coalesce((v_result->>'duplicate')::boolean, false) then
    perform public.mechanic_job_approval_open_gate_internal(
      p_job_id, 'Aprobación registrada · '
        || public.mechanic_job_approval_channel_label(v_channel));
    -- Un sí que llega con el trabajo ya terminado factura en ese momento
    -- (bloque 4 del flujo, tramo 1: la sombra lo vio en dos de cuatro).
    v_gate := public.mechanic_job_invoice_late_approval_internal(
      v_tenant, p_job_id,
      coalesce(nullif(btrim(p_operation_key), ''), p_job_id::text));
    if v_gate is not null then
      v_result := v_result || jsonb_build_object('invoice', v_gate);
    end if;
  end if;
  return v_result;
end;
$function$;

-- El botón de WhatsApp.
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
  v_invoice jsonb;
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
      v_invoice := public.mechanic_job_invoice_late_approval_internal(
        v_event.tenant_id, p_job_id, 'whatsapp-button:' || p_external_message_id);
      if v_invoice is not null then
        v_change_result := v_change_result || jsonb_build_object('invoice', v_invoice);
      end if;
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

    -- El sí que llega con el trabajo ya terminado deja su factura en este
    -- momento, cuando el presupuesto ya quedó aprobado (bloque 4, tramo 1b).
    if v_quotation_status = 'approved' then
      v_invoice := public.mechanic_job_invoice_late_approval_internal(
        v_event.tenant_id, p_job_id, 'whatsapp-button:' || p_external_message_id);
    end if;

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
    if v_invoice is not null then
      v_action_response := v_action_response || jsonb_build_object('invoice', v_invoice);
    end if;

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
$function$;

-- El portal del cliente.
CREATE OR REPLACE FUNCTION public.respond_to_action_request(p_message_id uuid, p_action_type text, p_status text, p_metadata_updates jsonb DEFAULT '{}'::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_message record;
  v_stored_action_type text;
  v_current_status text;
  v_sanitized_updates jsonb;
  v_response_note text;
  v_target_text text;
  v_customer_id uuid;
  v_conversation_tenant_id uuid;
  v_conversation_status text;
  v_job record;
  v_quotation_status text;
  v_reason text;
  v_status_id uuid;
  v_transition_result jsonb;
begin
  if auth.uid() is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  if lower(coalesce(p_action_type, '')) not in (
    'approve_quote',
    'pay_now',
    'confirm_delivery'
  ) then
    raise exception 'Unsupported action request type'
      using errcode = '22023';
  end if;

  if lower(coalesce(p_status, '')) not in ('accepted', 'declined') then
    raise exception 'Unsupported action request status'
      using errcode = '22023';
  end if;

  if jsonb_typeof(coalesce(p_metadata_updates, '{}'::jsonb)) <> 'object'
     or coalesce(p_metadata_updates, '{}'::jsonb) - 'response_note'
       <> '{}'::jsonb then
    raise exception 'Unsupported action response metadata'
      using errcode = '22023';
  end if;

  v_response_note := nullif(btrim(coalesce(
    p_metadata_updates->>'response_note',
    ''
  )), '');
  if v_response_note is not null and char_length(v_response_note) > 1000 then
    raise exception 'Action response note is too long'
      using errcode = '22023';
  end if;
  if lower(p_status) <> 'declined' and v_response_note is not null then
    raise exception 'Response note is only allowed for declined actions'
      using errcode = '22023';
  end if;

  select
    message.id,
    message.conversation_id,
    message.type,
    coalesce(message.metadata, '{}'::jsonb) as metadata
  into v_message
  from public.messages message
  where message.id = p_message_id
  for update;

  if not found then
    raise exception 'Action request message not found'
      using errcode = 'P0002';
  end if;

  if v_message.type <> 'action_request' then
    raise exception 'Message is not an action request'
      using errcode = '22023';
  end if;

  if not public.messaging_can_read_conversation_messages(
    v_message.conversation_id
  ) then
    raise exception 'Not authorized to respond to this action request'
      using errcode = '42501';
  end if;

  -- Action cards in a support thread are customer-facing commands. Shared
  -- inbox staff can read those threads, but they must never click/answer on
  -- behalf of the customer. Require the authenticated user to be both the
  -- explicit participant and the tenant-owned customer for this conversation.
  select conversation.tenant_id, conversation.status, customer.id
  into v_conversation_tenant_id, v_conversation_status, v_customer_id
  from public.conversations conversation
  join public.conversation_participants participant
    on participant.conversation_id = conversation.id
   and participant.user_id = auth.uid()
   and participant.tenant_id = conversation.tenant_id
  join public.customers customer
    on customer.auth_user_id = participant.user_id
   and customer.tenant_id = conversation.tenant_id
   and coalesce(customer.is_active, true)
  where conversation.id = v_message.conversation_id
    and conversation.type = 'support'
  limit 1
  for share of conversation;

  if not found then
    raise exception 'Only the linked customer can answer this action request'
      using errcode = '42501';
  end if;

  v_stored_action_type := lower(coalesce(
    v_message.metadata->>'action_type',
    ''
  ));
  if v_stored_action_type <> lower(p_action_type) then
    raise exception 'Action request type mismatch'
      using errcode = '22023';
  end if;

  v_current_status := lower(coalesce(
    v_message.metadata->>'status',
    'pending'
  ));
  if v_current_status in ('accepted', 'declined') then
    if v_current_status = lower(p_status) then
      return;
    end if;
    if v_current_status <> lower(p_status) then
      raise exception 'Action request already has a terminal response'
        using errcode = '23514';
    end if;
  end if;
  if v_current_status not in ('pending', 'accepted', 'declined') then
    raise exception 'Action request has an invalid current status'
      using errcode = '23514';
  end if;

  if coalesce(v_conversation_status, '') not in ('pending', 'active') then
    raise exception 'Action request conversation is closed'
      using errcode = '23514';
  end if;

  v_target_text := case v_stored_action_type
    when 'approve_quote' then coalesce(
      nullif(v_message.metadata->>'jobId', ''),
      nullif(v_message.metadata->>'target_id', '')
    )
    else nullif(v_message.metadata->>'target_id', '')
  end;
  if v_target_text is null
     or v_target_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' then
    raise exception 'Action request has no valid target'
      using errcode = '22023';
  end if;

  if v_stored_action_type = 'approve_quote' then
    select
      job.id,
      job.tenant_id,
      job.customer_id,
      job.job_type,
      job.workflow_kind,
      job.quotation_status,
      job.quotation_valid_until,
      conversation.tenant_id as conversation_tenant_id
    into v_job
    from public.mechanic_jobs job
    join public.conversations conversation
      on conversation.id = v_message.conversation_id
    where job.id = v_target_text::uuid
      and job.deleted_at is null
      and conversation.type = 'support'
      and conversation.tenant_id = job.tenant_id
      and exists (
        select 1
        from public.conversation_participants cp
        where cp.conversation_id = conversation.id
          and cp.user_id = auth.uid()
          and cp.tenant_id = conversation.tenant_id
      )
      and exists (
        select 1
        from public.customers customer
        where customer.id = job.customer_id
          and customer.tenant_id = job.tenant_id
          and customer.auth_user_id = auth.uid()
          and coalesce(customer.is_active, true)
      )
      and (
        (
          conversation.context_type = 'job'
          and conversation.context_id = job.id
        )
        or exists (
          select 1
          from public.conversation_contexts context
          where context.conversation_id = conversation.id
            and context.tenant_id = conversation.tenant_id
            and context.context_type = 'job'
          and context.context_id = job.id
        )
      )
    for update of job;

    if not found then
      raise exception 'Customer, conversation, and quotation are not linked'
        using errcode = '42501';
    end if;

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

    v_quotation_status := case lower(p_status)
      when 'accepted' then 'approved'
      when 'declined' then 'rejected'
    end;
    v_reason := coalesce(
      v_response_note,
      case lower(p_status)
        when 'accepted' then 'Aprobado por el cliente desde mensajería'
        else 'Rechazado por el cliente desde mensajería'
      end
    );

    -- B1.2 (R-25): el sí desde el enlace del cliente queda como hecho.
    if v_quotation_status = 'approved' then
      perform public.mechanic_job_register_messaging_approval_internal(
        v_job.id,
        'customer_link',
        v_message.metadata->>'amount',
        jsonb_build_object('action_message_id', p_message_id),
        'customer-link:' || p_message_id::text
      );
    end if;

    perform pg_catalog.set_config(
      'app.messaging_customer_quote_transition_tenant',
      v_job.tenant_id::text,
      true
    );
    perform public.transition_mechanic_job_quotation(
      v_job.id,
      v_quotation_status,
      v_reason,
      p_message_id
    );
    -- Con el trabajo ya terminado, la aprobación deja su factura (bloque 4,
    -- tramo 1b).
    if v_quotation_status = 'approved' then
      perform public.mechanic_job_invoice_late_approval_internal(
        v_job.tenant_id, v_job.id, 'customer-link:' || p_message_id::text);
    end if;
    perform pg_catalog.set_config(
      'app.messaging_customer_quote_transition_tenant',
      '',
      true
    );
  elsif v_stored_action_type = 'pay_now' then
    if not exists (
      select 1
      from public.sales_invoices invoice
      where invoice.id = v_target_text::uuid
        and invoice.tenant_id = v_conversation_tenant_id
        and invoice.customer_id = v_customer_id
        and (
          exists (
            select 1
            from public.conversations conversation
            where conversation.id = v_message.conversation_id
              and conversation.tenant_id = invoice.tenant_id
              and conversation.context_type = 'invoice'
              and conversation.context_id = invoice.id
          )
          or exists (
            select 1
            from public.conversation_contexts context
            where context.conversation_id = v_message.conversation_id
              and context.tenant_id = invoice.tenant_id
              and context.context_type = 'invoice'
              and context.context_id = invoice.id
          )
        )
    ) then
      raise exception 'Customer, conversation, and invoice are not linked'
        using errcode = '42501';
    end if;
  elsif v_stored_action_type = 'confirm_delivery' then
    -- Do not pre-lock the job: the canonical command owns the global
    -- invoice -> job lock order. Revalidation and the message update remain in
    -- this transaction, so either both ledger/message effects commit or none.
    select job.id, job.tenant_id, job.customer_id, job.status, job.status_id
    into v_job
    from public.mechanic_jobs job
    where job.id = v_target_text::uuid
      and job.deleted_at is null
      and job.tenant_id = v_conversation_tenant_id
      and job.customer_id = v_customer_id
      and (
        exists (
          select 1
          from public.conversations conversation
          where conversation.id = v_message.conversation_id
            and conversation.tenant_id = job.tenant_id
            and conversation.context_type = 'job'
            and conversation.context_id = job.id
        )
        or exists (
          select 1
          from public.conversation_contexts context
          where context.conversation_id = v_message.conversation_id
            and context.tenant_id = job.tenant_id
            and context.context_type = 'job'
            and context.context_id = job.id
        )
      );

    if not found then
      raise exception 'Customer, conversation, and delivery job are not linked'
        using errcode = '42501';
    end if;

    if lower(p_status) = 'accepted' then
      if not public.mechanic_job_resolves_completion(
        v_job.status,
        v_job.status_id
      ) then
        raise exception 'El trabajo aún no está terminado para confirmar entrega'
          using errcode = '23514';
      end if;

      select status.id
      into v_status_id
      from public.job_statuses status
      where status.tenant_id = v_job.tenant_id
        and upper(btrim(status.code)) = 'ENTREGADO'
        and status.is_active
      order by status.sort_order
      limit 1;
      if v_status_id is null then
        raise exception 'Status ENTREGADO not found for tenant %',
          v_job.tenant_id;
      end if;

      perform pg_catalog.set_config(
        'app.messaging_customer_workshop_transition_tenant',
        v_job.tenant_id::text,
        true
      );
      v_transition_result := public.transition_mechanic_job_status(
        v_job.id,
        v_status_id,
        'messaging-delivery:' || p_message_id::text
      );
      perform pg_catalog.set_config(
        'app.messaging_customer_workshop_transition_tenant',
        '',
        true
      );
    end if;
  end if;

  v_sanitized_updates := case
    when lower(p_status) = 'declined' and v_response_note is not null then
      jsonb_build_object('response_note', v_response_note)
    else '{}'::jsonb
  end;

  update public.messages
  set metadata = v_message.metadata
    || v_sanitized_updates
    || jsonb_build_object(
      'action_type', v_stored_action_type,
      'status', lower(p_status),
      'responded_at', now(),
      'responded_by', auth.uid()
    )
  where id = p_message_id;
exception
  when others then
    perform pg_catalog.set_config(
      'app.messaging_customer_quote_transition_tenant',
      '',
      true
    );
    perform pg_catalog.set_config(
      'app.messaging_customer_workshop_transition_tenant',
      '',
      true
    );
    raise;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 4. Lo que se le contesta a quien aprueba con el trabajo ya terminado
-- ---------------------------------------------------------------------------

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
  v_finished boolean;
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
  -- Aprobó con el trabajo ya terminado: no se le promete empezarlo.
  v_finished := upper(btrim(coalesce(v_job.status, ''))) = 'FINALIZADO';
  v_text := case p_kind
    when 'quote_approved' then case when v_finished then format(
      'Gracias, %s, quedó aprobado.', v_first) else format(
      'Gracias, %s, quedó aprobado. Ya nos ponemos manos a la obra con tu %s y te avisamos por aquí apenas terminemos.',
      v_first, v_item) end
    when 'question' then format(
      'Claro, %s. Cuéntanos tu consulta por aquí y te respondemos lo antes posible.',
      v_first)
    -- Los del presupuesto en dos toques, con el texto del lienzo aprobado
    -- (2026-12-02).
    when 'quote_approved_confirmed' then case when v_finished then format(
      'Listo, %s: quedó aprobado el presupuesto de %s.', v_first,
      public.workshop_notice_money_internal(public.workshop_notice_quote_total_internal(v_job)))
      else format(
      'Listo, %s: quedó aprobado el presupuesto de %s. Empezamos con tu %s y te avisamos por aquí apenas %s.',
      v_first,
      public.workshop_notice_money_internal(public.workshop_notice_quote_total_internal(v_job)),
      v_item,
      case when v_job.intake_kind = 'component' then 'terminemos' else 'esté lista' end) end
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
$function$;

commit;
