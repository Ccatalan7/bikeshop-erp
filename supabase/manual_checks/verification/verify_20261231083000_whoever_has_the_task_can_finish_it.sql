-- 20261231083000 · Quien tiene una tarea la puede terminar. Sólo lectura: divide por cero si algo falta.
select 1 / (case when d like '%smart_task_reach_internal(p_tenant_id, p_actor, v_task)%' and d like '%v_reach.works_on and p_command not in (''acknowledge'', ''return'')%'
                  and d like '%coalesce(v_task.completed_by = p_actor, false)%' then 1 else 0 end) as la_regla_la_usa
  from (select pg_get_functiondef('public.smart_task_apply_command(uuid, uuid, boolean, text[], uuid, integer, text, jsonb)'::regprocedure) as d) f;
select 1 / (case when count(*) = 0 then 1 else 0 end) as cerrada from unnest(array['anon', 'authenticated', 'service_role']) r
 where has_function_privilege(r, 'public.smart_task_reach_internal(uuid, uuid, public.smart_tasks)', 'execute');
-- Con las tareas de verdad: contesta para cada persona del taller sin caerse.
select 1 / (case when count(*) = count(reach.is_member) then 1 else 0 end) as responde
  from public.smart_tasks task join public.user_profiles profile on profile.tenant_id = task.tenant_id
  cross join lateral public.smart_task_reach_internal(task.tenant_id, profile.user_id, task) reach where task.status not in ('completed', 'cancelled');
