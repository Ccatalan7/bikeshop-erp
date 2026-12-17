-- Lo que se saca de un trabajo queda pendiente en la bicicleta (20261217110000).
select 1 / case when not exists (
    select 1 from unnest(array['bike_pending_work_internal(uuid,uuid[],uuid)', 'mechanic_job_items_keep_what_left()',
             'job_line_part_internal(text,text,text,text)', 'job_line_kind_internal(uuid,uuid,text,text,text)',
             'job_line_short_name_internal(boolean,text,text)', 'job_sheet_piece_reason_internal(text,jsonb)',
             'job_line_sheet_reason_internal(text,text,boolean,text,jsonb)',
             'job_line_same_work_internal(uuid,boolean,text,text,text,uuid,boolean,text,text,text,boolean)']) f
     cross join unnest(array['anon', 'authenticated', 'service_role']) r
     where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
  then 1 else 0 end as still_internal;
select 1 / case when has_function_privilege('authenticated', 'public.bike_pending_work_v1(uuid[],uuid)', 'execute')
    and has_function_privilege('authenticated', 'public.dismiss_bike_pending_work_v1(uuid,uuid,boolean)', 'execute')
    and not has_function_privilege('anon', 'public.bike_pending_work_v1(uuid[],uuid)', 'execute')
    and not has_function_privilege('anon', 'public.dismiss_bike_pending_work_v1(uuid,uuid,boolean)', 'execute')
  then 1 else 0 end as the_team_reads_and_dismisses;
select 1 / case when exists (
    select 1 from pg_trigger where tgrelid = 'public.mechanic_job_items'::regclass
       and tgname = 'zz_mechanic_job_items_keep_what_left' and tgenabled = 'O')
  then 1 else 0 end as what_leaves_is_kept;
-- Lo que se guardó es del mismo taller que su trabajo.
select 1 / case when not exists (
    select 1 from public.mechanic_job_declined_items line
      join public.mechanic_jobs job on job.id = line.job_id where job.tenant_id <> line.tenant_id)
  then 1 else 0 end as each_in_its_shop;
-- La regla se lee para todas las bicis que dejaron algo, sin repetir una línea ni mostrar
-- lo que sigue puesto en un trabajo que no se canceló.
select 1 / case when not exists (
    select 1 from public.tenants t
     cross join lateral public.bike_pending_work_internal(t.id, array(
       select distinct line.bike_id from public.mechanic_job_declined_items line
        where line.tenant_id = t.id and line.bike_id is not null)) w
     where t.is_active
     group by t.id, w.item_id, w.declined_id
    having count(*) > 1 or bool_or(w.total is null or w.total <= 0)
        or (w.declined_id is null and not bool_or(exists (
             select 1 from public.mechanic_jobs job where job.id = w.job_id
                and not public.mechanic_job_resolves_delivery(job.status, job.status_id)))))
  then 1 else 0 end as the_rule_reads;
