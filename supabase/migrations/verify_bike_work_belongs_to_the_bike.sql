-- Falla antes de 20261231310000 y pasa después.
select 1 / (case when not exists (
  select 1
    from public.mechanic_job_items line
    join public.mechanic_jobs job on job.id = line.job_id and job.tenant_id = line.tenant_id
    left join public.products product
      on product.id = coalesce(line.product_id, line.service_product_id) and product.tenant_id = line.tenant_id
    left join public.product_categories category
      on category.id = product.category_id and category.tenant_id = product.tenant_id
   where line.job_bike_id is null
     and job.deleted_at is null
     and job.status <> 'CANCELADO'
     and not (job.workflow_kind = 'quotation' and coalesce(job.quotation_status, 'pending') <> 'pending')
     and (select count(*) from public.mechanic_job_bikes own
           where own.job_id = job.id and own.tenant_id = job.tenant_id) = 1
     and (line.item_type = 'service'
          or split_part(category.full_path, ' / ', 1) in ('Componentes', 'Servicio'))
) then 1 else 0 end) as bike_work_is_on_its_bike;

select 1 / (case when not exists (
  select 1
    from public.mechanic_job_bikes own
    join public.mechanic_jobs job on job.id = own.job_id and job.tenant_id = own.tenant_id
   where job.deleted_at is null
     and own.status_id is not null
     and own.status_id is distinct from job.status_id
     and public.mechanic_job_resolves_delivery(job.status, job.status_id)
) then 1 else 0 end) as a_delivered_bike_says_its_job_status;
