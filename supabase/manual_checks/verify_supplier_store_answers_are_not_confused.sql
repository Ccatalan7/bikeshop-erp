-- Read-back de 20261213050000_supplier_store_answers_are_not_confused.sql.
-- Cada fila debe decir ok = true.

select 'la puerta entrega cuándo falló la tienda' as check_name,
       pg_get_functiondef('public.assistant_supplier_stock_v1(text,text[],integer)'::regprocedure)
         like '%''lastFailureAt'', source.last_failure_at%' as ok
union all
select 'confirmar lo detectado renueva su fecha',
       pg_get_functiondef(
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid)'::regprocedure)
         like '%when v_good or v_detected then clock_timestamp()%else source.detected_at%'
       and pg_get_functiondef(
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid)'::regprocedure)
         not like '%source.method is distinct from excluded.method%'
union all
select 'las dos puertas siguen sólo para usuarios con sesión',
       has_function_privilege('authenticated',
         'public.assistant_supplier_stock_v1(text,text[],integer)', 'execute')
       and has_function_privilege('authenticated',
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid)', 'execute')
       and not has_function_privilege('anon',
         'public.assistant_supplier_stock_v1(text,text[],integer)', 'execute')
       and not has_function_privilege('anon',
         'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid)', 'execute');
