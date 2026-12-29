-- Comprobación de 20261231124000: cada línea se divide por cero si no se cumple.
select 1 / (case when pg_get_functiondef('public.claude_act_hold_internal(public.chat_review_actions)'::regprocedure)
                       ~ 'claude_act_touched_internal\(p_action\.tenant_id, v_job\.id, v_said\.created_at, v_type = ''finish''\)' then 1 else 0 end) as se_abstiene;
select 1 / (case when pg_get_functiondef('public.claude_act_rest_internal(uuid,text)'::regprocedure) ~ 'limit 20\) recent'
                  and pg_get_functiondef('public.claude_acts_json_internal(uuid)'::regprocedure) ~ 'limit 20\) last' then 1 else 0 end) as mira_veinte;
select 1 / (case when not has_function_privilege('authenticated', 'public.claude_act_touched_internal(uuid,uuid,timestamptz,boolean)', 'execute')
                  and not has_function_privilege('anon', 'public.claude_act_touched_internal(uuid,uuid,timestamptz,boolean)', 'execute')
                  and not has_function_privilege('service_role', 'public.claude_act_touched_internal(uuid,uuid,timestamptz,boolean)', 'execute') then 1 else 0 end) as por_dentro;
