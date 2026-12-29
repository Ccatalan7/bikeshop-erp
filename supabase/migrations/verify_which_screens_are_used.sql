select 1/(case when (select relrowsecurity from pg_class where oid = 'public.screen_opens'::regclass)
                and not has_table_privilege('authenticated', 'public.screen_opens', 'select')
                and not has_table_privilege('anon', 'public.screen_opens', 'select')
           then 1 else 0 end) as la_tabla_es_interna;
select 1/(case when has_function_privilege('authenticated', 'public.note_screen_opens_v1(jsonb)', 'execute')
                and not has_function_privilege('anon', 'public.note_screen_opens_v1(jsonb)', 'execute')
           then 1 else 0 end) as la_cuenta_el_equipo;
select 1/(case when pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%''screen_opens''%'
           then 1 else 0 end) as no_se_recupera_con_un_trabajo;
