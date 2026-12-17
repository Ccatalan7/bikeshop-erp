-- Una visita que ya pasó sale de «Hoy» (20261217080000).
select 1 / case when not exists (
    select 1 from unnest(array['agent_today_work_internal(uuid,uuid,timestamptz)', 'agent_today_visit_internal(jsonb,timestamptz,text)']) f
     cross join unnest(array['anon', 'authenticated', 'service_role']) r
     where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
  then 1 else 0 end as still_internal;
select 1 / case when public.agent_today_visit_internal(
    '{"from": "2026-10-16T21:01:00Z", "to": "2026-10-16T22:00:00Z", "said_at": "2026-10-16T21:01:16Z"}', '2026-10-16T21:05:00Z', 'America/Santiago')
    = 'viene hoy antes de las 19:00'
  then 1 else 0 end as says_it_like_a_person;
-- En cada taller, nadie «por llegar» con su hora pasada ni con su trabajo ya cerrado.
select 1 / case when not exists (
    select 1 from public.tenants t
     cross join lateral public.agent_today_work_internal(t.id, null, now()) w
     where t.is_active and w.kind = 'visit'
       and ((w.data#>>'{visit,to}')::timestamptz < now() - interval '1 hour'
         or (w.data->'job' is null and exists (
              select 1 from public.mechanic_jobs job
               where job.tenant_id = t.id and job.customer_id = (w.data#>>'{customer,id}')::uuid and job.deleted_at is null
                 and upper(job.status) in ('CANCELADO', 'ENTREGADO')
                 and job.status_updated_at > (w.data#>>'{visit,said_at}')::timestamptz))))
  then 1 else 0 end as nobody_left_waiting;
