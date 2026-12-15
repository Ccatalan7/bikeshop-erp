-- Vuelta atrás de 20261215100000_job_phases.
--
-- Restaura los cuatro cuerpos exactos de antes (leídos de producción el
-- 2026-12-15) y quita la función de los hechos de cada fase. Sin esos hechos,
-- la app con las fases dibuja la línea desde el estado y sin acciones; el
-- menú de estado sigue igual. No toca datos.
begin;

CREATE OR REPLACE FUNCTION public.mechanic_job_step_target_code(p_step text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE PARALLEL SAFE
 SET search_path TO 'pg_catalog'
AS $function$
  select case p_step
    when 'diagnose' then 'DIAGNOSTICO'
    when 'send_quote' then 'ESPERANDO_APROBACION'
    when 'resend_quote' then 'ESPERANDO_APROBACION'
    when 'approve' then 'COMENZAR'
    when 'approve_phone' then 'COMENZAR'
    when 'decline' then 'RETIRO_SIN_SERVICIO'
    when 'release' then 'RETIRO_SIN_SERVICIO'
    -- Se fue sin servicio: se cierra sin comprobante de entrega ni garantía.
    when 'picked_up' then 'CANCELADO'
    when 'start' then 'EN_CURSO'
    when 'missing_part' then 'ESPERANDO_REPUESTOS'
    when 'pause' then 'EN_PAUSA'
    when 'finish' then 'FINALIZADO'
    when 'back_to_workshop' then 'EN_CURSO'
    when 'deliver' then 'ENTREGADO'
    when 'collect_deliver' then 'ENTREGADO'
  end;
$function$;

CREATE OR REPLACE FUNCTION public.mechanic_job_next_step_codes(p_status_code text, p_stage text, p_wait_stage text, p_workflow_kind text, p_intake_kind text, p_quotation_status text, p_total numeric, p_has_approval boolean, p_approved_total numeric, p_balance numeric, p_quote_sent boolean, p_quote_total numeric, p_can_message boolean, p_covered_warranty boolean)
 RETURNS text[]
 LANGUAGE plpgsql
 IMMUTABLE PARALLEL SAFE
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_code text := upper(btrim(coalesce(p_status_code, '')));
  v_stage text := coalesce(p_stage, '');
  v_total numeric := coalesce(p_total, 0);
  v_can_message boolean := coalesce(p_can_message, false);
  v_sent boolean := coalesce(p_quote_sent, false);
  v_in_shop boolean := coalesce(p_intake_kind, '') in ('bike', 'component');
  v_quotation boolean := p_workflow_kind = 'quotation';
  v_quote_status text := coalesce(p_quotation_status, 'pending');
  -- Quién paga al entregar: nada que cobrar en una garantía cubierta.
  v_collect boolean := coalesce(p_balance, 0) >= 1
    and not coalesce(p_covered_warranty, false);
  -- El sí: el hecho, o un trabajo que ya se facturó.
  v_yes boolean := not v_quotation
    or coalesce(p_has_approval, false)
    or v_quote_status = 'approved';
  -- Lo que entró después del sí espera su propio sí. Ya facturado, la
  -- diferencia es de la factura.
  v_over boolean := v_quotation
    and coalesce(p_has_approval, false)
    and p_approved_total is not null
    and v_total - p_approved_total >= 1;
  v_quote_changed boolean := v_sent
    and p_quote_total is not null
    and abs(v_total - p_quote_total) >= 1;
begin
  if p_workflow_kind = 'sale' or v_code = 'CANCELADO' then
    return '{}';
  end if;
  if v_stage = 'cerrado' then
    return case when v_collect then array['collect'] else '{}'::text[] end;
  end if;

  -- Una espera primero se cierra.
  if v_code = 'ESPERANDO_REPUESTOS' then
    return array['part_arrived', 'continue_without'];
  elsif v_code = 'EN_PAUSA' then
    return array['resume', 'finish'];
  elsif v_code = 'CONTACTAR' and p_wait_stage = 'para_retirar' then
    return array['contacted', case when v_collect then 'collect_deliver' else 'deliver' end];
  elsif v_code = 'CONTACTAR' and p_wait_stage = 'taller' then
    return array['contacted', 'finish', 'missing_part'];
  end if;

  if v_stage = 'para_retirar' then
    if v_code = 'RETIRO_SIN_SERVICIO' then
      return array['picked_up', 'back_to_workshop'];
    end if;
    return array[
      case when v_collect then 'collect_deliver' else 'deliver' end,
      'back_to_workshop'];
  end if;

  if v_stage = 'taller' then
    if v_over then
      return case when v_can_message
        then array['ask_change', 'notify_change', 'approve_change']
        else array['approve_change', 'finish'] end;
    end if;
    return case v_code
      when 'COMENZAR' then array['start', 'finish']
      when 'PROBADO' then array['finish', 'missing_part']
      else array['finish', 'missing_part', 'pause']
    end;
  end if;

  -- Recepción y con el cliente.
  if v_quotation and v_quote_status = 'rejected' then
    return case when v_in_shop then array['release'] else '{}'::text[] end;
  end if;

  -- Una cotización sin nada en el taller: se arma, se manda y se contesta.
  if v_quotation and not v_in_shop then
    if v_total < 1 then
      return array['prepare_quote'];
    elsif v_yes then
      return '{}';
    elsif v_quote_status = 'expired' or not v_can_message then
      return array['approve', 'approve_phone', 'decline'];
    elsif v_quote_changed then
      return array['resend_quote', 'approve'];
    elsif v_sent then
      return array['approve', 'approve_phone', 'decline'];
    end if;
    return array['send_quote', 'approve', 'decline'];
  end if;

  if v_yes and (v_total >= 1 or coalesce(p_has_approval, false)
                or p_workflow_kind = 'warranty') then
    return case
      when v_code = 'CONTACTAR' then array['start', 'contacted', 'finish']
      when v_code = 'GARANTA' or (v_code = 'PENDIENTE' and v_total < 1)
        then array['diagnose', 'start']
      else array['start', 'finish']
    end;
  end if;

  if v_total < 1 then
    return case
      when v_code = 'CONTACTAR' then array['contacted', 'start']
      when v_code in ('DIAGNOSTICO', 'PRESUPUESTO', 'ESPERANDO_APROBACION', 'DESGLOSAR')
        then array['prepare_quote', 'start']
      else array['diagnose', 'start', 'finish']
    end;
  end if;

  -- Con monto y sin el sí.
  if v_quote_status = 'expired' then
    return array['approve', 'approve_phone', 'decline'];
  elsif v_quote_changed and v_can_message then
    return array['resend_quote', 'approve'];
  elsif v_sent then
    return array['approve', 'approve_phone', 'decline'];
  elsif v_code = 'CONTACTAR' then
    return case when v_can_message
      then array['approve_phone', 'send_quote', 'contacted']
      else array['approve_phone', 'contacted', 'decline'] end;
  elsif v_stage = 'con_cliente' and not v_can_message then
    return array['approve', 'approve_phone', 'decline'];
  elsif v_stage = 'con_cliente'
        or v_code in ('DIAGNOSTICO', 'DESGLOSAR') then
    return case when v_can_message
      then array['send_quote', 'approve', 'finish']
      else array['approve', 'approve_phone', 'finish'] end;
  end if;
  -- Llegó con el precio acordado en el mesón.
  return case when v_can_message
    then array['approve', 'send_quote', 'finish']
    else array['approve', 'approve_phone', 'finish'] end;
end;
$function$;

CREATE OR REPLACE FUNCTION public.mechanic_job_step_plans_internal(p_tenant_id uuid, p_job_ids uuid[])
 RETURNS TABLE(job_id uuid, plan jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select
    facts.job_id,
    jsonb_strip_nulls(jsonb_build_object(
      'job_id', facts.job_id,
      'status_id', facts.status_id,
      'status_code', facts.status_code,
      'stage', facts.stage,
      'steps', coalesce((
        select jsonb_agg(
          jsonb_strip_nulls(jsonb_build_object(
            'code', step.code,
            'target_status_id', target.id,
            'target_code', target.code,
            'target_name', target.name))
          order by step.place)
        from (
          select listed.code, listed.place,
            case
              when listed.code in ('resume', 'part_arrived', 'continue_without', 'contacted')
                then origin.status_code
              -- Una cotización sin nada en el taller: el sí sólo se anota y
              -- el no la cierra.
              when listed.code in ('approve', 'approve_phone')
                and coalesce(facts.intake_kind, '') not in ('bike', 'component') then null
              when listed.code = 'decline'
                and coalesce(facts.intake_kind, '') not in ('bike', 'component')
                then 'CANCELADO'
              else public.mechanic_job_step_target_code(listed.code)
            end as target_code
          from unnest(codes.steps) with ordinality as listed(code, place)
        ) step
        left join lateral (
          select status.id, upper(btrim(status.code)) as code, status.name
          from public.job_statuses status
          where status.tenant_id = p_tenant_id
            and status.is_active
            and upper(btrim(status.code)) = step.target_code
          order by status.sort_order
          limit 1
        ) target on true
        where step.target_code is null or target.id is not null
           or step.code in ('approve', 'approve_phone')), '[]'::jsonb),
      'needs_approval', facts.workflow_kind = 'quotation'
        and facts.approval_id is null
        and coalesce(facts.quotation_status, 'pending') = 'pending'
        and facts.total >= 1,
      'total', facts.total,
      'approved_total', facts.approved_total,
      'balance', facts.balance,
      'invoice_id', facts.invoice_id,
      'can_message', facts.can_message,
      'quote_sent_at', facts.quote_sent_at,
      'quote_total', facts.quote_total,
      'wait', case when public.mechanic_job_step_is_wait_code(facts.status_code)
        then jsonb_strip_nulls(jsonb_build_object(
          'since', origin.since, 'from_code', origin.status_code)) end))
  from public.mechanic_job_step_facts_internal(p_tenant_id, p_job_ids) facts
  left join lateral (
    select wait.status_id, wait.status_code, wait.stage, wait.since
    from public.mechanic_job_wait_origin_internal(
      p_tenant_id, facts.job_id, facts.status_code) wait
    where public.mechanic_job_step_is_wait_code(facts.status_code)
  ) origin on true
  cross join lateral (
    select public.mechanic_job_next_step_codes(
      facts.status_code, facts.stage, origin.stage, facts.workflow_kind,
      facts.intake_kind, facts.quotation_status, facts.total,
      facts.approval_id is not null, facts.approved_total, facts.balance,
      facts.quote_sent_at is not null, facts.quote_total, facts.can_message,
      facts.covered_warranty) as steps
  ) codes;
$function$;

CREATE OR REPLACE FUNCTION public.mechanic_job_next_steps_v1(p_job_ids uuid[] DEFAULT NULL::uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_mode text;
  v_ids uuid[] := p_job_ids;
begin
  if auth.uid() is null or v_tenant is null
     or not public.is_active_tenant_member(v_tenant) then
    raise exception 'Active workshop staff required' using errcode = '42501';
  end if;
  v_mode := public.job_next_step_mode(v_tenant);
  if v_mode <> 'on' then
    return jsonb_build_object('mode', v_mode, 'jobs', '[]'::jsonb);
  end if;
  if v_ids is null then
    select array_agg(job.id) into v_ids
    from public.mechanic_jobs job
    left join public.job_statuses status
      on status.id = job.status_id
     and status.tenant_id = job.tenant_id
    left join public.sales_invoices invoice
      on invoice.id = job.invoice_id
     and invoice.tenant_id = job.tenant_id
    where job.tenant_id = v_tenant
      and job.deleted_at is null
      and (
        coalesce(status.stage, '') <> 'cerrado'
        or (
          upper(btrim(coalesce(status.code, job.status))) = 'ENTREGADO'
          and lower(coalesce(invoice.status, '')) not in ('cancelled', 'cancelado')
          and coalesce(invoice.total, 0) - coalesce(invoice.paid_amount, 0) >= 1
        )
      );
  end if;
  return jsonb_build_object(
    'mode', v_mode,
    'jobs', coalesce((
      select jsonb_agg(plans.plan)
      from public.mechanic_job_step_plans_internal(
        v_tenant, coalesce(v_ids, '{}'::uuid[])) plans), '[]'::jsonb));
end;
$function$;

drop function if exists public.mechanic_job_phase_facts_internal(uuid, uuid[]);

commit;
