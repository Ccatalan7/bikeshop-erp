-- Read-back de 20261213190000_supplier_stock_checks_every_account.sql.
-- Cada fila debe decir ok = true.

select 'queda una sola función para revisar stock' as check_name,
       (select count(*) from pg_proc
        where pronamespace = 'public'::regnamespace
          and proname = 'assistant_supplier_stock_v1') = 1 as ok
union all
select 'sin nombres entran los proveedores con cuenta que nos venden productos',
       pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) like '%select credential.supplier_id, 5%'
       and pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) like '%line.product_id is not null%'
union all
select 'las tiendas usan lo que dejan los archivos del tope de 10',
       pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) like '%limit v_store_limit%'
       and pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) not like '%limit 5%'
union all
select 'el sitio de la cuenta sigue sin salir de la base',
       pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) not like '%accountSite%'
union all
select 'la puerta sigue sólo para usuarios con sesión',
       has_function_privilege('authenticated',
         'public.assistant_supplier_stock_v1(text,text[],integer)', 'execute')
       and not has_function_privilege('anon',
         'public.assistant_supplier_stock_v1(text,text[],integer)', 'execute');
