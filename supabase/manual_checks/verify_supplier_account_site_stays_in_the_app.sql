-- Read-back de 20261213112000_supplier_account_site_stays_in_the_app.sql.
-- Cada fila debe decir ok = true.

select 'queda una sola función para revisar stock' as check_name,
       (select count(*) from pg_proc
        where pronamespace = 'public'::regnamespace
          and proname = 'assistant_supplier_stock_v1') = 1 as ok
union all
select 'el sitio de la cuenta no sale de la base',
       pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) not like '%accountSite%'
       and pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) not like '%origin_url%'
union all
select 'la nota medida del proveedor sigue en la respuesta',
       pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) like '%''catalogNote'', source.catalog_note%'
union all
select 'la puerta sigue sólo para usuarios con sesión',
       has_function_privilege('authenticated',
         'public.assistant_supplier_stock_v1(text,text[],integer)', 'execute')
       and not has_function_privilege('anon',
         'public.assistant_supplier_stock_v1(text,text[],integer)', 'execute');
