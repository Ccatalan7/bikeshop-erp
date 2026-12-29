-- Falla antes de 20261231160000 y pasa después.
select 1/(case when to_regprocedure('public.shop_person_here_v1(boolean)') is not null
                and to_regprocedure('public.shop_person_at_internal(uuid,uuid,timestamptz,boolean)') is not null
                and to_regprocedure('public.shop_people_here_internal(uuid,timestamptz)') is not null then 1 else 0 end) as estan;
select 1/(case when has_function_privilege('authenticated', 'public.shop_person_here_v1(boolean)', 'execute')
                and not has_function_privilege('anon', 'public.shop_person_here_v1(boolean)', 'execute')
                and not has_function_privilege('authenticated', 'public.shop_people_here_internal(uuid,timestamptz)', 'execute')
                and not has_function_privilege('authenticated', 'public.shop_person_at_internal(uuid,uuid,timestamptz,boolean)', 'execute')
               then 1 else 0 end) as con_sus_permisos;
