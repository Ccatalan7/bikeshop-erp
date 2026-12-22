-- Sólo lectura, después de 20261222233000.
with conditions as materialized (
  select condition.*
    from public.tenants tenant
    cross join lateral public.bike_condition_internal(tenant.id, array(select bike.id from public.bikes bike where bike.tenant_id = tenant.id)) condition
)
select 1 / (case when
    not exists (
      select from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('bike_findings_internal', 'bike_condition_internal')
         and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute')))
    and not exists (select from conditions where (status = 'ok') <> (note is null) or note ~ 'Servicio guiado')
    -- «Mantención de cambio» y «Mantención Full» sueltan las piolas duras.
    and not exists (
      select from conditions c join public.mechanic_jobs j on j.id = c.job_id
       where c.note ~ 'Piolas de cambio: duras' and j.status in ('FINALIZADO', 'ENTREGADO')
         and exists (select from public.mechanic_job_items i where i.job_id = j.id and i.item_type = 'service' and i.job_bike_id is not null
                        and i.product_name ~* 'mantenci[oó]n (de cambio|full)'
                        and i.job_bike_id = (select jb.id from public.mechanic_job_bikes jb where jb.job_id = j.id and jb.bike_id = c.bike_id limit 1)))
  then 1 else 0 end) as cada_arreglo_cierra_lo_suyo,
  (select count(*) from conditions where status = 'critical') as criticos,
  (select count(*) from conditions where status = 'attention') as en_atencion;
