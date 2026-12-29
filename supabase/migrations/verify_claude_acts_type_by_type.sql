-- Comprobación de 20261231120000: cada línea se divide por cero si no se cumple.
select 1 / (case when not has_function_privilege('authenticated', 'public.move_mechanic_job_internal(uuid,uuid,uuid,text,text,text,uuid,text,text,uuid,text)', 'execute')
                  and not has_function_privilege('service_role', 'public.claude_move_job_internal(uuid,uuid,text,text,text,uuid,text)', 'execute')
                  and not has_function_privilege('authenticated', 'public.job_ready_by_message_internal(uuid)', 'execute')
                  and has_function_privilege('authenticated', 'public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid,text,text,uuid)', 'execute')
                  and has_function_privilege('authenticated', 'public.claude_act_set_v1(uuid,text,boolean)', 'execute')
                  and not has_function_privilege('anon', 'public.claude_act_set_v1(uuid,text,boolean)', 'execute') then 1 else 0 end) as una_puerta;
select 1 / (case when pg_get_functiondef('public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid,text,text,uuid)'::regprocedure) ~ 'move_mechanic_job_internal'
                  and pg_get_functiondef('public.move_mechanic_job_internal(uuid,uuid,uuid,text,text,text,uuid,text,text,uuid,text)'::regprocedure) ~ 'mechanic_job_invoice_follow_status_internal' then 1 else 0 end) as un_solo_camino;
select 1 / (case when pg_get_functiondef('public.chat_review_apply_action_internal(uuid,uuid,boolean)'::regprocedure) ~ 'claude_act_note_internal'
                  and pg_get_functiondef('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure) ~ 'foreach v_action_id in array v_todo'
                  and pg_get_functiondef('public.chat_review_undo_action_internal(uuid,uuid)'::regprocedure) ~ 'claude_unmove_job_internal' then 1 else 0 end) as la_base_decide;
select 1 / (select case when count(*) = 6 * (select count(*) from public.tenants t where t.is_active) then 1 else 0 end
              from public.tenants t cross join lateral jsonb_array_elements(public.claude_acts_json_internal(t.id)) a where t.is_active) as seis_tipos_por_taller;
