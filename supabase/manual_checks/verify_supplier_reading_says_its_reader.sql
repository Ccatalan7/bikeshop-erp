-- Read-back de 20261214170000_supplier_reading_says_its_reader.sql.
-- Cada fila debe decir ok = true.

select 'la lectura guarda la versión del lector, con su forma y sólo de la app' as check_name,
       exists (
         select 1 from pg_constraint
         where conrelid = 'public.supplier_store_readings'::regclass
           and conname = 'supplier_store_readings_reader_version_check'
           and pg_get_constraintdef(oid) like '%erp_browser%'
       ) as ok
union all
select 'una lectura y la salud del proveedor admiten «su sitio está caído»',
       (select count(*) from pg_constraint
        where conname in (
            'supplier_store_readings_status_check',
            'supplier_store_sources_browser_last_failure_status_check')
          and convalidated
          and pg_get_constraintdef(oid) like '%site_down%') = 2
union all
select 'queda una sola función para anotar lecturas, y recibe la versión',
       (select count(*) from pg_proc
        where pronamespace = 'public'::regnamespace
          and proname = 'assistant_record_supplier_store_reading_v1') = 1
       and to_regprocedure(
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid,text,text)'
       ) is not null
union all
select 'la llamada de una app instalada sigue calzando: lo nuevo tiene valor por omisión',
       (select pronargs - pronargdefaults from pg_proc
        where pronamespace = 'public'::regnamespace
          and proname = 'assistant_record_supplier_store_reading_v1') = 6
union all
select 'la puerta es de quien inició sesión, nunca de la llave pública',
       (select bool_and(
          has_function_privilege('authenticated', oid, 'EXECUTE')
          and has_function_privilege('service_role', oid, 'EXECUTE')
          and not has_function_privilege('anon', oid, 'EXECUTE'))
        from pg_proc
        where pronamespace = 'public'::regnamespace
          and proname in (
            'assistant_record_supplier_store_reading_v1',
            'assistant_supplier_browser_readings_v1',
            'assistant_supplier_stock_v1'))
union all
select 'la lectura vuelve al servidor del asistente con su versión',
       pg_get_functiondef(
         'public.assistant_supplier_browser_readings_v1(uuid)'::regprocedure
       ) like '%''readerVersion'', reading.reader_version%'
       and pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) like '%''readerVersion'', reading.reader_version%'
union all
select 'un «no tiene» sin versión no se reutiliza 15 minutos',
       pg_get_functiondef(
         'public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure
       ) like '%and reading.reader_version is null%';
