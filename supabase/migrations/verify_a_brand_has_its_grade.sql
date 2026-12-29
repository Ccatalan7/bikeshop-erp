select 1/(case when (select relrowsecurity from pg_class where oid = 'public.part_grades'::regclass)
                and not has_table_privilege('authenticated', 'public.part_grades', 'select')
                and not has_table_privilege('anon', 'public.part_grades', 'select')
           then 1 else 0 end) as la_tabla_es_interna;
select 1/(case when has_function_privilege('authenticated', 'public.part_grade_save_v1(text, uuid, uuid, numeric, text)', 'execute')
                and not has_function_privilege('anon', 'public.part_grade_save_v1(text, uuid, uuid, numeric, text)', 'execute')
                and not has_function_privilege('authenticated', 'public.part_grade_propose_internal(uuid, jsonb)', 'execute')
           then 1 else 0 end) as la_pone_el_equipo;
select 1/(case when pg_get_functiondef('public.stock_needs_v1()'::regprocedure) like '%part_grade_json_internal(shared)%'
                and pg_get_functiondef('public.assistant_list_stock_needs_v1(text, text, integer)'::regprocedure) like '%nota de calidad%'
           then 1 else 0 end) as la_leen_los_dos;
