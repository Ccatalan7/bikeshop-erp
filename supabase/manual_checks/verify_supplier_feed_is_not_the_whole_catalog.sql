-- Read-back de 20261213200000_supplier_feed_is_not_the_whole_catalog.sql.
-- Cada fila debe decir ok = true.

select 'un número calza sólo como número' as check_name,
       not public.supplier_stock_token_in_internal_v1('29', 'piston srm00290')
       and public.supplier_stock_token_in_internal_v1('29', 'camara 29x1.95-2.10')
       and public.supplier_stock_token_in_internal_v1('2.1', 'camara 29x1.95-2.10')
       and not public.supplier_stock_token_in_internal_v1('118', 'eje 68/113') as ok
union all
select 'la comparación no la ejecuta un usuario',
       not has_function_privilege('authenticated',
         'public.supplier_stock_token_in_internal_v1(text,text)', 'execute')
       and not has_function_privilege('anon',
         'public.supplier_stock_token_in_internal_v1(text,text)', 'execute')
union all
select 'el archivo se busca con esa comparación',
       pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) like '%supplier_stock_token_in_internal_v1%'
union all
select 'si el archivo no trae lo buscado, su tienda también se lee',
       pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) like '%(feed_item ->> ''totalMatches'')::integer, 0) > 0%'
union all
select 'siguen los proveedores con cuenta y el tope de 10',
       pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) like '%select credential.supplier_id, 5%'
       and pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) like '%limit v_store_limit%'
union all
select 'la puerta sigue sólo para usuarios con sesión',
       has_function_privilege('authenticated',
         'public.assistant_supplier_stock_v1(text,text[],integer)', 'execute')
       and not has_function_privilege('anon',
         'public.assistant_supplier_stock_v1(text,text[],integer)', 'execute');
