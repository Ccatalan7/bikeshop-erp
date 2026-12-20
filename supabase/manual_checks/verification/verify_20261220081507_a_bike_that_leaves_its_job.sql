-- 20261220081507: una bici que sale de un trabajo no se pierde.
select 1 / (case when
  -- Lo nuevo existe y no se llama desde afuera; el formulario sigue abierto al taller.
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('job_request_scope_internal', 'bikes_without_a_job_internal', 'agent_today_bikes_internal')) = 3
  and not exists (
    select 1 from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
     where p.pronamespace = 'public'::regnamespace
       and p.proname in ('job_request_scope_internal', 'bikes_without_a_job_internal', 'agent_today_bikes_internal', 'job_request_gaps_saved_internal')
       and has_function_privilege(r, p.oid, 'execute'))
  and has_function_privilege('authenticated', 'public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)', 'execute')
  and not has_function_privilege('anon', 'public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)', 'execute')
  and to_regclass('public.mechanic_job_line_saves_bikes_left_idx') is not null
  -- «Hoy» la pide.
  and position('''bikes''' in pg_get_functiondef('public.agent_today_list_internal(uuid,uuid,timestamptz)'::regprocedure)) > 0
then 1 else 0 end) as piezas;

-- Un pedido se pregunta una sola vez por trabajo: ningún trabajo trae dos veces lo mismo con el mismo texto.
select 1 / (case when not exists (
  select 1 from public.tenants tenant
    cross join lateral public.job_request_scope_internal(tenant.id, array(
      select job_bike.job_id from public.mechanic_job_bikes job_bike
       where job_bike.tenant_id = tenant.id group by job_bike.job_id having count(*) > 1)) scope
   where scope.first
   group by tenant.id, scope.job_id, lower(btrim(regexp_replace(scope.request, '\s+', ' ', 'g')))
  having count(*) > 1) then 1 else 0 end) as un_pedido_una_vez;

-- Lo de una bici que ya no está en un trabajo no sale como «para después» en sus papeles.
select 1 / (case when not exists (
  select 1 from (select distinct away.tenant_id, away.job_id from public.mechanic_job_declined_items away
                  where away.job_bike_id is not null and away.restored_at is null
                    and not exists (select 1 from public.mechanic_job_bikes still where still.id = away.job_bike_id)) departed
    join public.mechanic_jobs job on job.id = departed.job_id and job.tenant_id = departed.tenant_id and job.deleted_at is null
    cross join lateral public.bike_pending_work_internal(departed.tenant_id, array(
      select here.bike_id from public.mechanic_job_bikes here where here.job_id = job.id), job.id) pending
    join public.mechanic_job_declined_items away on away.id = pending.declined_id
   where not exists (select 1 from public.mechanic_job_bikes still where still.id = away.job_bike_id)
     and not away.bike_id = any (array(select here.bike_id from public.mechanic_job_bikes here where here.job_id = job.id)))
then 1 else 0 end) as se_fue_con_ella;

-- Y toda bici que «Hoy» muestra suelta está de verdad sin trabajo.
select 1 / (case when not exists (
  select 1 from public.tenants tenant
    cross join lateral public.bikes_without_a_job_internal(tenant.id, now()) loose
    join public.mechanic_job_bikes here on here.tenant_id = tenant.id and here.bike_id = loose.bike_id
    join public.mechanic_jobs job on job.id = here.job_id and job.deleted_at is null
   where job.id = loose.job_id or job.created_at > loose.left_at) then 1 else 0 end) as sueltas_de_verdad;
