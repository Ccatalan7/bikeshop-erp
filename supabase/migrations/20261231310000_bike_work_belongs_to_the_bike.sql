-- Trabajo de la bici que quedó en General, y bicis con un estado viejo.
--
-- 1. Al elegir la bici después de escribir las líneas, el formulario las mandaba
--    todas a General, que es lo que el cliente compra aparte. Medido el
--    2026-12-30: desde octubre, ocho líneas en cuatro trabajos de una sola bici,
--    las ocho trabajo de la bici, y ni su ficha ni su historia lo sabían. El
--    formulario ya las reparte; aquí se corrigen los trabajos vigentes, con el
--    mismo criterio de 20261001200000: servicios, «Componentes» y «Servicio» van
--    a la única bici; accesorios se quedan. No cambia ningún precio, total ni
--    factura.
-- 2. R-43: hasta el 2026-12-17 el estado de cada bici se escribía sin el comando
--    del trabajo. Desde entonces se mueven juntos, y quedaron siete bicis de
--    trabajos entregados que decían «Comenzar», «Esperando aprobación» o
--    «Terminado». Toman el de su trabajo; con una sola bici, ninguno, como hace
--    `job_move_bikes_internal_v1`.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

do $repair$
declare
  v_lines integer;
  v_bikes integer;
begin
  -- La guardia de lo facturado protege precios y piezas; aquí sólo cambia de qué
  -- bici es la línea.
  perform set_config('app.syncing_invoice_to_job', 'true', true);

  create temporary table bike_work_in_general on commit drop as
  select line.id as line_id, line.tenant_id, only_bike.id as job_bike_id
    from public.mechanic_job_items line
    join public.mechanic_jobs job
      on job.id = line.job_id and job.tenant_id = line.tenant_id
    join lateral (
      select min(own.id::text)::uuid as id
        from public.mechanic_job_bikes own
       where own.job_id = job.id and own.tenant_id = job.tenant_id
      having count(*) = 1) only_bike on true
   where line.job_bike_id is null
     and job.deleted_at is null
     and job.status <> 'CANCELADO'
     and not (job.workflow_kind = 'quotation'
              and coalesce(job.quotation_status, 'pending') <> 'pending')
     and (line.item_type = 'service' or exists (
           select 1
             from public.products product
             join public.product_categories category
               on category.id = product.category_id
              and category.tenant_id = product.tenant_id
            where product.id = coalesce(line.product_id, line.service_product_id)
              and product.tenant_id = line.tenant_id
              and split_part(category.full_path, ' / ', 1) in ('Componentes', 'Servicio')));

  update public.mechanic_job_items line
     set job_bike_id = due.job_bike_id
    from bike_work_in_general due
   where line.id = due.line_id and line.tenant_id = due.tenant_id;
  get diagnostics v_lines = row_count;

  update public.mechanic_job_bikes own
     set parts_cost = total.parts, labor_cost = total.labor,
         subtotal = total.parts + total.labor, updated_at = clock_timestamp()
    from (
      select line.job_bike_id, line.tenant_id,
             coalesce(sum(line.total_price) filter (
               where public.job_line_cost_bucket(line.item_type) = 'parts'), 0) as parts,
             coalesce(sum(line.total_price) filter (
               where public.job_line_cost_bucket(line.item_type) = 'labor'), 0) as labor
        from public.mechanic_job_items line
       where line.job_bike_id in (select due.job_bike_id from bike_work_in_general due)
       group by line.job_bike_id, line.tenant_id) total
   where own.id = total.job_bike_id and own.tenant_id = total.tenant_id;

  perform set_config('app.syncing_invoice_to_job', '', true);

  update public.mechanic_job_bikes own
     set status_id = case when siblings.n = 1 then null else job.status_id end,
         updated_at = clock_timestamp()
    from public.mechanic_jobs job
    cross join lateral (
      select count(*) as n from public.mechanic_job_bikes other
       where other.job_id = job.id and other.tenant_id = job.tenant_id) siblings
   where job.id = own.job_id and job.tenant_id = own.tenant_id
     and job.deleted_at is null
     and own.status_id is distinct from job.status_id
     and own.status_id is not null
     and public.mechanic_job_resolves_delivery(job.status, job.status_id);
  get diagnostics v_bikes = row_count;

  raise notice 'Líneas a su bici: %. Bicis con el estado de su trabajo: %.', v_lines, v_bikes;
end;
$repair$;

commit;
