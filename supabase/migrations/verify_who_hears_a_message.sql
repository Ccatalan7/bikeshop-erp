-- Sólo lectura, después de 20261231043000.
select
  1 / (case when (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('tell_browser_notices_v1', 'prove_web_push_device_v1', 'team_people_v1')) = 3
    and has_function_privilege('authenticated', 'public.team_people_v1()', 'execute')
    and has_function_privilege('authenticated', 'public.tell_browser_notices_v1(uuid, text, text)', 'execute')
    and has_function_privilege('authenticated', 'public.prove_web_push_device_v1(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.team_people_v1()', 'execute')
    and not has_function_privilege('anon', 'public.tell_browser_notices_v1(uuid, text, text)', 'execute')
    and not has_function_privilege('anon', 'public.prove_web_push_device_v1(uuid)', 'execute')
    then 1 else 0 end) as las_tres_y_para_quien,
  1 / (case when (select c.relrowsecurity from pg_class c where c.oid = 'public.staff_browser_notices'::regclass)
    and not has_table_privilege('authenticated', 'public.staff_browser_notices', 'select')
    and not has_table_privilege('anon', 'public.staff_browser_notices', 'select')
    then 1 else 0 end) as la_tabla_cerrada,
  1 / (case when exists (select from public.workshop_backup_policy_internal() p where p.table_name = 'staff_browser_notices')
    then 1 else 0 end) as fuera_del_respaldo;
