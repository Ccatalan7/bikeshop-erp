-- Comprobación de 20261231121000: cada línea se divide por cero si no se cumple.
select 1 / (case when 'ready_button' = any (public.work_workers_internal())
                  and pg_get_functiondef('public.work_run_internal(text)'::regprocedure) ~ 'ready_button_run_internal'
                  and pg_get_functiondef('public.work_next_due_internal(text,timestamptz)'::regprocedure) ~ '''ready_button''' then 1 else 0 end) as es_un_trabajador_de_la_pasada;
select 1 / (case when exists (select from pg_trigger where tgrelid = 'public.messages'::regclass and tgname = 'work_wake_ready_button' and tgenabled <> 'D')
             then 1 else 0 end) as lo_despierta_el_aviso;
select 1 / (case when pg_get_functiondef('public.job_ready_by_message_internal(uuid)'::regprocedure) ~ 'ya_se_miro.*claude_act_touched_internal'
                  and pg_get_functiondef('public.move_mechanic_job_internal(uuid,uuid,uuid,text,text,text,uuid,text,text,uuid,text)'::regprocedure)
                        ~ 'v_undo.step_source is distinct from ''accion''' then 1 else 0 end) as manda_la_persona_y_se_deshace;
select 1 / (case when not has_function_privilege('authenticated', 'public.ready_button_run_internal(timestamptz)', 'execute')
                  and not has_function_privilege('anon', 'public.ready_button_run_internal(timestamptz)', 'execute')
                  and not has_function_privilege('service_role', 'public.ready_button_run_internal(timestamptz)', 'execute') then 1 else 0 end) as por_dentro;
