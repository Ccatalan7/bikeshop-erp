-- El buscador de bicicletas encuentra también por lo que el taller ya le puso:
-- «rotor», «piñón de 7», «horquilla suntour» (R-160). Una lectura para todas las
-- bicis, con los nombres de cada trabajo. No escribe ni deduce nada en la ficha.
begin;
set local lock_timeout = '5s';

create or replace function public.bike_job_parts_v1()
returns jsonb
language plpgsql
stable
security invoker
set search_path = pg_catalog, public
as $$
declare
  shop uuid := public.user_tenant_id();
begin
  if shop is null or auth.uid() is null then
    raise insufficient_privilege using message = 'Se requiere un taller activo';
  end if;
  return (
    with job_bikes as (
      select b.job_id, count(*) as bikes, (array_agg(b.bike_id))[1] as only_bike
        from public.mechanic_job_bikes b
       where b.tenant_id = shop
       group by b.job_id
    ), named as (
      -- Una línea de General es de la bici del trabajo cuando hay una sola.
      -- Con dos o más no se sabe de cuál es, y no se le anota a ninguna.
      select distinct j.id as job_id, btrim(i.product_name) as part,
             coalesce(own.bike_id,
                      case when jobs.bikes = 1 then jobs.only_bike
                           when jobs.bikes is null then j.bike_id end) as bike_id
        from public.mechanic_job_items i
        join public.mechanic_jobs j
          on j.tenant_id = shop and j.id = i.job_id and j.deleted_at is null
        left join public.mechanic_job_bikes own
          on own.tenant_id = shop and own.id = i.job_bike_id and own.job_id = i.job_id
        left join job_bikes jobs on jobs.job_id = i.job_id
       where i.tenant_id = shop and btrim(i.product_name) <> ''
    ), per_job as (
      select bike_id, job_id, jsonb_agg(part order by part) as parts
        from named
       where bike_id is not null
       group by bike_id, job_id
    ), per_bike as (
      select bike_id, jsonb_object_agg(job_id, parts) as jobs
        from per_job
       group by bike_id
    )
    -- Una sola fila: la API corta las listas largas sin avisar.
    select coalesce(jsonb_object_agg(bike_id, jobs), '{}'::jsonb) from per_bike
  );
end
$$;

revoke all on function public.bike_job_parts_v1() from public, anon;
grant execute on function public.bike_job_parts_v1() to authenticated;
notify pgrst, 'reload schema';
commit;
