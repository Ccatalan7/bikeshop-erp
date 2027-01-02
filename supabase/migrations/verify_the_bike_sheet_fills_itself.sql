select 1 / (case when to_regprocedure('public.fill_bike_sheets_internal(uuid,uuid[])') is not null
                  and to_regprocedure('public.bike_known_internal(uuid,uuid[])') is not null
                  and to_regprocedure('public.bike_signs_internal(uuid,uuid[])') is not null then 1 else 0 end) as las_funciones_estan;
select 1 / (case when not has_table_privilege('authenticated', 'public.bike_model_sheets', 'select')
                  and not has_table_privilege('anon', 'public.bike_fact_reasons', 'select')
                  and not has_function_privilege('authenticated', 'public.fill_bike_sheets_internal(uuid,uuid[])', 'execute')
                  and not has_function_privilege('authenticated', 'public.bike_signs_internal(uuid,uuid[])', 'execute') then 1 else 0 end) as son_del_servidor;
select 1 / (case when public.bike_fact_valid_internal('rearWheelBsdMm', '622') and not public.bike_fact_valid_internal('rearWheelBsdMm', '585') then 1 else 0 end) as medidas_que_existen;
select 1 / (case when (select count(*) from cron.job where jobname = 'vinabike_bike_sheets' and active) = 1 then 1 else 0 end) as cada_madrugada;
