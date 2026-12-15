-- Las fases del trabajo (flujo del trabajo, 2026-12-15).
--
-- El trabajo se mostraba siempre con todo junto: cinco etapas en fila, los 16
-- estados en un menú y, desde la víspera, una columna «Siguiente» con un
-- botón por fila. El dueño la rechazó y definió lo que faltaba: hay tres
-- fases (recepción, taller y entrega), cada una con sus pasos, y la pantalla
-- muestra sólo los de la fase en que va el trabajo. Medido en 120 días: 796
-- cambios de estado, 25 hacia una fase anterior.
--
-- Esta función decía dos cosas que no calzan con el taller:
--
-- - Con un presupuesto en el taller, o ya terminado, sin la aprobación
--   anotada, proponía «Empezar» o «Cobrar» al lado de un estado que dice
--   «Revisar: sin el sí». Desde aquí lo que falta de una fase anterior va
--   primero.
-- - «Cobrar y entregar» era un solo paso. En 60 días, 22 trabajos se pagaron
--   antes de entregarse (hasta 25 días antes) y 8 se entregaron antes de
--   pagarse: son dos pasos, en cualquier orden.
--
-- Además la lectura trae los hechos de cada paso (diagnóstico, presupuesto,
-- aprobación, factura, pago, entrega, con su fecha) y a qué estado lleva cada
-- acción, para que la pantalla ofrezca también los pasos de otra fase sin
-- otra lectura.
--
-- Los estados y sus etapas en la base no cambian. La app instalada sigue
-- leyendo lo mismo de siempre: los códigos nuevos ya los conoce y las claves
-- nuevas las ignora.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- Lo que se reemplaza está como se leyó en producción el 2026-12-15.
do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.signature, ', ') into v_changed
  from (values
    ('public.mechanic_job_step_target_code(text)', '1270cd8852ee591849520128e4ff4be4'),
    ('public.mechanic_job_next_step_codes(text,text,text,text,text,text,numeric,boolean,numeric,numeric,boolean,numeric,boolean,boolean)', 'e6c66ab5c6dce847a64dbbf8e64debf5'),
    ('public.mechanic_job_step_plans_internal(uuid,uuid[])', 'eb91902f2d93109eca178fe9b6d3e57d'),
    ('public.mechanic_job_next_steps_v1(uuid[])', 'd5ee8d9060d0354249398369ade19fd8')
  ) as expected(signature, body)
  left join pg_proc p on p.oid = to_regprocedure(expected.signature)
  where md5(p.prosrc) is distinct from expected.body;
  if v_changed is not null then
    raise exception 'Cambió desde que se leyó: %', v_changed;
  end if;
end;
$guard$;

-- ---------------------------------------------------------------------------
-- 1. Pasar al taller, un paso que faltaba
-- ---------------------------------------------------------------------------

create or replace function public.mechanic_job_step_target_code(p_step text)
returns text
language sql
immutable
parallel safe
set search_path = pg_catalog
as $$
  select case p_step
    when 'diagnose' then 'DIAGNOSTICO'
    when 'send_quote' then 'ESPERANDO_APROBACION'
    when 'resend_quote' then 'ESPERANDO_APROBACION'
    when 'approve' then 'COMENZAR'
    when 'approve_phone' then 'COMENZAR'
    -- A la cola del taller, sin empezar.
    when 'to_workshop' then 'COMENZAR'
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
$$;

-- ---------------------------------------------------------------------------
-- 2. Qué sigue
-- ---------------------------------------------------------------------------

-- El primero es el paso que sigue; los otros, lo demás que suele hacerse
-- desde ahí. «Cómo aprobó» se elige en la pantalla: el paso es uno solo.
create or replace function public.mechanic_job_next_step_codes(
  p_status_code text,
  p_stage text,
  p_wait_stage text,
  p_workflow_kind text,
  p_intake_kind text,
  p_quotation_status text,
  p_total numeric,
  p_has_approval boolean,
  p_approved_total numeric,
  p_balance numeric,
  p_quote_sent boolean,
  p_quote_total numeric,
  p_can_message boolean,
  p_covered_warranty boolean
)
returns text[]
language plpgsql
immutable
parallel safe
set search_path = pg_catalog, public
as $$
declare
  v_code text := upper(btrim(coalesce(p_status_code, '')));
  v_stage text := coalesce(p_stage, '');
  -- «Contactar» cuelga del lugar de donde salió: un llamado a un cliente por
  -- una bici terminada no la devuelve a recepción.
  v_at text := case when upper(btrim(coalesce(p_status_code, ''))) = 'CONTACTAR'
    then coalesce(p_wait_stage, p_stage, '') else coalesce(p_stage, '') end;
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
  -- Ya está en el taller, o terminado, y nadie anotó la aprobación.
  v_missing boolean := v_quotation
    and not (coalesce(p_has_approval, false) or v_quote_status = 'approved')
    and v_quote_status = 'pending'
    and v_total >= 1
    and v_at in ('taller', 'para_retirar')
    and v_code <> 'RETIRO_SIN_SERVICIO';
  -- Lo que entró después del sí espera su propio sí. Ya facturado, la
  -- diferencia es de la factura.
  v_over boolean := v_quotation
    and coalesce(p_has_approval, false)
    and p_approved_total is not null
    and v_total - p_approved_total >= 1;
  v_quote_changed boolean := v_sent
    and p_quote_total is not null
    and abs(v_total - p_quote_total) >= 1;
  v_steps text[];
