-- Read-back de 20261213060000_supplier_stock_through_the_erp_browser.sql.
-- Cada fila debe decir ok = true.

select 'las lecturas dicen quién leyó, cómo y para qué pedido' as check_name,
       (select count(*) from information_schema.columns
        where table_schema = 'public' and table_name = 'supplier_store_readings'
          and column_name in ('read_by', 'browser_method', 'request_id')) = 3 as ok
union all
select 'cada proveedor guarda aparte la salud de su navegador',
       (select count(*) from information_schema.columns
        where table_schema = 'public' and table_name = 'supplier_store_sources'
          and column_name in ('browser_method', 'browser_last_ok_at',
            'browser_last_failure_at', 'browser_last_failure_status',
            'browser_consecutive_failures')) = 5
union all
select 'PrestaShop es una conexión pública en las dos tablas',
       (select count(*) from pg_constraint
        where conname in ('supplier_store_sources_method_check',
                          'supplier_store_readings_method_check')
          and pg_get_constraintdef(oid) like '%prestashop_search%') = 2
union all
select 'lo que leyó el navegador siempre dice cómo',
       exists (select 1 from pg_constraint
        where conname = 'supplier_store_readings_browser_shape_check'
          and conrelid = 'public.supplier_store_readings'::regclass)
union all
select 'ninguna lectura anterior quedó fuera de la regla',
       not exists (select 1 from public.supplier_store_readings
        where read_by <> 'server' and request_id is null and browser_method is null
          and status in ('ok', 'no_matches'))
union all
select 'queda una sola función para anotar lecturas',
       (select count(*) from pg_proc
        where pronamespace = 'public'::regnamespace
          and proname = 'assistant_record_supplier_store_reading_v1') = 1
union all
select 'la puerta entrega la lectura del navegador y su salud',
       pg_get_functiondef('public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure)
         like '%''browserMethod'', source.browser_method%'
       and pg_get_functiondef('public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure)
         like '%''readBy'', reading.read_by%'
union all
select 'una falla se reutiliza 2 minutos y lo leído 15',
       pg_get_functiondef('public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure)
         like '%else interval ''2 minutes''%'
union all
select 'las puertas siguen sólo para usuarios con sesión',
       has_function_privilege('authenticated',
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid)', 'execute')
       and has_function_privilege('authenticated',
         'public.assistant_supplier_browser_readings_v1(uuid)', 'execute')
       and has_function_privilege('authenticated',
         'public.assistant_supplier_stock_v1(text,text[],integer)', 'execute')
       and not has_function_privilege('anon',
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid)', 'execute')
       and not has_function_privilege('anon',
         'public.assistant_supplier_browser_readings_v1(uuid)', 'execute');
