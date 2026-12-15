-- Vuelta atrás de 20261215070000_job_invoice_at_finish.
--
-- Deja la puerta en sombra, quita la función de la factura al terminar y
-- restaura los tres cuerpos exactos de antes. Las columnas del registro se
-- quedan con lo anotado. Las facturas que la puerta creó o confirmó siguen
-- como están: son documentos del trabajo y se corrigen como cualquier otra
-- (anulación con su reverso), no borrándolas.
begin;

insert into public.company_settings (tenant_id, key, value, updated_at)
select tenant.id, 'job_accounting_gates_mode', 'shadow', clock_timestamp()
  from public.tenants tenant
  where exists (
    select 1 from public.company_settings setting
     where setting.tenant_id = tenant.id
       and setting.key = 'job_accounting_gates_mode')
on conflict (tenant_id, key) do update
   set value = excluded.value, updated_at = excluded.updated_at;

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
    when v_invoice_status in ('sent', 'enviado', 'confirmed', 'overdue') then 'confirmada'
    when v_invoice_status = 'paid' then 'pagada'
    when v_invoice_status = 'draft' then 'borrador'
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

  -- Lo que sigue ahora va en la misma respuesta: el botón cambia sin otro
  -- viaje. Si no se pudo leer, la app lo pide aparte.
  begin
    v_next := public.mechanic_job_next_steps_v1(array[p_job_id]);
  exception when others then
    v_next := null;
  end;

  return v_response
    || jsonb_build_object('transition_id', v_transition_id)
    || case when v_next is null then '{}'::jsonb
            else jsonb_build_object('next_steps', v_next) end;
end;
$function$
;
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
  end if;
  return v_result;
end;
$function$
;

drop function if exists public.mechanic_job_invoice_at_finish_internal(uuid, uuid, text);

commit;
