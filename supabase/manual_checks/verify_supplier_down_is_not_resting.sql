-- Read-back de 20261214173000_supplier_down_is_not_resting.sql.
-- Cada fila debe decir ok = true.

select 'sólo una página ilegible o una protección hacen descansar al navegador' as check_name,
       pg_get_functiondef(
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid,text,text)'::regprocedure
       ) like '%v_browser_stuck boolean := p_status in (''unreadable'', ''blocked'')%' as ok
union all
select 'la puerta es de quien inició sesión, nunca de la llave pública',
       (select has_function_privilege('authenticated', oid, 'EXECUTE')
          and has_function_privilege('service_role', oid, 'EXECUTE')
          and not has_function_privilege('anon', oid, 'EXECUTE')
        from pg_proc
        where pronamespace = 'public'::regnamespace
          and proname = 'assistant_record_supplier_store_reading_v1')
union all
select 'ningún proveedor descansa por lecturas en que su sitio no contestó',
       not exists (
         select 1
         from public.supplier_store_sources source
         where source.browser_consecutive_failures >= 3
           and source.browser_consecutive_failures > (
             select count(*)
             from public.supplier_store_readings reading
             where reading.tenant_id = source.tenant_id
               and reading.supplier_id = source.supplier_id
               and reading.read_by = 'erp_browser'
               and reading.status in ('unreadable', 'blocked')
               and reading.checked_at > coalesce((
                 select max(other.checked_at)
                 from public.supplier_store_readings other
                 where other.tenant_id = source.tenant_id
                   and other.supplier_id = source.supplier_id
                   and other.read_by = 'erp_browser'
                   and other.status not in ('unreadable', 'blocked')
               ), '-infinity'::timestamptz)
           )
       );
