-- Lo que le falta a un trabajo ya facturado también se sigue (2026-12-31, R-368).
--
-- La factura saca los repuestos del stock al confirmarse. Con un abono eso pasa antes
-- de terminar, y `job_parts_lines_internal` dejaba fuera el trabajo: lo que no había
-- quedaba con el stock bajo cero, la falta ya anotada se borraba sola («Salió del
-- trabajo») y nadie lo pedía. Es el peor caso: el cliente ya pagó y está esperando.
-- En cuatro meses, 19 trabajos se facturaron antes de terminar y a 8 les faltaba algo.
--
-- Desde aquí un trabajo que sigue en el taller se mira igual, facturado o no. Lo que
-- su factura ya sacó se le devuelve a la cuenta, para no restarlo dos veces, y su
-- `wanted` es sólo lo que todavía no sale de la bodega.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.job_parts_lines_internal(p_tenant_id uuid)
returns table (job_id uuid, product_id uuid, name text, wanted numeric, short numeric, since timestamptz)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  with going as (
    select job.id, job.created_at, coalesce(yes.at, job.created_at) as since, public.job_is_test_internal(job) as test,
           -- Un borrador todavía no descuenta stock.
           case when invoice.status <> 'draft' then invoice.id end as billed
      from public.mechanic_jobs job
      left join public.job_statuses status on status.id = job.status_id and status.tenant_id = job.tenant_id
      left join public.sales_invoices invoice on invoice.id = job.invoice_id and invoice.tenant_id = job.tenant_id
      left join lateral (
        select min(approval.approved_at) as at from public.mechanic_job_approvals approval
         where approval.tenant_id = job.tenant_id and approval.job_id = job.id and approval.undone_at is null) yes on true
     where job.tenant_id = p_tenant_id and job.workflow_kind <> 'sale'
       and coalesce(status.stage, 'taller') not in ('para_retirar', 'cerrado')
       and (yes.at is not null or status.stage = 'taller')
       and public.mechanic_job_holds_parts(
             job.deleted_at, null, status.stage, job.workflow_kind, job.quotation_status, yes.at is not null)
  ), wanted as (
    select going.id as job_id, item.product_id, sum(item.quantity) as wanted, going.since, going.created_at, going.test
      from going
      join public.mechanic_job_items item on item.tenant_id = p_tenant_id and item.job_id = going.id
       and item.item_type = 'product' and item.product_id is not null and item.quantity > 0
     group by going.id, item.product_id, going.since, going.created_at, going.test
    union all
    -- Lo que alguien anotó a mano y no es una línea del trabajo.
    select going.id, need.product_id, sum(need.quantity), going.since, going.created_at, going.test
      from going
      join public.supply_needs need on need.tenant_id = p_tenant_id and need.mechanic_job_id = going.id
       and need.created_by is not null and need.product_id is not null
       and need.supply_state in ('open', 'committed', 'in_purchase', 'received')
     where not exists (select 1 from public.mechanic_job_items item
                        where item.tenant_id = p_tenant_id and item.job_id = going.id and item.product_id = need.product_id)
     group by going.id, need.product_id, going.since, going.created_at, going.test
  ), keyed as (
    select wanted.*, product.name, public.job_part_key_internal(p_tenant_id, wanted.product_id) as what
      from wanted
      join public.products product on product.id = wanted.product_id and product.tenant_id = p_tenant_id
     where public.product_counts_job_stock(product.track_stock, product.is_service, product.is_set, product.product_type)
       and coalesce(product.purchase_treatment, 'inventory') = 'inventory'
  ), taken as (
    -- Lo que la factura de cada trabajo ya sacó, menos lo que se devolvió.
    select going.id as job_id, movement.product_id, -sum(movement.quantity) as units
      from going
      join public.stock_movements movement on movement.tenant_id = p_tenant_id
       and movement.source_document_type = 'sales_invoice' and movement.source_document_id = going.billed
     group by going.id, movement.product_id
  ), stock as (
    -- Lo que hay de eso, sumando las marcas que sirven igual. Un saldo bajo cero es
    -- una que se puso y se anotó como otra: también resta.
    select each.what, sum(product.stock_quantity - coalesce(reserved.units, 0) + coalesce(taken.units, 0)) as units
      from (select distinct keyed.what from keyed) each
      join lateral (
        select member.product_id from public.stock_need_products member
         where member.tenant_id = p_tenant_id and member.need_key = each.what
        union
        select keyed.product_id from keyed where keyed.what = each.what) same on true
      join public.products product on product.id = same.product_id and product.tenant_id = p_tenant_id
      left join (select each_job.product_id, sum(each_job.units) as units from taken each_job group by each_job.product_id) taken
        on taken.product_id = product.id
      left join lateral (
        select sum(reservation.quantity) as units from public.online_order_inventory_reservations reservation
         where reservation.tenant_id = p_tenant_id and reservation.product_id = product.id
           and reservation.state = 'active' and reservation.expires_at > clock_timestamp()) reserved on true
     group by each.what
  ), queued as (
    select keyed.*, sum(keyed.wanted) over (partition by keyed.what order by keyed.test, keyed.since, keyed.created_at, keyed.job_id, keyed.product_id
                                            rows between unbounded preceding and current row) as upto
      from keyed
  ), missing as (
    select queued.*, least(queued.wanted, greatest(0, queued.upto - greatest(coalesce(stock.units, 0), 0))) as short
      from queued left join stock on stock.what = queued.what
  )
  select missing.job_id, missing.product_id, missing.name,
         greatest(missing.wanted - coalesce(mine.units, 0), missing.short), missing.short, missing.since
    from missing
    left join taken mine on mine.job_id = missing.job_id and mine.product_id = missing.product_id
$function$;

revoke all on function public.job_parts_lines_internal(uuid) from public, anon, authenticated;

commit;
