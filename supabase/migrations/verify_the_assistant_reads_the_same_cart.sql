-- Falla antes de 20261230190000 y pasa después.
select 1/(case when to_regprocedure('public.assistant_supplier_carts_internal(uuid)') is not null then 1 else 0 end) as hay_lectura_de_carros;
select 1/(case when position('assistant_supplier_carts_internal' in pg_get_functiondef('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure)) > 0
                and position('not in (''1'', ''2'')' in pg_get_functiondef('public.assistant_list_stock_needs_v1(text,text,integer)'::regprocedure)) > 0
               then 1 else 0 end) as el_asistente_los_recibe;
select 1/(case when not has_function_privilege('authenticated', 'public.assistant_supplier_carts_internal(uuid)', 'execute')
                and not has_function_privilege('anon', 'public.assistant_supplier_carts_internal(uuid)', 'execute')
               then 1 else 0 end) as nadie_los_lee_directo;
