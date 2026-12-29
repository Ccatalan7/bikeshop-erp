select 1/(case when has_function_privilege('authenticated', 'public.part_grade_record_v1(text, uuid, uuid)', 'execute')
                and not has_function_privilege('anon', 'public.part_grade_record_v1(text, uuid, uuid)', 'execute')
           then 1 else 0 end) as la_lee_el_equipo;
