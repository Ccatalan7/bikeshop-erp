-- B1.2 del plan del ciclo del trabajo (docs/architecture/ciclo-del-trabajo-por-etapas.md):
-- todos los caminos que aprueban un presupuesto escriben el hecho por el mismo
-- comando (R-25), y la línea «aprobado» del historial la escribe sólo ese
-- comando.
--
-- Los caminos medidos en producción hasta el 2026-12-07:
--   - el botón de WhatsApp (apply_whatsapp_job_action): anota «WhatsApp» con
--     el monto de la tarjeta que vio el cliente;
--   - el enlace del cliente (respond_to_action_request): anota «Enlace del
--     cliente»;
--   - el sí escrito que leyó Claude (chat_review_*): anota «WhatsApp
--     escrito» con la hora del mensaje y las palabras del cliente; deshacerlo
--     deshace ese hecho; el adicional aceptado por escrito anota el cambio;
--   - el «Aprobada» del ERP (transition_mechanic_job_quotation sin canal):
--     anota «En el ERP» si ninguna aprobación vigente cubre el total. En 180
--     días hubo 208 de éstas y 126 fueron el paso de «Facturar» a menos de 5
--     segundos de la factura: por eso no se llaman «En persona».
-- El disparador de mechanic_jobs escribía «Customer approved the work» cada
-- vez que approved_by_customer pasaba a verdadero, sobre todo al facturar
-- (194 líneas en 120 días): deja de escribirla.
--
-- Nada de esto frena una aprobación: si el hecho no se pudo anotar, el sí
-- sigue su camino y el hueco lo cuenta la sombra (B0.2), que también nace
-- aquí: mechanic_job_workshop_entries dice qué trabajo entró al taller sin
-- una aprobación vigente.
--
-- Volver atrás: la definición de producción de cada función que este archivo
-- cambia quedó, tal cual, en
-- supabase/manual_checks/recovery/rollback_20261207090000_approval_paths.sql;
-- se copia a una migración nueva y se despliega. Los hechos anotados se
-- quedan: no congelan nada.

-- 0. El autor de una línea del historial es una persona del taller
-- (auth.users), no un cliente. La llave apuntaba a customers desde el
-- principio y nadie la había usado: 0 de 11.934 líneas con autor el
-- 2026-12-07. Con ella, la aprobación que anota un coworker fallaba (lo
-- encontró la prueba con la forma de producción).
alter table public.mechanic_job_timeline
  drop constraint if exists mechanic_job_timeline_created_by_fkey;
alter table public.mechanic_job_timeline
  add constraint mechanic_job_timeline_created_by_fkey
  foreign key (created_by) references auth.users(id) on delete set null;

-- 1. El canal «En el ERP».
alter table public.mechanic_job_approvals
  drop constraint if exists mechanic_job_approvals_channel_check;
alter table public.mechanic_job_approvals
  add constraint mechanic_job_approvals_channel_check
  check (channel in (
    'whatsapp_button', 'whatsapp_text', 'in_person', 'phone',
    'workshop', 'customer_link', 'erp'
  ));

create or replace function public.mechanic_job_approval_channel_label(p_channel text)
returns text
language sql
immutable
set search_path = public
as $$
  select case p_channel
    when 'whatsapp_button' then 'WhatsApp'
    when 'whatsapp_text' then 'WhatsApp escrito'
    when 'in_person' then 'En persona'
    when 'phone' then 'Por teléfono'
    when 'workshop' then 'Autorización del taller'
    when 'customer_link' then 'Enlace del cliente'
    when 'erp' then 'En el ERP'
    else p_channel
  end
$$;

