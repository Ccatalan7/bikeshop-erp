-- Lo prometido por 20261229090000: sólo lecturas, cada una falla si no se cumple.
select 1 / (case when pg_get_functiondef('public.stock_cart_save_v1(jsonb,integer)'::regprocedure) like '%o.need_key=n and o.supplier_id=supplier and o.quantity>0 and o.ask_id is null%' then 1 else 0 end) as la_elegida_reemplaza;
select 1 / (case when pg_get_functiondef('public.stock_cart_rows_internal(uuid)'::regprocedure) like '%''contents'',(select%'
                  and pg_get_functiondef('public.stock_needs_v1()'::regprocedure) like '%''contents'', case when n.by_eye%' then 1 else 0 end) as se_dice_cuantas_trae;
select 1 / (case when not has_function_privilege('anon', 'public.stock_cart_save_v1(jsonb,integer)', 'execute')
                  and has_function_privilege('authenticated', 'public.stock_cart_save_v1(jsonb,integer)', 'execute') then 1 else 0 end) as los_permisos_siguen_igual;