begin
  if p_workflow_kind = 'sale' or v_code = 'CANCELADO' then
    return '{}';
  end if;
  if v_stage = 'cerrado' then
    return case when v_collect then array['collect'] else '{}'::text[] end;
  end if;

  -- Una espera primero se cierra.
  if v_code = 'ESPERANDO_REPUESTOS' then
    v_steps := array['part_arrived', 'continue_without'];
  elsif v_code = 'EN_PAUSA' then
    v_steps := array['resume', 'finish'];
  elsif v_code = 'CONTACTAR' and v_at = 'para_retirar' then
    v_steps := case when v_collect
      then array['contacted', 'collect', 'deliver']
      else array['contacted', 'deliver'] end;
  elsif v_code = 'CONTACTAR' and v_at = 'taller' then
    v_steps := array['contacted', 'finish', 'missing_part'];
  elsif v_stage = 'para_retirar' then
    -- Cobrar y entregar son dos pasos: hay quien paga y la retira otro día.
    v_steps := case
      when v_code = 'RETIRO_SIN_SERVICIO' then array['picked_up', 'back_to_workshop']
      when v_collect then array['collect', 'deliver', 'back_to_workshop']
      else array['deliver', 'back_to_workshop']
    end;
  elsif v_stage = 'taller' then
    v_steps := case
      when v_over and v_can_message then array['ask_change', 'notify_change', 'approve_change']
      when v_over then array['approve_change', 'finish']
      when v_code = 'COMENZAR' then array['start', 'finish']
      when v_code = 'PROBADO' then array['finish', 'missing_part']
      else array['finish', 'missing_part', 'pause']
    end;
  end if;
  if v_steps is not null then
    -- Lo que falta de una fase anterior va primero; lo demás sigue ahí.
    return case when v_missing then array['approve'] || v_steps else v_steps end;
  end if;

  -- Recepción.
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
      return array['approve', 'decline'];
    elsif v_quote_changed then
      return array['resend_quote', 'approve', 'decline'];
    elsif v_sent then
      return array['approve', 'resend_quote', 'decline'];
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
    return array['approve', 'decline'];
  elsif v_quote_changed and v_can_message then
    return array['resend_quote', 'approve', 'decline'];
  elsif v_sent then
    return case when v_can_message
      then array['approve', 'resend_quote', 'decline']
      else array['approve', 'decline'] end;
  elsif v_code = 'CONTACTAR' then
    return case when v_can_message
      then array['approve', 'send_quote', 'contacted']
      else array['approve', 'contacted', 'decline'] end;
  elsif v_stage = 'con_cliente' and not v_can_message then
    return array['approve', 'decline'];
  elsif v_stage = 'con_cliente'
        or v_code in ('DIAGNOSTICO', 'DESGLOSAR') then
    return case when v_can_message
      then array['send_quote', 'approve', 'finish']
      else array['approve', 'finish'] end;
  end if;
  -- Llegó con el precio acordado en el mesón.
  return case when v_can_message
    then array['approve', 'send_quote', 'finish']
    else array['approve', 'finish'] end;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Los hechos de cada paso
-- ---------------------------------------------------------------------------

