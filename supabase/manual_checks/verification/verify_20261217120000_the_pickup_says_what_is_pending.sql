-- Al entregar, lo que quedó pendiente (20261217120000).
select 1 / case when not exists (
    select 1 from unnest(array['agent_today_pending_internal(uuid,uuid[])', 'agent_today_rows_internal(uuid,uuid,timestamptz)',
             'agent_today_line_internal(text,jsonb,timestamptz,text)']) f
     cross join unnest(array['anon', 'authenticated', 'service_role']) r
     where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
  then 1 else 0 end as still_internal;
-- En cada taller, sólo una tarjeta de retiro lo trae, y con sus cuentas.
select 1 / case when not exists (
    select 1 from public.tenants t
     cross join lateral jsonb_array_elements(public.agent_today_rows_internal(t.id, null, now())) r(item)
     where t.is_active and r.item->'data' ? 'pending'
       and (r.item->>'kind' not in ('job_pickup', 'job_unclaimed')
         or jsonb_array_length(r.item#>'{data,pending,lines}') <> (r.item#>>'{data,pending,count}')::integer
         or (r.item#>>'{data,pending,total}')::numeric <= 0))
  then 1 else 0 end as only_the_pickup_says_it;
