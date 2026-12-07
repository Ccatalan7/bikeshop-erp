-- B3.4, segunda parte: sólo apartan los trabajos que siguen adelante.
--
-- Leída en producción el 2026-12-07, la primera versión
-- (20261207150000) contaba como pedido todo trabajo abierto sin factura. Un
-- presupuesto rechazado en julio, que seguía en «Presupuesto», le quitaba
-- la única unidad a un trabajo de octubre, y la línea de ese trabajo decía
-- «también en» el número rechazado. Un presupuesto pendiente en recepción
-- tampoco pide nada todavía: el cliente no ha dicho que sí.
--
-- Aparta sus repuestos un trabajo abierto (sin factura, fuera de cerrado)
-- que sigue adelante:
--   - un servicio, una garantía o una venta (no es presupuesto);
--   - un presupuesto en el taller o para retirar, aunque el sí no esté
--     anotado (así entra hoy la mayoría);
--   - un presupuesto con el sí: una aprobación vigente o la casilla aprobada.
-- Un presupuesto rechazado o vencido nunca aparta.
--
-- Se cuenta por trabajo: una línea agregada después del sí, todavía sin
-- aprobar, ya cuenta para los demás. Es una lectura que avisa, y avisar de
-- más es mejor que vender lo que un trabajo espera.
--
-- job_holds dice si el trabajo que se mira aparta sus repuestos: con eso la
-- app dice «Apartado» en una línea de un servicio, o de un presupuesto que
-- ya está en el taller, y no sólo en la aprobada.
--
-- La función cambia su tabla de salida, así que se borra y se crea de nuevo.
-- Ninguna versión publicada de la app la usa todavía (sale en la 1.0.87).

drop function if exists public.mechanic_job_line_stock_v1(uuid);

create function public.mechanic_job_line_stock_v1(p_job_id uuid)
returns table (
  item_id uuid,
  product_id uuid,
  quantity numeric,
  on_hand numeric,
  other_jobs_quantity numeric,
  other_job_numbers text[],
  online_reserved numeric,
  available numeric,
  job_holds boolean
)
language sql
stable
security invoker
set search_path = public, pg_temp
as $$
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
$$;

comment on function public.mechanic_job_line_stock_v1(uuid) is
  'B3.4: el stock de cada repuesto del trabajo, lo que apartan los otros trabajos que siguen adelante y los pedidos web, y si este trabajo aparta los suyos. Sólo lee; nunca frena una venta.';

revoke all on function public.mechanic_job_line_stock_v1(uuid) from public, anon;
grant execute on function public.mechanic_job_line_stock_v1(uuid) to authenticated;
