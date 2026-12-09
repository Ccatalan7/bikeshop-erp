-- Vuelta atrás de 20261207210000 (B6.4 en sombra). Quita los siete
-- disparadores y sus funciones, la mirada y el interruptor; devuelve
-- `mechanic_job_line_stock_v1` a su definición de producción del 2026-12-07
-- (pg_get_functiondef, antes de la migración) y después quita las dos reglas.
--
-- El registro `mechanic_job_parts_waits` se queda con lo anotado: es lo que
-- midió la sombra. Ningún estado ni stock se movió, así que no hay nada que
-- revertir en el taller ni en la contabilidad.

drop trigger if exists zz_products_parts_wait on public.products;
drop trigger if exists zz_mechanic_jobs_parts_wait on public.mechanic_jobs;
drop trigger if exists zz_mechanic_job_status_transitions_parts_wait on public.mechanic_job_status_transitions;
drop trigger if exists zz_mechanic_job_approvals_parts_wait on public.mechanic_job_approvals;
drop trigger if exists zz_mechanic_job_items_parts_wait_insert on public.mechanic_job_items;
drop trigger if exists zz_mechanic_job_items_parts_wait_update on public.mechanic_job_items;
drop trigger if exists zz_mechanic_job_items_parts_wait_delete on public.mechanic_job_items;
drop function if exists public.products_parts_wait_shadow();
drop function if exists public.mechanic_jobs_parts_wait_shadow();
drop function if exists public.mechanic_job_status_transitions_parts_wait_shadow();
drop function if exists public.mechanic_job_approvals_parts_wait_shadow();
drop function if exists public.mechanic_job_items_parts_wait_shadow();
drop function if exists public.mechanic_job_parts_wait_evaluate_internal(uuid, uuid, text);
drop function if exists public.job_parts_wait_skip_internal();
drop function if exists public.job_parts_wait_set_mode_v1(text);
drop function if exists public.job_parts_wait_mode_v1();
drop function if exists public.job_parts_wait_mode(uuid);

CREATE OR REPLACE FUNCTION public.mechanic_job_line_stock_v1(p_job_id uuid)
 RETURNS TABLE(item_id uuid, product_id uuid, quantity numeric, on_hand numeric, other_jobs_quantity numeric, other_job_numbers text[], online_reserved numeric, available numeric, job_holds boolean)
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
  lines as (
    select i.id, i.product_id, i.quantity, p.stock_quantity
    from public.mechanic_job_items i
    join job on job.tenant_id = i.tenant_id and job.id = i.job_id
    join public.products p
      on p.id = i.product_id
     and p.tenant_id = i.tenant_id
    where i.item_type = 'product'
      and coalesce(p.track_stock, true)
      and not coalesce(p.is_service, false)
      and not coalesce(p.is_set, false)
      and coalesce(p.product_type, 'product') <> 'service'
  ),
  products_in_job as (
    select distinct lines.product_id from lines
  ),
  -- Los trabajos abiertos que apartan sus repuestos: el que se mira y los
  -- que piden alguno de sus repuestos.
  holding_jobs as (
    select candidate.id, candidate.job_number
    from public.mechanic_jobs candidate
    join job on job.tenant_id = candidate.tenant_id
    left join public.job_statuses status
      on status.id = candidate.status_id
     and status.tenant_id = candidate.tenant_id
    where candidate.deleted_at is null
      and candidate.invoice_id is null
      and coalesce(status.stage, 'taller') <> 'cerrado'
      and not (
        candidate.workflow_kind = 'quotation'
        and coalesce(candidate.quotation_status, 'pending') in ('rejected', 'expired')
      )
      and (
        candidate.workflow_kind <> 'quotation'
        or coalesce(status.stage, 'taller') in ('taller', 'para_retirar')
        or candidate.quotation_status = 'approved'
        or exists (
          select 1
          from public.mechanic_job_approvals approval
          where approval.tenant_id = candidate.tenant_id
            and approval.job_id = candidate.id
            and approval.undone_at is null
        )
      )
      and (
        candidate.id = job.id
        or exists (
          select 1
          from public.mechanic_job_items wanted
          where wanted.tenant_id = candidate.tenant_id
            and wanted.job_id = candidate.id
            and wanted.item_type = 'product'
            and wanted.product_id in (select products_in_job.product_id from products_in_job)
        )
      )
  ),
  other_demand as (
    select
      i.product_id,
      sum(i.quantity) as quantity,
      array_agg(distinct holding.job_number order by holding.job_number) as job_numbers
    from public.mechanic_job_items i
    join job on job.tenant_id = i.tenant_id
    join holding_jobs holding on holding.id = i.job_id
    where i.product_id in (select products_in_job.product_id from products_in_job)
      and i.item_type = 'product'
      and holding.id <> job.id
    group by i.product_id
  ),
  online as (
    select reservation.product_id, sum(reservation.quantity) as quantity
    from public.online_order_inventory_reservations reservation
    join job on job.tenant_id = reservation.tenant_id
    where reservation.product_id in (select products_in_job.product_id from products_in_job)
      and reservation.state = 'active'
      and reservation.expires_at > clock_timestamp()
    group by reservation.product_id
  )
  select
    lines.id,
    lines.product_id,
    lines.quantity,
    coalesce(lines.stock_quantity, 0)::numeric,
    coalesce(other_demand.quantity, 0),
    coalesce(other_demand.job_numbers, array[]::text[]),
    coalesce(online.quantity, 0)::numeric,
    coalesce(lines.stock_quantity, 0)
      - coalesce(other_demand.quantity, 0)
      - coalesce(online.quantity, 0),
    exists (select 1 from holding_jobs, job where holding_jobs.id = job.id)
  from lines
  left join other_demand on other_demand.product_id = lines.product_id
  left join online on online.product_id = lines.product_id
$function$

;

drop function if exists public.mechanic_job_holds_parts(timestamptz, uuid, text, text, text, boolean);
drop function if exists public.product_counts_job_stock(boolean, boolean, boolean, text);
