-- Una sola lectura de Sigue para la ficha, la tabla, Hoy y el comando v3.
-- La ausencia del ajuste equivale a off. No se enciende ningún taller.
-- Prueba: supabase/tests/job_move.sql
-- Verificación: supabase/manual_checks/verification/verify_20261221070000_job_move.sql

-- Una migración y una transacción para que el plan, sus decisiones y la
-- orden nunca queden en versiones distintas. El ajuste se lee por sesión.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.job_move_enabled_internal_v1(p_tenant_id uuid)
returns boolean
language sql stable security invoker
set search_path = pg_catalog, public, pg_temp
as $$
  select exists (
    select 1 from public.company_settings s
     where s.tenant_id = p_tenant_id and s.key = 'job_move_mode' and s.value = 'on'
  )
$$;

-- 1. Lectura por lote y compatibilidad con la bandeja anterior.

-- Una sola forma de guardar las líneas al presentar, avisar o aprobar. No
-- incluye costos, fechas de edición ni posición. La misma lectura sirve en
-- lote y para el único trabajo bloqueado por un movimiento.
create or replace function public.job_move_snapshots_internal_v1(
  p_tenant_id uuid, p_job_ids uuid[]
)
returns table(job_id uuid, snapshot jsonb)
language plpgsql stable security invoker
set search_path = pg_catalog, public, pg_temp
as $$
begin
  return query
    select i.job_id, jsonb_agg(jsonb_build_object(
      'id', i.id, 'product_id', i.product_id, 'service_product_id', i.service_product_id,
      'product_name', i.product_name, 'description', i.description,
      'item_type', i.item_type,
      'quantity', i.quantity, 'unit_price', i.unit_price, 'total_price', i.total_price
    ) || case
      -- Sin bici recibida todavía no hay atribución que aprobar. Al recibir
      -- desde la ficha, la conversión asigna la primera bici sin pasar por v3.
      -- Con bici, null sí significa que la línea es general.
      when i.job_bike_id is not null or j.intake_kind = 'bike'
        then jsonb_build_object('job_bike_id', i.job_bike_id)
      else '{}'::jsonb end order by i.id)
    from public.mechanic_job_items i
    join public.mechanic_jobs j on j.id = i.job_id and j.tenant_id = i.tenant_id
    where i.tenant_id = p_tenant_id and i.job_id = any(p_job_ids)
    group by i.job_id;
end
$$;

create or replace function public.job_move_snapshot_internal_v1(p_tenant_id uuid, p_job_id uuid)
returns jsonb
language sql stable security invoker
set search_path = pg_catalog, public, pg_temp
as $$
  select coalesce((
    select s.snapshot from public.job_move_snapshots_internal_v1(p_tenant_id, array[p_job_id]) s
  ), '[]'::jsonb)
$$;

-- Una aprobación se conserva al bajar un precio, reducir cantidades o quitar
-- líneas. Una presentación o un aviso, en cambio, se refieren a la lista exacta.
-- Las fotos históricas de las aprobaciones no guardaban el vínculo de la bici.
create or replace function public.job_move_changed_internal_v1(
  p_now jsonb, p_then jsonb, p_approved boolean
)
returns boolean
language plpgsql immutable security invoker
set search_path = pg_catalog, pg_temp
as $$
declare
  indexed jsonb;
  item jsonb;
  old_item jsonb;
  k text;
  delta numeric;
begin
  if jsonb_typeof(p_then) is distinct from 'array' then return false; end if;
  if not p_approved and jsonb_array_length(p_now) <> jsonb_array_length(p_then) then
    return true;
  end if;
  select jsonb_object_agg(l ->> 'id', l) into indexed
    from jsonb_array_elements(p_then) l where l ->> 'id' is not null;
  for item in select value from jsonb_array_elements(p_now) loop
    old_item := indexed -> (item ->> 'id');
    if old_item is null then return true; end if;
    -- La factura lleva el servicio en product_id. Al volver al trabajo
    -- queda en service_product_id y la nota se copia a description. Ninguno
    -- de esos cambios de representación modifica lo que aprobó el cliente.
    if old_item ?| array['service_product_id','product_id']
       and coalesce(nullif(old_item->>'service_product_id',''), nullif(old_item->>'product_id',''))
           is distinct from coalesce(nullif(item->>'service_product_id',''), nullif(item->>'product_id','')) then
      return true;
    end if;
    if old_item ? 'line_total' then
      old_item := old_item || jsonb_build_object('total_price', old_item -> 'line_total');
    end if;
    -- Si se guardó la bici, una línea general (null) también es una elección.
    foreach k in array array['product_name','job_bike_id','item_type'] loop
      if old_item ? k and old_item ->> k is distinct from item ->> k then
        return true;
      end if;
    end loop;
    foreach k in array array['quantity','unit_price','total_price'] loop
      if not (old_item ? k) then continue; end if;
      delta := coalesce((item ->> k)::numeric, 0) - coalesce((old_item ->> k)::numeric, 0);
      if delta > 0 or (not p_approved and delta < 0) then return true; end if;
    end loop;
  end loop;
  return false;
end
$$;

-- La marca de cada línea en la ficha también lee la foto anterior a la
-- conversión. Sigue como invocador con RLS, por eso lee el ajuste del
-- taller del propio trabajo sin abrir a la app las funciones privadas.
do $lines$
begin
  if (select md5(p.prosrc) from pg_proc p
      where p.oid = 'public.mechanic_job_line_approvals_v1(uuid)'::regprocedure)
      not in ('2fd098ff73fc2a4068249fe9bebda0e1','177ccac21ce2f347753f3ac2a80e9fb3') then
    raise exception 'Cambió la lectura de la aprobación por línea. Revisar la identidad del servicio.';
  end if;
end
$lines$;

