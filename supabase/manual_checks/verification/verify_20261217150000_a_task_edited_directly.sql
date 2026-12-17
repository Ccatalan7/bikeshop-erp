-- Una tarea corregida fuera de los comandos guarda su cambio (20261217150000).
-- Lee la función: probarlo escribiendo dejaría un evento en una tarea de verdad. La
-- prueba de escribir está en supabase/tests/a_task_edited_directly.sql.
select 1 / case when pg_get_functiondef('public.smart_tasks_audit_direct_write()'::regprocedure) not like '%v_fields || %'
    and (length(pg_get_functiondef('public.smart_tasks_audit_direct_write()'::regprocedure))
         - length(replace(pg_get_functiondef('public.smart_tasks_audit_direct_write()'::regprocedure), 'array_append(v_fields, ', '')))
        / length('array_append(v_fields, ') = 7
  then 1 else 0 end as every_field_is_appended;
select 1 / case when exists (
    select 1 from pg_trigger t
     where t.tgrelid = 'public.smart_tasks'::regclass and t.tgname = 'trg_smart_tasks_audit_direct_write'
       and t.tgenabled = 'O')
  then 1 else 0 end as still_listening;
select 1 / case when not exists (
    select 1 from unnest(array['anon', 'authenticated', 'service_role']) r
     where has_function_privilege(r, 'public.smart_tasks_audit_direct_write()', 'execute'))
  then 1 else 0 end as still_internal;
