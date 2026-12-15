-- El siguiente paso de un trabajo (flujo del trabajo, bloque 1, 2026-12-14).
--
-- La tabla de trabajos tenía un menú con 16 estados: el coworker elegía un
-- estado y hacía aparte lo que ese estado significa. Medido en 90 días: 78
-- recorridos distintos en 189 trabajos. Y desde que existe el botón «Enviar
-- presupuesto» (2026-12-03), 8 de los 10 presupuestos que salieron con él
-- dejaron el trabajo en «Diagnóstico»; los 10 que el cliente aprobó con el
-- botón de WhatsApp esperaron a que una persona moviera el trabajo, desde un
-- minuto hasta casi dos días.
--
-- Desde aquí una sola función dice qué sigue en cada trabajo, y la leen igual
-- la tabla, el formulario, el chat y el teléfono. El coworker hace una
-- acción; el estado queda como consecuencia:
--
-- - «Enviar presupuesto» que sale deja el trabajo en Esperando Aprobación.
-- - El sí del cliente, por cualquier canal, deja en COMENZAR un trabajo que
--   todavía no entraba al taller. Si ese sí se deshace, el trabajo vuelve.
-- - Una espera (REPUESTOS, En Pausa, Contactar) no es un paso: al terminar,
--   el trabajo vuelve al estado del que salió, leído del registro.
-- - Empezar o terminar sin aprobación anotada lleva el cómo en el mismo
--   toque, y «Deshacer» se lleva también esa aprobación.
--
-- Los 16 estados se quedan con su nombre y el menú sigue donde está. Nada se
-- frena: un paso que no se puede hacer dice por qué y el estado se cambia
-- igual con el menú. Cada cambio anota qué proponía el botón antes de que
-- pasara, para saber cuándo el botón y la persona no coinciden.
--
-- Interruptor `company_settings.job_next_step_mode`, sin publicar la app:
-- `shadow` (sin fila: sólo anota), `on` (el botón se ve y sus consecuencias
-- corren) y `off`.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '120s';

-- Lo que se reemplaza está como se leyó en producción el 2026-12-14.
do $guard$
declare
  v_changed text;
begin
  select string_agg(expected.signature, ', ') into v_changed
  from (values
    ('public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid)', 'f6157e07eb942164b7d02529be2937dd'),
    ('public.register_mechanic_job_approval_internal(uuid,text,text,numeric,jsonb,text,uuid,timestamptz,text,boolean)', '46259c6c286cc2e6eeb5cd883aae3e18'),
    ('public.undo_mechanic_job_approval_internal(uuid,text,uuid)', '4d5218e2ee4017a32ebff58e2e14a3aa'),
    ('public.send_job_quote_v1(uuid,uuid)', '4aa3a610ddc17afb8d194dc78ab916c6')
  ) as expected(signature, body)
  left join pg_proc p on p.oid = to_regprocedure(expected.signature)
  where md5(p.prosrc) is distinct from expected.body;
  if v_changed is not null then
    raise exception 'Cambió desde que se leyó: %', v_changed;
  end if;
end;
$guard$;

-- ---------------------------------------------------------------------------
-- 1. El interruptor
-- ---------------------------------------------------------------------------

create or replace function public.job_next_step_mode(p_tenant_id uuid)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select case
    when setting.value in ('off', 'shadow', 'on') then setting.value
    else 'shadow'
  end
  from (select 1) as one
  left join public.company_settings setting
    on setting.tenant_id = p_tenant_id
   and setting.key = 'job_next_step_mode'
  limit 1
$$;

create or replace function public.job_next_step_set_mode_v1(p_mode text)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tenant_id uuid := public.user_tenant_id();
begin
  if v_tenant_id is null or not public.can_edit_tenant_settings(v_tenant_id) then
    raise exception 'job_next_step_not_allowed' using errcode = '42501';
  end if;
  if p_mode is null or p_mode not in ('off', 'shadow', 'on') then
    raise exception 'job_next_step_invalid_mode' using errcode = '22023';
  end if;
  insert into public.company_settings (tenant_id, key, value, updated_at)
  values (v_tenant_id, 'job_next_step_mode', p_mode, clock_timestamp())
  on conflict (tenant_id, key) do update
     set value = excluded.value,
         updated_at = excluded.updated_at;
  return p_mode;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Qué sigue
