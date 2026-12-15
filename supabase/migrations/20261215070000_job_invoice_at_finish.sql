-- Flujo del trabajo, bloque 4, tramo 1: la factura nace al terminar.
--
-- Es B5.1 del ciclo del trabajo en `on` (`job_accounting_gates_mode`). Desde
-- el 2026-12-07 la puerta de Terminado anotaba en sombra qué habría hecho con
-- la factura; la semana se revisó el 2026-12-15
-- (`docs/architecture/flujo-del-trabajo.md`, §6). Con el modo en `on`:
--
-- * Al pasar a Terminado por el comando (`transition_mechanic_job_status_v2`),
--   un presupuesto con el sí se convierte y se factura, un servicio sin factura
--   se factura, y un borrador se confirma. La factura se confirma con la fecha
--   de hoy: sale el stock y queda el asiento el día en que se terminó.
-- * Sin el sí no se factura: el trabajo pasa igual y «Revisar» lo muestra.
-- * Un sí que llega con el trabajo ya terminado factura en ese momento
--   (`register_mechanic_job_approval_v1`).
-- * «Deshacer» Terminado, dentro de sus diez minutos, devuelve a borrador la
--   factura que confirmó, si no tiene pagos.
-- * Nada de esto frena el cambio de estado: cada paso corre en su propia
--   subtransacción y lo que falle queda escrito en el registro del cambio
--   (`accounting_gate_result`, `accounting_gate_error`).
--
-- Corre en el comando y no en un disparador del trabajo porque
-- `handle_sales_invoice_change` no hace nada a más de un nivel de
-- disparadores: una factura confirmada desde otro disparador quedaría sin
-- asiento ni stock.
--
-- De paso, `mechanic_job_accounting_gate_action` deja de tratar una factura
-- `sent` como confirmada: `sent` no mueve stock ni hace asiento.
--
-- Esta migración no cambia el modo. Con la puerta en `shadow` (hoy, sin fila)
-- nada cambia; se enciende aparte, después del ensayo:
-- `company_settings.job_accounting_gates_mode = 'on'`.

begin;

set local lock_timeout = '5s';

do $guard$
begin
  if (select md5(prosrc) from pg_proc
       where oid = 'public.transition_mechanic_job_status_v2(uuid, uuid, text, text, text, uuid, text, text, uuid)'::regprocedure)
     is distinct from 'dbe95f6b812ae920a3023d692e84405a' then
    raise exception 'transition_mechanic_job_status_v2 cambió desde que se escribió esta migración';
  end if;
  if (select md5(prosrc) from pg_proc
       where oid = 'public.register_mechanic_job_approval_v1(uuid, text, text, text)'::regprocedure)
     is distinct from 'df187833cf249aa5445af1d920249316' then
    raise exception 'register_mechanic_job_approval_v1 cambió desde que se escribió esta migración';
  end if;
  if (select md5(prosrc) from pg_proc
       where oid = 'public.mechanic_job_accounting_gate_action(uuid, uuid, text)'::regprocedure)
     is distinct from '971bc383617d4c78858b6ba4128c33bc' then
    raise exception 'mechanic_job_accounting_gate_action cambió desde que se escribió esta migración';
  end if;
end
$guard$;

-- ---------------------------------------------------------------------------
-- 1. Lo que hizo la puerta, en el registro del cambio
-- ---------------------------------------------------------------------------

alter table public.mechanic_job_status_transitions
  add column if not exists accounting_gate_result text,
  add column if not exists accounting_gate_error text,
  add column if not exists accounting_gate_invoice_id uuid;

comment on column public.mechanic_job_status_transitions.accounting_gate_result is
  'Lo que la puerta hizo de verdad con el modo en on (bloque 4): facturada, confirmada, borrador, sin_si, ya_confirmada, nada o error. Null = no actuó (sombra, otra puerta o antes del bloque 4).';
comment on column public.mechanic_job_status_transitions.accounting_gate_error is
  'Por qué la puerta no pudo facturar o confirmar, si falló.';
comment on column public.mechanic_job_status_transitions.accounting_gate_invoice_id is
  'La factura que la puerta creó o confirmó; con ella «Deshacer» la devuelve a borrador.';

