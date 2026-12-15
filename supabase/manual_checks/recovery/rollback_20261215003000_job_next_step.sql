-- Vuelta atrás de 20261215003000 (flujo del trabajo, bloque 1: el siguiente
-- paso). Devuelve el comando de cambio de estado, el registro de una
-- aprobación, su deshacer y el envío del presupuesto a como estaban el
-- 2026-12-14, y quita el botón, la lectura del plan y sus disparadores. Las
-- columnas del registro se quedan con lo que anotaron. Nada de esto movió una
-- factura, stock ni un asiento: no hay reverso contable que hacer.
--
-- Antes de correrla, apagar el botón sin publicar nada:
--   select public.job_next_step_set_mode_v1('off');
-- La app nueva deja de mostrarlo con el interruptor apagado o sin la función.

begin;

drop trigger if exists trg_mechanic_job_status_transitions_next_step
  on public.mechanic_job_status_transitions;
drop trigger if exists trg_mechanic_jobs_capture_next_step on public.mechanic_jobs;
drop view if exists public.mechanic_job_step_agreement;

-- Los cuerpos de antes, tal como estaban.
CREATE OR REPLACE FUNCTION public.register_mechanic_job_approval_internal(p_job_id uuid, p_channel text, p_scope text DEFAULT 'quote'::text, p_approved_total numeric DEFAULT NULL::numeric, p_evidence jsonb DEFAULT '{}'::jsonb, p_note text DEFAULT NULL::text, p_actor_id uuid DEFAULT NULL::uuid, p_approved_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_operation_key text DEFAULT NULL::text, p_write_timeline boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.undo_mechanic_job_approval_internal(p_approval_id uuid, p_reason text DEFAULT NULL::text, p_actor_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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

  -- Sin otra aprobación vigente, el presupuesto vuelve a esperar el sí (B1.3).
  if not exists (
    select 1
    from public.mechanic_job_approvals other
    where other.tenant_id = v_row.tenant_id
      and other.job_id = v_row.job_id
      and other.undone_at is null
  ) then
    perform public.mechanic_job_approval_close_gate_internal(
      v_row.job_id,
      left('Aprobación deshecha' || coalesce(' · ' || v_row.undo_reason, ''), 300));
  end if;

  return public.mechanic_job_approval_json_internal(v_row)
    || jsonb_build_object('duplicate', false);
end;
$function$;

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

drop function if exists public.transition_mechanic_job_status_v2(
  uuid, uuid, text, text, text, uuid, text, text, uuid);
CREATE FUNCTION public.transition_mechanic_job_status_v2(p_job_id uuid, p_status_id uuid, p_operation_key text, p_reason_code text DEFAULT NULL::text, p_reason_note text DEFAULT NULL::text, p_undoes_transition_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_reason_code text := nullif(btrim(coalesce(p_reason_code, '')), '');
  v_reason_note text := nullif(left(btrim(coalesce(p_reason_note, '')), 500), '');
  v_undo public.mechanic_job_status_transitions%rowtype;
  v_latest_id uuid;
  v_response jsonb;
  v_transition_id uuid;
begin
  if v_reason_code is not null and v_reason_code not in (
    'trabajo_pendiente', 'pedido_cliente', 'reclamo', 'no_aprobo',
    'duplicado', 'error', 'otro'
  ) then
    raise exception 'job_status_reason_invalid' using errcode = '22023';
  end if;

  if p_undoes_transition_id is not null then
    select t.* into v_undo
      from public.mechanic_job_status_transitions t
     where t.id = p_undoes_transition_id
       and t.tenant_id = v_tenant_id
       and t.job_id = p_job_id;
    select t.id into v_latest_id
      from public.mechanic_job_status_transitions t
     where t.tenant_id = v_tenant_id
       and t.job_id = p_job_id
     order by t.occurred_at desc, t.created_at desc
     limit 1;
    if v_undo.id is null
       or v_undo.id is distinct from v_latest_id
       or v_undo.from_status_id is distinct from p_status_id
       or v_undo.occurred_at < clock_timestamp() - interval '10 minutes' then
      raise exception 'job_status_undo_expired'
        using errcode = 'P0001',
              hint = 'Ya pasó otro cambio o más de diez minutos.';
    end if;
  end if;

  perform set_config('vinabike.job_status_reason_code', coalesce(v_reason_code, ''), true);
  perform set_config('vinabike.job_status_reason_note', coalesce(v_reason_note, ''), true);
  perform set_config('vinabike.job_status_undo_of', coalesce(p_undoes_transition_id::text, ''), true);
  begin
    v_response := public.transition_mechanic_job_status(p_job_id, p_status_id, p_operation_key);
  exception when others then
    perform set_config('vinabike.job_status_reason_code', '', true);
    perform set_config('vinabike.job_status_reason_note', '', true);
    perform set_config('vinabike.job_status_undo_of', '', true);
    raise;
  end;
  perform set_config('vinabike.job_status_reason_code', '', true);
  perform set_config('vinabike.job_status_reason_note', '', true);
  perform set_config('vinabike.job_status_undo_of', '', true);

  -- La fila del registro de este cambio, para poder deshacerlo: la última
  -- del trabajo hacia ese estado, de los últimos diez minutos (también si
  -- la respuesta es la repetición de una llave ya aplicada).
  select t.id into v_transition_id
    from public.mechanic_job_status_transitions t
   where t.tenant_id = v_tenant_id
     and t.job_id = p_job_id
     and t.to_status_id = p_status_id
     and t.occurred_at > clock_timestamp() - interval '10 minutes'
   order by t.occurred_at desc, t.created_at desc
   limit 1;

  return v_response || jsonb_build_object('transition_id', v_transition_id);
end;
$function$;
revoke all on function public.transition_mechanic_job_status_v2(uuid, uuid, text, text, text, uuid)
  from public, anon;
grant execute on function public.transition_mechanic_job_status_v2(uuid, uuid, text, text, text, uuid)
  to authenticated, service_role;

drop function if exists public.mechanic_job_unfollow_step_internal(uuid, uuid, uuid);
drop function if exists public.mechanic_job_follow_step_internal(uuid, uuid, text, text, uuid);
drop function if exists public.mechanic_job_status_transitions_next_step();
drop function if exists public.mechanic_jobs_capture_next_step();
drop function if exists public.mechanic_job_remember_plan_internal(uuid, uuid);
drop function if exists public.mechanic_job_next_steps_v1(uuid[]);
drop function if exists public.mechanic_job_step_plans_internal(uuid, uuid[]);
drop function if exists public.mechanic_job_wait_origin_internal(uuid, uuid, text);
drop function if exists public.mechanic_job_step_facts_internal(uuid, uuid[]);
drop function if exists public.mechanic_job_next_step_codes(
  text, text, text, text, text, text, numeric, boolean, numeric, numeric, boolean, numeric, boolean, boolean);
drop function if exists public.mechanic_job_step_is_wait_code(text);
drop function if exists public.mechanic_job_step_target_code(text);
drop function if exists public.job_next_step_set_mode_v1(text);
drop function if exists public.job_next_step_mode(uuid);
-- La fila del interruptor en company_settings se queda: sin las funciones no
-- hace nada.

commit;
