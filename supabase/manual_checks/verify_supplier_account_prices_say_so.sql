-- Read-back de 20261213070000_supplier_account_prices_say_so.sql.
-- Cada fila debe decir ok = true.

select 'cada lectura puede decir con qué sesión se leyó' as check_name,
       exists (select 1 from information_schema.columns
        where table_schema = 'public' and table_name = 'supplier_store_readings'
          and column_name = 'account_session') as ok
union all
select 'sólo quien leyó desde la app dice con qué sesión',
       exists (select 1 from pg_constraint
        where conname = 'supplier_store_readings_account_session_reader_check'
          and conrelid = 'public.supplier_store_readings'::regclass)
union all
select 'ninguna lectura del servidor dice tener la sesión de la cuenta',
       not exists (select 1 from public.supplier_store_readings
        where read_by = 'server' and account_session is not null)
union all
select 'el proveedor recuerda la última sesión y el último ingreso que falló',
       (select count(*) from information_schema.columns
        where table_schema = 'public' and table_name = 'supplier_store_sources'
          and column_name in ('account_session', 'account_session_at',
            'account_sign_in_failed_at')) = 3
union all
select 'queda una sola función para anotar lecturas, y recibe la sesión',
       (select count(*) from pg_proc
        where pronamespace = 'public'::regnamespace
          and proname = 'assistant_record_supplier_store_reading_v1') = 1
       and to_regprocedure(
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid,text)'
       ) is not null
union all
select 'la puerta dice si el taller tiene cuenta con el proveedor',
       pg_get_functiondef('public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure)
         like '%''hasAccount'', account.has_account%'
       and pg_get_functiondef('public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure)
         like '%''accountSignInMayBeTried''%'
union all
select 'y de la cuenta sólo sale eso: ni usuario, ni origen, ni secreto',
       pg_get_functiondef('public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure)
         not like '%credential.username%'
       and pg_get_functiondef('public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure)
         not like '%credential.origin_url%'
       and pg_get_functiondef('public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure)
         not like '%vault_secret_id%'
union all
select 'lo leído sin la sesión de la cuenta se reutiliza 2 minutos y no 15',
       pg_get_functiondef('public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure)
         like '%coalesce(reading.account_session, ''signed_in'') = ''signed_in''%'
union all
select 'el gateway recoge la sesión de cada lectura del navegador',
       pg_get_functiondef('public.assistant_supplier_browser_readings_v1(uuid)'::regprocedure)
         like '%''accountSession'', reading.account_session%'
union all
select 'las puertas siguen sólo para usuarios con sesión',
       has_function_privilege('authenticated',
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid,text)', 'execute')
       and has_function_privilege('authenticated',
         'public.assistant_supplier_browser_readings_v1(uuid)', 'execute')
       and has_function_privilege('authenticated',
         'public.assistant_supplier_stock_v1(text,text[],integer)', 'execute')
       and not has_function_privilege('anon',
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid,text)', 'execute')
       and not has_function_privilege('anon',
         'public.assistant_supplier_browser_readings_v1(uuid)', 'execute')
       and not has_function_privilege('anon',
         'public.assistant_supplier_stock_v1(text,text[],integer)', 'execute');