-- ---------------------------------------------------------------------------

-- Los pasos que dejan el trabajo en un estado fijo. Los que no están aquí
-- vuelven de una espera (al estado del que salió el trabajo) o abren algo:
-- armar el presupuesto, cobrar, pedir la aprobación de un cambio.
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

-- Una espera cuelga del trabajo: al terminar, vuelve a donde estaba.
create or replace function public.mechanic_job_step_is_wait_code(p_code text)
returns boolean
language sql
immutable
parallel safe
set search_path = pg_catalog
as $$
  select upper(btrim(coalesce(p_code, '')))
    in ('ESPERANDO_REPUESTOS', 'EN_PAUSA', 'CONTACTAR');
$$;

-- El primero es el botón; los otros (hasta dos), las salidas a la vista. El
-- orden salió de lo que hicieron las personas desde cada estado en 90 días.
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
$$;

-- Lo que hay que saber de cada trabajo para decidir, en una lectura.
create or replace function public.mechanic_job_step_facts_internal(
  p_tenant_id uuid,
  p_job_ids uuid[]
)
returns table (
  job_id uuid,
  status_id uuid,
  status_code text,
  stage text,
  workflow_kind text,
  intake_kind text,
  quotation_status text,
  total numeric,
  approval_id uuid,
  approved_total numeric,
  invoice_id uuid,
  balance numeric,
  quote_sent_at timestamptz,
  quote_total numeric,
  can_message boolean,
  covered_warranty boolean
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select
    job.id,
    job.status_id,
    coalesce(upper(btrim(status.code)), upper(btrim(job.status))),
    status.stage,
    job.workflow_kind,
    job.intake_kind,
    job.quotation_status,
    coalesce(job.total_cost, 0),
    approval.id,
    approval.approved_total,
    invoice.id,
    case
      when invoice.id is not null
        then greatest(coalesce(invoice.total, 0) - coalesce(invoice.paid_amount, 0), 0)
      when coalesce(job.is_paid, false) then 0
      when job.workflow_kind = 'quotation'
        and coalesce(job.quotation_status, 'pending') in ('rejected', 'expired') then 0
      else coalesce(job.total_cost, 0)
    end,
    quote.sent_at,
    quote.total,
    coalesce(
      public.normalize_whatsapp_phone(customer.phone) ~ '^569[0-9]{8}$'
      and customer.is_active is true
      and coalesce(preference.whatsapp_enabled, true)
      and exists (
        select 1 from public.whatsapp_channels channel
        where channel.tenant_id = job.tenant_id and channel.is_active), false),
    job.workflow_kind = 'warranty'
      and coalesce(job.warranty_outcome, '') = 'covered'
  from public.mechanic_jobs job
  left join public.job_statuses status
    on status.id = job.status_id
   and status.tenant_id = job.tenant_id
  left join public.customers customer
    on customer.id = job.customer_id
   and customer.tenant_id = job.tenant_id
  left join public.customer_workshop_notice_preferences preference
    on preference.tenant_id = job.tenant_id
   and preference.customer_id = job.customer_id
  left join public.sales_invoices invoice
    on invoice.id = job.invoice_id
   and invoice.tenant_id = job.tenant_id
   and lower(coalesce(invoice.status, '')) not in ('cancelled', 'cancelado')
  left join lateral (
    select a.id, a.approved_total
    from public.mechanic_job_approvals a
    where a.tenant_id = job.tenant_id
      and a.job_id = job.id
      and a.undone_at is null
    order by a.approved_at desc, a.created_at desc
    limit 1
  ) approval on true
  left join lateral (
    -- El último presupuesto que salió, por WhatsApp o correo. El total es el
    -- que vio el cliente: el de su última tarjeta de WhatsApp.
    select max(sent.at) as sent_at,
           (array_agg(sent.amount order by sent.at desc)
              filter (where sent.amount is not null))[1] as total
    from (
      select notice.sent_at as at,
             case when message.metadata ->> 'amount' ~ '^[0-9]+([.][0-9]+)?$'
               then (message.metadata ->> 'amount')::numeric end as amount
      from public.workshop_customer_notices notice
      left join public.messages message
        on message.id = notice.message_id
       and message.tenant_id = notice.tenant_id
      where notice.tenant_id = job.tenant_id
        and notice.job_id = job.id
        and notice.kind = 'quote_ready'
        and notice.state = 'sent'
        -- Uno que WhatsApp devolvió no le llegó a nadie.
        and coalesce(message.external_status, '') <> 'failed'
    ) sent
  ) quote on true
  where job.tenant_id = p_tenant_id
    and job.id = any (p_job_ids)
    and job.deleted_at is null;
$$;

-- De qué estado salió un trabajo que espera: la última vez que entró a una
-- espera desde fuera de ellas. Un repuesto o una pausa devuelven al taller,
-- aunque el trabajo ya figurara terminado; un llamado al cliente devuelve a
-- donde estaba. Sin registro, el comienzo de su fila.
create or replace function public.mechanic_job_wait_origin_internal(
  p_tenant_id uuid,
  p_job_id uuid,
  p_status_code text
)
returns table (status_id uuid, status_code text, stage text, since timestamptz)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with entered as (
    select transition.from_status_id, transition.occurred_at
    from public.mechanic_job_status_transitions transition
    where transition.tenant_id = p_tenant_id
      and transition.job_id = p_job_id
      and public.mechanic_job_step_is_wait_code(transition.to_status)
      and transition.from_status is not null
      and not public.mechanic_job_step_is_wait_code(transition.from_status)
    order by transition.occurred_at desc, transition.created_at desc
    limit 1
  )
  select origin.id, upper(btrim(origin.code)), origin.stage, origin.occurred_at
  from (
    select status.id, status.code, status.stage, entered.occurred_at, 0 as place
    from entered
    join public.job_statuses status
      on status.id = entered.from_status_id
     and status.tenant_id = p_tenant_id
     and status.is_active
     and coalesce(status.stage, '') <> 'cerrado'
     and (coalesce(status.stage, '') <> 'para_retirar'
          or upper(btrim(p_status_code)) = 'CONTACTAR')
    union all
    select status.id, status.code, null, (select occurred_at from entered), 1
    from public.job_statuses status
    where status.tenant_id = p_tenant_id
      and status.is_active
      and upper(btrim(status.code)) =
        case when upper(btrim(p_status_code)) = 'CONTACTAR'
          then 'PENDIENTE' else 'COMENZAR' end
  ) origin
  order by origin.place
  limit 1;
$$;

-- El plan de un trabajo: sus pasos, con el estado en que lo dejan, y lo que
-- la pantalla necesita para decirlo. Un paso cuyo estado no existe en el
-- catálogo del taller no se ofrece, salvo el sí: sin COMENZAR, sólo se anota.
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
$$;

-- Lo que lee la app: los trabajos pedidos o, sin pedir ninguno, los abiertos
-- del taller y los entregados que todavía deben. Con el interruptor apagado
-- o en sombra no trae trabajos y la pantalla no muestra el botón.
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
    'jobs', coalesce((
      select jsonb_agg(plans.plan)
      from public.mechanic_job_step_plans_internal(
        v_tenant, coalesce(v_ids, '{}'::uuid[])) plans), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Lo que queda anotado de cada cambio de estado
-- ---------------------------------------------------------------------------

alter table public.mechanic_job_status_transitions
  add column if not exists next_step_mode text,
  add column if not exists next_steps text[],
  add column if not exists next_step_targets text[],
  add column if not exists step text,
  add column if not exists step_source text,
  add column if not exists step_approval_id uuid;

comment on column public.mechanic_job_status_transitions.next_steps is
  'Lo que proponía el botón antes de este cambio: el primero es el botón, los otros las salidas a la vista.';
comment on column public.mechanic_job_status_transitions.next_step_targets is
  'En qué estado habría dejado el trabajo cada uno, en el mismo orden («-»: en ninguno).';
comment on column public.mechanic_job_status_transitions.step is
  'El paso que hizo este cambio. Vacío: se eligió el estado en el menú.';
comment on column public.mechanic_job_status_transitions.step_source is
  'boton: una persona tocó el paso. accion: el estado quedó como consecuencia (el presupuesto salió, el cliente aprobó).';
comment on column public.mechanic_job_status_transitions.step_approval_id is
  'La aprobación que nació con este cambio: «Deshacer» se la lleva.';

-- Guarda, para el cambio de estado que viene en esta transacción, el plan
-- del trabajo tal como está ahora.
create or replace function public.mechanic_job_remember_plan_internal(
  p_tenant_id uuid,
  p_job_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_key text := 'vinabike.next_step_' || replace(p_job_id::text, '-', '');
  v_mode text := public.job_next_step_mode(p_tenant_id);
  v_steps jsonb;
begin
  if v_mode = 'off' or nullif(current_setting(v_key, true), '') is not null then
    return;
  end if;
  select plans.plan -> 'steps' into v_steps
  from public.mechanic_job_step_plans_internal(p_tenant_id, array[p_job_id]) plans;
  perform set_config(v_key, jsonb_build_object(
    'mode', v_mode,
    'steps', coalesce((
      select jsonb_agg(item -> 'code' order by place)
      from jsonb_array_elements(v_steps) with ordinality as listed(item, place)), '[]'::jsonb),
    'targets', coalesce((
      select jsonb_agg(coalesce(item ->> 'target_code', '-') order by place)
      from jsonb_array_elements(v_steps) with ordinality as listed(item, place)), '[]'::jsonb)
  )::text, true);
end;
$$;

create or replace function public.mechanic_jobs_capture_next_step()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  begin
    if new.status_id is distinct from old.status_id
       or new.status is distinct from old.status then
      perform public.mechanic_job_remember_plan_internal(new.tenant_id, new.id);
    end if;
  exception when others then
    -- Un cambio de estado nunca se frena por esto.
    null;
  end;
  return new;
end;
$$;

-- Corre antes de que la fila cambie: los planes se leen de la tabla, que
-- todavía tiene el estado de antes.
drop trigger if exists trg_mechanic_jobs_capture_next_step on public.mechanic_jobs;
create trigger trg_mechanic_jobs_capture_next_step
  before update of status_id, status on public.mechanic_jobs
  for each row
  execute function public.mechanic_jobs_capture_next_step();

create or replace function public.mechanic_job_status_transitions_next_step()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_key text;
  v_captured text;
begin
  begin
    -- Sólo un cambio que pasa ahora: una fila restaurada trae lo suyo.
    if new.next_steps is null
       and coalesce(new.occurred_at, clock_timestamp())
           >= clock_timestamp() - interval '5 minutes' then
      v_key := 'vinabike.next_step_' || replace(new.job_id::text, '-', '');
      v_captured := nullif(current_setting(v_key, true), '');
      if v_captured is not null then
        new.next_step_mode := v_captured::jsonb ->> 'mode';
        new.next_steps := array(
          select jsonb_array_elements_text(v_captured::jsonb -> 'steps'));
        new.next_step_targets := array(
          select jsonb_array_elements_text(v_captured::jsonb -> 'targets'));
        perform set_config(v_key, '', true);
      end if;
      if new.step is null then
        new.step := nullif(current_setting('vinabike.job_step', true), '');
        if new.step is not null then
          new.step_source := nullif(current_setting('vinabike.job_step_source', true), '');
          new.step_approval_id :=
            nullif(current_setting('vinabike.job_step_approval', true), '')::uuid;
        end if;
      end if;
    end if;
  exception when others then
    null;
  end;
  return new;
end;
$$;

drop trigger if exists trg_mechanic_job_status_transitions_next_step
  on public.mechanic_job_status_transitions;
create trigger trg_mechanic_job_status_transitions_next_step
  before insert on public.mechanic_job_status_transitions
  for each row
  when (not public.workshop_restore_effect_suppressed(
    'public.mechanic_job_status_transitions'::regclass,
    'trg_mechanic_job_status_transitions_next_step'::name))
  execute function public.mechanic_job_status_transitions_next_step();

-- Cuándo el botón y la persona no coinciden: la lectura de la semana.
create or replace view public.mechanic_job_step_agreement
with (security_invoker = true)
as
select
  transition.id,
  transition.tenant_id,
  transition.job_id,
  transition.occurred_at,
  transition.actor_user_id,
  transition.from_status,
  transition.to_status,
  transition.move_kind,
  transition.next_step_mode,
  transition.step,
  transition.step_source,
  transition.next_steps,
  transition.next_step_targets,
  case
    when transition.undoes_transition_id is not null then 'deshecho'
    when transition.step_source = 'accion' then 'consecuencia'
    when transition.step is not null then 'boton'
    when cardinality(transition.next_steps) = 0 then 'sin_propuesta'
    when upper(btrim(transition.to_status)) = transition.next_step_targets[1]
      then 'menu_igual_al_boton'
    when upper(btrim(transition.to_status)) = any (transition.next_step_targets)
      then 'menu_igual_a_una_salida'
    when transition.to_stage is not null
         and transition.to_stage = (
           select status.stage
           from public.job_statuses status
           where status.tenant_id = transition.tenant_id
             and upper(btrim(status.code)) = transition.next_step_targets[1]
           order by status.is_active desc
           limit 1)
      then 'menu_misma_etapa'
    else 'menu_distinto'
  end as agreement
from public.mechanic_job_status_transitions transition
where transition.next_steps is not null
  and transition.from_status is not null;

comment on view public.mechanic_job_step_agreement is
  'Cada cambio de estado contra lo que proponía el botón (20261215003000).';

-- ---------------------------------------------------------------------------
-- 4. El estado como consecuencia de la acción
-- ---------------------------------------------------------------------------

-- Deja el trabajo donde corresponde después de una acción. No frena nada: si
-- el estado no se puede cambiar, la acción queda hecha igual.
create or replace function public.mechanic_job_follow_step_internal(
  p_tenant_id uuid,
  p_job_id uuid,
  p_step text,
  p_operation_key text,
  p_approval_id uuid default null
)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_code text := public.mechanic_job_step_target_code(p_step);
  v_stage text;
  v_current uuid;
  v_intake text;
  v_target uuid;
  v_customer_tenant text;
begin
  if v_code is null
     or public.job_next_step_mode(p_tenant_id) <> 'on'
     -- El paso que está corriendo ya sabe a qué estado va.
     or nullif(current_setting('vinabike.job_step', true), '') is not null then
    return false;
  end if;

  select status.stage, job.status_id, job.intake_kind
    into v_stage, v_current, v_intake
  from public.mechanic_jobs job
  left join public.job_statuses status
    on status.id = job.status_id
   and status.tenant_id = job.tenant_id
  where job.id = p_job_id
    and job.tenant_id = p_tenant_id
    and job.deleted_at is null
    and job.workflow_kind <> 'sale';
  -- Sólo un trabajo que todavía no entra al taller; y una cotización sin
  -- nada en el taller no tiene qué empezar.
  if not found
     or coalesce(v_stage, '') not in ('recepcion', 'con_cliente')
     or (v_code = 'COMENZAR' and coalesce(v_intake, '') not in ('bike', 'component')) then
    return false;
  end if;

  select status.id into v_target
  from public.job_statuses status
  where status.tenant_id = p_tenant_id
    and status.is_active
    and upper(btrim(status.code)) = v_code
  order by status.sort_order
  limit 1;
  if v_target is null or v_target is not distinct from v_current then
    return false;
  end if;

  v_customer_tenant := current_setting(
    'app.messaging_customer_workshop_transition_tenant', true);
  begin
    -- El sí también lo da el cliente, que no es del taller.
    perform set_config(
      'app.messaging_customer_workshop_transition_tenant', p_tenant_id::text, true);
    perform set_config('vinabike.job_step', p_step, true);
    perform set_config('vinabike.job_step_source', 'accion', true);
    perform set_config('vinabike.job_step_approval', coalesce(p_approval_id::text, ''), true);
    perform public.transition_mechanic_job_status(p_job_id, v_target, p_operation_key);
  exception when others then
    raise warning 'mechanic_job_step_not_followed job=% step=% error=%',
      p_job_id, p_step, sqlerrm;
    v_target := null;
  end;
  perform set_config('vinabike.job_step', '', true);
  perform set_config('vinabike.job_step_source', '', true);
  perform set_config('vinabike.job_step_approval', '', true);
  perform set_config(
    'app.messaging_customer_workshop_transition_tenant',
    coalesce(v_customer_tenant, ''), true);
  return v_target is not null;
end;
$$;

-- El sí que se deshace se lleva el estado que dejó, si nadie movió el
-- trabajo después.
create or replace function public.mechanic_job_unfollow_step_internal(
  p_tenant_id uuid,
  p_job_id uuid,
  p_approval_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_last public.mechanic_job_status_transitions%rowtype;
  v_done boolean := true;
begin
  if p_approval_id is null
     or public.job_next_step_mode(p_tenant_id) <> 'on'
     -- «Deshacer» ya está devolviendo el trabajo.
     or nullif(current_setting('vinabike.job_status_undo_of', true), '') is not null then
    return false;
  end if;
  select transition.* into v_last
  from public.mechanic_job_status_transitions transition
  where transition.tenant_id = p_tenant_id
    and transition.job_id = p_job_id
  order by transition.occurred_at desc, transition.created_at desc
  limit 1;
  if v_last.id is null
     or v_last.step_source is distinct from 'accion'
     or v_last.step_approval_id is distinct from p_approval_id
     or v_last.from_status_id is null then
    return false;
  end if;
  begin
    perform set_config('vinabike.job_status_undo_of', v_last.id::text, true);
    perform public.transition_mechanic_job_status(
      p_job_id, v_last.from_status_id, 'paso:deshacer:' || p_approval_id::text);
  exception when others then
    raise warning 'mechanic_job_step_not_undone job=% error=%', p_job_id, sqlerrm;
    v_done := false;
  end;
  perform set_config('vinabike.job_status_undo_of', '', true);
  return v_done;
end;
$$;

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

  -- El sí deja en la cola del taller un trabajo que todavía no entraba.
  if v_scope = 'quote' then
    perform public.mechanic_job_follow_step_internal(
      v_job.tenant_id, v_job.id, 'approve', 'paso:approve:' || v_row.id::text, v_row.id);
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
  perform public.mechanic_job_unfollow_step_internal(
    v_row.tenant_id, v_row.job_id, v_row.id);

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

-- ---------------------------------------------------------------------------
-- 5. El cambio de estado, con el paso que lo pidió
-- ---------------------------------------------------------------------------

-- Se reemplaza entera (más parámetros, todos opcionales): la app instalada la
-- sigue llamando con los de antes. Corre como dueña para anotar el plan; el
-- taller sale de la sesión y el comando canónico vuelve a comprobarlo.
drop function public.transition_mechanic_job_status_v2(uuid, uuid, text, text, text, uuid);

create function public.transition_mechanic_job_status_v2(
  p_job_id uuid,
  p_status_id uuid,
  p_operation_key text,
  p_reason_code text default null,
  p_reason_note text default null,
  p_undoes_transition_id uuid default null,
  p_step text default null,
  p_approval_channel text default null,
  p_seen_status_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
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
$$;

-- ---------------------------------------------------------------------------
-- 6. Quién puede qué
-- ---------------------------------------------------------------------------

do $grants$
declare
  v_function text;
begin
  foreach v_function in array array[
    'public.job_next_step_mode(uuid)',
    'public.job_next_step_set_mode_v1(text)',
    'public.mechanic_job_step_target_code(text)',
    'public.mechanic_job_step_is_wait_code(text)',
    'public.mechanic_job_next_step_codes(text, text, text, text, text, text, numeric, boolean, numeric, numeric, boolean, numeric, boolean, boolean)',
    'public.mechanic_job_step_facts_internal(uuid, uuid[])',
    'public.mechanic_job_wait_origin_internal(uuid, uuid, text)',
    'public.mechanic_job_step_plans_internal(uuid, uuid[])',
    'public.mechanic_job_next_steps_v1(uuid[])',
    'public.mechanic_job_remember_plan_internal(uuid, uuid)',
    'public.mechanic_jobs_capture_next_step()',
    'public.mechanic_job_status_transitions_next_step()',
    'public.mechanic_job_follow_step_internal(uuid, uuid, text, text, uuid)',
    'public.mechanic_job_unfollow_step_internal(uuid, uuid, uuid)',
    'public.transition_mechanic_job_status_v2(uuid, uuid, text, text, text, uuid, text, text, uuid)'
  ]
  loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', v_function);
  end loop;
end;
$grants$;
grant execute on function public.job_next_step_set_mode_v1(text) to authenticated;
grant execute on function public.mechanic_job_next_steps_v1(uuid[]) to authenticated;
grant execute on function public.transition_mechanic_job_status_v2(
  uuid, uuid, text, text, text, uuid, text, text, uuid) to authenticated, service_role;
revoke all on public.mechanic_job_step_agreement from public, anon, authenticated;
grant select on public.mechanic_job_step_agreement to authenticated, service_role;

commit;