CREATE OR REPLACE FUNCTION public.mechanic_job_line_approvals_v1(p_job_id uuid)
 RETURNS TABLE(item_id uuid, state text, product_name text, quantity numeric, unit_price numeric, total_price numeric, approved_quantity numeric, approved_unit_price numeric, approved_total_price numeric, approved_product_id uuid, approval_id uuid, basis text, declined_id uuid, declined_at timestamp with time zone, note text)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  with job as (
    select j.id, j.tenant_id
    from public.mechanic_jobs j
    where j.id = p_job_id
      and j.tenant_id = public.user_tenant_id()
      and j.deleted_at is null
  ),
  approval as (
    select a.id, a.approved_at, a.snapshot
    from public.mechanic_job_approvals a
    join job on job.tenant_id = a.tenant_id and job.id = a.job_id
    where a.undone_at is null
    order by a.approved_at desc, a.created_at desc
    limit 1
  ),
  basis as (
    select
      approval.id as approval_id,
      exists (select 1 from public.company_settings s
              join job on job.tenant_id = s.tenant_id
              where s.key = 'job_move_mode' and s.value = 'on') as flow,
      approval.approved_at,
      case
        when jsonb_typeof(approval.snapshot->'items') = 'array' then 'snapshot'
        else 'time'
      end as kind
    from approval
  ),
  approved_items as (
    select (elem->>'id')::uuid as id, elem
    from approval
    cross join lateral jsonb_array_elements(
      case
        when jsonb_typeof(approval.snapshot->'items') = 'array'
          then approval.snapshot->'items'
        else '[]'::jsonb
      end
    ) elem
    where elem->>'id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  ),
  current_items as (
    select i.*
    from public.mechanic_job_items i
    join job on job.tenant_id = i.tenant_id and job.id = i.job_id
  ),
  declined as (
    select d.*
    from public.mechanic_job_declined_items d
    join job on job.tenant_id = d.tenant_id and job.id = d.job_id
    where d.restored_at is null
      and d.origin = 'declined'
  )
  select
    i.id,
    case
      when basis.approval_id is null then 'none'
      when basis.kind = 'time' then
        case when i.created_at <= basis.approved_at then 'approved' else 'pending' end
      when ai.id is null then 'pending'
      when (ai.elem->>'quantity')::numeric is distinct from i.quantity
        or (ai.elem->>'unit_price')::numeric is distinct from i.unit_price
        or case when basis.flow then
             coalesce(nullif(ai.elem->>'service_product_id', '')::uuid,
                      nullif(ai.elem->>'product_id', '')::uuid)
               is distinct from coalesce(i.service_product_id, i.product_id)
           else nullif(ai.elem->>'product_id', '')::uuid is distinct from i.product_id
             or nullif(ai.elem->>'service_product_id', '')::uuid is distinct from i.service_product_id
           end
        then 'changed'
      else 'approved'
    end,
    i.product_name,
    i.quantity,
    i.unit_price,
    i.total_price,
    (ai.elem->>'quantity')::numeric,
    (ai.elem->>'unit_price')::numeric,
    (ai.elem->>'total_price')::numeric,
    coalesce(case when basis.flow then nullif(ai.elem->>'service_product_id', '')::uuid end,
             nullif(ai.elem->>'product_id', '')::uuid, nullif(ai.elem->>'service_product_id', '')::uuid),
    basis.approval_id,
    basis.kind,
    null::uuid,
    null::timestamptz,
    null::text
  from current_items i
  left join basis on true
  left join approved_items ai on ai.id = i.id
  union all
  select
    ai.id,
    'removed',
    ai.elem->>'product_name',
    null::numeric,
    null::numeric,
    null::numeric,
    (ai.elem->>'quantity')::numeric,
    (ai.elem->>'unit_price')::numeric,
    (ai.elem->>'total_price')::numeric,
    coalesce(case when basis.flow then nullif(ai.elem->>'service_product_id', '')::uuid end,
             nullif(ai.elem->>'product_id', '')::uuid, nullif(ai.elem->>'service_product_id', '')::uuid),
    basis.approval_id,
    basis.kind,
    null::uuid,
    null::timestamptz,
    null::text
  from approved_items ai
  cross join basis
  where not exists (select 1 from current_items i where i.id = ai.id)
    and not exists (select 1 from declined d where d.item_id = ai.id)
  union all
  select
    d.item_id,
    'declined',
    d.product_name,
    d.quantity,
    d.unit_price,
    d.total_price,
    null::numeric,
    null::numeric,
    null::numeric,
    null::uuid,
    d.approval_id,
    null::text,
    d.id,
    d.declined_at,
    d.note
  from declined d
$function$;

-- La versión impresa real conserva nombre de catálogo, cantidad y precios.
-- No contiene los id de las líneas. Comparamos el conjunto con multiplicidad
-- y sin orden. En la historia sin líneas sólo hay un total que comparar.
create or replace function public.job_move_paper_changed_internal_v1(p_now jsonb, p_lines jsonb)
returns boolean
language plpgsql immutable security invoker
set search_path = pg_catalog, pg_temp
as $$
begin
  if jsonb_typeof(p_lines) is distinct from 'array' then return false; end if;
  return exists (
    with printed as (
      select btrim(coalesce(l ->> 'catalog_name', l ->> 'name')) as name,
             (l ->> 'quantity')::numeric as quantity, (l ->> 'unit_price')::numeric as price,
             (l ->> 'total')::numeric as total
        from jsonb_array_elements(p_lines) l
    ), actual as (
      select btrim(l ->> 'product_name'), (l ->> 'quantity')::numeric,
             (l ->> 'unit_price')::numeric, (l ->> 'total_price')::numeric
        from jsonb_array_elements(p_now) l
       where nullif(btrim(l ->> 'product_name'), '') is not null
    )
    (select * from printed except all select * from actual)
    union all
    (select * from actual except all select * from printed)
  );
end
$$;

-- Todos los accesos a tablas se hacen por lote. Dentro del bucle sólo se
-- ordenan decisiones con los hechos de esa fila. El comando usa esta misma
-- lectura con el único id que bloqueó.
create or replace function public.job_move_plans_internal_v1(
  p_tenant_id uuid, p_job_ids uuid[]
)
returns table(job_id uuid, plan jsonb)
language plpgsql stable security invoker
set search_path = pg_catalog, public, pg_temp
as $$
declare
  j record;
  catalog jsonb;
  notices boolean;
  code text;
  origin text;
  in_shop boolean;
  offer boolean;
  sale boolean;
  active boolean;
  evaluating boolean;
  free boolean;
  rejected boolean;
  expired boolean;
  paid boolean;
  authorized boolean;
  approved_total numeric;
  extra boolean;
  required boolean;
  pending numeric;
  collect boolean;
  sent_at timestamptz;
  sent_total numeric;
  presented_at timestamptz;
  base_total numeric;
  modified boolean;
  delta numeric;
  told_at timestamptz;
  ask_change boolean;
  missing jsonb;
  actions text[];
  action text;
  target text;
  steps jsonb;
begin
  if coalesce(cardinality(p_job_ids), 0) = 0 then return; end if;

  select jsonb_object_agg(s.code, jsonb_build_object(
    'target_status_id', s.id, 'target_code', s.code, 'target_name', s.name, 'stage', s.stage))
    into catalog
    from (
      select distinct on (upper(btrim(st.code))) upper(btrim(st.code)) as code, st.id, st.name, st.stage
        from public.job_statuses st
       where st.tenant_id = p_tenant_id and st.is_active and st.code is not null
       order by upper(btrim(st.code)), st.sort_order, st.id
    ) s;
  notices := public.workshop_notice_reminders_mode_internal(p_tenant_id) = 'on'
    and exists (select 1 from public.workshop_notice_settings_internal(p_tenant_id) settings
                 where settings.whatsapp_enabled and settings.started_at is not null);

  for j in
    with jobs as materialized (
      select f.*, coalesce(m.job_move_facts, '{}'::jsonb) as memo,
             m.job_number, m.customer_id, m.warranty_outcome, m.status_updated_at,
             m.arrival_date, m.created_at, m.started_at, m.completed_at,
             m.discount_amount, m.quotation_valid_until,
             m.invoice_id is null and not coalesce(m.is_invoiced, false) and not coalesce(m.is_paid, false)
               and m.bike_id is null and m.subject_id is null and m.service_package_id is null as sale_eligible,
             public.job_quote_state_refusal_internal(m, statement_timestamp()) is null as sendable,
             v.total as invoice_total, v.paid_amount, v.items as invoice_items,
             a.snapshot -> 'items' as approved_items,
             ph.facts as phase, coalesce(s.snapshot, '[]'::jsonb) as items
        from public.mechanic_job_step_facts_internal(p_tenant_id, p_job_ids) f
        join public.mechanic_jobs m on m.tenant_id = p_tenant_id and m.id = f.job_id
        left join public.mechanic_job_phase_facts_internal(p_tenant_id, p_job_ids) ph on ph.job_id = m.id
        left join public.job_move_snapshots_internal_v1(p_tenant_id, p_job_ids) s on s.job_id = m.id
        left join public.mechanic_job_approvals a
          on a.tenant_id = p_tenant_id and a.job_id = m.id and a.id = f.approval_id and a.undone_at is null
        left join public.sales_invoices v on v.tenant_id = p_tenant_id and v.id = f.invoice_id
    ), old_approvals as (
      -- Antes del registro por canal, convertir una cotización ya dejaba
      -- constancia de las líneas. Sirve para comparar, nunca para inferir
      -- un canal ni para escribir una aprobación retroactiva.
      select distinct on (e.job_id) e.job_id, e.metadata -> 'quotation_snapshot' as snapshot
        from jobs x join public.mechanic_job_mode_events e
          on e.tenant_id = p_tenant_id and e.job_id = x.job_id
       where x.approval_id is null and x.quotation_status = 'approved'
         and e.event_type = 'quotation_status_changed' and e.to_quotation_status = 'approved'
         and e.metadata ? 'quotation_snapshot'
       order by e.job_id, e.occurred_at desc, e.id desc
    ), bikes as (
      select b.job_id, jsonb_object_agg(b.id::text, coalesce(upper(btrim(s.code)), x.status_code)
             order by b.order_index, b.id) as statuses
        from jobs x join public.mechanic_job_bikes b on b.tenant_id = p_tenant_id and b.job_id = x.job_id
        left join public.job_statuses s on s.tenant_id = p_tenant_id and s.id = b.status_id
       group by b.job_id
    ), deliveries as (
      select e.job_id, min(e.occurred_at) as first_at
        from public.mechanic_job_delivery_events e
       where e.tenant_id = p_tenant_id and e.job_id = any(p_job_ids)
         and e.event_kind in ('delivered', 'redelivered')
       group by e.job_id
    ), sources as (
      select distinct on (w.warranty_job_id) w.warranty_job_id, w.source_job_id, w.eligibility
        from public.mechanic_job_warranty_claim_events w
       where w.tenant_id = p_tenant_id and w.warranty_job_id = any(p_job_ids)
         and w.event_type = 'registration'
       order by w.warranty_job_id, w.occurred_at desc, w.id desc
    ), payments as (
      select p.invoice_id, jsonb_agg(jsonb_build_object('id', p.id, 'amount', p.amount)
             order by p.created_at, p.id) as entries
        from public.sales_payments p
       where p.tenant_id = p_tenant_id and p.deleted_at is null
         and p.invoice_id in (select x.invoice_id from jobs x)
       group by p.invoice_id
    ), versions as (
      select v.id, v.job_id, v.version, v.total, v.document, v.last_sent_at,
             row_number() over (partition by v.job_id order by v.version desc) as pos
        from public.mechanic_job_quote_versions v
       where v.tenant_id = p_tenant_id and v.job_id = any(p_job_ids)
    ), history as (
      select v.job_id, jsonb_agg(jsonb_build_object(
               'id', v.id, 'version', v.version, 'total', v.total, 'date', v.last_sent_at)
               order by v.version desc) as quotes
        from versions v where v.document is not null
       group by v.job_id
    ), changes as (
      -- Un pedido real anterior a v3 tampoco se repite. Debe corresponder
      -- al último sí, al cliente actual y al monto todavía vigente.
      select x.job_id, max(n.sent_at) as at
        from jobs x join public.workshop_customer_notices n
          on n.tenant_id = p_tenant_id and n.job_id = x.job_id and n.customer_id = x.customer_id
        left join public.messages msg on msg.tenant_id = p_tenant_id and msg.id = n.message_id
        left join public.mechanic_job_items i on i.tenant_id = p_tenant_id and i.job_id = x.job_id
       where n.kind in ('change_approval','change_notice') and n.state = 'sent'
         and coalesce(msg.external_status, '') <> 'failed'
         and n.sent_at > (x.phase #>> '{approval,at}')::timestamptz
         and n.details -> 'approved_total' = to_jsonb(x.approved_total)
         and n.details -> 'total' = to_jsonb(x.total)
       group by x.job_id
      having max(n.sent_at) >= coalesce(max(greatest(i.updated_at,i.created_at)), '-infinity'::timestamptz)
    ), waiting as (
      -- Lo mismo que mechanic_job_wait_origin_internal, con un origen por
      -- trabajo aunque haya pasado de una espera a otra.
      select distinct on (t.job_id) t.job_id, t.occurred_at, t.from_status_id
        from public.mechanic_job_status_transitions t
        join jobs x on x.job_id = t.job_id and public.mechanic_job_step_is_wait_code(x.status_code)
       where t.tenant_id = p_tenant_id and public.mechanic_job_step_is_wait_code(t.to_status)
         and t.from_status is not null and not public.mechanic_job_step_is_wait_code(t.from_status)
       order by t.job_id, t.occurred_at desc, t.created_at desc, t.id desc
    ), needs as (
      select n.id, n.mechanic_job_id, n.product_id, n.job_bike_id, n.created_at,
             coalesce(nullif(btrim(p.website_name), ''), p.name, n.original_description) as name,
             count(*) over (partition by n.mechanic_job_id) as count
        from public.supply_needs n
        left join public.products p on p.tenant_id = p_tenant_id and p.id = n.product_id
       where n.tenant_id = p_tenant_id and n.mechanic_job_id = any(p_job_ids)
         and n.origin_kind = 'mechanic_job' and n.usage_state = 'pending'
         and n.supply_state in ('open','committed','in_purchase')
    ), linked as (
      select distinct n.id
        from needs n join public.mechanic_job_items i
          on i.tenant_id = p_tenant_id and i.job_id = n.mechanic_job_id
         and i.product_id = n.product_id and (n.job_bike_id is null or n.job_bike_id = i.job_bike_id)
    ), parts as (
      select n.mechanic_job_id, jsonb_agg(jsonb_build_object(
               'code','part', 'id',n.id, 'name',n.name, 'linked', l.id is not null, 'count',n.count)
               order by n.created_at, n.id) as missing
        from needs n left join linked l on l.id = n.id
       group by n.mechanic_job_id
    )
    select x.*, old_yes.snapshot as old_snapshot, b.statuses, coalesce(doc.delivered_at, d.first_at) as first_delivery,
           w.source_job_id, w.eligibility, pay.entries, v.document, v.total as version_total, v.last_sent_at,
           h.quotes, wt.occurred_at as waiting_since, upper(btrim(st.code)) as previous,
           pr.missing as parts, ch.at as previous_notice
      from jobs x
      left join old_approvals old_yes on old_yes.job_id = x.job_id
      left join bikes b on b.job_id = x.job_id
      left join public.mechanic_job_delivery_documents doc
        on doc.tenant_id = p_tenant_id and doc.job_id = x.job_id
      left join deliveries d on d.job_id = x.job_id
      left join sources w on w.warranty_job_id = x.job_id
      left join payments pay on pay.invoice_id = x.invoice_id
      left join versions v on v.job_id = x.job_id and v.pos = 1
      left join history h on h.job_id = x.job_id
      left join changes ch on ch.job_id = x.job_id
      left join waiting wt on wt.job_id = x.job_id
      left join public.job_statuses st on st.tenant_id = p_tenant_id and st.id = wt.from_status_id
        and st.is_active and st.stage <> 'cerrado' and (st.stage <> 'para_retirar' or x.status_code = 'CONTACTAR')
      left join parts pr on pr.mechanic_job_id = x.job_id
     order by x.job_id
  loop
    code := coalesce(j.status_code, '');
    in_shop := coalesce(j.intake_kind in ('bike','component'), false);
    offer := not in_shop and j.workflow_kind = 'quotation';
    sale := j.workflow_kind = 'sale';
    evaluating := j.workflow_kind = 'warranty'
      and coalesce(j.warranty_outcome, '') not in ('covered','not_covered');
    free := j.covered_warranty or j.memo @> '{"no_charge":true}';
    rejected := j.workflow_kind = 'quotation' and coalesce(j.quotation_status = 'rejected', false);
    expired := j.workflow_kind = 'quotation' and (coalesce(j.quotation_status = 'expired', false)
      or coalesce(j.quotation_valid_until <= statement_timestamp(), false));
    origin := coalesce(j.memo ->> 'wait_from_code', j.previous);
    if origin is null or origin = code or public.mechanic_job_step_is_wait_code(origin)
       or (catalog -> origin) is null or catalog -> origin ->> 'stage' = 'cerrado' then
      origin := case when code = 'CONTACTAR' then 'PENDIENTE' else 'COMENZAR' end;
    end if;

    -- El pago vale para lo facturado. Ni un abono ni la factura de otra
    -- composición autorizan agregar una línea. No se inventa un sí escrito.
    -- La conversión de una oferta sin objeto exige su propia aprobación.
    -- Una factura previa no es autorización para recibir ni facturar de nuevo.
    paid := not offer and coalesce(j.invoice_total > 0 and j.paid_amount >= j.invoice_total
      and j.invoice_total >= j.total, false);
    if paid and jsonb_typeof(j.invoice_items) = 'array' then
      paid := not public.job_move_changed_internal_v1(j.items, j.invoice_items, true);
    end if;
    pending := case
      when code = 'CANCELADO' or free or (sale and j.invoice_id is null) then 0
      else j.balance end;
    collect := pending >= 1;
    -- Un cierre sin deuda tampoco deja notas (monto, piezas o aprobación).
    -- El estado de retiro sólo tiene sentido si hay algo que retirar.
    active := not sale and code <> 'CANCELADO' and (code <> 'ENTREGADO' or collect)
      and (offer or code <> 'RETIRO_SIN_SERVICIO');
    authorized := coalesce(j.quotation_status = 'approved', false)
      or j.approval_id is not null or paid or free
      or (j.workflow_kind = 'service' and not (j.memo @> '{"approval_withdrawn":true}'));
    approved_total := coalesce(j.approved_total, nullif(j.old_snapshot #>> '{job,total_cost}', '')::numeric);
    extra := not evaluating and not free and not paid and (j.approval_id is not null or j.old_snapshot is not null) and (
      coalesce(j.total > approved_total, false)
      or public.job_move_changed_internal_v1(j.items,
        case when j.memo ->> 'approval_id' = j.approval_id::text
                   and jsonb_typeof(j.memo -> 'approval_snapshot') = 'array'
             then j.memo -> 'approval_snapshot'
             else coalesce(j.approved_items, j.old_snapshot -> 'items') end, true));

    sent_at := greatest(j.last_sent_at, j.quote_sent_at);
    sent_total := case when j.quote_sent_at > j.last_sent_at then j.quote_total
                       else coalesce(j.version_total, j.quote_total) end;
    presented_at := (j.memo ->> 'presented_at')::timestamptz;
    if presented_at is not null and (sent_at is null or presented_at >= sent_at) then
      base_total := (j.memo ->> 'presented_total')::numeric;
      modified := coalesce(j.total <> base_total, false)
        or public.job_move_changed_internal_v1(j.items, j.memo -> 'presented_snapshot', false);
    else
      base_total := sent_total;
      modified := sent_at is not null and (coalesce(j.total <> base_total, false)
        or (j.last_sent_at = sent_at and (
          coalesce(round(coalesce(j.discount_amount, 0)) <> (j.document ->> 'discount')::numeric, false)
          or public.job_move_changed_internal_v1(j.items, j.document -> 'items', false)
          or public.job_move_paper_changed_internal_v1(j.items, j.document -> 'lines'))));
    end if;
    delta := j.total - coalesce(case when extra then coalesce(approved_total, j.total) else base_total end, 0);
    told_at := case
      when j.memo ->> 'change_told_at' is null then j.previous_notice
      when not public.job_move_changed_internal_v1(j.items, j.memo -> 'change_snapshot', false)
       and coalesce((j.memo ->> 'change_total')::numeric = j.total, true)
       and (j.memo ->> 'change_told_at')::timestamptz >=
           coalesce((j.phase #>> '{approval,at}')::timestamptz, '-infinity'::timestamptz)
      then (j.memo ->> 'change_told_at')::timestamptz end;
    required := active and not free and j.total >= 1 and (not authorized or extra)
      and (not rejected or code in ('FINALIZADO','ENTREGADO') or j.stage = 'taller');

    -- Mantener el orden de la nota y del recuadro, incluso si el trabajo
    -- saltó de fase. No confundir «sin monto» con «sin cargo».
    missing := '[]'::jsonb;
    if active and evaluating then
      missing := missing || jsonb_build_object('code','warranty');
    end if;
    if required and not evaluating then
      missing := missing || case when extra
        then jsonb_build_object('code','change', 'amount',delta, 'told_at',told_at)
        else jsonb_build_object('code','approval', 'amount',j.total,
                                'sent_at',sent_at, 'presented_at',presented_at) end;
    end if;
    if active and j.parts is not null then missing := missing || j.parts; end if;
    if active and not free and not evaluating and j.total < 1 then
      missing := missing || jsonb_build_object('code','amount');
    end if;
    if collect and (sale or j.invoice_id is not null or code in ('FINALIZADO','ENTREGADO')) then
      missing := missing || jsonb_build_object('code','balance', 'amount',pending);
    end if;

    -- El primer código es Sigue. Si no hay alza, el RPC de pedir el cambio
    -- por WhatsApp no lo acepta. En ese caso sí se puede registrar el sí.
    ask_change := extra and j.approval_id is not null and told_at is null and delta >= 1 and j.can_message;
    actions := case
      when code = 'CANCELADO' then '{}'::text[]
      when sale or code = 'ENTREGADO' then
        case when collect then array['collect'] else '{}'::text[] end
      when not offer and code = 'RETIRO_SIN_SERVICIO' then array['picked_up','back_to_workshop']
      when not offer and code = 'ESPERANDO_REPUESTOS' then
        array['part_arrived','continue_without']
      when not offer and code = 'EN_PAUSA' then array['resume','finish']
      when not offer and code = 'CONTACTAR' then array['contacted']
      when not offer and code = 'FINALIZADO' then
        array['deliver', case when collect then 'collect' end, 'back_to_workshop']
      when not offer and j.stage = 'taller' then
        array[case when ask_change then 'ask_change' end, case when code = 'COMENZAR' then 'start' end,
              'finish','missing_part','pause', case when extra then 'approve_change' when required and not evaluating then 'approve' end]
      when not offer and evaluating then array['evaluate']
      when not offer and free then array['to_workshop']
      when rejected then array[case when offer then 'close_quote' else 'release' end]
      when expired and j.total > 0 and not authorized then
        array[case when j.can_message then 'resend_quote' end, 'approve','decline']
      when authorized and not extra and (j.total > 0 or j.approval_id is not null or j.quotation_status = 'approved')
        then case when offer then array['receive', case when j.sale_eligible and j.statuses is null
                  and j.items <> '[]'::jsonb
                  and not jsonb_path_exists(j.items, '$[*] ? (@.item_type != "product" || @.product_id == null)')
                  then 'to_sale' end]
                  else array['to_workshop','finish'] end
      when j.total < 1 then
        array[case when not offer and code = 'PENDIENTE' and j.phase ->> 'diagnosed_at' is null
                   then 'diagnose' else 'prepare_quote' end,
              case when not offer then 'to_workshop' end]
      when extra and told_at is null then array[case when ask_change then 'ask_change' end, 'approve_change']
      when modified and not extra and j.can_message and j.sendable then array['resend_quote','approve','decline']
      when sent_at is null and presented_at is null and not extra and j.can_message and j.sendable
        then array['send_quote','approve','decline']
      else array[case when not offer then 'to_workshop' end, 'approve','decline']
    end;

    steps := '[]'::jsonb;
    foreach action in array array_remove(actions, null) loop
      target := case
        when action in ('contacted','resume','continue_without','part_arrived') then origin
        when action = 'approve' and (not in_shop or j.stage = 'taller'
                                    or code in ('FINALIZADO','ENTREGADO')) then null
        when action = 'close_quote' or (action = 'decline' and offer) then 'CANCELADO'
        else public.mechanic_job_step_target_code(action) end;
      if target is not null and (catalog -> target) is null and action <> 'approve' then continue; end if;
      steps := steps || (jsonb_build_object('code', action) || coalesce((catalog -> target) - 'stage', '{}'::jsonb));
    end loop;

    job_id := j.job_id;
    plan := jsonb_build_object(
      'job_id', j.job_id, 'status_id', j.status_id, 'status_code', code, 'stage', j.stage,
      'steps', steps, 'missing', missing, 'bike_statuses', coalesce(j.statuses, '{}'::jsonb),
      'skipped', coalesce(j.memo -> 'skipped', '[]'::jsonb), 'presented_at', presented_at,
      'no_charge', free, 'warranty', j.warranty_outcome,
      'warranty_eligibility', j.eligibility, 'notices', notices and j.can_message,
      'change', case when extra or (modified and not authorized)
                     then jsonb_build_object('amount', delta, 'told_at', told_at) end,
      'documents', jsonb_build_object(
        'job_number', j.job_number, 'customer_id', j.customer_id, 'warranty_source_job_id', j.source_job_id,
        'payments', coalesce(j.entries, '[]'::jsonb), 'quotes', coalesce(j.quotes, '[]'::jsonb))
        || case when not sale and coalesce(j.first_delivery, (j.phase ->> 'delivered_at')::timestamptz) is not null
                then jsonb_build_object('first_delivered_at',
                       coalesce(j.first_delivery, (j.phase ->> 'delivered_at')::timestamptz))
                else '{}'::jsonb end,
      'needs_approval', required and not evaluating, 'total', j.total, 'balance', pending,
      'can_message', j.can_message, 'approved_total', approved_total, 'invoice_id', j.invoice_id,
      'facts', j.phase || jsonb_build_object(
        'workflow_kind', j.workflow_kind, 'intake_kind', j.intake_kind, 'quotation_status', j.quotation_status,
        'covered_warranty', j.covered_warranty,
        'received_at', case when in_shop then coalesce(j.arrival_date, j.created_at) end,
        'started_at', coalesce(j.phase -> 'started_at', to_jsonb(j.started_at)),
        'diagnosed_at', j.phase -> 'diagnosed_at', 'queued_at', j.phase -> 'queued_at',
        'delivered_at', j.phase -> 'delivered_at',
        'finished_at', coalesce(to_jsonb(j.completed_at), j.phase -> 'finished_at')))
      || case when sent_at is not null
              then jsonb_build_object('quote_sent_at',sent_at,'quote_total',sent_total)
              else '{}'::jsonb end
      || case when public.mechanic_job_step_is_wait_code(code) then jsonb_build_object(
             'wait', jsonb_build_object('since', coalesce(j.status_updated_at, j.waiting_since),
               'from_code', origin, 'from_stage', coalesce(catalog -> origin ->> 'stage',
                                                          public.job_status_default_stage(origin))))
              else '{}'::jsonb end;
    return next;
  end loop;
end
$$;

-- Copias fijas de las dos lecturas de 20261215100000. La comparación y la
-- ruta apagada usan exactamente el mismo código anterior, incluida su
-- comprobación de sesión y su selección predeterminada. No se renombran
-- funciones instaladas ni se pierden dependencias por OID.
create or replace function public.mechanic_job_step_plans_legacy_internal_v1(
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
create or replace function public.mechanic_job_next_steps_legacy_internal_v1(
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
      from public.mechanic_job_step_plans_legacy_internal_v1(
        v_tenant, coalesce(v_ids, '{}'::uuid[])) plans), '[]'::jsonb));
end;
$$;

-- Si otra entrega modificó una lectura, no instalar una copia desactualizada.
-- En una reaplicación ya existen los dos despachadores.
do $guard$
begin
  if exists (
    select 1
    from (values
      ('public.mechanic_job_step_plans_internal(uuid,uuid[])'::regprocedure,
       'public.mechanic_job_step_plans_legacy_internal_v1(uuid,uuid[])'::regprocedure),
      ('public.mechanic_job_next_steps_v1(uuid[])'::regprocedure,
       'public.mechanic_job_next_steps_legacy_internal_v1(uuid[])'::regprocedure)
    ) f(original, previous)
    join pg_catalog.pg_proc o on o.oid = f.original
    join pg_catalog.pg_proc p on p.oid = f.previous
    where not o.prosecdef or o.provolatile <> 's'
       or (position('public.job_move_enabled_internal_v1(' in o.prosrc) = 0
           and o.prosrc is distinct from replace(p.prosrc,
               'public.mechanic_job_step_plans_legacy_internal_v1(',
               'public.mechanic_job_step_plans_internal('))
  ) then
    raise exception 'Cambió la lectura anterior de Sigue. Revisar antes de instalar.';
  end if;
end
$guard$;

-- Hoy, la tabla del asistente y la lectura que registra la transición usan
-- el mismo plan que la pantalla. La firma de v2 y su bandeja no se tocan.
create or replace function public.mechanic_job_step_plans_internal(
  p_tenant_id uuid, p_job_ids uuid[]
)
returns table(job_id uuid, plan jsonb)
language plpgsql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if public.job_move_enabled_internal_v1(p_tenant_id) then
    return query select x.* from public.job_move_plans_internal_v1(p_tenant_id, p_job_ids) x;
  else
    return query select x.* from public.mechanic_job_step_plans_legacy_internal_v1(p_tenant_id, p_job_ids) x;
  end if;
end
$$;

create or replace function public.mechanic_job_next_steps_v1(p_job_ids uuid[] default null)
returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_mode text;
  v_ids uuid[] := p_job_ids;
begin
  if auth.uid() is null or v_tenant is null or not public.is_active_tenant_member(v_tenant) then
    raise exception 'Active workshop staff required' using errcode = '42501';
  end if;
  if not public.job_move_enabled_internal_v1(v_tenant) then
    return public.mechanic_job_next_steps_legacy_internal_v1(p_job_ids);
  end if;
  v_mode := public.job_next_step_mode(v_tenant);
  if v_mode <> 'on' then
    return jsonb_build_object('mode', v_mode, 'jobs', '[]'::jsonb);
  end if;
  -- Sin ids, la bandeja activa, incluidos los entregados que quedaron
  -- por cobrar antes de emitir factura. Por id también se consulta el archivo.
  if v_ids is null then
    select array_agg(m.id) into v_ids
      from public.mechanic_jobs m
      left join public.job_statuses s on s.tenant_id = v_tenant and s.id = m.status_id
      left join public.sales_invoices i on i.tenant_id = v_tenant and i.id = m.invoice_id
        and lower(coalesce(i.status,'')) not in ('cancelled','cancelado')
     where m.tenant_id = v_tenant and m.deleted_at is null
       and (coalesce(s.stage, '') <> 'cerrado'
         or (upper(btrim(coalesce(s.code,m.status))) = 'ENTREGADO'
           and (i.total - coalesce(i.paid_amount,0) >= 1
             or (i.id is null and m.workflow_kind <> 'sale' and m.is_paid is not true
               and m.total_cost >= 1 and coalesce(m.warranty_outcome,'') <> 'covered'
               and not coalesce(m.job_move_facts @> '{"no_charge":true}', false)))));
  end if;
  return jsonb_build_object(
    'mode', v_mode,
    'targets', coalesce((
      select jsonb_object_agg(step.code, jsonb_build_object(
        'status_id', target.id, 'code', target.code, 'name', target.name))
      from unnest(array['diagnose', 'to_workshop', 'start', 'missing_part',
                        'pause', 'finish', 'back_to_workshop', 'deliver',
                        'decline', 'release', 'picked_up']) as step(code)
      join (
        select distinct on (upper(btrim(s.code))) s.id, upper(btrim(s.code)) as code, s.name
          from public.job_statuses s
         where s.tenant_id = v_tenant and s.is_active
         order by upper(btrim(s.code)), s.sort_order, s.id
      ) target on target.code = public.mechanic_job_step_target_code(step.code)), '{}'::jsonb),
    'jobs', coalesce((
      select jsonb_agg(x.plan order by x.job_id)
        from public.job_move_plans_internal_v1(v_tenant, v_ids) x), '[]'::jsonb));
end
$$;

-- El historial registra la acción del botón. Hoy y la tabla, en cambio,
-- preguntan qué falta. Si el cliente ya vio este presupuesto, pasar al
-- taller, empezar o terminar no sustituyen su respuesta. Una espera de
-- repuesto, la pausa y el reenvío conservan su propia prioridad.
create or replace function public.job_move_pending_step_internal_v1(p_plan jsonb)
returns text language sql immutable parallel safe
set search_path = pg_catalog
as $$
  select case
    when p_plan #>> '{steps,0,code}' in ('to_workshop','start','finish','deliver')
     and p_plan -> 'missing' @> '[{"code":"approval"}]'
     and coalesce(p_plan ->> 'quote_sent_at', p_plan ->> 'presented_at') is not null
     and p_plan ->> 'change' is null then 'approve'
    else p_plan #>> '{steps,0,code}' end
$$;
revoke all on function public.job_move_pending_step_internal_v1(jsonb)
  from public, anon, authenticated, service_role;

-- Conservar la selección, las prioridades y las llaves de postergación de
-- Hoy. Sólo cambia la lectura del paso y la tarjeta que lo cuenta. Si las
-- piezas no tienen cola propia, una espera antigua puede entrar como pausa.
do $today$
declare
  body text := pg_get_functiondef('public.agent_today_work_internal(uuid,uuid,timestamptz)'::regprocedure);
  old_step constant text := $src$plans.plan#>>'{steps,0,code}' as step,$src$;
  pending constant text := $src$public.job_move_pending_step_internal_v1(plans.plan) as step,
           plans.plan ? 'missing' as move_plan,
           plans.plan->>'presented_at' is not null as presented,$src$;
  old_kind constant text := $src$case when picked.place = 7 or (jobs.stage = 'recepcion' and ($src$;
  pending_kind constant text := $src$case when jobs.move_plan and (
           (picked.place = 10 and jobs.step = 'part_arrived')
           or (picked.place = 12 and jobs.presented and jobs.step = 'approve')) then 'job_workshop'
         when picked.place = 7 or (jobs.stage = 'recepcion' and ($src$;
begin
  if strpos(body, pending) > 0 and strpos(body, pending_kind) > 0 then return; end if;
  if cardinality(string_to_array(body, old_step)) <> 2
     or cardinality(string_to_array(body, old_kind)) <> 2 then
    raise exception 'Cambió agent_today_work_internal. Revisar la lectura del trabajo en Hoy.';
  end if;
  execute replace(replace(body, old_step, pending), old_kind, pending_kind);
end
$today$;

-- El cierre completa los plazos sin tarjeta en Hoy (20261220020000).
-- La acción del botón puede ser avanzar aunque aún falte el sí del cliente.
do $agenda$
declare
  body text := pg_get_functiondef(
    'public.day_close_agenda_internal(uuid,date,timestamptz,jsonb,timestamptz)'::regprocedure);
  classify constant text := $src$case plan#>>'{steps,0,code}'$src$;
  display constant text := $src$'step', p.plan#>>'{steps,0,code}'$src$;
  new_class constant text := 'case public.job_move_pending_step_internal_v1(plan)';
  new_step constant text := $src$'step', public.job_move_pending_step_internal_v1(p.plan)$src$;
begin
  if strpos(body, new_class) > 0 and strpos(body, new_step) > 0 then return; end if;
  if cardinality(string_to_array(body, classify)) <> 2
     or cardinality(string_to_array(body, display)) <> 2 then
    raise exception 'Cambió la lectura de plazos del cierre. Revisar day_close_agenda_internal.';
  end if;
  execute replace(replace(body, classify, new_class), display, new_step);
end
$agenda$;

-- La tabla y Hoy cambiaron juntos en 20261219057000. No sustituir una
-- edición posterior de ninguno de los dos.
do $board$
begin
  if exists (
    select from (values
      ('public.workshop_board_v1()'::regprocedure,
       'd3a674fa2e509f3372f1a0b6bb2b7af1','ee4c320c76b73fe24774418135ddfa2c'),
      ('public.workshop_step_label_internal(text)'::regprocedure,
       '03eead4fb7b87576664ba62e930d79ce','7751271d923342fecf1a63ec3bf729ca')
    ) v(fn,previous,current_body)
    join pg_proc p on p.oid = v.fn
    where md5(p.prosrc) not in (v.previous,v.current_body)
  ) then raise exception 'Revisar la tabla y los pasos de Hoy antes de instalar'; end if;
end
$board$;

-- Hoy comparte con el asistente la etiqueta del paso pendiente. Sólo se
-- añaden códigos que no existen en los planes anteriores.
create or replace function public.workshop_step_label_internal(p_step text)
returns text
language sql immutable parallel safe
set search_path = pg_catalog
as $$
  select case p_step
    when 'evaluate' then 'evaluar la garantía'
    when 'receive' then 'recibir el trabajo'
    when 'to_sale' then 'pasar a venta'
    when 'close_quote' then 'cerrar la cotización'
    when 'diagnose' then 'diagnosticar'
    when 'prepare_quote' then 'armar el presupuesto'
    when 'send_quote' then 'enviar el presupuesto'
    when 'resend_quote' then 'reenviar el presupuesto'
    when 'approve' then 'que el cliente apruebe'
    when 'approve_phone' then 'que el cliente apruebe'
    when 'approve_change' then 'que el cliente apruebe el cambio'
    when 'ask_change' then 'preguntarle el cambio al cliente'
    when 'notify_change' then 'avisarle el cambio al cliente'
    when 'start' then 'comenzar'
    when 'finish' then 'terminar'
    when 'collect' then 'cobrar'
    when 'deliver' then 'entregar'
    when 'resume' then 'seguir: está en pausa'
    when 'part_arrived' then 'que llegue el repuesto'
    when 'contacted' then 'contactar al cliente'
    when 'picked_up' then 'que la retiren'
    when 'release' then 'que la retiren'
    when 'to_workshop' then 'pasar al taller'
    when 'decline' then 'registrar el rechazo'
    when 'missing_part' then 'anotar el repuesto que falta'
    when 'continue_without' then 'seguir sin el repuesto'
    when 'pause' then 'poner en pausa'
    when 'back_to_workshop' then 'volver al taller'
  end
$$;
revoke all on function public.workshop_step_label_internal(text) from public, anon, authenticated, service_role;

-- Una presentación en el mesón no es un presupuesto que falte enviar y
-- cambiar de producto puede requerir un sí sin que varíe el total. Mientras
-- el plan no traiga missing, conservar los indicadores anteriores.
create or replace function public.workshop_board_v1()
returns table (
  job_id uuid, job_number text, kind text, customer text, bikes text, request text,
  status text, stage text, technician text, arrived_at timestamptz, promised_for timestamptz,
  next_step text, needs_diagnosis boolean, needs_quote boolean, quote_not_sent boolean,
  quote_changed_since_sent boolean, waiting_approval boolean, waiting_part boolean,
  total numeric, last_sent_total numeric, last_sent_at timestamptz,
  billed numeric, paid numeric, balance numeric)
language plpgsql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
#variable_conflict use_column
declare
  v_tenant uuid := public.user_tenant_id();
begin
  if auth.uid() is null or v_tenant is null or not public.is_active_tenant_member(v_tenant) then
    raise exception 'Active workshop staff required' using errcode = '42501';
  end if;
  return query
  with active as materialized (
    select a.* from public.workshop_active_jobs_internal_v1(v_tenant) a
  ), bikes as (
    select link.job_id, string_agg(nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''), ', '
                              order by link.order_index) as names
      from active a
      join public.mechanic_job_bikes link on link.tenant_id = v_tenant and link.job_id = a.job_id
      join public.bikes bike on bike.id = link.bike_id and bike.tenant_id = v_tenant
     group by link.job_id
  ), plan as materialized (
    select p.job_id, p.plan, public.job_move_pending_step_internal_v1(p.plan) as code,
           coalesce((p.plan ->> 'total')::numeric, 0) as total,
           (p.plan ->> 'quote_total')::numeric as sent_total,
           (p.plan ->> 'quote_sent_at')::timestamptz as sent_at,
           coalesce((p.plan ->> 'needs_approval')::boolean, false) as needs_approval,
           p.plan ? 'missing' as complete,
           coalesce(p.plan ->> 'quote_sent_at', p.plan ->> 'presented_at') is not null as presented,
           p.plan ->> 'change' is not null as modified,
           p.plan #>> '{change,told_at}' is not null as told
      from public.mechanic_job_step_plans_internal(v_tenant, (select array_agg(active.job_id) from active)) p
  )
  select j.id, j.job_number,
         case when j.workflow_kind = 'warranty' then 'garantía'
              when j.workflow_kind = 'sale' then 'venta suelta'
              when j.workflow_kind = 'quotation' and coalesce(j.intake_kind, '') <> 'bike'
                and not (plan.complete and j.intake_kind = 'component') then 'cotización'
              when j.workflow_kind = 'quotation' then 'presupuesto'
              else 'trabajo' end,
         customer.name,
         bikes.names,
         j.client_request, coalesce(status.name, j.status), status.stage, j.assigned_technician_name,
         j.arrival_date, j.deadline,
         coalesce(public.workshop_step_label_internal(plan.code), plan.code),
         coalesce(plan.code = 'diagnose', false),
         case when plan.complete then plan.plan -> 'missing' @> '[{"code":"amount"}]'
              else plan.total < 1 and coalesce(status.stage, 'recepcion') in ('recepcion', 'con_cliente', 'taller')
                and j.workflow_kind <> 'warranty' end,
         case when plan.complete then plan.needs_approval and not plan.presented and not plan.modified
              else plan.needs_approval and plan.sent_at is null end,
         case when plan.complete then plan.needs_approval and plan.modified and not plan.told
              else plan.needs_approval and plan.sent_at is not null and abs(coalesce(plan.sent_total, 0) - plan.total) >= 1 end,
         case when plan.complete then plan.needs_approval and
                   ((plan.presented and not plan.modified) or plan.told)
              else plan.needs_approval and plan.sent_at is not null and abs(coalesce(plan.sent_total, 0) - plan.total) < 1 end,
         upper(coalesce(status.code, '')) = 'ESPERANDO_REPUESTOS'
           or (plan.complete and plan.plan -> 'missing' @> '[{"code":"part"}]'),
         plan.total, plan.sent_total, plan.sent_at,
         active.billed_total, active.billed_paid, greatest(active.billed_total - active.billed_paid, 0)
    from active
    join public.mechanic_jobs j on j.id = active.job_id and j.tenant_id = v_tenant
    left join bikes on bikes.job_id = active.job_id
    left join plan on plan.job_id = active.job_id
    left join public.job_statuses status on status.id = j.status_id and status.tenant_id = v_tenant
    left join public.customers customer on customer.id = j.customer_id and customer.tenant_id = v_tenant
   order by j.arrival_date desc;
end;
$$;

-- Un PATCH de la ficha no puede inventar una presentación, una aprobación,
-- la decisión de no cobrar o la respuesta de un cliente.
create or replace function public.job_move_guard_internal_v1()
returns trigger
language plpgsql security invoker
set search_path = pg_catalog, pg_temp
as $$
begin
  if current_user in ('anon','authenticated') and
     (case when tg_op = 'INSERT' then new.job_move_facts is not null
           else new.job_move_facts is distinct from old.job_move_facts end) then
    raise exception 'job_move_facts_read_only' using errcode = '42501';
  end if;
  return new;
end
$$;

revoke all on function
  public.job_move_enabled_internal_v1(uuid),
  public.job_move_snapshots_internal_v1(uuid,uuid[]),
  public.job_move_snapshot_internal_v1(uuid,uuid),
  public.job_move_changed_internal_v1(jsonb,jsonb,boolean),
  public.job_move_paper_changed_internal_v1(jsonb,jsonb),
  public.job_move_plans_internal_v1(uuid,uuid[]),
  public.job_move_guard_internal_v1(),
  public.mechanic_job_step_plans_legacy_internal_v1(uuid,uuid[]),
  public.mechanic_job_next_steps_legacy_internal_v1(uuid[]),
  public.mechanic_job_step_plans_internal(uuid,uuid[])
  from public, anon, authenticated, service_role;
revoke all on function public.mechanic_job_next_steps_v1(uuid[]) from public, anon, service_role;
grant execute on function public.mechanic_job_next_steps_v1(uuid[]) to authenticated;

-- Sin DEFAULT ni actualización de la historia.
alter table public.mechanic_jobs add column if not exists job_move_facts jsonb;
comment on column public.mechanic_jobs.job_move_facts is
  'Decisiones de Sigue y las líneas a que se refieren. Los documentos, abonos y aprobaciones conservan su registro original.';
drop trigger if exists trg_job_move_guard on public.mechanic_jobs;
create trigger trg_job_move_guard
  before insert or update of job_move_facts on public.mechanic_jobs
  for each row execute function public.job_move_guard_internal_v1();

-- R-31. El validador no crea efectos externos. El registro comprueba la
-- definición completa de la función y se detiene si cambia otra revisión.
do $restore$
begin
  if (select md5(p.prosrc) from pg_proc p
      where p.oid = 'public.workshop_restore_trigger_review_internal()'::regprocedure)
      not in ('be3005b8b366a0f5fb0c4c57f10bdec1','bafc641cfd9e9cc8b17d09cf12c5ea14') then
    raise exception 'Revisar las guardias de recuperación de Trabajos';
  end if;
end
$restore$;

create or replace function public.workshop_restore_trigger_review_internal()
returns table(table_name text, trigger_name name, review text, function_md5 text)
language sql
immutable
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select * from public.workshop_restore_trigger_review_without_private_copies_internal()
  union all select 'workshop_legacy_asset_copies', 'workshop_legacy_asset_copy_guard'::name,
    'keep', 'c9cf3791c21e9f75f9acc399a647a178'
  -- A backup from before B0.1 has no stage: this trigger gives it one
  -- (R-31, 2026-12-07).
  union all select 'job_statuses', 'trg_job_statuses_default_stage'::name,
    'keep', 'b79704811ba261e463cdaddee69efde4'
  -- La restauración como dueño conserva las decisiones y líneas originales.
  union all select 'mechanic_jobs', 'trg_job_move_guard'::name,
    'keep', '378c7bfe586edc07a8e4d7bd4d468a4a'
$function$;

-- 2. Decisiones y su inversa después de bloquear factura y trabajo.
-- Las ejecuta sólo el dueño de la transacción.

-- Un pendiente explícito puede coexistir con «Terminado». El reconciliador de
-- 20261218030000 lo daría primero por instalado (4.1) y, si evitáramos sólo eso,
-- por retirado al no salir ya en la lista de trabajos activos (4.2).
alter table public.supply_needs add column if not exists job_move_left_open boolean;
comment on column public.supply_needs.job_move_left_open is
  'La persona dejó expresamente este repuesto pendiente al terminar o entregar.';

-- Se conservan las dos ramas y sus contadores, incluida la cancelación real.
-- El ajuste vale también en el cron, que no tiene usuario. Sin el interruptor
-- las dos consultas recorren exactamente los mismos repuestos de siempre.
do $settle$
declare
  body text := pg_get_functiondef('public.job_parts_settle_internal(uuid)'::regprocedure);
  ended text := $src$       and (job.deleted_at is not null or status.stage in ('para_retirar', 'cerrado'))
  loop
    if v_row.dropped then$src$;
  keep_ended text := $src$       and (job.deleted_at is not null or status.stage in ('para_retirar', 'cerrado'))
       and not (need.job_move_left_open is true and job.deleted_at is null
                and upper(btrim(coalesce(status.code, job.status, ''))) not in ('CANCELADO', 'RETIRO_SIN_SERVICIO')
                and public.job_move_enabled_internal_v1(p_tenant_id))
  loop
    if v_row.dropped then$src$;
  unlisted text := $src$       and need.supply_state in ('open', 'committed', 'in_purchase', 'received') and need.product_id is not null
  loop
    if not v_row.listed then$src$;
  keep_unlisted text := $src$       and need.supply_state in ('open', 'committed', 'in_purchase', 'received') and need.product_id is not null
       and not (need.job_move_left_open is true and line.job_id is null
                and public.job_move_enabled_internal_v1(p_tenant_id)
                and exists (
                  select 1 from public.mechanic_jobs j
                  join public.job_statuses s on s.tenant_id = j.tenant_id and s.id = j.status_id
                  where j.tenant_id = p_tenant_id and j.id = need.mechanic_job_id
                    and j.deleted_at is null and s.stage in ('para_retirar', 'cerrado')))
  loop
    if not v_row.listed then$src$;
begin
  if strpos(body, keep_ended) > 0 and strpos(body, keep_unlisted) > 0 then return; end if;
  if cardinality(string_to_array(body, ended)) <> 2 or cardinality(string_to_array(body, unlisted)) <> 2 then
    raise exception 'Cambió job_parts_settle_internal. Revisar el cierre y los repuestos fuera de la lista.';
  end if;
  execute replace(replace(body, ended, keep_ended), unlisted, keep_unlisted);
end
$settle$;

-- La orden de un repuesto usa el mismo movimiento y el mismo historial que
-- job_part_decide_v1. El RPC completo también reconciliaría TODO el taller y
-- podría mover el trabajo antes de que v3 registrara su propia transición.
create or replace function public.job_move_part_internal_v1(
  p_tenant_id uuid, p_job_id uuid, p_need_id uuid, p_decision text
)
returns jsonb
language plpgsql security invoker
set search_path = pg_catalog, public, pg_temp
as $$
declare
  actor uuid := auth.uid();
  need public.supply_needs%rowtype;
  line_ids uuid[];
  gone_id uuid;
  removed_at timestamptz;
  link_id uuid;
  link_at timestamptz;
  after_version bigint;
begin
  if actor is null or p_tenant_id is null or public.user_tenant_id() is distinct from p_tenant_id
     or public.messaging_is_staff_in_tenant(p_tenant_id) is not true then
    raise exception 'job_parts_forbidden' using errcode = '42501';
  end if;
  select n.* into need from public.supply_needs n
    where n.tenant_id = p_tenant_id and n.mechanic_job_id = p_job_id and n.id = p_need_id
      and n.origin_kind = 'mechanic_job' and n.usage_state = 'pending'
      and n.supply_state in ('open', 'committed', 'in_purchase')
    for update;
  if not found then raise exception 'job_part_missing'; end if;

  case p_decision
    when 'open' then
      update public.supply_needs n
         set job_move_left_open = true, version = n.version + 1,
             updated_at = clock_timestamp(), updated_by = actor
       where n.tenant_id = p_tenant_id and n.id = need.id;
      perform public.job_part_event_internal(
        p_tenant_id, need.id, 'updated', '{"left_open":true}', actor);
    when 'here', 'installed' then
      perform public.job_part_move_internal(
        p_tenant_id, need.id, 'covered', 'covered', jsonb_build_object('decision', p_decision),
        actor, p_decision = 'installed');
    when 'removed' then
      -- Una necesidad agrupa el producto. Con varias líneas posibles no se
      -- adivina cuál sacar. El guardia de la factura decide si se puede editar.
      select array_agg(i.id) into line_ids from (
        select item.id from public.mechanic_job_items item
        where item.tenant_id = p_tenant_id and item.job_id = p_job_id
          and item.product_id = need.product_id
          and (need.job_bike_id is null or item.job_bike_id = need.job_bike_id)
        order by item.id for update
      ) i;
      if cardinality(line_ids) > 1 then raise exception 'job_part_selection_required'; end if;
      if line_ids is not null then
        if exists (
          select 1 from public.mechanic_jobs j
          where j.tenant_id = p_tenant_id and j.id = p_job_id and j.invoice_id is not null
            and public.mechanic_job_invoice_lock_internal(p_tenant_id, j.invoice_id) is not null
        ) then raise exception 'job_part_invoiced'; end if;
        -- El trigger guarda «Para después» y recalcula el trabajo. No es
        -- «No aceptó»: el cliente no ha dicho que rechace esa línea.
        removed_at := clock_timestamp();
        delete from public.mechanic_job_items item
        where item.tenant_id = p_tenant_id and item.job_id = p_job_id and item.id = line_ids[1];
        select d.id into gone_id from public.mechanic_job_declined_items d
          where d.tenant_id = p_tenant_id and d.job_id = p_job_id and d.item_id = line_ids[1]
            and d.origin = 'left' and d.restored_at is null and d.declined_at >= removed_at
          order by d.declined_at desc, d.id desc limit 1;
      end if;
      update public.supply_need_links l set undone_at = clock_timestamp(), undone_by = actor
        where l.tenant_id = p_tenant_id and l.supply_need_id = need.id and l.undone_at is null
        returning l.id, l.undone_at into link_id, link_at;
      perform public.job_part_move_internal(
        p_tenant_id, need.id, 'cancelled', 'cancelled', '{"reason":"Ya no hace falta"}', actor);
    else raise exception 'job_part_decision_invalid' using errcode = '22023';
  end case;
  select n.version into after_version from public.supply_needs n
    where n.tenant_id = p_tenant_id and n.id = need.id;
  return jsonb_strip_nulls(jsonb_build_object(
    'id', need.id, 'decision', p_decision, 'before', need.supply_state,
    'left_open', need.job_move_left_open, 'version', after_version,
    'link_id', link_id, 'link_at', link_at, 'line_id', line_ids[1], 'left_id', gone_id,
    'irreversible', line_ids is not null and gone_id is null));
end
$$;
revoke all on function public.job_move_part_internal_v1(uuid, uuid, uuid, text)
  from public, anon, authenticated, service_role;

-- Esta función no decide a qué estado pasar. Mientras se anotan los hechos,
-- el automatismo de «seguir el paso» deja el movimiento físico a v2.
create or replace function public.job_move_decisions_internal_v1(
  p_tenant_id uuid, p_job_id uuid, p_operation_key text, p_step text, p_answers jsonb
)
returns jsonb
language plpgsql security invoker
set search_path = pg_catalog, public, pg_temp
as $$
declare
  j public.mechanic_jobs%rowtype;
  status_after uuid;
  key_prefix text := 'move:' || md5(p_job_id::text || ':' || p_operation_key);
  old_step text := current_setting('vinabike.job_step', true);
  old_undo text := current_setting('vinabike.job_status_undo_of', true);
  old_caller text := current_setting('app.mechanic_job_approval_by_caller', true);
  approval uuid;
  approval_invoice jsonb;
  received_lines jsonb;
  withdrawal uuid;
  claim jsonb;
  decision jsonb;
  parts jsonb := '[]';
  waiting uuid[];
  kind text := p_answers #>> '{intake,kind}';
  converted jsonb;
  description text;
  sent jsonb;
  renewed boolean := false;
  irreversible boolean := false;
begin
  if auth.uid() is null or p_tenant_id is null or public.user_tenant_id() is distinct from p_tenant_id then
    raise exception 'job_move_forbidden' using errcode = '42501';
  end if;
  perform public.assert_workshop_rpc_tenant(p_tenant_id);
  select m.* into strict j from public.mechanic_jobs m
    where m.tenant_id = p_tenant_id and m.id = p_job_id and m.deleted_at is null for update;
  perform set_config('vinabike.job_step', coalesce(nullif(p_step, ''), 'move'), true);

  if p_answers->'withdraw_approval' = 'true'::jsonb then
    -- El ERP registra un «deshecha» inmutable por cada sí. Ni la aprobación
    -- original ni la de un cambio anterior deben volver a aparecer.
    perform set_config('vinabike.job_status_undo_of', p_job_id::text, true);
    for withdrawal in
      select a.id from public.mechanic_job_approvals a
        where a.tenant_id = p_tenant_id and a.job_id = p_job_id and a.undone_at is null
        order by a.approved_at desc, a.id for update
    loop
      perform public.undo_mechanic_job_approval_v1(withdrawal, 'Quitar aprobación');
      irreversible := true;
    end loop;
    perform set_config('vinabike.job_status_undo_of', coalesce(old_undo, ''), true);
    if j.workflow_kind = 'quotation' and j.quotation_status = 'approved' then
      -- Incluye la aprobación antigua sin fila. El comando no repite eventos
      -- si la última retirada ya dejó pendiente la cotización.
      perform public.transition_mechanic_job_quotation(
        p_job_id, 'pending', 'Quitar aprobación', md5(key_prefix || ':withdraw')::uuid);
      irreversible := true;
    end if;
  end if;

  -- Primero las decisiones que pueden cambiar el documento o su monto. La
  -- aprobación se registra sobre las líneas que efectivamente van a quedar.
  if p_answers->>'warranty' in ('covered','not_covered') then
    if j.workflow_kind is distinct from 'warranty' then raise exception 'job_warranty_invalid'; end if;
    claim := public.decide_mechanic_job_warranty_claim(
      p_job_id, p_answers->>'warranty', nullif(btrim(p_answers->>'warranty_reason'), ''),
      key_prefix || ':warranty');
    if (claim->>'replay')::boolean then raise exception 'job_status_operation_mismatch'; end if;
  end if;

  if p_step = 'part_arrived' then
    select array_agg(n.id) into waiting from public.supply_needs n
      where n.tenant_id = p_tenant_id and n.mechanic_job_id = p_job_id
        and n.origin_kind = 'mechanic_job' and n.usage_state = 'pending'
        and n.supply_state in ('open', 'committed', 'in_purchase');
    if cardinality(waiting) > 1 then raise exception 'job_part_selection_required'; end if;
    -- Si no había ninguna pieza anotada, sólo se sale de la espera.
    if waiting is not null then
      parts := jsonb_build_array(public.job_move_part_internal_v1(p_tenant_id, p_job_id, waiting[1], 'here'));
    end if;
  end if;
  for decision in select value from jsonb_array_elements(p_answers->'parts') loop
    if decision->>'decision' not in ('open','installed','removed') then
      raise exception 'job_part_decision_invalid' using errcode = '22023';
    end if;
    decision := public.job_move_part_internal_v1(
      p_tenant_id, p_job_id, (decision->>'id')::uuid, decision->>'decision');
    irreversible := irreversible or (decision->>'irreversible')::boolean;
    parts := parts || jsonb_build_array(decision);
  end loop;

  if p_answers->>'approval' in ('in_person','phone','whatsapp_text','workshop') then
    decision := public.register_mechanic_job_approval_v1(
      p_job_id, p_answers->>'approval', null, key_prefix || ':approval');
    if (decision->>'duplicate')::boolean then raise exception 'job_status_operation_mismatch'; end if;
    approval := (decision->>'approval_id')::uuid;
    approval_invoice := decision->'invoice';
    perform set_config('app.mechanic_job_approval_by_caller', coalesce(old_caller, ''), true);
  end if;

  if p_step in ('receive','to_sale') or kind is not null then
    if j.workflow_kind is distinct from 'quotation' or coalesce(j.intake_kind, '') not in ('none','unspecified')
       or j.bike_id is not null or j.subject_id is not null
       or exists (select 1 from public.mechanic_job_bikes b where b.tenant_id = p_tenant_id and b.job_id = p_job_id)
       or kind is null or kind not in ('bike','component','sale')
       or (kind = 'bike') is distinct from (nullif(p_answers #>> '{intake,bike_id}', '') is not null)
       or (kind <> 'component' and p_answers->'intake' ? 'description') then
      raise exception 'job_intake_invalid' using errcode = '22023';
    end if;
    if j.quotation_status = 'pending' and exists (
      select 1 from public.mechanic_job_approvals a
        where a.tenant_id = p_tenant_id and a.job_id = p_job_id and a.undone_at is null
    ) then
      perform public.mechanic_job_approval_open_gate_internal(p_job_id, 'Cotización con aprobación vigente');
      perform set_config('app.mechanic_job_approval_by_caller', coalesce(old_caller, ''), true);
    end if;
    -- La descripción queda en la ficha que la conversión valida. El comando
    -- comprueba que la bicicleta sea activa, de este cliente y este taller.
    if kind = 'component' then
      description := nullif(btrim(p_answers #>> '{intake,description}'), '');
      if description is null then raise exception 'job_intake_invalid' using errcode = '22023'; end if;
      update public.mechanic_jobs m set subject_notes = description
        where m.tenant_id = p_tenant_id and m.id = p_job_id;
    end if;
    converted := public.convert_mechanic_job_to_billable(
      p_job_id, case kind when 'sale' then 'sale' when 'bike' then 'service' else 'item_service' end,
      case kind when 'sale' then 'Pasar a venta' else 'Recibir cotización' end,
      kind = 'sale', (p_answers #>> '{intake,bike_id}')::uuid, null, md5(key_prefix || ':receive')::uuid);
    if kind <> 'sale' then
      update public.mechanic_jobs m set arrival_date = clock_timestamp()
        where m.tenant_id = p_tenant_id and m.id = p_job_id;
    end if;
    -- El comando acaba de atribuir las líneas a la primera bici. Cambiar
    -- sólo esa referencia en la lectura del sí, sin volver a autorizar
    -- precios, cantidades o líneas distintas de las que vio el cliente.
    if kind = 'bike' and jsonb_typeof(j.job_move_facts->'approval_snapshot') = 'array' then
      select a.id into approval from public.mechanic_job_approvals a
        where a.tenant_id = p_tenant_id and a.job_id = p_job_id and a.undone_at is null
        order by a.approved_at desc, a.created_at desc limit 1;
      if approval::text = j.job_move_facts->>'approval_id' then
        select jsonb_agg(case when i.job_bike_id is null then l.value
                    else l.value || jsonb_build_object('job_bike_id', i.job_bike_id) end order by l.ord)
          into received_lines
          from jsonb_array_elements(j.job_move_facts->'approval_snapshot') with ordinality l(value,ord)
          left join public.mechanic_job_items i
            on i.tenant_id = p_tenant_id and i.job_id = p_job_id and i.id::text = l.value->>'id';
      else
        approval := null;
      end if;
    end if;
    -- No hay orden inversa para convertir un servicio o una venta en oferta.
    irreversible := true;
  end if;

  -- Volver a presentar una cotización vencida reabre esa oferta. Un
  -- rechazo no se transforma en pendiente por el solo hecho de enviar.
  if p_answers->>'quote' in ('send','known') and j.workflow_kind = 'quotation'
     and (j.quotation_status = 'expired'
          or (j.quotation_status = 'pending' and j.quotation_valid_until <= clock_timestamp())) then
    perform public.transition_mechanic_job_quotation(
      p_job_id, 'pending', 'Renovar presupuesto', md5(key_prefix || ':renew')::uuid);
    update public.mechanic_jobs m set quotation_valid_until = null
      where m.tenant_id = p_tenant_id and m.id = p_job_id and m.quotation_status = 'pending';
    renewed := true;
  end if;

  -- La respuesta válida es un mensaje real aceptado por la bandeja de salida.
  -- Ni la elección «Ya lo sabe» ni «Seguir sin aprobar» despachan nada.
  if p_answers->>'quote' = 'send' then
    sent := public.send_job_quote_v1(p_job_id);
  elsif p_answers->>'change' in ('ask','notify') then
    -- Nombres para el cliente, no las notas internas del trabajo.
    select string_agg(q.name, ', ' order by q.rank, q.ord) into description
      from public.job_quote_lines_internal(p_tenant_id, p_job_id) q
      join public.mechanic_job_line_approvals_v1(p_job_id) l on l.item_id = q.item_id
      where l.state in ('pending','changed');
    sent := public.request_mechanic_job_change_v1(
      p_job_id, case when p_answers->>'change' = 'ask' then 'approval' else 'notice' end,
      description, key_prefix || ':change');
    -- «Sólo avisar» anota autorización del taller en el propio comando.
    approval := (sent #>> '{approval,approval_id}')::uuid;
  end if;
  if p_answers->>'quote' = 'send' or p_answers->>'change' in ('ask','notify') then
    if sent->>'ok' is distinct from 'true' or sent->>'message_id' is null then
      raise exception '%', coalesce(sent->>'reason', 'send_failed')
        using hint = coalesce(sent->>'message', 'El aviso no salió.');
    end if;
    if (sent->>'duplicate')::boolean then raise exception 'job_status_operation_mismatch'; end if;
    irreversible := true;
  end if;

  perform set_config('vinabike.job_step', coalesce(old_step, ''), true);
  select m.status_id into strict status_after from public.mechanic_jobs m
    where m.tenant_id = p_tenant_id and m.id = p_job_id;
  return jsonb_strip_nulls(jsonb_build_object(
    'status_id', status_after, 'moved', status_after is distinct from j.status_id,
    'approval_id', approval, 'approval_invoice', approval_invoice, 'parts', parts, 'irreversible', irreversible,
    'warranty_event_id', claim->'id', 'warranty_before', case when claim is not null then j.warranty_outcome end,
    'conversion_event_id', converted->'event_id', 'notice_id', sent->'notice_id', 'message_id', sent->'message_id',
    'renewed', renewed, 'previous_valid_until', case when renewed then j.quotation_valid_until end,
    'previous_quote', case when renewed or approval is not null then j.quotation_status end))
    || case when received_lines is null then '{}'::jsonb
            else jsonb_build_object('approval_snapshot', received_lines) end;
end
$$;
revoke all on function public.job_move_decisions_internal_v1(uuid, uuid, text, text, jsonb)
  from public, anon, authenticated, service_role;

-- v3 comprueba tiempo, último evento y firma de los hechos. Esta inversa
-- sólo acepta referencias del recibo privado y vuelve a verificar su dueño.
create or replace function public.job_move_undo_decisions_internal_v1(
  p_tenant_id uuid, p_job_id uuid, p_operation_key text, p_decisions jsonb
)
returns void
language plpgsql security invoker
set search_path = pg_catalog, public, pg_temp
as $$
declare
  j public.mechanic_jobs%rowtype;
  key_prefix text := 'undo-move:' || md5(p_job_id::text || ':' || p_operation_key);
  old_undo text := current_setting('vinabike.job_status_undo_of', true);
  old_caller text := current_setting('app.mechanic_job_approval_by_caller', true);
  approval uuid := (p_decisions->>'approval_id')::uuid;
  previous_quote text := case when p_decisions->>'declined' = 'true'
                              then 'pending' else p_decisions->>'previous_quote' end;
  part jsonb;
  need uuid;
  gone uuid;
  restored jsonb;
  claim uuid := (p_decisions->>'warranty_event_id')::uuid;
begin
  if auth.uid() is null or p_tenant_id is null or public.user_tenant_id() is distinct from p_tenant_id then
    raise exception 'job_move_forbidden' using errcode = '42501';
  end if;
  perform public.assert_workshop_rpc_tenant(p_tenant_id);
  if p_decisions->>'irreversible' = 'true' then raise exception 'job_status_undo_expired'; end if;
  select m.* into strict j from public.mechanic_jobs m
    where m.tenant_id = p_tenant_id and m.id = p_job_id and m.deleted_at is null for update;

  if approval is not null then
    perform 1 from public.mechanic_job_approvals a
      where a.tenant_id = p_tenant_id and a.job_id = p_job_id and a.id = approval
        and a.undone_at is null for update;
    if not found then raise exception 'job_status_undo_expired'; end if;
    perform set_config('vinabike.job_status_undo_of', p_job_id::text, true);
    perform public.undo_mechanic_job_approval_v1(approval, 'Deshacer movimiento');
    perform set_config('vinabike.job_status_undo_of', coalesce(old_undo, ''), true);
  end if;
  if j.workflow_kind = 'quotation' and previous_quote is not null then
    if p_decisions->>'renewed' = 'true' then
      update public.mechanic_jobs m
        set quotation_valid_until = (p_decisions->>'previous_valid_until')::timestamptz
        where m.tenant_id = p_tenant_id and m.id = p_job_id;
    end if;
    -- Si cambió sólo el estado del presupuesto, se restaura sin fabricar
    -- una nueva aprobación «En el ERP» sobre la anterior.
    perform set_config('app.mechanic_job_approval_by_caller', p_job_id::text, true);
    perform public.transition_mechanic_job_quotation(
      p_job_id, previous_quote, 'Deshacer movimiento', md5(key_prefix || ':quote')::uuid);
    perform set_config('app.mechanic_job_approval_by_caller', coalesce(old_caller, ''), true);
  end if;

  for part in select value from jsonb_array_elements(p_decisions->'parts') loop
    need := (part->>'id')::uuid;
    gone := (part->>'left_id')::uuid;
    perform 1 from public.supply_needs n
      where n.tenant_id = p_tenant_id and n.mechanic_job_id = p_job_id and n.id = need
        and n.version = (part->>'version')::bigint for update;
    if not found then raise exception 'job_status_undo_expired'; end if;
    if gone is not null then
      perform 1 from public.mechanic_job_declined_items d
        where d.tenant_id = p_tenant_id and d.job_id = p_job_id and d.id = gone
          and d.item_id = (part->>'line_id')::uuid and d.restored_at is null
          and d.origin = 'left' and d.dismissed_at is null for update;
      if not found then raise exception 'job_status_undo_expired'; end if;
      restored := public.restore_mechanic_job_declined_line_v1(gone, key_prefix || ':' || gone::text);
      if restored->>'item_id' is distinct from part->>'line_id' then
        raise exception 'job_status_undo_expired';
      end if;
    end if;
    if part ? 'link_id' then
      update public.supply_need_links l set undone_at = null, undone_by = null
        where l.tenant_id = p_tenant_id and l.supply_need_id = need and l.id = (part->>'link_id')::uuid
          and l.undone_at = (part->>'link_at')::timestamptz
          and not exists (select 1 from public.supply_need_links newer
            where newer.tenant_id = p_tenant_id and newer.supply_need_id = need and newer.undone_at is null);
      if not found then raise exception 'job_status_undo_expired'; end if;
    end if;
    if part->>'decision' = 'open' then
      update public.supply_needs n set job_move_left_open = (part->>'left_open')::boolean,
          version = n.version + 1, updated_at = clock_timestamp(), updated_by = auth.uid()
        where n.tenant_id = p_tenant_id and n.id = need;
      perform public.job_part_event_internal(
        p_tenant_id, need, 'updated', '{"undo":"open"}', auth.uid());
    else
      perform public.job_part_move_internal(
        p_tenant_id, need, part->>'before', 'updated', jsonb_build_object('undo', part->>'decision'), auth.uid());
    end if;
  end loop;

  if claim is not null then
    if claim is distinct from (
      select c.id from public.mechanic_job_warranty_claim_events c
        where c.tenant_id = p_tenant_id and c.warranty_job_id = p_job_id and c.event_type = 'decision'
        order by c.occurred_at desc, c.id desc limit 1
    ) then raise exception 'job_status_undo_expired'; end if;
    -- También revierte el respaldo cubierto mediante la puerta de la garantía.
    perform public.decide_mechanic_job_warranty_claim(
      p_job_id, coalesce(p_decisions->>'warranty_before', 'pending'), 'Deshacer movimiento',
      key_prefix || ':warranty');
  end if;
end
$$;
revoke all on function public.job_move_undo_decisions_internal_v1(uuid, uuid, text, jsonb)
  from public, anon, authenticated, service_role;

-- 3. Orden del operador, movimiento físico y recibo de la bandeja.
-- La primera conserva las respuestas y el resultado efectivo. El segundo,
-- cuando lo hay, pasa por v2 con su propia llave. Los recibos son inmutables.

-- La puerta de hoy confirma incluso un borrador anterior al último cambio.
-- La misma precaución debe valer si el sí llega por otro canal a una pega
-- ya terminada. Se conserva íntegro el dueño de las decisiones contables.
create or replace function public.job_move_review_before_invoice_internal_v1(
  p_tenant_id uuid, p_job_id uuid
) returns boolean
language plpgsql stable
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_plan jsonb;
begin
  select x.plan into v_plan
    from public.job_move_plans_internal_v1(p_tenant_id, array[p_job_id]) x
   where x.job_id = p_job_id;
  return v_plan is null
      or coalesce((v_plan->>'no_charge')::boolean, false)
      or coalesce((v_plan->>'needs_approval')::boolean, false)
      or exists (
        select 1 from jsonb_array_elements(v_plan->'missing') m
        where m->>'code' in ('warranty', 'change', 'approval')
           or (m->>'code' = 'part' and m->>'linked' = 'true'));
end;
$$;

-- Añadir sólo el caso de revisión antes de confirmar, crear o convertir.
-- Conserva OID, firma, permisos y todas las demás acciones. No sustituir una
-- definición desconocida ni tocar ajustes de contabilidad del taller.
do $gate$
declare
  v_body text := pg_get_functiondef(
    'public.mechanic_job_accounting_gate_action(uuid,uuid,text)'::regprocedure);
  v_anchor constant text := $match$    action := case
      when v_invoice_status = 'borrador' then 'confirmar'$match$;
  v_check constant text := $check$    if public.job_move_enabled_internal_v1(p_tenant_id)
       and v_invoice_status not in ('confirmada', 'pagada')
       and (v_invoice_status = 'borrador' or coalesce(v_job.total_cost, 0) > 0) then
      if public.job_move_review_before_invoice_internal_v1(p_tenant_id, p_job_id) then
        action := 'revisar_sin_si';
        return next;
        return;
      end if;
    end if;
$check$;
begin
  if strpos(v_body, v_check) = 0 then
    if cardinality(string_to_array(v_body, v_anchor)) is distinct from 2 then
      raise exception 'Revisar mechanic_job_accounting_gate_action antes de incorporar el flujo';
    end if;
    execute replace(v_body, v_anchor, v_check || v_anchor);
  end if;
end;
$gate$;

-- Terminar también escribe en la ficha técnica de la bici. No atribuirle
-- el repuesto que el operador dejó pendiente, ni en v2 ni al resincronizar.
-- El resto de las líneas pasa por el instalador habitual, con sus controles.
do $parts$
declare
  body text := pg_get_functiondef(
    'public.apply_job_installed_bike_facts_internal(uuid,uuid,boolean)'::regprocedure);
  bike_anchor constant text := $match$       and (
         i.service_configuration_data ? 'hole_count'
         or i.service_configuration_data ? 'part_change'
       )$match$;
  bike_check constant text := $check$
       and not exists (
         select 1 from public.supply_needs n
          where n.tenant_id = p_tenant_id and n.mechanic_job_id = p_job_id
            and n.origin_kind = 'mechanic_job' and n.job_move_left_open is true
            and n.product_id = i.product_id and (n.job_bike_id is null or n.job_bike_id = i.job_bike_id)
            and n.usage_state = 'pending' and n.supply_state in ('open','committed','in_purchase')
            and public.job_move_enabled_internal_v1(p_tenant_id)
       )$check$;
begin
  if strpos(body, bike_check) = 0 then
    if cardinality(string_to_array(body,bike_anchor)) is distinct from 2 then
      raise exception 'Revisar las líneas que instala apply_job_installed_bike_facts_internal';
    end if;
    execute replace(body,bike_anchor,bike_anchor || bike_check);
  end if;
end
$parts$;

-- Sólo hace falta poder invertir la última orden. No se copian clientes,
-- documentos ni un historial de estados. La firma de los hechos invalida el
-- botón en cuanto hay un pago, otra versión o una edición de otro equipo.
create table if not exists public.job_move_undo_internal (
  tenant_id uuid not null references public.tenants(id),
  job_id uuid not null references public.mechanic_jobs(id) on delete cascade,
  event_id uuid not null references public.mechanic_job_status_transition_events(id),
  physical_id uuid references public.mechanic_job_status_transitions(id),
  facts_before jsonb,
  bikes_before jsonb not null,
  decisions jsonb not null,
  after_stamp text not null,
  primary key (tenant_id, job_id)
);
alter table public.job_move_undo_internal enable row level security;
revoke all on public.job_move_undo_internal from public, anon, authenticated, service_role;

-- La historia se respalda con el trabajo. La inversa vence en diez minutos
-- y depende del estado vivo. No se debe recuperar sobre otro estado.
do $backup$
declare
  body text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor constant text := 'excluded(why, names) as (values';
begin
  if strpos(body, '''job_move_undo_internal''') = 0 then
    if cardinality(string_to_array(body, anchor)) <> 2 then
      raise exception 'Revisar las exclusiones de workshop_backup_policy_internal';
    end if;
    execute replace(body, anchor, anchor || $row$
    ('Deshacer sólo vale sobre el último movimiento intacto durante diez minutos.',
      array['job_move_undo_internal']),$row$);
  end if;
  if (select disposition from public.workshop_backup_policy_internal()
       where table_name = 'job_move_undo_internal') is distinct from 'exclude' then
    raise exception 'La recuperación no debe reactivar Deshacer';
  end if;
end
$backup$;

create or replace function public.job_move_stamp_internal_v1(
  p_tenant_id uuid, p_job_id uuid
) returns text
language sql stable
set search_path = pg_catalog, public, pg_temp
set timezone = 'UTC'
as $$
  select md5(jsonb_build_array(
    (select jsonb_agg(c.id order by c.id)
     from public.mechanic_job_warranty_claim_events c
     where c.tenant_id = j.tenant_id and c.warranty_job_id = j.id),
    to_jsonb(j), to_jsonb(i),
    (select jsonb_agg(to_jsonb(l) order by l.id)
     from public.mechanic_job_items l where l.tenant_id = j.tenant_id and l.job_id = j.id),
    (select jsonb_agg(to_jsonb(b) order by b.id)
     from public.mechanic_job_bikes b where b.tenant_id = j.tenant_id and b.job_id = j.id),
    (select jsonb_agg(to_jsonb(a) order by a.id)
     from public.mechanic_job_approvals a where a.tenant_id = j.tenant_id and a.job_id = j.id),
    (select jsonb_agg(jsonb_build_array(v.id,v.sends) order by v.id)
     from public.mechanic_job_quote_versions v where v.tenant_id = j.tenant_id and v.job_id = j.id),
    (select jsonb_agg(to_jsonb(n) order by n.id)
     from public.supply_needs n where n.tenant_id = j.tenant_id and n.mechanic_job_id = j.id),
    (select jsonb_agg(to_jsonb(p) order by p.id)
     from public.sales_payments p where p.tenant_id = j.tenant_id and p.invoice_id = i.id),
    (select jsonb_agg(d.id order by d.id)
     from public.mechanic_job_delivery_documents d where d.tenant_id = j.tenant_id and d.job_id = j.id)
  )::text)
  from public.mechanic_jobs j
  left join public.sales_invoices i on i.tenant_id = j.tenant_id and i.id = j.invoice_id
  where j.tenant_id = p_tenant_id and j.id = p_job_id
$$;

create or replace function public.job_move_rank_internal_v1(p_code text)
returns integer language sql immutable parallel safe
set search_path = pg_catalog, pg_temp
as $$
  select case
    when p_code in ('DIAGNOSTICO','GARANTA','GARANTIA') then 1
    when p_code in ('PRESUPUESTO','DESGLOSAR','CONTACTAR') then 2
    when p_code = 'ESPERANDO_APROBACION' then 3
    when p_code = 'COMENZAR' then 4
    when p_code in ('EN_CURSO','PROBADO','EN_PAUSA','ESPERANDO_REPUESTOS') then 5
    when p_code in ('FINALIZADO','RETIRO_SIN_SERVICIO') then 6
    when p_code in ('ENTREGADO','CANCELADO') then 7
    else 0 end
$$;

-- La pregunta se refiere al estado del grupo antes de sustituir «Sólo
-- cobrar» o «Queda aquí». Al escribir se vuelve a resolver sobre las filas.
create or replace function public.job_move_group_internal_v1(
  p_plan jsonb, p_target text, p_bike text
) returns text language plpgsql immutable
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if p_bike is null then return p_target; end if;
  if not coalesce(p_plan->'bike_statuses' ? p_bike,false) then
    raise exception 'job_bike_missing';
  end if;
  return (
    select case when b.key = p_bike then p_target else b.value end as code
      from jsonb_each_text(p_plan->'bike_statuses') b
     order by public.job_move_rank_internal_v1(
                case when b.key = p_bike then p_target else b.value end), b.key::uuid
     limit 1
  );
end;
$$;

-- Una sola bici hereda siempre, también después de un cambio por v2.
-- Sólo al separar varias se fija el estado que hasta entonces heredaban.
create or replace function public.job_move_bikes_internal_v1(
  p_tenant_id uuid, p_job_id uuid, p_from uuid, p_to uuid, p_bike uuid
) returns uuid
language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_result uuid;
  v_rank int;
begin
  if p_bike is not null and not exists (
    select from public.mechanic_job_bikes b
    where b.tenant_id = p_tenant_id and b.job_id = p_job_id and b.id = p_bike
  ) then
    raise exception 'job_bike_missing';
  end if;

  select public.job_move_rank_internal_v1(s.code) into strict v_rank
    from public.job_statuses s where s.tenant_id = p_tenant_id and s.id = p_to;
  with links as (
    select b.id, coalesce(s.id, p_from) as old_id, count(*) over () as n,
           public.job_move_rank_internal_v1(s.code) as pos
    from public.mechanic_job_bikes b
    left join public.job_statuses s on s.tenant_id = b.tenant_id and s.id = b.status_id
    where b.tenant_id = p_tenant_id and b.job_id = p_job_id
  ), targets as (
    select id, case when n = 1 then null
                    when id = p_bike or (p_bike is null and (old_id = p_from or pos < v_rank))
                      then p_to else old_id end as new_id
    from links
  )
  update public.mechanic_job_bikes b set status_id = t.new_id, updated_at = clock_timestamp()
    from targets t
   where b.id = t.id and b.tenant_id = p_tenant_id and b.job_id = p_job_id
     and b.status_id is distinct from t.new_id;

  select s.id into v_result
    from public.mechanic_job_bikes b
    join public.job_statuses s on s.tenant_id = b.tenant_id and s.id = b.status_id
   where b.tenant_id = p_tenant_id and b.job_id = p_job_id
   -- bike_statuses llega como objeto jsonb. A igual rango el recuadro
   -- recorre las claves UUID en orden canónico, no en orden de inserción.
   order by public.job_move_rank_internal_v1(s.code), b.id limit 1;
  return coalesce(v_result, p_to);
end;
$$;

-- Equivalente del destino que resuelve el recuadro. El cliente pide un
-- destino, pero «Sólo cobrar» o «Queda aquí» pueden llevar a otro.
create or replace function public.job_move_destination_internal_v1(
  p_plan jsonb, p_target text, p_step text, a jsonb
) returns text language plpgsql immutable
set search_path = pg_catalog, public, pg_temp
as $$
declare
  src text := p_plan->>'status_code';
  kind text := p_plan#>>'{facts,workflow_kind}';
  physical boolean := coalesce(p_plan#>>'{facts,intake_kind}' in ('bike','component'), false);
  incoming boolean := p_plan->>'stage' in ('recepcion','con_cliente');
  accepts boolean := coalesce(a->>'approval' not in ('none','rejected'), false);
  rejects boolean := coalesce(p_step = 'decline', false) or coalesce(a->>'approval' = 'rejected', false);
  approved boolean := p_plan#>>'{facts,approval,id}' is not null
    or coalesce(p_plan#>>'{facts,quotation_status}' = 'approved', false);
  dest text := p_target;
  asked text := public.job_move_group_internal_v1(p_plan,p_target,a->>'job_bike_id');
begin
  if (a - array['reason','pickup','quote','withdraw_approval','approval','warranty',
        'warranty_reason','amount','parts','payment','intake','change','job_bike_id']) <> '{}'
     or exists (select from jsonb_each(a) e where e.value = 'null'::jsonb)
     or a->>'reason' not in ('trabajo_pendiente','fallo_prueba','pedido_cliente',
         'reclamo','no_aprobo','duplicado','error','otro')
     or a->>'pickup' not in ('taken','stays')
     or a->>'quote' not in ('send','known')
     or (a ? 'withdraw_approval' and a->'withdraw_approval' <> 'true')
     or a->>'approval' not in ('none','rejected','in_person','phone','whatsapp_text','workshop')
     or a->>'warranty' not in ('later','covered','not_covered')
     or (a ? 'warranty' and kind is distinct from 'warranty')
     or a->>'amount' <> 'no_charge'
     or (a ? 'amount' and (p_plan->>'total')::numeric >= 1)
     or a->>'payment' not in ('collect','only','later')
     or a->>'change' not in ('ask','notify','skip')
     or (a ? 'warranty_reason' and not a ? 'warranty')
     or (a ? 'parts' and asked not in ('FINALIZADO','ENTREGADO'))
     or (a ? 'amount' and asked not in ('FINALIZADO','ENTREGADO'))
     or (a ? 'payment' and asked not in ('FINALIZADO','ENTREGADO')
         and coalesce(p_step,'') <> 'collect')
     or (a ? 'quote' and asked <> 'ESPERANDO_APROBACION'
         and coalesce(p_step,'') not in ('send_quote','resend_quote'))
     or jsonb_typeof(a->'parts') <> 'array'
     or jsonb_typeof(a->'intake') <> 'object'
     or (a ? 'intake' and coalesce(a#>>'{intake,kind}', '') not in ('bike','component','sale'))
     or (a ? 'pickup' and asked <> 'CANCELADO')
     or (a ? 'withdraw_approval' and (asked <> 'ESPERANDO_APROBACION' or a ? 'approval'))
     or (a ? 'change' and (a ?| array['approval','quote'] or
          not (p_plan->'missing' @> '[{"code":"change"}]')))
     or (a ? 'quote' and (a ? 'approval' or (p_plan->>'total')::numeric < 1))
     or (rejects and (accepts or a ?| array['quote','change','payment','intake']))
     or (p_step in ('approve','approve_change') and not accepts and not rejects)
     or (p_step in ('send_quote','resend_quote') and not (a ? 'quote' or accepts or rejects))
     or (p_step in ('ask_change','notify_change') and not (a ? 'change' or accepts or rejects))
     or (p_step = 'evaluate' and not a ? 'warranty')
     or (p_step = 'part_arrived' and src <> 'ESPERANDO_REPUESTOS')
     or (kind = 'sale' and (dest <> src or (a - 'payment') <> '{}'))
     or (dest in ('GARANTA','GARANTIA') and kind <> 'warranty')
     or (p_step is not null and p_step not in ('diagnose','send_quote','resend_quote',
         'approve','decline','release','picked_up','to_workshop','start','missing_part',
         'pause','finish','part_arrived','continue_without','contacted','resume','ask_change',
         'notify_change','approve_change','back_to_workshop','deliver','receive','evaluate',
         'to_sale','close_quote','collect')) then
    raise exception 'job_move_answers_invalid';
  end if;
  -- Un nombre de paso no es permiso para desplazar el trabajo a un
  -- destino ajeno a ese hecho sin contestar el recuadro correspondiente.
  if (p_step in ('evaluate','ask_change','notify_change','approve_change','collect')
        and p_target <> src)
     or (p_step in ('send_quote','resend_quote') and p_target not in ('ESPERANDO_APROBACION',src))
     or (p_step in ('part_arrived','resume','contacted','continue_without')
         and p_target is distinct from p_plan#>>'{wait,from_code}')
     or (p_step in ('diagnose','release','picked_up','to_workshop','start','missing_part',
                    'pause','finish','back_to_workshop','deliver')
         and p_target is distinct from public.mechanic_job_step_target_code(p_step))
     or (p_step = 'close_quote' and (physical or p_target <> 'CANCELADO'))
     or (p_step = 'collect' and not (a ? 'payment' or coalesce(a->>'approval' = 'none',false))) then
    raise exception 'job_move_answers_invalid';
  end if;
  if a ? 'intake' or p_step in ('receive','to_sale') then
    if kind <> 'quotation' or physical or not approved or not a ? 'intake'
       or a - 'intake' <> '{}' or (p_plan->'missing' @> '[{"code":"change"}]')
       or (a#>>'{intake,kind}' = 'bike' and nullif(btrim(a#>>'{intake,bike_id}'),'') is null)
       or (a#>>'{intake,kind}' = 'component' and nullif(btrim(a#>>'{intake,description}'),'') is null)
       or (a#>>'{intake,kind}' = 'sale' and not p_plan->'steps' @> '[{"code":"to_sale"}]')
       or (p_step = 'receive' and a#>>'{intake,kind}' = 'sale')
       or (p_step = 'to_sale' and a#>>'{intake,kind}' <> 'sale') then
      raise exception 'job_move_intake_invalid';
    end if;
    return case when a#>>'{intake,kind}' = 'sale' then 'ENTREGADO' else 'COMENZAR' end;
  end if;
  if rejects then
    dest := case when physical then 'RETIRO_SIN_SERVICIO' else 'CANCELADO' end;
  elsif accepts and p_step in ('approve','approve_change','send_quote','resend_quote','ask_change','notify_change') then
    dest := case when physical and incoming then 'COMENZAR'
                 when not physical and kind = 'quotation' and src = 'ESPERANDO_APROBACION'
                   then 'PRESUPUESTO' else src end;
  elsif a ? 'quote' and incoming and p_step in ('send_quote','resend_quote') then
    dest := 'ESPERANDO_APROBACION';
  end if;
  if not physical and kind = 'quotation' and dest <> src
     and dest not in ('PENDIENTE','PRESUPUESTO','ESPERANDO_APROBACION','CANCELADO') then
    raise exception 'job_move_intake_required';
  end if;
  return case when dest = 'CANCELADO' and a->>'pickup' = 'stays' then 'RETIRO_SIN_SERVICIO'
              when dest = 'ENTREGADO' and a->>'payment' = 'only' and src <> 'ENTREGADO' then 'FINALIZADO'
              else dest end;
end;
$$;

-- Comprueba las preguntas contra la lectura bajo bloqueo. Las alternativas
-- explícitas «ninguna», «después» y «pendiente» son respuestas válidas.
create or replace function public.job_move_check_internal_v1(
  p jsonb, dest text, requested text, step text, a jsonb
) returns void language plpgsql immutable
set search_path = pg_catalog, public, pg_temp
as $$
declare
  src text := p->>'status_code';
  asked text := public.job_move_group_internal_v1(p,requested,a->>'job_bike_id');
  origin text := case when src in ('CONTACTAR','EN_PAUSA','ESPERANDO_REPUESTOS')
                      then coalesce(p#>>'{wait,from_code}',src) else src end;
  start_pos int := public.job_move_rank_internal_v1(origin);
  end_pos int := public.job_move_rank_internal_v1(dest);
  finish boolean := dest in ('FINALIZADO','ENTREGADO');
  entering boolean := start_pos < 4 and end_pos in (4,5);
  free boolean := coalesce(p->>'no_charge' = 'true',false)
    or coalesce(p#>>'{facts,covered_warranty}' = 'true',false)
    or a ? 'amount' or coalesce(a->>'warranty' = 'covered',false);
  charged boolean := not free and (p->>'total')::numeric >= 1;
  pending boolean := p->'missing' @> '[{"code":"warranty"}]';
  approved boolean := p#>>'{facts,approval,id}' is not null
    or coalesce(p#>>'{facts,quotation_status}' = 'approved',false);
  waiting boolean := dest in ('CONTACTAR','EN_PAUSA','ESPERANDO_REPUESTOS');
begin
  if exists (
    select from jsonb_array_elements(a->'parts') x
    where jsonb_typeof(x) <> 'object' or x->>'id' is null
       or coalesce(x->>'decision','') not in ('open','installed','removed')
       or not exists (select from jsonb_array_elements(p->'missing') m
                      where m->>'code' = 'part' and m->>'id' = x->>'id')
  ) or exists (select from jsonb_array_elements(a->'parts') x group by x->>'id' having count(*) > 1)
  then raise exception 'job_move_part_invalid'; end if;
  -- La vigencia quedó fijada al registrar el reclamo. Un motivo de
  -- movimiento nunca justifica por sí solo conceder o negar la cobertura.
  if (a->>'warranty' = 'not_covered' or
      (a->>'warranty' = 'covered' and p->>'warranty_eligibility' is distinct from 'within_window'))
     and (jsonb_typeof(a->'warranty_reason') is distinct from 'string'
          or coalesce(a->>'warranty_reason','') !~ '[^[:space:]]') then
    raise exception 'job_warranty_reason_required';
  end if;
  if src = asked and a ? 'job_bike_id' then
    if a - 'job_bike_id' <> '{}' then raise exception 'job_move_answers_invalid'; end if;
    return;
  end if;
  if dest = 'ESPERANDO_APROBACION' and src <> dest and approved
     and not (p->'missing' @> '[{"code":"change"}]')
     and not a ? 'withdraw_approval' and not a ? 'approval' then
    raise exception 'job_move_approval_changed';
  end if;

  -- Las acciones directas de un hecho resuelven su destino como consecuencia.
  if a ? 'intake' or step in ('approve','approve_change','evaluate',
      'send_quote','resend_quote','ask_change','notify_change')
     or a->>'approval' = 'rejected' then return; end if;
  -- El motivo de una vuelta se exige también desde Sigue. Los atajos
  -- de cierre lo precargan, no hace falta preguntarlo dos veces.
  if (src <> dest and not a ? 'reason' and
       (src in ('CANCELADO','ENTREGADO') or asked = 'CANCELADO'
        or (not waiting and dest <> origin and end_pos < start_pos)))
    or (asked = 'CANCELADO' and src not in ('ENTREGADO','RETIRO_SIN_SERVICIO','CANCELADO')
        and p#>>'{facts,intake_kind}' in ('bike','component') and not a ? 'pickup')
    or (dest = 'ESPERANDO_APROBACION' and src <> dest and charged and not a ? 'quote'
        and (a ? 'withdraw_approval' or p->>'change' is not null
          or (p->>'presented_at' is null and p->>'quote_sent_at' is null)))
    or ((entering or finish) and pending and not a ? 'warranty')
    or (finish and not free and not charged and coalesce(a->>'warranty','') <> 'later'
        and (p->'missing' @> '[{"code":"amount"}]' or a->>'warranty' = 'not_covered'))
    or ((finish or entering) and charged and not a ? 'approval'
        and coalesce(a->>'warranty','') <> 'later'
        and (p->>'needs_approval' = 'true' or p->'missing' @> '[{"code":"change"}]'
             or p->'missing' @> '[{"code":"approval"}]'
             or (pending and a->>'warranty' = 'not_covered')))
    or (finish and exists (
      select from jsonb_array_elements(p->'missing') m
       where m->>'code' = 'part' and not exists (
         select from jsonb_array_elements(a->'parts') x where x->>'id' = m->>'id')))
    or (dest = 'ENTREGADO' and not free and (p->>'balance')::numeric >= 1
        and coalesce(a->>'warranty','') <> 'later' and coalesce(a->>'approval','') <> 'none'
        and not a ? 'payment') then
    raise exception 'job_move_incomplete';
  end if;
end;
$$;

-- Los únicos datos nuevos del trabajo son decisiones que no estaban en el
-- libro de estados, aprobaciones, versiones, piezas ni pagos. Una presentación
-- jamás crea una versión enviada. Un salto jamás inventa la hora de un paso.
create or replace function public.job_move_notes_internal_v1(
  memo jsonb, p jsonb, dest text, a jsonb, decisions jsonb, lines jsonb
) returns jsonb language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  result jsonb := coalesce(memo,'{}');
  src text := p->>'status_code';
  start_pos int := public.job_move_rank_internal_v1(coalesce(p#>>'{wait,from_code}',src));
  end_pos int := public.job_move_rank_internal_v1(dest);
  paid_work boolean := (p->>'total')::numeric >= 1 and p->>'no_charge' <> 'true'
                      and coalesce(a->>'warranty','') <> 'covered';
  has_yes boolean := p#>>'{facts,approval,id}' is not null
                   or coalesce(p#>>'{facts,quotation_status}' = 'approved',false);
  skip jsonb := coalesce(memo->'skipped','[]'::jsonb);
  item text;
begin
  if dest in ('EN_PAUSA','CONTACTAR','ESPERANDO_REPUESTOS') then
    if src not in ('EN_PAUSA','CONTACTAR','ESPERANDO_REPUESTOS') then
      result := result || jsonb_build_object('wait_from_code',src);
    end if;
  else
    result := result - 'wait_from_code';
  end if;
  if a ? 'withdraw_approval' then
    result := (result - array['approval_id','approval_snapshot']) || '{"approval_withdrawn":true}';
  end if;
  if a->>'amount' = 'no_charge' then result := result || '{"no_charge":true}'; end if;
  if a->>'quote' = 'known' then
    result := result || jsonb_build_object('presented_at',clock_timestamp(),
       'presented_total',p->'total','presented_snapshot',lines);
  end if;
  if a ? 'change' then
    result := result || jsonb_build_object('change_told_at',clock_timestamp(),
       'change_snapshot',lines,'change_total',p->'total','change_decision',a->>'change');
  end if;
  if decisions->>'approval_id' is not null then
    result := (result - array['approval_withdrawn','change_told_at','change_snapshot',
                             'change_total','change_decision'])
              || jsonb_build_object('approval_id',decisions->'approval_id','approval_snapshot',coalesce(decisions->'approval_snapshot',lines));
  end if;

  if dest not in ('CANCELADO','RETIRO_SIN_SERVICIO','EN_PAUSA','CONTACTAR','ESPERANDO_REPUESTOS')
     and dest <> src and end_pos > start_pos then
    foreach item in array array[
      case when start_pos < 1 and end_pos > 1 and p#>>'{facts,diagnosed_at}' is null then 'diagnose' end,
      case when start_pos < 4 and end_pos >= 4 and p->>'quote_sent_at' is null
        and p->>'presented_at' is null and paid_work and not has_yes then 'send_quote' end,
      case when end_pos >= 4 and paid_work and (p->>'needs_approval' = 'true'
        or a->>'approval' = 'none' or a->>'warranty' = 'not_covered') then 'approve' end,
      case when start_pos < 4 and end_pos > 4 and p#>>'{facts,queued_at}' is null then 'to_workshop' end,
      case when start_pos < 5 and end_pos > 5 and p#>>'{facts,started_at}' is null then 'start' end,
      case when start_pos < 6 and dest = 'ENTREGADO' and p#>>'{facts,finished_at}' is null then 'finish' end,
      case when dest = 'ENTREGADO' and (p->>'balance')::numeric >= 1 and a->>'payment' = 'later'
           then 'collect' end
    ] loop
      if item is not null and not skip ? item then skip := skip || to_jsonb(item); end if;
    end loop;
  end if;
  if a ? 'quote' then skip := skip - 'send_quote'; end if;
  if decisions->>'approval_id' is not null then skip := skip - 'approve'; end if;
  if dest <> src then
    skip := skip - (case dest when 'DIAGNOSTICO' then 'diagnose' when 'COMENZAR' then 'to_workshop'
                      when 'EN_CURSO' then 'start' when 'FINALIZADO' then 'finish' else '' end);
  end if;
  if skip <> '[]' then result := result || jsonb_build_object('skipped',skip);
  else result := result - 'skipped'; end if;
  return nullif(result,'{}'::jsonb);
end;
$$;

-- Única operación de vuelta. El identificador del botón es el de la
-- transición real si la hubo. En una decisión sin movimiento es el recibo.
-- Nunca se rebobinan filas completas sobre un cambio, pago o envío posterior.
create or replace function public.job_move_revert_internal_v1(
  p_tenant_id uuid, p_job_id uuid, p_status_id uuid, p_current uuid,
  p_token uuid, p_key text, p_stamp text
) returns jsonb language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
declare
  u public.job_move_undo_internal%rowtype;
  e public.mechanic_job_status_transition_events%rowtype;
  r jsonb := '{}';
  restored_facts jsonb;
begin
  select x.* into u from public.job_move_undo_internal x
   where x.tenant_id = p_tenant_id and x.job_id = p_job_id for update;
  select x.* into e from public.mechanic_job_status_transition_events x
   where x.tenant_id = p_tenant_id and x.job_id = p_job_id
   order by x.occurred_at desc, x.id desc limit 1;
  if u.event_id is null or e.id is distinct from u.event_id
     or coalesce(u.physical_id,u.event_id) is distinct from p_token
     or e.from_status_id is distinct from p_status_id or e.to_status_id is distinct from p_current
     or e.occurred_at < clock_timestamp() - interval '10 minutes'
     or p_stamp is distinct from u.after_stamp then
    raise exception 'job_status_undo_expired';
  end if;
  if u.physical_id is not null then
    r := public.transition_mechanic_job_status_v2(
      p_job_id,p_status_id,p_key,p_undoes_transition_id => u.physical_id);
  end if;
  -- El sí tardío puede confirmar antes de que v2 llegue a ver la factura
  -- o sin mover la bici. Sólo en ese caso la inversa no está en el cambio
  -- físico. Mismo paso a borrador que v2, con sus triggers de asiento y stock.
  if u.decisions#>>'{approval_invoice,result}' in ('facturada','confirmada') then
    update public.sales_invoices i set status = 'draft'
      where i.tenant_id = p_tenant_id and i.id = (u.decisions#>>'{approval_invoice,invoice_id}')::uuid
        and exists (select from public.mechanic_jobs j where j.tenant_id = i.tenant_id
                    and j.id = p_job_id and j.invoice_id = i.id)
        and ((i.status = 'confirmed' and coalesce(i.paid_amount,0) = 0)
             or (i.status in ('confirmed','paid') and public.sales_invoice_has_only_deposits_internal(p_tenant_id,i.id)));
    if not found then raise exception 'job_status_undo_expired'; end if;
  end if;
  perform public.job_move_undo_decisions_internal_v1(p_tenant_id,p_job_id,p_key,u.decisions);
  -- La conversión a servicio no se borra al reabrir la factura. Tampoco
  -- debe aparecer la aprobación presunta de un servicio histórico.
  restored_facts := u.facts_before;
  if u.decisions->>'first_approval' = 'true' and exists (
     select from public.mechanic_jobs j where j.tenant_id = p_tenant_id and j.id = p_job_id
       and j.workflow_kind = 'service') then
    restored_facts := coalesce(restored_facts,'{}') || '{"approval_withdrawn":true}';
  end if;
  update public.mechanic_job_bikes b set status_id = old.status_id, updated_at = clock_timestamp()
    from (
      select x.id, case when jsonb_array_length(u.bikes_before) > 1 then x.status_id end as status_id
      from jsonb_to_recordset(u.bikes_before) as x(id uuid,status_id uuid)
    ) old
   where b.tenant_id = p_tenant_id and b.job_id = p_job_id
     and b.id = old.id and b.status_id is distinct from old.status_id;
  update public.mechanic_jobs j set job_move_facts = restored_facts
   where j.tenant_id = p_tenant_id and j.id = p_job_id
     and j.job_move_facts is distinct from restored_facts;
  if not exists (select from public.mechanic_jobs j
                 where j.tenant_id = p_tenant_id and j.id = p_job_id and j.status_id = p_status_id) then
    raise exception 'job_status_undo_expired';
  end if;
  return r;
end;
$$;

create or replace function public.transition_mechanic_job_status_v3(
  p_job_id uuid, p_status_id uuid, p_operation_key text,
  p_reason_code text default null, p_reason_note text default null,
  p_undoes_transition_id uuid default null, p_step text default null,
  p_approval_channel text default null, p_seen_status_id uuid default null,
  p_answers jsonb default '{}', p_seen_total numeric default null
) returns jsonb
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_tenant uuid := public.user_tenant_id();
  v_actor uuid := auth.uid();
  v_op text := btrim(p_operation_key);
  v_receipt_id uuid := gen_random_uuid();
  v_inner_key text := 'job-move:' || v_receipt_id::text;
  v_request jsonb;
  v_receipt public.mechanic_job_status_transition_events%rowtype;
  v_prev public.mechanic_jobs%rowtype;
  v_final_job public.mechanic_jobs%rowtype;
  v_prior_invoice uuid;
  v_physical_id uuid;
  v_undo_id uuid;
  v_plan jsonb;
  v_requested text;
  v_dest text;
  v_target_id uuid;
  v_bike uuid;
  v_bikes_before jsonb;
  v_stamp_before text;
  v_stamp_after text;
  v_a jsonb := p_answers;
  v_decisions jsonb := '{}';
  v_notes jsonb;
  v_lines jsonb;
  v_step text := p_step;
  v_applied jsonb := '{}';
  v_gate jsonb;
  v_response jsonb;
  v_changed boolean;
  v_under_undo boolean := p_undoes_transition_id is not null;
begin
  if v_tenant is null or v_actor is null or not public.is_active_tenant_member(v_tenant) then
    raise exception 'job_move_forbidden' using errcode = '42501';
  end if;
  perform public.assert_workshop_rpc_tenant(v_tenant);
  if nullif(v_op,'') is null or v_op <> p_operation_key or length(v_op) > 160 then
    raise exception 'job_move_key' using errcode = '22023';
  end if;
  if jsonb_typeof(v_a) is distinct from 'object' then raise exception 'job_move_answers_invalid'; end if;

  -- Igual que toRpcParams. Quitar sólo los parámetros ausentes, jamás las
  -- claves nulas de una respuesta (incluidas las de cada repuesto).
  v_request := jsonb_strip_nulls(jsonb_build_object(
    'job_id',p_job_id,'status_id',p_status_id,'reason_code',p_reason_code,
    'reason_note',p_reason_note,'undoes_transition_id',p_undoes_transition_id,
    'step',p_step,'approval_channel',p_approval_channel,
    'seen_status_id',p_seen_status_id,'seen_total',p_seen_total))
    || jsonb_build_object('answers',p_answers);

  perform pg_advisory_xact_lock(hashtextextended(v_tenant::text || ':job-move:' || v_op, 0));
  select j.invoice_id into v_prior_invoice from public.mechanic_jobs j
   where j.tenant_id = v_tenant and j.id = p_job_id;
  if not found then raise exception 'job_missing' using errcode = 'P0002'; end if;
  select e.* into v_receipt from public.mechanic_job_status_transition_events e
   where e.tenant_id = v_tenant and e.operation_key = v_op;
  if found then
    if v_receipt.job_id is distinct from p_job_id or v_receipt.request_snapshot is distinct from v_request then
      raise exception 'job_status_operation_mismatch';
    end if;
    return to_jsonb(v_receipt) || v_receipt.response_snapshot || '{"replay":true}';
  end if;
  if not public.job_move_enabled_internal_v1(v_tenant) then raise exception 'job_move_disabled'; end if;

  -- El mismo orden que pagos y v2. Si entretanto cambiaron el vínculo, el
  -- cliente debe volver a leerlo antes de tocar la nueva factura.
  if v_prior_invoice is not null then
    perform 1 from public.sales_invoices i
     where i.tenant_id = v_tenant and i.id = v_prior_invoice for update;
    if not found then raise exception 'job_invoice_missing'; end if;
  end if;
  select j.* into strict v_prev from public.mechanic_jobs j
   where j.tenant_id = v_tenant and j.id = p_job_id and j.deleted_at is null for update;
  if (not v_under_undo or p_seen_status_id is not null) and v_prev.status_id is distinct from p_seen_status_id then
    raise exception 'job_status_moved';
  end if;
  if v_prev.invoice_id is distinct from v_prior_invoice then
    raise exception 'job_invoice_changed' using errcode = 'PT409';
  end if;
  if p_seen_total is not null and p_seen_total <> coalesce(v_prev.total_cost,0) then
    raise exception 'job_total_changed';
  end if;
  select upper(btrim(s.code)) into v_requested from public.job_statuses s
   where s.tenant_id = v_tenant and s.id = p_status_id and s.is_active for share;
  if v_requested is null then raise exception 'job_status_invalid'; end if;

  perform 1 from public.mechanic_job_bikes b where b.tenant_id = v_tenant and b.job_id = p_job_id
   order by b.id for update;
  perform 1 from public.mechanic_job_items l where l.tenant_id = v_tenant and l.job_id = p_job_id
   order by l.id for update;
  v_stamp_before := public.job_move_stamp_internal_v1(v_tenant,p_job_id);
  if v_under_undo then
    if v_a <> '{}' or p_reason_code is not null or p_reason_note is not null
       or v_step is not null or p_approval_channel is not null then raise exception 'job_move_answers_invalid'; end if;
    v_applied := public.job_move_revert_internal_v1(v_tenant,p_job_id,p_status_id,v_prev.status_id,
                                                 p_undoes_transition_id,v_inner_key,v_stamp_before);
  else
    if (p_reason_code is not null and v_a ? 'reason' and p_reason_code is distinct from v_a->>'reason')
       or (p_approval_channel is not null and v_a ? 'approval' and p_approval_channel is distinct from v_a->>'approval')
    then raise exception 'job_move_answers_invalid'; end if;
    v_a := jsonb_strip_nulls(jsonb_build_object('reason',p_reason_code,'approval',p_approval_channel)) || v_a;
    if p_seen_total is null and (v_a->>'approval' in ('in_person','phone','whatsapp_text','workshop')
        or v_a->>'payment' in ('only','collect')) then raise exception 'job_total_changed'; end if;

    select x.plan into strict v_plan from public.job_move_plans_internal_v1(v_tenant,array[p_job_id]) x
     where x.job_id = p_job_id;
    v_dest := public.job_move_destination_internal_v1(v_plan,v_requested,v_step,v_a);
    if v_a->>'approval' = 'rejected' then v_step := 'decline'; end if;
    select s.id into v_target_id from public.job_statuses s
     where s.tenant_id = v_tenant and upper(btrim(s.code)) = v_dest and s.is_active
     order by (s.id = p_status_id) desc, s.sort_order, s.id limit 1 for share;
    if v_target_id is null then raise exception 'job_status_invalid'; end if;

    v_bike := (v_a->>'job_bike_id')::uuid;
    select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'status_id',b.status_id) order by b.id),'[]')
      into v_bikes_before from public.mechanic_job_bikes b
     where b.tenant_id = v_tenant and b.job_id = p_job_id;
    if v_target_id is distinct from v_prev.status_id or v_bike is not null
       or (jsonb_array_length(v_bikes_before) = 1 and v_bikes_before#>>'{0,status_id}' is not null) then
      v_target_id := public.job_move_bikes_internal_v1(v_tenant,p_job_id,v_prev.status_id,v_target_id,v_bike);
      select upper(btrim(s.code)) into strict v_dest from public.job_statuses s
       where s.tenant_id = v_tenant and s.id = v_target_id and s.is_active;
    end if;
    perform public.job_move_check_internal_v1(v_plan,v_dest,v_requested,v_step,v_a);

    -- Recordar el plan ANTES del sí o del no. Lo consumirá el trigger del
    -- movimiento. Las decisiones y las bicis se revierten si falla el resto.
    if v_target_id is distinct from v_prev.status_id then
      perform public.mechanic_job_remember_plan_internal(v_tenant,p_job_id);
    end if;
    v_decisions := public.job_move_decisions_internal_v1(v_tenant,p_job_id,v_inner_key,v_step,v_a);
    if v_a#>>'{intake,kind}' = 'bike' then
      -- El vínculo se crea al convertir la oferta, después de mirar el grupo.
      perform public.job_move_bikes_internal_v1(v_tenant,p_job_id,v_prev.status_id,v_target_id,null);
    end if;
    if v_decisions->>'approval_id' is not null or v_a ? 'change' or v_a->>'quote' = 'known' then
      v_lines := public.job_move_snapshot_internal_v1(v_tenant,p_job_id);
    end if;
    v_notes := public.job_move_notes_internal_v1(v_prev.job_move_facts,v_plan,v_dest,v_a,v_decisions,v_lines);
    update public.mechanic_jobs j set job_move_facts = v_notes
     where j.tenant_id = v_tenant and j.id = p_job_id and j.job_move_facts is distinct from v_notes;

    if (v_decisions->>'status_id')::uuid is distinct from v_target_id then
      v_applied := public.transition_mechanic_job_status_v2(
        p_job_id,v_target_id,v_inner_key,v_a->>'reason',p_reason_note,null,v_step,null,
        (v_decisions->>'status_id')::uuid);
      v_physical_id := (v_applied->>'transition_id')::uuid;
    elsif v_step = 'decline' and v_prev.workflow_kind = 'quotation' and v_prev.job_type = 'quotation'
       and coalesce(v_prev.quotation_status,'pending') <> 'rejected' then
      perform public.transition_mechanic_job_quotation(
        p_job_id,'rejected',coalesce(p_reason_note,'El cliente no aceptó el presupuesto'),
        md5(v_inner_key || ':decline')::uuid);
      v_decisions := v_decisions || '{"declined":true}';
    elsif v_dest in ('FINALIZADO','ENTREGADO') and v_prev.workflow_kind <> 'sale'
       and public.job_accounting_gates_mode(v_tenant) = 'on'
       and not v_decisions ? 'approval_invoice'
       and (v_decisions ? 'approval_id' or v_a->>'payment' in ('collect','only')) then
      -- Abrir el pago no lo registra. Puede faltar el documento si el trabajo
      -- se entregó antes del sí o la confirmación previa quedó pendiente.
      v_gate := public.mechanic_job_invoice_at_finish_internal(v_tenant,p_job_id,v_inner_key);
      if v_gate is not null then v_decisions := v_decisions || jsonb_build_object('approval_invoice',v_gate); end if;
    end if;
    if v_decisions ? 'approval_invoice' then
      v_applied := v_applied || jsonb_build_object('invoice',v_decisions->'approval_invoice');
    end if;
    if v_prev.workflow_kind = 'quotation' and v_decisions ? 'approval_id'
       and v_plan#>>'{facts,approval,id}' is null and coalesce(v_prev.quotation_status,'pending') <> 'approved' then
      v_decisions := v_decisions || '{"first_approval":true}';
    end if;
    perform set_config('vinabike.next_step_' || replace(p_job_id::text,'-',''),'',true);
  end if;

  select j.* into strict v_final_job from public.mechanic_jobs j
   where j.tenant_id = v_tenant and j.id = p_job_id and j.deleted_at is null;
  if not v_under_undo and v_final_job.status_id is distinct from v_target_id then
    raise exception 'job_status_moved';
  end if;
  v_stamp_after := public.job_move_stamp_internal_v1(v_tenant,p_job_id);
  v_changed := v_stamp_after is distinct from v_stamp_before;
  if not v_under_undo and v_changed and v_prev.status_id is not null
      -- Una ficha técnica actualizada queda como constancia permanente.
      and coalesce(v_applied#>'{installed_bike_facts,applied}','[]') = '[]'::jsonb
      and coalesce(v_decisions->>'irreversible','false') <> 'true'
      and coalesce(v_decisions->>'moved','false') <> 'true'
      and (v_physical_id is not null or v_prev.status_id = v_final_job.status_id) then
    v_undo_id := coalesce(v_physical_id,v_receipt_id);
  end if;

  v_response := jsonb_build_object(
    'job_id',p_job_id,'status_id',v_final_job.status_id,'status',v_final_job.status,
    'status_updated_at',v_final_job.status_updated_at,'changed',v_changed,'job',to_jsonb(v_final_job),
    'transition_id',v_undo_id,'status_event_id',v_applied->'id',
    'next_steps',public.mechanic_job_next_steps_v1(array[p_job_id]))
    || (coalesce(v_applied->'response_snapshot','{}'::jsonb) - array[
      'job_id','status_id','status','status_updated_at','changed','job'])
    || case when v_applied ? 'invoice' then jsonb_build_object('invoice',v_applied->'invoice') else '{}'::jsonb end;

  insert into public.mechanic_job_status_transition_events
    (id,tenant_id,job_id,from_status_id,to_status_id,from_legacy_status,to_legacy_status,
     changed,actor_id,operation_key,request_snapshot,response_snapshot)
  values (v_receipt_id,v_tenant,p_job_id,v_prev.status_id,v_final_job.status_id,v_prev.status,v_final_job.status,
          v_changed,v_actor,v_op,v_request,v_response)
  returning * into v_receipt;

  delete from public.job_move_undo_internal u where u.tenant_id = v_tenant and u.job_id = p_job_id;
  if v_undo_id is not null then
    insert into public.job_move_undo_internal
      (tenant_id,job_id,event_id,physical_id,facts_before,bikes_before,decisions,after_stamp)
    values (v_tenant,p_job_id,v_receipt_id,v_physical_id,v_prev.job_move_facts,v_bikes_before,v_decisions,v_stamp_after);
  end if;
  return to_jsonb(v_receipt) || v_response || '{"replay":false}';
end;
$$;

revoke all on function
  public.job_move_review_before_invoice_internal_v1(uuid,uuid),
  public.job_move_stamp_internal_v1(uuid,uuid),
  public.job_move_rank_internal_v1(text),
  public.job_move_group_internal_v1(jsonb,text,text),
  public.job_move_bikes_internal_v1(uuid,uuid,uuid,uuid,uuid),
  public.job_move_destination_internal_v1(jsonb,text,text,jsonb),
  public.job_move_check_internal_v1(jsonb,text,text,text,jsonb),
  public.job_move_notes_internal_v1(jsonb,jsonb,text,jsonb,jsonb,jsonb),
  public.job_move_revert_internal_v1(uuid,uuid,uuid,uuid,uuid,text,text),
  public.transition_mechanic_job_status_v3(uuid,uuid,text,text,text,uuid,text,text,uuid,jsonb,numeric)
  from public, anon, authenticated, service_role;
grant execute on function public.transition_mechanic_job_status_v3(
  uuid,uuid,text,text,text,uuid,text,text,uuid,jsonb,numeric) to authenticated, service_role;

comment on function public.transition_mechanic_job_status_v3(
  uuid,uuid,text,text,text,uuid,text,text,uuid,jsonb,numeric) is
  'Movimiento de Trabajos para sesiones del taller con job_move_mode en on. Un recibo de la solicitud completa y hasta diez minutos para deshacer la última orden reversible intacta.';

commit;
