select 1 / (case when public.asked_measure_internal('chain:chain', 'cambio de cadena 10 velocidades') = '10'
             and public.asked_measure_internal('chain:chain', 'cambio de cadena') is null
             and public.asked_measure_internal('tube:tubes', 'cambio de camara 27') = '27.5'
             and public.asked_measure_internal('tube:tubes', 'cambio de camara $20') is null then 1 else 0 end) as the_measure_is_read;
select 1 / (case when pg_get_functiondef('public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid, text)'::regprocedure) like '%asked_measure_internal%'
             and pg_get_functiondef('public.job_part_options_internal(uuid, text, text, uuid, text, numeric, uuid, boolean)'::regprocedure) like '%told.speeds%'
            then 1 else 0 end) as the_offer_uses_it;
select 1 / (case when not has_function_privilege('authenticated', 'public.asked_measure_internal(text, text)', 'execute')
             and not has_function_privilege('authenticated', 'public.job_part_options_internal(uuid, text, text, uuid, text, numeric, uuid, boolean)', 'execute')
             and has_function_privilege('authenticated', 'public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid, text)', 'execute')
             and not has_function_privilege('anon', 'public.job_diagnosis_gaps_v1(jsonb, jsonb, uuid, uuid, text)', 'execute')
            then 1 else 0 end) as the_doors_stay_the_same;
