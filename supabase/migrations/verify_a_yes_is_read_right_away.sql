-- Comprobación de 20261231810000: cada línea se divide por cero si no se cumple.
select 1 / (case when 'chat_moves' = any (public.work_workers_internal())
                  and pg_get_functiondef('public.work_run_internal(text)'::regprocedure) ~ 'chat_moves_run_internal'
                  and pg_get_functiondef('public.work_next_due_internal(text,timestamptz)'::regprocedure) ~ 'chat_moves_next_due_internal' then 1 else 0 end) as es_un_trabajador_de_la_pasada;
select 1 / (case when exists (select from pg_trigger where tgrelid = 'public.messages'::regclass and tgname = 'work_wake_chat_moves' and tgenabled <> 'D') then 1 else 0 end) as lo_despierta_el_mensaje;
select 1 / (case when pg_get_functiondef('public.dispatch_chat_reviews(uuid[],boolean,boolean)'::regprocedure) ~ 'chat_moves_a_job_internal' then 1 else 0 end) as la_lectura_no_espera;
select 1 / (case when not has_function_privilege('authenticated', 'public.chat_moves_run_internal(timestamptz)', 'execute')
                  and not has_function_privilege('anon', 'public.chat_moves_a_job_internal(uuid,uuid,uuid)', 'execute')
                  and not has_function_privilege('authenticated', 'public.chat_moves_pending_internal(timestamptz)', 'execute') then 1 else 0 end) as por_dentro;
