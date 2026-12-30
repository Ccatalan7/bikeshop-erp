select 1/(case when has_function_privilege('authenticated', 'public.staff_names_v1()', 'execute')
                and not has_function_privilege('anon', 'public.staff_names_v1()', 'execute')
                and not has_function_privilege('service_role', 'public.staff_names_v1()', 'execute')
               then 1 else 0 end) as la_lee_el_equipo;
select 1/(case when public.staff_names_v1() = '{}'::jsonb then 1 else 0 end) as sin_cuenta_no_dice_nada;
select 1/(case when (select prosecdef and provolatile = 's' from pg_proc where oid = 'public.staff_names_v1()'::regprocedure) then 1 else 0 end) as solo_lee;