-- Lo que pasó en cada paso de las tres fases, con su fecha: la pantalla lo
-- muestra al abrir la fase. Un hecho que no ocurrió no viene.
create or replace function public.mechanic_job_phase_facts_internal(
  p_tenant_id uuid,
  p_job_ids uuid[]
)
returns table (job_id uuid, facts jsonb)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select
    job.id,
    jsonb_strip_nulls(jsonb_build_object(
      'workflow_kind', job.workflow_kind,
      'intake_kind', job.intake_kind,
      'quotation_status', job.quotation_status,
      'covered_warranty', case
        when job.workflow_kind = 'warranty'
         and coalesce(job.warranty_outcome, '') = 'covered' then true end,
      'received_at', coalesce(job.arrival_date, job.created_at),
      'diagnosed_at', moves.diagnosed_at,
      'queued_at', moves.queued_at,
      'started_at', moves.started_at,
      'finished_at', moves.finished_at,
      'delivered_at', moves.delivered_at,
      'quote_version', version.number,
      'approval', case when approval.id is not null then jsonb_build_object(
        'id', approval.id,
        'channel', approval.channel,
        'at', approval.approved_at) end,
      'invoice', case when invoice.id is not null then jsonb_strip_nulls(jsonb_build_object(
        'number', invoice.invoice_number,
        'status', lower(invoice.status),
        'total', invoice.total,
        'paid', invoice.paid_amount,
        'paid_at', payment.at)) end))
  from public.mechanic_jobs job
  left join lateral (
    select
      min(t.occurred_at) filter (where upper(btrim(t.to_status)) = 'DIAGNOSTICO') as diagnosed_at,
      max(t.occurred_at) filter (where upper(btrim(t.to_status)) = 'COMENZAR') as queued_at,
      max(t.occurred_at) filter (where upper(btrim(t.to_status)) = 'EN_CURSO') as started_at,
      max(t.occurred_at) filter (where upper(btrim(t.to_status)) = 'FINALIZADO') as finished_at,
      max(t.occurred_at) filter (where upper(btrim(t.to_status)) = 'ENTREGADO') as delivered_at
    from public.mechanic_job_status_transitions t
    where t.tenant_id = job.tenant_id
      and t.job_id = job.id
  ) moves on true
  left join lateral (
    select a.id, a.channel, a.approved_at
    from public.mechanic_job_approvals a
    where a.tenant_id = job.tenant_id
      and a.job_id = job.id
      and a.undone_at is null
    order by a.approved_at desc, a.created_at desc
    limit 1
  ) approval on true
  left join lateral (
    select max(v.version) as number
    from public.mechanic_job_quote_versions v
    where v.tenant_id = job.tenant_id
      and v.job_id = job.id
      and v.last_sent_at is not null
  ) version on true
  left join public.sales_invoices invoice
    on invoice.id = job.invoice_id
   and invoice.tenant_id = job.tenant_id
   and lower(coalesce(invoice.status, '')) not in ('cancelled', 'cancelado')
  left join lateral (
    select max(coalesce(p.date::timestamptz, p.created_at)) as at
    from public.sales_payments p
    where p.tenant_id = job.tenant_id
      and p.invoice_id = invoice.id
      and p.deleted_at is null
  ) payment on true
  where job.tenant_id = p_tenant_id
    and job.id = any (p_job_ids)
    and job.deleted_at is null;
$$;

-- El plan de un trabajo: sus pasos, con el estado en que lo dejan, los hechos
-- de cada fase y lo que la pantalla necesita para decirlo. Un paso cuyo
-- estado no existe en el catálogo del taller no se ofrece, salvo el sí: sin
-- COMENZAR, sólo se anota.
create or replace function public.mechanic_job_step_plans_internal(
  p_tenant_id uuid,
  p_job_ids uuid[]
)
returns table (job_id uuid, plan jsonb)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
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
              -- Una cotización sin nada en el taller, o un trabajo que ya
              -- entró: el sí sólo se anota.
              when listed.code in ('approve', 'approve_phone')
                and (coalesce(facts.intake_kind, '') not in ('bike', 'component')
                     or facts.stage in ('taller', 'para_retirar')) then null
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
      'facts', phase.facts,
      'wait', case when public.mechanic_job_step_is_wait_code(facts.status_code)
        then jsonb_strip_nulls(jsonb_build_object(
          'since', origin.since,
          'from_code', origin.status_code,
          'from_stage', origin.stage)) end))
  from public.mechanic_job_step_facts_internal(p_tenant_id, p_job_ids) facts
  left join public.mechanic_job_phase_facts_internal(p_tenant_id, p_job_ids) phase
    on phase.job_id = facts.job_id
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
$$;

-- Lo que lee la app. Trae además a qué estado del taller lleva cada paso: la
-- pantalla ofrece los de cualquier fase, no sólo los que siguen.
create or replace function public.mechanic_job_next_steps_v1(
  p_job_ids uuid[] default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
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
    'targets', coalesce((
      select jsonb_object_agg(step.code, jsonb_build_object(
        'status_id', target.id, 'code', target.code, 'name', target.name))
      from unnest(array['diagnose', 'to_workshop', 'start', 'missing_part',
                        'pause', 'finish', 'back_to_workshop', 'deliver',
                        'decline', 'release', 'picked_up']) as step(code)
      cross join lateral (
        select status.id, upper(btrim(status.code)) as code, status.name
        from public.job_statuses status
        where status.tenant_id = v_tenant
          and status.is_active
          and upper(btrim(status.code)) = public.mechanic_job_step_target_code(step.code)
        order by status.sort_order
        limit 1
      ) target), '{}'::jsonb),
    'jobs', coalesce((
      select jsonb_agg(plans.plan)
      from public.mechanic_job_step_plans_internal(
        v_tenant, coalesce(v_ids, '{}'::uuid[])) plans), '[]'::jsonb));
end;
$$;

-- La pieza nueva no se llama desde afuera. Las demás conservan sus permisos.
revoke all on function public.mechanic_job_phase_facts_internal(uuid, uuid[])
  from public, anon, authenticated, service_role;

commit;
