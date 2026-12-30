select 1/(case when (select max(at) from public.whole_base_copies where kept) >= '2026-12-28 18:11:00+00'
               then 1 else 0 end) as estan_las_guardadas;
select 1/(case when (select relrowsecurity from pg_class where oid = 'public.whole_base_copies'::regclass)
                and not has_table_privilege('authenticated', 'public.whole_base_copies', 'select')
                and not has_table_privilege('anon', 'public.whole_base_copies', 'select')
                and not has_table_privilege('service_role', 'public.whole_base_copies', 'insert')
               then 1 else 0 end) as la_tabla_esta_cerrada;
select 1/(case when has_function_privilege('authenticated', 'public.whole_base_copies_v1()', 'execute')
                and not has_function_privilege('anon', 'public.whole_base_copies_v1()', 'execute')
                and not has_function_privilege('authenticated', 'public.whole_base_copy_note_internal(boolean, integer)', 'execute')
                and not has_function_privilege('anon', 'public.whole_base_copy_note_internal(boolean, integer)', 'execute')
                and not has_function_privilege('service_role', 'public.whole_base_copy_note_internal(boolean, integer)', 'execute')
               then 1 else 0 end) as solo_se_lee;
