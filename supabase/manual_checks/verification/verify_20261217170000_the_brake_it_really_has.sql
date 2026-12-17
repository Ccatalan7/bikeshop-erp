-- El freno que la bici de verdad lleva (20261217170000).
select 1 / case when has_function_privilege('authenticated', 'public.job_diagnosis_gap_options_v1(text,text,uuid,text,numeric)', 'execute')
    and not has_function_privilege('anon', 'public.job_diagnosis_gap_options_v1(text,text,uuid,text,numeric)', 'execute')
    and not has_function_privilege('service_role', 'public.job_diagnosis_gap_options_v1(text,text,uuid,text,numeric)', 'execute')
    and to_regprocedure('public.job_diagnosis_gap_options_v1(text,text,uuid,text)') is null
    and not exists (
      select 1 from unnest(array['anon', 'authenticated', 'service_role']) r
       where has_function_privilege(r, 'public.job_bike_has_rim_brakes_internal(uuid,uuid,jsonb,jsonb)', 'execute')
          or has_function_privilege(r, 'public.agent_today_list_internal(uuid,uuid,timestamptz)', 'execute'))
  then 1 else 0 end as who_can_call_what;
-- Patines puestos y «disco» anotado: no se sabe. Si calzan, o si sólo uno habla, se sabe.
select 1 / case when (
    select string_agg(coalesce(public.job_bike_has_rim_brakes_internal(null, null, v.lines::jsonb, v.sheet::jsonb)::text, '?'), ' ' order by v.n)
      from (values
        (1, '[{"name": "patin freno", "gone": false}]', '{"front_brake": {"notes": "Tipo de freno: Disco mecánico"}}'),
        (2, '[{"name": "patin freno", "gone": false}]', '{"front_brake": {"notes": "Tipo de freno: V-Brake"}}'),
        (3, '[{"name": "pastillas de disco", "gone": false}]', '{}'),
        (4, '[{"name": "pastillas de disco", "gone": true}]', '{"rear_brake": {"notes": "Tipo de freno: V-Brake"}}'),
        (5, '[{"name": "patin freno", "gone": false}, {"name": "pastillas de disco", "gone": false}]', '{}'),
        (6, '[]', '{}')) v(n, lines, sheet)) = '? true false true ? ?'
  then 1 else 0 end as the_brake_it_has;
-- «Hoy» se lee entero en cada taller y ningún trabajo sale en dos tarjetas del mismo grupo.
select 1 / case when not exists (
    select 1 from public.tenants t
     cross join lateral jsonb_array_elements(public.agent_today_rows_internal(t.id, null, now())) r(item)
     where t.is_active and r.item->>'kind' = 'source_down')
   and not exists (
    with listed as (
      select t.id as tenant_id, r.item
        from public.tenants t
       cross join lateral jsonb_array_elements(public.agent_today_list_internal(t.id, null, now())) r(item)
       where t.is_active
    ), nested as (
      select listed.tenant_id, task->>'key' as item_key
        from listed cross join lateral jsonb_array_elements(coalesce(listed.item#>'{data,tasks}', '[]')) task
    )
    select 1 from listed task
      join listed job on job.tenant_id = task.tenant_id and job.item#>>'{data,job,id}' = task.item#>>'{data,job,id}'
       and job.item#>'{data,job}' ? 'stage' and job.item->>'kind' <> 'task' and job.item->>'grp' = task.item->>'grp'
     where task.item->>'kind' = 'task'
       and not exists (select 1 from nested where nested.tenant_id = task.tenant_id and nested.item_key = task.item->>'item_key'))
  then 1 else 0 end as one_job_one_card;
-- Lo que pidió el diagnóstico va antes que lo demás de su trabajo.
select 1 / case when position('(listed.basis = ''sheet'') desc, (listed.reason is not null) desc'
    in pg_get_functiondef('public.bike_pending_work_internal(uuid,uuid[],uuid)'::regprocedure)) > 0
  and not exists (
    select 1 from public.tenants t
     cross join lateral public.bike_pending_work_internal(t.id, array(select b.id from public.bikes b where b.tenant_id = t.id limit 20), null) w
     where t.is_active and (w.job_id is null or w.name is null))
  then 1 else 0 end as what_matters_first;
