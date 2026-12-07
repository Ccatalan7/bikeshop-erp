-- B3.4 del plan del ciclo del trabajo (docs/architecture/ciclo-del-trabajo-por-etapas.md):
-- cada repuesto del trabajo dice su stock y si está apartado.
--
-- Medido el 2026-12-07: 15 productos estaban pedidos por trabajos abiertos;
-- en 3 lo pedido superaba el stock y 4 los pedían dos trabajos a la vez.
-- La línea no lo decía, y el mesón podía vender lo que un trabajo aprobado
-- esperaba.
--
-- El apartado es una lectura, no un candado: workshop_inventory_commitments
-- (que nunca se usó) cuenta en la guardia de saldo del producto y frenaría
-- una venta del mesón, y una regla nunca detiene un trabajo («Riguroso,
-- nunca rígido»). Esta lectura calcula, por línea de repuesto, el stock de
-- hoy, lo que piden los otros trabajos abiertos (sin factura) y los pedidos
-- web apartados, y lo que queda para esta línea. Como se calcula, un
-- reemplazo suelta el anterior y toma el nuevo solo. El stock sale con la
-- factura, como siempre.

create or replace function public.mechanic_job_line_stock_v1(p_job_id uuid)
returns table (
  item_id uuid,
  product_id uuid,
  quantity numeric,
  on_hand numeric,
  other_jobs_quantity numeric,
  other_job_numbers text[],
  online_reserved numeric,
  available numeric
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
  other_demand as (
    select
      i.product_id,
      sum(i.quantity) as quantity,
      array_agg(distinct other.job_number order by other.job_number) as job_numbers
    from public.mechanic_job_items i
    join job on job.tenant_id = i.tenant_id
    join public.mechanic_jobs other
      on other.id = i.job_id
     and other.tenant_id = i.tenant_id
    left join public.job_statuses status
      on status.id = other.status_id
    where i.product_id in (select products_in_job.product_id from products_in_job)
      and i.item_type = 'product'
      and other.id <> job.id
      and other.deleted_at is null
      and other.invoice_id is null
      and coalesce(status.stage, 'taller') <> 'cerrado'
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
      - coalesce(online.quantity, 0)
  from lines
  left join other_demand on other_demand.product_id = lines.product_id
  left join online on online.product_id = lines.product_id
$$;

revoke all on function public.mechanic_job_line_stock_v1(uuid) from public, anon;
grant execute on function public.mechanic_job_line_stock_v1(uuid) to authenticated;
