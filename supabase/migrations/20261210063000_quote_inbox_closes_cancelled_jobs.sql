-- La bandeja de cotizaciones decide «cancelado» como «Trabajos activos»
-- (inspección nocturna, 2026-12-10, área 4: presupuestos y cotizaciones).
--
-- La parte del taller de customer_quote_inbox_v1 no miraba el estado del
-- trabajo: un presupuesto suelto cancelado seguía como «Ofrecida» o
-- «Vencida», y uno convertido y después cancelado, como «Aceptada». La
-- regla de activos (workshop_active_jobs_internal_v1) ya lo saca por el
-- estado viejo CANCELADO. Ahora la bandeja lo muestra «Anulada»
-- ('cancelled', el mismo estado de una cotización web anulada) y sin
-- vencimiento. Hoy no cambia ninguna cifra (0 de 5 filas del taller); deja
-- de haber dos definiciones.
--
-- Sólo lectura interna del ERP: no toca lo que recibe el cliente.
-- Volver atrás: supabase/manual_checks/recovery/rollback_20261210063000_quote_inbox_closes_cancelled_jobs.sql

CREATE OR REPLACE FUNCTION public.customer_quote_inbox_v1(p_tenant_id uuid, p_status text DEFAULT NULL::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public.customer_quote_assert_staff_internal(p_tenant_id);
  return (
    with web as (
      select q.id, q.quote_number as number, q.status, q.source,
             q.customer_name as "customerName",
             q.notify_email as "notifyEmail", q.notify_whatsapp as "notifyWhatsapp",
             q.requested_at as "requestedAt", q.updated_at as "updatedAt",
             q.expires_at as "expiresAt",
             (select count(*) from public.customer_quote_lines l where l.quote_id = q.id) as lines,
             (select o.total from public.customer_quote_offers o where o.id = q.current_offer_id) as total,
             (select count(*) from public.customer_quote_supplier_tasks t
               where t.quote_id = q.id and t.status = 'open') as "openTasks",
             (select min(t.due_at) from public.customer_quote_supplier_tasks t
               where t.quote_id = q.id and t.status = 'open') as "nextDueAt",
             false as converted,
             (select o.order_number from public.online_orders o
               where o.id = q.online_order_id and o.tenant_id = q.tenant_id) as "orderNumber",
             case when q.online_order_id is not null
                  then public.customer_quote_order_waiting_internal(q.online_order_id) end as "orderWaiting"
        from public.customer_quotes q
       where q.tenant_id = p_tenant_id
    ),
    workshop_jobs as (
      select j.id, j.tenant_id, j.customer_id, j.job_number, j.workflow_kind,
             j.quotation_status, j.quotation_valid_until, j.total_cost,
             j.created_at, j.updated_at,
             -- Cancelado con la regla de «Trabajos activos»
             -- (workshop_active_jobs_internal_v1): el estado viejo.
             upper(coalesce(j.status, '')) = 'CANCELADO' as is_cancelled,
             (select count(*) from public.mechanic_job_items i
               where i.job_id = j.id and i.tenant_id = j.tenant_id) as item_count
        from public.mechanic_jobs j
       where j.tenant_id = p_tenant_id
         and j.deleted_at is null
         and j.archive_reason is null
         and (
           (j.workflow_kind = 'quotation' and j.intake_kind is distinct from 'bike')
           or exists (
             select 1 from public.mechanic_job_mode_events e
              where e.tenant_id = j.tenant_id and e.job_id = j.id
                and e.event_type = 'converted_to_billable'
                and e.from_workflow_kind = 'quotation'
                and e.from_intake_kind is distinct from 'bike'
           )
         )
    ),
    workshop as (
      select w.id, w.job_number as number,
             case
               when w.is_cancelled then 'cancelled'
               when w.workflow_kind is distinct from 'quotation' then 'accepted'
               when w.quotation_status = 'approved' then 'accepted'
               when w.quotation_status = 'rejected' then 'rejected'
               when w.quotation_status = 'expired' then 'expired'
               when w.quotation_valid_until < now() then 'expired'
               when w.item_count = 0 then 'confirming'
               else 'offered'
             end as status,
             'workshop'::text as source,
             coalesce(nullif(btrim(c.name), ''), 'Sin cliente') as "customerName",
             null::boolean as "notifyEmail", null::boolean as "notifyWhatsapp",
             w.created_at as "requestedAt", w.updated_at as "updatedAt",
             case when w.workflow_kind = 'quotation' and w.quotation_status = 'pending'
                  and not w.is_cancelled
                  then w.quotation_valid_until end as "expiresAt",
             w.item_count as lines,
             w.total_cost as total,
             0::bigint as "openTasks",
             null::timestamptz as "nextDueAt",
             (w.workflow_kind is distinct from 'quotation') as converted,
             null::text as "orderNumber",
             null::boolean as "orderWaiting"
        from workshop_jobs w
        left join public.customers c on c.id = w.customer_id and c.tenant_id = w.tenant_id
    ),
    all_quotes as (
      select * from web
      union all
      select * from workshop
    )
    select jsonb_build_object(
      'counts', (
        select coalesce(jsonb_object_agg(s.status, s.n), '{}'::jsonb)
          from (select a.status, count(*) as n from all_quotes a group by a.status) s
      ),
      'quotes', coalesce((
        select jsonb_agg(to_jsonb(r) order by r."updatedAt" desc)
          from (
            select a.* from all_quotes a
             where p_status is null or a.status = p_status
             order by a."updatedAt" desc
             limit greatest(1, least(coalesce(p_limit, 50), 200))
            offset greatest(0, coalesce(p_offset, 0))
          ) r
      ), '[]'::jsonb)
    )
  );
end;
$function$;
