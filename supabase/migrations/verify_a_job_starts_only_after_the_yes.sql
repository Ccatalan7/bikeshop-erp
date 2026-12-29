-- Comprobación de 20261231122000: cada línea se divide por cero si no se cumple.
select 1 / (case when pg_get_functiondef('public.claude_act_hold_internal(public.chat_review_actions)'::regprocedure)
                       ~ 'or not \(public\.chat_review_job_started_internal\(v_job\)' then 1 else 0 end) as empezar_pide_el_si;
select 1 / (case when not has_function_privilege('authenticated', 'public.claude_act_hold_internal(public.chat_review_actions)', 'execute')
                  and not has_function_privilege('anon', 'public.claude_act_hold_internal(public.chat_review_actions)', 'execute') then 1 else 0 end) as sigue_por_dentro;
