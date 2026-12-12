-- Read-back for 20261212054612_assistant_respects_private_tasks.sql.
-- Each denominator is catalog-derived: an absent change fails SQL.

-- La regla de visibilidad es interna: nadie de afuera la llama.
select 1 / count(*)::integer as visibility_rule_is_internal
from pg_proc
where oid = 'public.smart_task_visible_to_internal_v1(text,uuid,uuid,uuid)'::regprocedure
  and not has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and not has_function_privilege('service_role', oid, 'execute');

-- Las cuatro lecturas de tareas del asistente la usan y siguen abiertas sólo
-- a usuarios del ERP.
select 1 / (count(*) = 4)::integer as assistant_task_reads_respect_private
from pg_proc
where oid in (
    'public.assistant_get_business_snapshot_v2(text)'::regprocedure,
    'public.assistant_list_attention_items_v1(text)'::regprocedure,
    'public.assistant_query_tasks_v2(text,text,text,text,text,integer)'::regprocedure,
    'public.assistant_search_tasks_v1(text,integer)'::regprocedure)
  and prosecdef
  and has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and pg_get_functiondef(oid) like '%smart_task_visible_to_internal_v1(%v_authority.actor_user_id)%';
