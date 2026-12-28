-- Sólo lectura: el renglón dice cuánto se va en ese plazo.
select 1/(case when pg_get_functiondef('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure)
                     like '%y lo demás es reserva por si se vende más de lo normal%' then 1 else 0 end) as dice_por_que,
       1/(case when not has_function_privilege('anon', 'public.assistant_list_stock_needs_v1(text,text,integer)', 'execute')
                and has_function_privilege('authenticated', 'public.assistant_list_stock_needs_v1(text,text,integer)', 'execute') then 1 else 0 end) as mismos_permisos;
