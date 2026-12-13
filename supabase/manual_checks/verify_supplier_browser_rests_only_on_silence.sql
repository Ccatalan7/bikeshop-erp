-- Read-back de 20261213080000_supplier_browser_rests_only_on_silence.sql.
-- Cada fila debe decir ok = true.

select 'queda una sola función para anotar lecturas' as check_name,
       (select count(*) from pg_proc
        where pronamespace = 'public'::regnamespace
          and proname = 'assistant_record_supplier_store_reading_v1') = 1 as ok
union all
select 'sólo el silencio del navegador suma para su descanso',
       pg_get_functiondef(
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid,text)'::regprocedure
       ) like '%when v_browser_silent then source.browser_consecutive_failures + 1%'
union all
select 'ninguna cuenta guardada supera las lecturas sin respuesta seguidas de su historial',
       not exists (
         select 1
         from public.supplier_store_sources source
         where source.browser_consecutive_failures > (
           select count(*)
           from public.supplier_store_readings reading
           where reading.tenant_id = source.tenant_id
             and reading.supplier_id = source.supplier_id
             and reading.read_by = 'erp_browser'
             and reading.status in ('unreachable', 'unreadable', 'blocked')
             and reading.checked_at > coalesce((
               select max(answered.checked_at)
               from public.supplier_store_readings answered
               where answered.tenant_id = source.tenant_id
                 and answered.supplier_id = source.supplier_id
                 and answered.read_by = 'erp_browser'
                 and answered.status not in ('unreachable', 'unreadable', 'blocked')
             ), '-infinity'::timestamptz)
         )
       )
union all
select 'ningún proveedor descansa por lecturas que sí contestaron',
       not exists (
         select 1 from public.supplier_store_sources source
         where source.browser_last_failure_status = 'login_required'
           and source.browser_consecutive_failures > 0
       )
union all
select 'la puerta sigue sólo para usuarios con sesión',
       has_function_privilege('authenticated',
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid,text)', 'execute')
       and not has_function_privilege('anon',
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid,text)', 'execute');
