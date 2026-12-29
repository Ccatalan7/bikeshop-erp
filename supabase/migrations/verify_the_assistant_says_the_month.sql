-- Comprobación de 20261230170000: cada línea se divide por cero si no se cumple.
select 1 / (has_function_privilege('authenticated', 'public.assistant_available_funds_v2(numeric)', 'execute')
            and not has_function_privilege('anon', 'public.assistant_available_funds_v2(numeric)', 'execute')
            and not has_function_privilege('service_role', 'public.assistant_available_funds_v2(numeric)', 'execute'))::integer as one_door;
select 1 / ((select p.prosrc from pg_proc p where p.oid = 'public.assistant_available_funds_v2(numeric)'::regprocedure) like '%purchasesByMonth%')::integer as month_by_month;
