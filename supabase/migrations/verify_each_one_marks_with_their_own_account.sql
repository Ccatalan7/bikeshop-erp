-- Falla antes de 20261231086000 y pasa después.
select 1/(case when to_regprocedure('public.staff_clock_v1()') is not null
                and to_regprocedure('public.staff_clock_mark_v1(uuid,text)') is not null
                and to_regprocedure('public.staff_clock_mark_internal(uuid,uuid,text,text)') is not null then 1 else 0 end) as estan;
select 1/(case when has_function_privilege('authenticated', 'public.staff_clock_v1()', 'execute')
                and has_function_privilege('authenticated', 'public.staff_clock_mark_v1(uuid,text)', 'execute')
                and not has_function_privilege('anon', 'public.staff_clock_v1()', 'execute')
                and not has_function_privilege('anon', 'public.staff_clock_mark_v1(uuid,text)', 'execute')
                and not has_function_privilege('authenticated', 'public.staff_clock_mark_internal(uuid,uuid,text,text)', 'execute')
                and not has_function_privilege('authenticated', 'public.staff_clock_reaches_internal(uuid,uuid)', 'execute')
               then 1 else 0 end) as con_sus_permisos;