-- 2. El comando: acepta «En el ERP» y su línea dice si es un cambio y la nota
-- (las palabras del cliente, el motivo de quien aprobó).
create or replace function public.register_mechanic_job_approval_internal(
  p_job_id uuid,
  p_channel text,
  p_scope text default 'quote',
  p_approved_total numeric default null,
  p_evidence jsonb default '{}'::jsonb,
  p_note text default null,
  p_actor_id uuid default null,
  p_approved_at timestamptz default null,
  p_operation_key text default null,
  p_write_timeline boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_job public.mechanic_jobs%rowtype;
  v_row public.mechanic_job_approvals%rowtype;
  v_channel text := lower(btrim(coalesce(p_channel, '')));
  v_scope text := lower(btrim(coalesce(p_scope, 'quote')));
  v_key text := coalesce(nullif(btrim(coalesce(p_operation_key, '')), ''), gen_random_uuid()::text);
  v_total numeric;
begin
  select * into v_job
  from public.mechanic_jobs
  where id = p_job_id
    and deleted_at is null
  for update;
  if not found then
    raise exception 'Trabajo no encontrado.' using errcode = 'P0002';
  end if;

  select * into v_row
  from public.mechanic_job_approvals
  where tenant_id = v_job.tenant_id
    and operation_key = v_key;
  if found then
    if v_row.job_id <> v_job.id then
      raise exception 'La clave de operación ya pertenece a otra aprobación.'
        using errcode = '23505';
    end if;
    return public.mechanic_job_approval_json_internal(v_row)
      || jsonb_build_object('duplicate', true);
  end if;

  if v_channel not in (
    'whatsapp_button', 'whatsapp_text', 'in_person', 'phone',
    'workshop', 'customer_link', 'erp'
  ) then
    raise exception 'Canal de aprobación inválido: %', p_channel using errcode = '22023';
  end if;
  if v_scope not in ('quote', 'change') then
    raise exception 'Alcance de aprobación inválido: %', p_scope using errcode = '22023';
  end if;

  v_total := coalesce(p_approved_total, v_job.total_cost);

  insert into public.mechanic_job_approvals (
    tenant_id, job_id, scope, channel, approved_total, snapshot, evidence,
    note, actor_id, approved_at, operation_key
  ) values (
    v_job.tenant_id,
    v_job.id,
    v_scope,
    v_channel,
    v_total,
    coalesce(public.mechanic_job_quotation_content_snapshot(v_job.id), '{}'::jsonb),
    coalesce(p_evidence, '{}'::jsonb),
    nullif(btrim(coalesce(p_note, '')), ''),
    p_actor_id,
    coalesce(p_approved_at, clock_timestamp()),
    v_key
  )
  returning * into v_row;

  if p_write_timeline then
    insert into public.mechanic_job_timeline (
      job_id, tenant_id, event_type, new_value, description, created_by, created_at
    ) values (
      v_job.id,
      v_job.tenant_id,
      'approved',
      v_row.channel,
      left(
        case v_row.scope when 'change' then 'Cambio aprobado · ' else 'Aprobado · ' end
          || public.mechanic_job_approval_channel_label(v_row.channel)
          || coalesce(' · $' || replace(to_char(v_row.approved_total, 'FM999,999,999,990'), ',', '.'), '')
          || coalesce(' · ' || v_row.note, ''),
        500),
      p_actor_id,
      v_row.approved_at
    );
  end if;

  return public.mechanic_job_approval_json_internal(v_row)
    || jsonb_build_object('duplicate', false);
end;
$$;

revoke all on function public.register_mechanic_job_approval_internal(
  uuid, text, text, numeric, jsonb, text, uuid, timestamptz, text, boolean
) from public, anon, authenticated;

-- 3. Deshacer por dentro (la revisión de Claude) y desde el ERP.
create or replace function public.undo_mechanic_job_approval_internal(
  p_approval_id uuid,
  p_reason text default null,
  p_actor_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_row public.mechanic_job_approvals%rowtype;
begin
  select * into v_row
  from public.mechanic_job_approvals
  where id = p_approval_id
  for update;
  if not found then
    raise exception 'Aprobación no encontrada.' using errcode = 'P0002';
  end if;

  if v_row.undone_at is not null then
    return public.mechanic_job_approval_json_internal(v_row)
      || jsonb_build_object('duplicate', true);
  end if;

  update public.mechanic_job_approvals
  set undone_at = clock_timestamp(),
      undone_by = p_actor_id,
      undo_reason = nullif(btrim(coalesce(p_reason, '')), '')
  where id = v_row.id
  returning * into v_row;

  insert into public.mechanic_job_timeline (
    job_id, tenant_id, event_type, old_value, description, created_by, created_at
  ) values (
    v_row.job_id,
    v_row.tenant_id,
    'approval_undone',
    v_row.channel,
    left('Aprobación deshecha' || coalesce(' · ' || v_row.undo_reason, ''), 500),
    v_row.undone_by,
    v_row.undone_at
  );

  return public.mechanic_job_approval_json_internal(v_row)
    || jsonb_build_object('duplicate', false);
end;
$$;

revoke all on function public.undo_mechanic_job_approval_internal(uuid, text, uuid)
  from public, anon, authenticated;

create or replace function public.undo_mechanic_job_approval_v1(
  p_approval_id uuid,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant uuid;
begin
  select tenant_id into v_tenant
  from public.mechanic_job_approvals
  where id = p_approval_id;
  if v_tenant is null then
    raise exception 'Aprobación no encontrada.' using errcode = 'P0002';
  end if;
  perform public.assert_workshop_rpc_tenant(v_tenant);
  return public.undo_mechanic_job_approval_internal(p_approval_id, p_reason, auth.uid());
end;
$$;

revoke all on function public.undo_mechanic_job_approval_v1(uuid, text) from public, anon;
grant execute on function public.undo_mechanic_job_approval_v1(uuid, text) to authenticated;

-- 4. El sí que llega por mensajería (el botón, el enlace). Marca el trabajo
-- para que el comando de la cotización no anote otro «En el ERP», no anota
-- dos veces el mismo monto y nunca frena la aprobación.
create or replace function public.mechanic_job_register_messaging_approval_internal(
  p_job_id uuid,
  p_channel text,
  p_amount_text text,
  p_evidence jsonb,
  p_operation_key text,
  p_approved_at timestamptz default null,
  p_actor_id uuid default null,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_job public.mechanic_jobs%rowtype;
  v_existing public.mechanic_job_approvals%rowtype;
  v_amount numeric;
  v_scope text := 'quote';
begin
  perform set_config('app.mechanic_job_approval_by_caller', p_job_id::text, true);

  select * into v_job
  from public.mechanic_jobs
  where id = p_job_id
    and deleted_at is null;
  if not found then
    return null;
  end if;

  if btrim(coalesce(p_amount_text, '')) ~ '^[0-9]+(\.[0-9]+)?$' then
    v_amount := btrim(p_amount_text)::numeric;
  end if;

  -- El mismo sí dos veces (escrito y con el botón) es una sola aprobación.
  select * into v_existing
  from public.mechanic_job_approvals approval
  where approval.tenant_id = v_job.tenant_id
    and approval.job_id = v_job.id
    and approval.undone_at is null
    and approval.approved_total is not distinct from coalesce(v_amount, v_job.total_cost)
  order by approval.approved_at desc, approval.created_at desc
  limit 1;
  if found then
    return public.mechanic_job_approval_json_internal(v_existing)
      || jsonb_build_object('duplicate', true);
  end if;

  if exists (
    select 1
    from public.mechanic_job_approvals approval
    where approval.tenant_id = v_job.tenant_id
      and approval.job_id = v_job.id
      and approval.undone_at is null
  ) then
    v_scope := 'change';
  end if;

  begin
    return public.register_mechanic_job_approval_internal(
      v_job.id, p_channel, v_scope, v_amount, coalesce(p_evidence, '{}'::jsonb),
      p_note, p_actor_id, p_approved_at, p_operation_key, true);
  exception
    when others then
      raise warning 'mechanic_job_approval_not_recorded job=% error=%', v_job.id, sqlerrm;
      return jsonb_build_object('error', left(sqlerrm, 300));
  end;
end;
$$;

revoke all on function public.mechanic_job_register_messaging_approval_internal(
  uuid, text, text, jsonb, text, timestamptz, uuid, text
) from public, anon, authenticated;

-- 5. El «Aprobada» del ERP, que llega sin canal.
create or replace function public.mechanic_job_quotation_approval_fallback_internal(
  p_job_id uuid,
  p_event_id uuid,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_job public.mechanic_jobs%rowtype;
  v_scope text := 'quote';
begin
  if coalesce(current_setting('app.mechanic_job_approval_by_caller', true), '')
       = p_job_id::text then
    return null;
  end if;

  select * into v_job
  from public.mechanic_jobs
  where id = p_job_id
    and deleted_at is null;
  if not found then
    return null;
  end if;

  if exists (
    select 1
    from public.mechanic_job_approvals approval
    where approval.tenant_id = v_job.tenant_id
      and approval.job_id = v_job.id
      and approval.undone_at is null
      and approval.approved_total is not distinct from v_job.total_cost
  ) then
    return null;
  end if;
  if exists (
    select 1
    from public.mechanic_job_approvals approval
    where approval.tenant_id = v_job.tenant_id
      and approval.job_id = v_job.id
      and approval.undone_at is null
  ) then
    v_scope := 'change';
  end if;

  begin
    return public.register_mechanic_job_approval_internal(
      v_job.id, 'erp', v_scope, null,
      jsonb_build_object('mode_event_id', p_event_id),
      p_reason, auth.uid(), null, 'quotation-event:' || p_event_id::text, true);
  exception
    when others then
      raise warning 'mechanic_job_approval_not_recorded job=% error=%', v_job.id, sqlerrm;
      return jsonb_build_object('error', left(sqlerrm, 300));
  end;
end;
$$;

revoke all on function public.mechanic_job_quotation_approval_fallback_internal(uuid, uuid, text)
  from public, anon, authenticated;

-- 6. Los caminos, desde su definición viva de producción.
-- 6a. El comando de la cotización.
CREATE OR REPLACE FUNCTION public.transition_mechanic_job_quotation(p_job_id uuid, p_status text, p_reason text DEFAULT NULL::text, p_operation_key uuid DEFAULT gen_random_uuid())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_job public.mechanic_jobs%rowtype;
  v_event public.mechanic_job_mode_events%rowtype;
  v_status text := lower(btrim(coalesce(p_status, '')));
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_operation_key text := coalesce(p_operation_key, gen_random_uuid())::text;
  v_request jsonb := jsonb_build_object(
    'status', v_status,
    'reason', v_reason
  );
begin
  if v_status not in ('pending', 'approved', 'rejected', 'expired') then
    raise exception 'Estado de cotización inválido: %', p_status;
  end if;

  select * into v_job
  from public.mechanic_jobs
  where id = p_job_id
    and deleted_at is null
  for update;

  if not found then
    raise exception 'Cotización no encontrada.';
  end if;
  perform public.assert_workshop_rpc_tenant(v_job.tenant_id);

  select * into v_event
  from public.mechanic_job_mode_events
  where tenant_id = v_job.tenant_id
    and operation_key = v_operation_key;
  if found then
    if v_event.job_id <> v_job.id
       or v_event.event_type <> 'quotation_status_changed'
       or v_event.metadata->'request' is distinct from v_request then
      raise exception 'La clave de operación ya pertenece a otra transición de trabajo.'
        using errcode = '23505';
    end if;
    return jsonb_build_object(
      'job_id', v_event.job_id,
      'job_type', v_event.to_job_type,
      'workflow_kind', v_event.to_workflow_kind,
      'intake_kind', v_event.to_intake_kind,
      'quotation_status', v_event.to_quotation_status,
      'event_id', v_event.id
    );
  end if;

  if v_job.workflow_kind <> 'quotation' or v_job.job_type <> 'quotation' then
    raise exception 'El trabajo no es una cotización.' using errcode = '23514';
  end if;

  if v_status in ('rejected', 'pending')
     and v_job.quotation_status is distinct from v_status
     and v_reason is null then
    raise exception 'Indica el motivo del cambio de estado de la cotización.'
      using errcode = '23514';
  end if;

  if v_status = 'approved'
     and v_job.quotation_valid_until is not null
     and v_job.quotation_valid_until < clock_timestamp()
     and v_reason is null then
    raise exception 'La cotización venció; registra el motivo para aprobarla fuera de plazo.'
      using errcode = '23514';
  end if;

  if v_status = 'expired'
     and (v_job.quotation_valid_until is null
       or v_job.quotation_valid_until >= clock_timestamp())
     and v_reason is null then
    raise exception 'Solo puede marcarse como vencida anticipadamente con un motivo.'
      using errcode = '23514';
  end if;

  if v_job.quotation_status is not distinct from v_status then
    return jsonb_build_object(
      'job_id', v_job.id,
      'job_type', v_job.job_type,
      'workflow_kind', v_job.workflow_kind,
      'intake_kind', v_job.intake_kind,
      'quotation_status', v_job.quotation_status,
      'event_id', null
    );
  end if;

  perform set_config('app.mechanic_job_mode_rpc', 'true', true);
  update public.mechanic_jobs
  set quotation_status = v_status,
      approved_by_customer = case
        when v_status = 'approved' then true
        when v_status in ('pending', 'rejected', 'expired') then false
        else approved_by_customer
      end,
      approved_at = case
        when v_status = 'approved' then clock_timestamp()
        when v_status in ('pending', 'rejected', 'expired') then null
        else approved_at
      end,
      updated_at = clock_timestamp()
  where id = v_job.id;

  insert into public.mechanic_job_mode_events (
    tenant_id,
    job_id,
    event_type,
    from_job_type,
    to_job_type,
    from_workflow_kind,
    to_workflow_kind,
    from_intake_kind,
    to_intake_kind,
    from_quotation_status,
    to_quotation_status,
    invoice_id,
    reason,
    actor_id,
    operation_key,
    metadata
  ) values (
    v_job.tenant_id,
    v_job.id,
    'quotation_status_changed',
    v_job.job_type,
    v_job.job_type,
    v_job.workflow_kind,
    v_job.workflow_kind,
    v_job.intake_kind,
    v_job.intake_kind,
    v_job.quotation_status,
    v_status,
    v_job.invoice_id,
    v_reason,
    auth.uid(),
    v_operation_key,
    jsonb_build_object(
      'quotation_valid_until', v_job.quotation_valid_until,
      'approved_after_expiry',
        v_status = 'approved'
        and v_job.quotation_valid_until is not null
        and v_job.quotation_valid_until < clock_timestamp(),
      'request', v_request
    )
  ) returning * into v_event;
  perform set_config('app.mechanic_job_mode_rpc', '', true);

  -- B1.2 (R-25): el hecho de la aprobación. Quien llama con su canal (el
  -- botón de WhatsApp, el enlace del cliente, la revisión de Claude) ya lo
  -- anotó; lo que llega sin canal es el «Aprobada» del ERP.
  if v_status = 'approved' then
    perform public.mechanic_job_quotation_approval_fallback_internal(
      v_job.id, v_event.id, v_reason);
  end if;

  return jsonb_build_object(
    'job_id', v_job.id,
    'job_type', 'quotation',
    'workflow_kind', 'quotation',
    'intake_kind', v_job.intake_kind,
    'quotation_status', v_status,
    'event_id', v_event.id
  );
exception
  when others then
    perform set_config('app.mechanic_job_mode_rpc', '', true);
    raise;
end;
$function$;

-- 6b. El botón de WhatsApp.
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
$function$;

-- 6c. El enlace del cliente.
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

-- 6d. El disparador de mechanic_jobs deja de escribir «Customer approved the work».
CREATE OR REPLACE FUNCTION public.handle_mechanic_job_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old_status text; v_new_status text; v_should_consume_inventory boolean := false; v_should_restore_inventory boolean := false; v_should_create_journal boolean := false; v_should_delete_journal boolean := false;
begin
  if pg_trigger_depth() > 1 then if TG_OP = 'DELETE' then return OLD; else return NEW; end if; end if;
  if TG_OP = 'INSERT' then
    if TG_WHEN = 'BEFORE' then if NEW.job_number is null or NEW.job_number = '' then NEW.job_number := public.generate_mechanic_job_number(); end if; if NEW.status = 'EN_CURSO' and NEW.started_at is null then NEW.started_at := now(); end if; if NEW.status = 'FINALIZADO' and NEW.completed_at is null then NEW.completed_at := now(); end if; if NEW.status = 'ENTREGADO' and NEW.delivered_at is null then NEW.delivered_at := now(); end if; return NEW; end if;
    if TG_WHEN = 'AFTER' then perform public.log_mechanic_job_timeline(NEW.id,'created',null,NEW.status,'Job created: ' || coalesce(NEW.client_request, 'Service request')); if NEW.status in ('EN_CURSO', 'FINALIZADO', 'ENTREGADO') then v_should_consume_inventory := true; end if; if NEW.status in ('FINALIZADO', 'ENTREGADO') and not NEW.is_invoiced then v_should_create_journal := true; end if; end if; return NEW;
  elsif TG_OP = 'UPDATE' then
    v_old_status := OLD.status; v_new_status := NEW.status;
    if v_old_status <> v_new_status then
      perform public.log_mechanic_job_timeline(NEW.id,'status_changed',v_old_status,v_new_status,'Status changed from ' || v_old_status || ' to ' || v_new_status);
      if v_new_status = 'EN_CURSO' and NEW.started_at is null then NEW.started_at := now(); end if; if v_new_status = 'FINALIZADO' and NEW.completed_at is null then NEW.completed_at := now(); end if; if v_new_status = 'ENTREGADO' and NEW.delivered_at is null then NEW.delivered_at := now(); end if;
      if NEW.invoice_id is not null then if v_new_status = 'ENTREGADO' then update public.sales_invoices set status = 'enviado', updated_at = now() where id = NEW.invoice_id and status = 'draft'; elsif v_new_status = 'CANCELADO' then update public.sales_invoices set status = 'cancelado', updated_at = now() where id = NEW.invoice_id and status != 'paid'; end if; end if;
      if v_old_status not in ('EN_CURSO', 'FINALIZADO', 'ENTREGADO') and v_new_status in ('EN_CURSO', 'FINALIZADO', 'ENTREGADO') then v_should_consume_inventory := true; elsif v_old_status in ('EN_CURSO', 'FINALIZADO', 'ENTREGADO') and v_new_status = 'CANCELADO' then v_should_restore_inventory := true; end if;
      if v_new_status in ('FINALIZADO', 'ENTREGADO') and v_old_status not in ('FINALIZADO', 'ENTREGADO') and not NEW.is_invoiced then v_should_create_journal := true; elsif v_new_status = 'CANCELADO' and v_old_status in ('FINALIZADO', 'ENTREGADO') then v_should_delete_journal := true; end if;
    end if;

    -- 🌟 Link Bridge Fix: If invoice_id is newly linked, force a Forward Sync!
    if NEW.invoice_id is not null and OLD.invoice_id is null then
      perform public.sync_invoice_items_to_job(NEW.invoice_id);
      perform public.sync_invoice_status_to_job(NEW.invoice_id);
    end if;

    if OLD.diagnosis is distinct from NEW.diagnosis and NEW.diagnosis is not null then perform public.log_mechanic_job_timeline(NEW.id,'diagnosis_added',null,null,'Diagnosis updated'); end if;
    if OLD.assigned_to is distinct from NEW.assigned_to then perform public.log_mechanic_job_timeline(NEW.id,'assigned',OLD.assigned_technician_name,NEW.assigned_technician_name,'Technician assigned'); end if;
    -- La línea «aprobado» del historial la escribe sólo el comando de la aprobación (B1.2, R-25).
    if OLD.is_invoiced <> NEW.is_invoiced and NEW.is_invoiced then perform public.log_mechanic_job_timeline(NEW.id,'invoiced',null,NEW.invoice_id::text,'Job invoiced'); v_should_delete_journal := true; end if;
    return NEW;
  elsif TG_OP = 'DELETE' then
    if OLD.status in ('EN_CURSO', 'FINALIZADO', 'ENTREGADO') then perform public.restore_mechanic_job_inventory(OLD.id); end if;
    perform public.delete_mechanic_job_journal_entry(OLD.id); return OLD;
  end if;
end;
$function$;

-- 6e. La revisión de Claude. Sólo donde existe (la base local no la tiene).
do $do$
begin
  if to_regclass('public.chat_review_actions') is null then
    return;
  end if;
  execute $ddl$
create or replace function public.chat_review_register_approval_internal(
  p_action_id uuid,
  p_actor uuid,
  p_scope text default 'quote',
  p_key_prefix text default 'chat-review:'
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_action public.chat_review_actions%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_existing public.mechanic_job_approvals%rowtype;
  v_said timestamptz;
  v_amount numeric;
  v_scope text := case when p_scope = 'change' then 'change' else 'quote' end;
begin
  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id;
  if not found or v_action.job_id is null then
    return null;
  end if;
  -- El comando de la cotización no anota otro «En el ERP» por este sí.
  perform set_config('app.mechanic_job_approval_by_caller', v_action.job_id::text, true);

  select * into v_job
    from public.mechanic_jobs job
   where job.id = v_action.job_id
     and job.tenant_id = v_action.tenant_id
     and job.deleted_at is null;
  if not found then
    return null;
  end if;

  -- La hora es la del mensaje del cliente, no la de la revisión.
  select max(message.created_at) into v_said
    from public.messages message
   where message.tenant_id = v_action.tenant_id
     and message.id = any(v_action.evidence_message_ids);

  if v_scope = 'quote' then
    -- El monto es el de la última tarjeta del trabajo antes de ese mensaje.
    select case
             when card.metadata->>'amount' ~ '^[0-9]+(\.[0-9]+)?$'
               then (card.metadata->>'amount')::numeric
           end
      into v_amount
      from public.messages card
     where card.tenant_id = v_action.tenant_id
       and card.conversation_id = v_action.conversation_id
       and card.type = 'action_request'
       and coalesce(nullif(card.metadata->>'target_id', ''),
                    nullif(card.metadata->>'jobId', '')) = v_action.job_id::text
       and card.created_at <= coalesce(v_said, v_action.created_at)
     order by card.created_at desc
     limit 1;
  else
    -- Un cambio que ya cubre una aprobación vigente no se anota dos veces.
    select * into v_existing
      from public.mechanic_job_approvals approval
     where approval.tenant_id = v_job.tenant_id
       and approval.job_id = v_job.id
       and approval.undone_at is null
       and approval.approved_total is not distinct from v_job.total_cost
     order by approval.approved_at desc
     limit 1;
    if found then
      return public.mechanic_job_approval_json_internal(v_existing)
        || jsonb_build_object('duplicate', true);
    end if;
  end if;

  return public.register_mechanic_job_approval_internal(
    v_job.id,
    'whatsapp_text',
    v_scope,
    v_amount,
    jsonb_strip_nulls(jsonb_build_object(
      'chat_review_action_id', v_action.id,
      'conversation_id', v_action.conversation_id,
      'evidence_message_ids', to_jsonb(v_action.evidence_message_ids)
    )),
    left('«' || v_action.quote || '»', 300),
    p_actor,
    coalesce(v_said, clock_timestamp()),
    p_key_prefix || v_action.id::text,
    true
  );
end;
$function$
$ddl$;
  execute $ddl$
CREATE OR REPLACE FUNCTION public.chat_review_apply_action_internal(p_action_id uuid, p_actor uuid, p_auto boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_action public.chat_review_actions%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_target public.job_statuses%rowtype;
  v_customer_id uuid;
  v_deadline timestamptz;
  v_due timestamptz;
  v_task_id uuid;
  v_before jsonb := null;
  v_result jsonb := '{}'::jsonb;
  v_state text := 'applied';
  v_closed boolean := false;
  v_waiting boolean := false;
  v_moves boolean := false;
  v_already boolean := false;
  v_already_channel text;
  v_error text;
begin
  -- Antes de nada, lo que el ERP muestra hoy: lo que ya está hecho no se
  -- aplica, lo pida Claude o una persona.
  if public.chat_review_settle_action_internal(p_action_id) = 'skipped' then
    return 'skipped';
  end if;

  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id
   for update;
  if not found then
    raise exception 'chat_review_action_not_found' using errcode = 'P0002';
  end if;
  if v_action.state not in ('proposed', 'failed') then
    return v_action.state;
  end if;

  -- Sin tomar la fila del trabajo: el cambio de estado canónico toma primero
  -- la factura y después el trabajo, y tomarlo aquí antes invertiría ese
  -- orden frente a un pago que se esté registrando.
  if v_action.job_id is not null then
    select * into v_job
      from public.mechanic_jobs job
     where job.id = v_action.job_id
       and job.tenant_id = v_action.tenant_id
       and job.deleted_at is null;
    v_closed := coalesce(
      v_job.status in ('ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO'),
      false);
  end if;

  begin
    if v_action.kind = 'quote_approval' then
      if v_job.id is null then
        raise exception 'El trabajo ya no existe.';
      end if;
      v_target := public.chat_review_approved_status_internal(
        v_action.tenant_id);
      v_waiting := upper(btrim(v_job.status)) = any (
        public.chat_review_waiting_statuses_internal(v_action.tenant_id));
      -- Claude mueve solo un trabajo que espera el sí. Uno que todavía no
      -- parte y está en otro estado (diagnóstico, pendiente) lo mueve una
      -- persona, al aplicar.
      v_moves := v_target.id is not null
        and v_job.status_id is distinct from v_target.id
        and (v_waiting or not p_auto);
      -- Ya consta: el trabajo tiene una aprobación vigente, por cualquier
      -- canal (el botón, el mesón, este mismo sí desde otro mensaje). B1.2.
      select approval.channel into v_already_channel
        from public.mechanic_job_approvals approval
       where approval.tenant_id = v_action.tenant_id
         and approval.job_id = v_job.id
         and approval.undone_at is null
       order by approval.approved_at desc, approval.created_at desc
       limit 1;
      v_already := v_already_channel is not null;
      -- Ya consta y no hay adónde moverlo: nada que hacer. Un trabajo que
      -- el cliente aprobó con el botón y sigue fuera de la espera sin haber
      -- partido queda para una persona, igual que cualquier otro.
      if v_already and not v_moves and (v_waiting or not p_auto) then
        v_state := 'skipped';
        v_result := jsonb_build_object('skip_reason', 'already_approved');
      elsif p_auto and (
              v_action.confidence <> 'alta'
              or v_closed
              or not v_waiting
              or coalesce(v_job.quotation_status, 'pending')
                   not in ('pending', 'approved')
            ) then
        return 'proposed';
      else
        v_before := jsonb_build_object(
          'status', v_job.status,
          'status_id', v_job.status_id
        );
        if v_moves then
          perform public.transition_mechanic_job_status(
            v_job.id, v_target.id,
            'chat-review-approval:' || v_action.id::text);
        end if;
        -- El sí escrito queda como hecho; su línea del historial la escribe
        -- el comando de la aprobación (B1.2).
        if not v_already then
          perform public.chat_review_register_approval_internal(
            v_action.id, p_actor, 'quote', 'chat-review:');
        end if;
        v_result := jsonb_strip_nulls(jsonb_build_object(
          'total', public.workshop_notice_quote_total_internal(v_job),
          'job_status', v_job.status,
          'moved_to', case when v_moves then upper(btrim(v_target.code)) end,
          'moved_to_id', case when v_moves then v_target.id end,
          'moved_to_name', case when v_moves then v_target.name end,
          'by_button', case when v_already_channel = 'whatsapp_button'
            then true end,
          'already_channel', v_already_channel
        ));
      end if;

    elsif v_action.kind = 'deadline' then
      if v_job.id is null then
        raise exception 'El trabajo ya no existe.';
      end if;
      v_deadline := public.chat_review_local_time_internal(
        v_action.payload->>'plazo');
      if v_deadline is null then
        raise exception 'La fecha de entrega no se entiende.';
      end if;
      if p_auto and v_action.confidence not in ('alta', 'media') then
        return 'proposed';
      end if;
      v_before := jsonb_build_object('deadline', v_job.deadline);
      update public.mechanic_jobs job
         set deadline = v_deadline
       where job.id = v_job.id
         and job.tenant_id = v_action.tenant_id;
      v_result := jsonb_build_object('deadline', v_deadline);

    elsif v_action.kind = 'task' then
      -- Un adicional o un pago de un trabajo ya cerrado no se arregla con
      -- una tarea más: lo mira una persona.
      if p_auto and (
           v_action.confidence not in ('alta', 'media')
           or (v_closed and (v_action.payload->'lineas' is not null
                             or v_action.payload->>'tarea_tipo' = 'pago'))
         ) then
        return 'proposed';
      end if;
      -- Una tarea tiene un solo contexto: el trabajo, o el cliente cuando no
      -- hay trabajo.
      if v_job.id is null then
        select binding.customer_id into v_customer_id
          from public.whatsapp_conversation_bindings binding
         where binding.tenant_id = v_action.tenant_id
           and binding.conversation_id = v_action.conversation_id
           and binding.customer_id is not null
         order by binding.last_inbound_at desc nulls last
         limit 1;
      end if;
      v_due := public.chat_review_local_time_internal(
        (v_action.payload->>'tarea_vence') || ' 18:00');
      insert into public.smart_tasks (
        tenant_id, title, description, task_kind, visibility, status,
        priority, due_date, created_by, linked_job_id, linked_customer_id
      ) values (
        v_action.tenant_id,
        left(v_action.payload->>'tarea_titulo', 200),
        left(concat_ws(
          E'\n\n',
          nullif(v_action.payload->>'tarea_detalle', ''),
          'Del chat de WhatsApp: «' || v_action.quote || '»',
          'En el ERP: ' || nullif(v_action.payload->>'erp', ''),
          'La dejó Claude al leer el chat.'
        ), 2000),
        'task',
        'team',
        'pending',
        'normal',
        v_due,
        p_actor,
        v_job.id,
        v_customer_id
      )
      returning id into v_task_id;
      v_result := jsonb_build_object('task_id', v_task_id);

    else
      raise exception 'Tipo de acción desconocido.';
    end if;
  exception
    when others then
      get stacked diagnostics v_error = message_text;
      update public.chat_review_actions action
         set state = 'failed',
             apply_error = left(v_error, 400)
       where action.id = v_action.id;
      return 'failed';
  end;

  update public.chat_review_actions action
     set state = v_state,
         applied_at = case when v_state = 'applied'
           then clock_timestamp() end,
         applied_by = case when v_state = 'applied' then p_actor end,
         applied_auto = v_state = 'applied' and p_auto,
         dismissed_at = case when v_state = 'skipped'
           then clock_timestamp() end,
         before = v_before,
         result = v_result,
         apply_error = null
   where action.id = v_action.id;
  return v_state;
end;
$function$
$ddl$;
  execute $ddl$
CREATE OR REPLACE FUNCTION public.chat_review_undo_action_internal(p_action_id uuid, p_actor uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_action public.chat_review_actions%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_task public.smart_tasks%rowtype;
  v_back_status_id uuid;
  v_note text := null;
begin
  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id
   for update;
  if not found then
    raise exception 'chat_review_action_not_found' using errcode = 'P0002';
  end if;
  if v_action.state <> 'applied' then
    return v_action.state;
  end if;

  if v_action.job_id is not null then
    select * into v_job
      from public.mechanic_jobs job
     where job.id = v_action.job_id
       and job.tenant_id = v_action.tenant_id
       and job.deleted_at is null;
  end if;

  if v_action.kind = 'quote_approval' then
    if v_action.result->>'moved_to_id' is not null then
      -- El estado en que esperaba: por su id, o por su código si el trabajo
      -- no lo tenía enlazado.
      select status.id into v_back_status_id
        from public.job_statuses status
       where status.tenant_id = v_action.tenant_id
         and status.is_active
         and (status.id::text = v_action.before->>'status_id'
              or (v_action.before->>'status_id' is null
                  and upper(btrim(status.code))
                        = upper(btrim(v_action.before->>'status'))))
       order by status.sort_order
       limit 1;
      if v_job.id is not null
         and v_job.status_id::text = v_action.result->>'moved_to_id'
         and v_back_status_id is not null then
        perform public.transition_mechanic_job_status(
          v_job.id,
          v_back_status_id,
          'chat-review-approval-undo:' || v_action.id::text);
      else
        v_note := 'estado_cambiado_despues';
      end if;
    end if;
    -- Se deshace el hecho que anotó esta nota, con su línea del historial.
    -- Una aprobación que ya estaba (el botón, el mesón) no se toca. B1.2.
    perform public.undo_mechanic_job_approval_internal(
              approval.id, 'Deshecho en la revisión del chat', p_actor)
       from public.mechanic_job_approvals approval
      where approval.tenant_id = v_action.tenant_id
        and approval.job_id = v_action.job_id
        and approval.undone_at is null
        and approval.operation_key in (
          'chat-review:' || v_action.id::text,
          'backfill:chat_review:v2:' || v_action.id::text,
          'backfill:chat_review:' || v_action.id::text);

  elsif v_action.kind = 'deadline' then
    if v_job.id is not null
       and v_job.deadline is not distinct from
             (v_action.result->>'deadline')::timestamptz then
      update public.mechanic_jobs job
         set deadline = (v_action.before->>'deadline')::timestamptz
       where job.id = v_job.id
         and job.tenant_id = v_action.tenant_id;
    else
      v_note := 'entrega_cambiada_despues';
    end if;

  elsif v_action.kind = 'task' then
    select * into v_task
      from public.smart_tasks task
     where task.tenant_id = v_action.tenant_id
       and task.id = (v_action.result->>'task_id')::uuid
     for update;
    if found then
      if v_task.status = 'completed' then
        raise exception 'La tarea ya está completada: no hay nada que deshacer.'
          using errcode = 'P0001';
      elsif v_task.status <> 'cancelled' then
        update public.smart_tasks task
           set status = 'cancelled'
         where task.id = v_task.id
           and task.tenant_id = v_action.tenant_id;
      end if;
    end if;
  end if;

  update public.chat_review_actions action
     set state = 'undone',
         undone_at = clock_timestamp(),
         undone_by = p_actor,
         result = action.result
           || jsonb_strip_nulls(jsonb_build_object('undo_note', v_note))
   where action.id = v_action.id;
  return 'undone';
end;
$function$
$ddl$;
  execute $ddl$
CREATE OR REPLACE FUNCTION public.chat_review_action_command_v1(p_tenant_id uuid, p_action_id uuid, p_command text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_actor uuid := auth.uid();
  v_action public.chat_review_actions%rowtype;
  v_task public.smart_tasks%rowtype;
begin
  if v_actor is null
     or not public.messaging_is_staff_in_tenant(p_tenant_id) then
    raise exception 'chat_review_not_allowed' using errcode = '42501';
  end if;
  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id
     and action.tenant_id = p_tenant_id
   for update;
  if not found then
    raise exception 'chat_review_action_not_found' using errcode = 'P0002';
  end if;

  if p_command = 'apply' then
    perform public.chat_review_apply_action_internal(v_action.id, v_actor, false);

  elsif p_command = 'dismiss' then
    update public.chat_review_actions action
       set state = 'skipped',
           dismissed_at = clock_timestamp(),
           dismissed_by = v_actor
     where action.id = v_action.id
       and action.state in ('proposed', 'failed');

  elsif p_command = 'undo' then
    perform public.chat_review_undo_action_internal(v_action.id, v_actor);

  elsif p_command = 'reopen_for_lines' then
    -- El adicional va a un trabajo cuyo presupuesto el cliente ya aprobó con
    -- el botón: sus líneas están cerradas. Se reabre por el comando canónico,
    -- con el motivo, para que el mecánico las agregue; al guardarlas
    -- («lines_added») vuelve a quedar aprobado.
    if v_action.kind <> 'task' or v_action.state <> 'applied'
       or v_action.payload->'lineas' is null or v_action.job_id is null then
      raise exception 'chat_review_action_has_no_lines' using errcode = '22023';
    end if;
    if exists (
      select 1
        from public.mechanic_jobs job
       where job.id = v_action.job_id
         and job.tenant_id = p_tenant_id
         and job.deleted_at is null
         and job.workflow_kind = 'quotation'
         and job.quotation_status = 'approved'
    ) then
      perform public.transition_mechanic_job_quotation(
        v_action.job_id,
        'pending',
        left('Adicional acordado por WhatsApp: «' || v_action.quote || '»', 500),
        md5('chat-review-lines-reopen:' || v_action.id::text)::uuid
      );
      update public.chat_review_actions action
         set result = action.result || jsonb_build_object(
               'reopened_for_lines_at', clock_timestamp(),
               'reopened_for_lines_by', v_actor)
       where action.id = v_action.id;
    end if;

  elsif p_command = 'lines_added' then
    -- El mecánico guardó en el trabajo las líneas del adicional: la tarea
    -- queda hecha, y un presupuesto que se reabrió para eso vuelve a quedar
    -- aprobado, con lo que el cliente aceptó por chat.
    if v_action.kind <> 'task' or v_action.state <> 'applied'
       or v_action.payload->'lineas' is null then
      raise exception 'chat_review_action_has_no_lines' using errcode = '22023';
    end if;
    if v_action.result->>'lines_added_at' is null then
      update public.chat_review_actions action
         set result = action.result || jsonb_build_object(
               'lines_added_at', clock_timestamp(),
               'lines_added_by', v_actor)
       where action.id = v_action.id;
      -- B1.2: el adicional que el cliente aceptó por escrito queda como
      -- aprobación del cambio, con el total de hoy (ya con las líneas). Si
      -- no se pudo anotar, las líneas quedan igual.
      if v_action.job_id is not null then
        begin
          perform public.chat_review_register_approval_internal(
            v_action.id, v_actor, 'change', 'chat-review-lines:');
        exception
          when others then
            raise warning 'mechanic_job_approval_not_recorded action=% error=%',
              v_action.id, sqlerrm;
        end;
      end if;
      if v_action.result->>'reopened_for_lines_at' is not null and exists (
        select 1
          from public.mechanic_jobs job
         where job.id = v_action.job_id
           and job.tenant_id = p_tenant_id
           and job.deleted_at is null
           and job.workflow_kind = 'quotation'
           and job.quotation_status = 'pending'
      ) then
        perform public.transition_mechanic_job_quotation(
          v_action.job_id,
          'approved',
          left('Adicional aceptado por escrito en WhatsApp: «'
               || v_action.quote || '»', 500),
          md5('chat-review-lines-approve:' || v_action.id::text)::uuid
        );
      end if;
      select * into v_task
        from public.smart_tasks task
       where task.tenant_id = p_tenant_id
         and task.id::text = v_action.result->>'task_id'
       for update;
      if found and v_task.status in ('pending', 'in_progress', 'blocked') then
        update public.smart_tasks task
           set status = 'completed'
         where task.id = v_task.id
           and task.tenant_id = p_tenant_id;
      end if;
    end if;

  else
    raise exception 'chat_review_invalid_command' using errcode = '22023';
  end if;

  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id;
  return jsonb_build_object(
    'item', public.chat_review_action_json_internal(v_action));
end;
$function$
$ddl$;
  execute $ddl$
revoke all on function public.chat_review_register_approval_internal(uuid, uuid, text, text)
  from public, anon, authenticated
$ddl$;
end
$do$;

-- 7. La sombra (B0.2): la primera vez que cada trabajo entra al taller, y si
-- tenía una aprobación vigente en ese momento. No decide nada; se lee.
create or replace view public.mechanic_job_workshop_entries
with (security_invoker = true)
as
select distinct on (move.tenant_id, move.job_id)
  move.tenant_id,
  move.job_id,
  job.job_number,
  move.occurred_at as entered_at,
  move.from_code,
  move.to_code,
  move.actor_user_id,
  (
    job.workflow_kind = 'quotation'
    or exists (
      select 1
      from public.mechanic_job_mode_events conversion
      where conversion.tenant_id = move.tenant_id
        and conversion.job_id = move.job_id
        and conversion.event_type = 'converted_to_billable'
        and conversion.occurred_at > move.occurred_at
    )
  ) as was_quotation,
  approval.id as approval_id,
  approval.channel as approval_channel,
  approval.approved_at,
  approval.id is null as entered_without_approval
from public.mechanic_job_stage_moves move
join public.mechanic_jobs job
  on job.id = move.job_id
 and job.tenant_id = move.tenant_id
 and job.deleted_at is null
left join lateral (
  select a.id, a.channel, a.approved_at
  from public.mechanic_job_approvals a
  where a.tenant_id = move.tenant_id
    and a.job_id = move.job_id
    and a.approved_at <= move.occurred_at
    and (a.undone_at is null or a.undone_at > move.occurred_at)
  order by a.approved_at desc
  limit 1
) approval on true
where move.to_stage = 'taller'
  and move.from_stage is distinct from 'taller'
order by move.tenant_id, move.job_id, move.occurred_at;

revoke all on public.mechanic_job_workshop_entries from anon;
grant select on public.mechanic_job_workshop_entries to authenticated;

comment on view public.mechanic_job_workshop_entries is
  'La primera entrada de cada trabajo al taller y la aprobación vigente en ese momento. Sombra B0.2 del plan del ciclo del trabajo: se lee, no decide.';
