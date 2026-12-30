-- Sólo lectura, después de 20261231215000.
select
  1 / (case when has_function_privilege('authenticated', 'public.today_ask_v1(uuid, text, uuid, text)', 'execute')
    and has_function_privilege('authenticated', 'public.today_asks_v1()', 'execute')
    and has_function_privilege('authenticated', 'public.today_ask_read_v1(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.today_ask_v1(uuid, text, uuid, text)', 'execute')
    and not has_function_privilege('anon', 'public.today_asks_v1()', 'execute')
    and not has_function_privilege('authenticated', 'public.today_asks_internal(uuid, uuid, uuid)', 'execute') then 1 else 0 end) as para_quien,
  1 / (case when (select c.relrowsecurity from pg_class c where c.oid = 'public.today_asks'::regclass)
    and not has_table_privilege('authenticated', 'public.today_asks', 'select')
    and not has_table_privilege('anon', 'public.today_asks', 'select') then 1 else 0 end) as nadie_la_lee_directo,
  1 / (case when position('today_asks' in pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure)) > 0 then 1 else 0 end) as respaldo;
