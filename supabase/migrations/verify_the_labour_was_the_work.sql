select 1 / (case when public.is_general_labour_internal('Mecánica media') and public.is_general_labour_internal('Mecánica Mayor')
             and not public.is_general_labour_internal('Mantención de maza') then 1 else 0 end) as general_labour_is_recognised;
select 1 / (case when (select string_agg(a.key || ':' || a.kind || ':' || a.side, ' ' order by a.ord)
                         from public.job_request_asks_internal('CAMBIAR PIOLA DEL FRENO TRASERO+INSTALACION DE FUNDA') a)
                  = 'brake_cables:brakes:change:rear' then 1 else 0 end) as the_housing_belongs_to_the_brake;
select 1 / (case when not exists (select from public.job_request_gaps_internal('Inflar ruedas', null, true,
              '[{"path": "servicio / ruedas", "service": true, "side": "none", "name": "inflado de rueda"}]')) then 1 else 0 end) as inflating_is_inflating;
select 1 / (case when pg_get_functiondef('public.job_request_gaps_saved_internal(uuid, uuid[], boolean)'::regprocedure)
                  like '%is_general_labour_internal%' then 1 else 0 end) as saved_jobs_count_the_labour;
select 1 / (case when not has_function_privilege('authenticated', 'public.is_general_labour_internal(text)', 'execute')
             and not has_function_privilege('anon', 'public.job_request_gaps_saved_internal(uuid, uuid[], boolean)', 'execute')
             and not has_function_privilege('authenticated', 'public.job_request_asks_internal(text)', 'execute')
            then 1 else 0 end) as nobody_calls_them_directly;
