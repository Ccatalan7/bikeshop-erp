-- Comprobación de 20261231219000: cada línea se divide por cero si no se cumple.
select 1 / (case when position('accepted := public.job_accepted_extras_internal' in pg_get_functiondef('public.job_move_plans_internal_v1(uuid, uuid[])'::regprocedure)) > 0
                  and position('accepted -> j.job_id::text' in pg_get_functiondef('public.job_move_plans_internal_v1(uuid, uuid[])'::regprocedure)) > 0 then 1 else 0 end) as el_plan_trae_lo_aceptado;
select 1 / (case when not has_function_privilege('authenticated', 'public.job_accepted_extras_internal(uuid, uuid[])', 'execute')
                  and not has_function_privilege('anon', 'public.job_accepted_extras_internal(uuid, uuid[])', 'execute') then 1 else 0 end) as nadie_la_llama_de_afuera;
select 1 / (case when not exists (select 1 from public.company_settings where key = 'job_accepted_mode') then 1 else 0 end) as parte_apagada;