-- ---------------------------------------------------------------------------
-- 2. La decisión: `sent` es un borrador para la puerta
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.mechanic_job_accounting_gate_action(p_tenant_id uuid, p_job_id uuid, p_to_code text)
 RETURNS TABLE(gate text, action text, invoice_status text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_job public.mechanic_jobs%rowtype;
  v_invoice_status text;
  v_balance numeric;
  v_has_approval boolean;
  v_code text := upper(btrim(coalesce(p_to_code, '')));
begin
  if v_code not in ('FINALIZADO', 'CANCELADO', 'ENTREGADO') then
    return;
  end if;

  select job.* into v_job
    from public.mechanic_jobs job
   where job.id = p_job_id
     and job.tenant_id = p_tenant_id;
  if not found then
    return;
  end if;

  if v_job.invoice_id is not null then
    select invoice.status, invoice.balance
      into v_invoice_status, v_balance
      from public.sales_invoices invoice
     where invoice.id = v_job.invoice_id
       and invoice.tenant_id = p_tenant_id;
  end if;
  v_invoice_status := case
    when v_job.invoice_id is null then 'sin_factura'
    when v_invoice_status in ('cancelled', 'cancelado') then 'anulada'
    -- `sent` no mueve stock ni hace asiento (`handle_sales_invoice_change`):
    -- para la puerta es un borrador (bloque 4 del flujo, 2026-12-15).
    when v_invoice_status in ('confirmed', 'overdue') then 'confirmada'
    when v_invoice_status = 'paid' then 'pagada'
    when v_invoice_status in ('draft', 'sent', 'enviado') then 'borrador'
    else coalesce(v_invoice_status, 'sin_factura')
  end;

  gate := case v_code
    when 'FINALIZADO' then 'terminado'
    when 'CANCELADO' then 'cancelado'
    else 'entregado'
  end;
  invoice_status := v_invoice_status;

  if gate = 'terminado' then
    v_has_approval := exists (
      select 1
        from public.mechanic_job_approvals approval
       where approval.tenant_id = p_tenant_id
         and approval.job_id = p_job_id
         and approval.undone_at is null
    );
    action := case
      when v_invoice_status = 'borrador' then 'confirmar'
      when v_invoice_status in ('confirmada', 'pagada') then 'ya_confirmada'
      when coalesce(v_job.total_cost, 0) <= 0 then 'nada'
      when v_job.workflow_kind = 'quotation'
           and (v_has_approval or v_job.quotation_status = 'approved') then 'convertir'
      when v_job.workflow_kind = 'quotation' then 'revisar_sin_si'
      when v_invoice_status = 'sin_factura' then 'crear'
      else 'nada'
    end;
  elsif gate = 'cancelado' then
    action := case
      when v_invoice_status in ('confirmada', 'pagada') then 'anular'
      when v_invoice_status = 'borrador' then 'descartar_borrador'
      else 'nada'
    end;
  else
    action := case
      when v_invoice_status = 'pagada' then 'nada'
      when v_invoice_status = 'confirmada' then
        case when coalesce(v_balance, 0) > 0 then 'deuda_escrita' else 'nada' end
      when v_invoice_status = 'borrador' then 'revisar_borrador'
      when v_invoice_status = 'sin_factura' and coalesce(v_job.total_cost, 0) > 0
        then 'revisar_sin_factura'
      else 'nada'
    end;
  end if;
  return next;
end;
$function$
;


-- ---------------------------------------------------------------------------
-- 3. La factura al terminar
-- ---------------------------------------------------------------------------

create or replace function public.mechanic_job_invoice_at_finish_internal(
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
    perform public.ensure_sales_invoice_journal_entry(v_invoice_id);
    v_result := case v_action when 'confirmar' then 'confirmada' else 'facturada' end;
  exception when others then
    v_result := 'borrador';
    v_error := left(sqlerrm, 300);
  end;

  return jsonb_build_object(
    'result', v_result, 'action', v_action,
    'invoice_id', v_invoice_id, 'error', v_error);
end;
$$;

comment on function public.mechanic_job_invoice_at_finish_internal(uuid, uuid, text) is
  'Bloque 4 del flujo, tramo 1: la factura de un trabajo que llega a Terminado. Convierte el presupuesto con el sí, crea la factura de un servicio o confirma su borrador, y la confirma con la fecha de hoy. Nunca lanza: devuelve el resultado (facturada, confirmada, borrador, sin_si, ya_confirmada, nada o error).';

revoke all on function public.mechanic_job_invoice_at_finish_internal(uuid, uuid, text)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 4. El comando de estado: Terminado factura y «Deshacer» la devuelve
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.transition_mechanic_job_status_v2(p_job_id uuid, p_status_id uuid, p_operation_key text, p_reason_code text DEFAULT NULL::text, p_reason_note text DEFAULT NULL::text, p_undoes_transition_id uuid DEFAULT NULL::uuid, p_step text DEFAULT NULL::text, p_approval_channel text DEFAULT NULL::text, p_seen_status_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_tenant_id uuid := public.user_tenant_id();
  v_key text := btrim(coalesce(p_operation_key, ''));
  v_reason_code text := nullif(btrim(coalesce(p_reason_code, '')), '');
  v_reason_note text := nullif(left(btrim(coalesce(p_reason_note, '')), 500), '');
  v_step text := nullif(btrim(coalesce(p_step, '')), '');
  v_channel text := nullif(lower(btrim(coalesce(p_approval_channel, ''))), '');
  v_applied boolean;
  v_undo public.mechanic_job_status_transitions%rowtype;
  v_latest_id uuid;
  v_job public.mechanic_jobs%rowtype;
  v_approval_id uuid;
  v_response jsonb;
  v_transition_id uuid;
  v_next jsonb;
  v_gate jsonb;
begin
  if v_reason_code is not null and v_reason_code not in (
    'trabajo_pendiente', 'fallo_prueba', 'pedido_cliente', 'reclamo',
    'no_aprobo', 'duplicado', 'error', 'otro'
  ) then
    raise exception 'job_status_reason_invalid' using errcode = '22023';
  end if;
  -- Un paso que esta base no conoce no frena el cambio de estado.
  if v_step !~ '^[a-z_]{3,40}$' then
    v_step := null;
  end if;

  -- Una llave ya aplicada devuelve su recibo: no vuelve a mirar, a anotar ni
  -- a deshacer nada.
  select exists (
    select 1 from public.mechanic_job_status_transition_events event
    where event.tenant_id = v_tenant_id
      and event.operation_key = v_key
  ) into v_applied;

  select * into v_job
    from public.mechanic_jobs job
   where job.id = p_job_id
     and job.tenant_id = v_tenant_id
     and job.deleted_at is null;

  if p_undoes_transition_id is not null and not v_applied then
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

  -- El botón dice qué sigue desde lo que la persona está viendo. Si otro
  -- equipo ya llevó el trabajo a otra parte, ese paso ya no es el que sigue.
  if v_step is not null and not v_applied
     and v_job.id is not null
     and p_seen_status_id is not null
     and v_job.status_id is distinct from p_seen_status_id
     and v_job.status_id is distinct from p_status_id then
    raise exception 'job_status_moved'
      using errcode = 'P0001', hint = 'El trabajo ya cambió de estado.';
  end if;

  perform set_config('vinabike.job_status_reason_code', coalesce(v_reason_code, ''), true);
  perform set_config('vinabike.job_status_reason_note', coalesce(v_reason_note, ''), true);
  perform set_config('vinabike.job_status_undo_of', coalesce(p_undoes_transition_id::text, ''), true);
  perform set_config('vinabike.job_step', coalesce(v_step, ''), true);
  perform set_config('vinabike.job_step_source', case when v_step is null then '' else 'boton' end, true);
  perform set_config('vinabike.job_step_approval', '', true);
  begin
    if not v_applied and v_job.id is not null then
      if v_undo.id is not null then
        -- Lo que nació con el cambio se va con él.
        -- La factura que confirmó «Terminar» vuelve a borrador si no tiene
        -- pagos: su asiento se borra y el stock vuelve (bloque 4, tramo 1).
        if v_undo.accounting_gate_result in ('facturada', 'confirmada')
           and v_undo.accounting_gate_invoice_id is not null then
          update public.sales_invoices invoice
             set status = 'draft'
           where invoice.id = v_undo.accounting_gate_invoice_id
             and invoice.tenant_id = v_tenant_id
             and invoice.status = 'confirmed'
             and coalesce(invoice.paid_amount, 0) = 0;
        end if;
        if v_undo.step_approval_id is not null then
          perform public.undo_mechanic_job_approval_internal(
            v_undo.step_approval_id, 'Se deshizo el cambio de estado', auth.uid());
        end if;
        if v_undo.step = 'decline' and v_job.quotation_status = 'rejected' then
          perform public.transition_mechanic_job_quotation(
            p_job_id, 'pending', 'Se deshizo «No aceptó»',
            md5(v_key || ':deshacer')::uuid);
        end if;
      elsif v_step is not null then
        -- Antes de anotar el sí o el no: después, el plan ya es otro.
        perform public.mechanic_job_remember_plan_internal(v_tenant_id, p_job_id);
        if v_channel is not null and not exists (
          select 1 from public.mechanic_job_approvals approval
          where approval.tenant_id = v_tenant_id
            and approval.job_id = p_job_id
            and approval.undone_at is null) then
          v_approval_id := (public.register_mechanic_job_approval_v1(
            p_job_id, v_channel, null, v_key || ':aprobacion') ->> 'approval_id')::uuid;
          perform set_config('vinabike.job_step_approval', coalesce(v_approval_id::text, ''), true);
        end if;
        if v_step = 'decline'
           and v_job.workflow_kind = 'quotation'
           and v_job.job_type = 'quotation'
           and coalesce(v_job.quotation_status, 'pending') <> 'rejected' then
          perform public.transition_mechanic_job_quotation(
            p_job_id, 'rejected',
            coalesce(v_reason_note, 'El cliente no aceptó el presupuesto'),
            md5(v_key || ':no-acepto')::uuid);
        end if;
      end if;
    end if;
    v_response := public.transition_mechanic_job_status(p_job_id, p_status_id, p_operation_key);
  exception when others then
    perform set_config('vinabike.job_status_reason_code', '', true);
    perform set_config('vinabike.job_status_reason_note', '', true);
    perform set_config('vinabike.job_status_undo_of', '', true);
    perform set_config('vinabike.job_step', '', true);
    perform set_config('vinabike.job_step_source', '', true);
    perform set_config('vinabike.job_step_approval', '', true);
    perform set_config('vinabike.next_step_' || replace(p_job_id::text, '-', ''), '', true);
    raise;
  end;
  perform set_config('vinabike.job_status_reason_code', '', true);
  perform set_config('vinabike.job_status_reason_note', '', true);
  perform set_config('vinabike.job_status_undo_of', '', true);
  perform set_config('vinabike.job_step', '', true);
  perform set_config('vinabike.job_step_source', '', true);
  perform set_config('vinabike.job_step_approval', '', true);
  perform set_config('vinabike.next_step_' || replace(p_job_id::text, '-', ''), '', true);

  -- Bloque 4 del flujo, tramo 1: con las puertas contables en `on`,
  -- Terminado deja la factura confirmada. Corre aquí, en el comando, y no
  -- en un disparador: la factura sólo mueve stock y asiento fuera de otro
  -- disparador (`handle_sales_invoice_change`). Nunca frena el cambio.
  if not v_applied and v_job.id is not null and v_undo.id is null
     and public.job_accounting_gates_mode(v_tenant_id) = 'on'
     and exists (
       select 1 from public.job_statuses status
        where status.id = p_status_id
          and status.tenant_id = v_tenant_id
          and upper(btrim(status.code)) = 'FINALIZADO') then
    v_gate := public.mechanic_job_invoice_at_finish_internal(
      v_tenant_id, p_job_id, v_key);
  end if;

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

  if v_gate is not null and v_transition_id is not null then
    update public.mechanic_job_status_transitions t
       set accounting_gate_result = v_gate->>'result',
           accounting_gate_error = v_gate->>'error',
           accounting_gate_invoice_id = nullif(v_gate->>'invoice_id', '')::uuid
     where t.id = v_transition_id
       and t.tenant_id = v_tenant_id;
  end if;

  -- Lo que sigue ahora va en la misma respuesta: el botón cambia sin otro
  -- viaje. Si no se pudo leer, la app lo pide aparte.
  begin
    v_next := public.mechanic_job_next_steps_v1(array[p_job_id]);
  exception when others then
    v_next := null;
  end;

  return v_response
    || jsonb_build_object('transition_id', v_transition_id)
    || case when v_gate is null then '{}'::jsonb
            else jsonb_build_object('invoice', v_gate) end
    || case when v_next is null then '{}'::jsonb
            else jsonb_build_object('next_steps', v_next) end;
end;
$function$
;

-- ---------------------------------------------------------------------------
-- 5. El sí con el trabajo terminado
-- ---------------------------------------------------------------------------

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
    if public.job_accounting_gates_mode(v_tenant) = 'on'
       and exists (
         select 1
           from public.mechanic_jobs job
           join public.job_statuses status
             on status.id = job.status_id
            and status.tenant_id = job.tenant_id
          where job.id = p_job_id
            and job.tenant_id = v_tenant
            and job.invoice_id is null
            and upper(btrim(status.code)) = 'FINALIZADO') then
      v_gate := public.mechanic_job_invoice_at_finish_internal(
        v_tenant, p_job_id,
        coalesce(nullif(btrim(p_operation_key), ''), p_job_id::text)
          || ':si-con-el-trabajo-terminado');
      v_result := v_result || jsonb_build_object('invoice', v_gate);
    end if;
  end if;
  return v_result;
end;
$function$
;

commit;
