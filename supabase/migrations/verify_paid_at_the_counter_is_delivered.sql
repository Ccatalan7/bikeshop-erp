-- Comprobación de 20261231820000: cada línea se divide por cero si no se cumple.
select 1 / (case when 'paid_gone' = any (public.work_workers_internal())
                  and pg_get_functiondef('public.work_run_internal(text)'::regprocedure) ~ 'paid_gone_run_internal'
                  and pg_get_functiondef('public.work_next_due_internal(text,timestamptz)'::regprocedure) ~ 'paid_gone_next_due_internal' then 1 else 0 end) as es_un_trabajador_de_la_pasada;
select 1 / (case when exists (select from pg_trigger where tgrelid = 'public.sales_payments'::regclass and tgname = 'work_wake_paid_gone' and tgenabled <> 'D') then 1 else 0 end) as lo_despierta_el_pago;
select 1 / (case when pg_get_functiondef('public.claude_did_internal(uuid,timestamptz)'::regprocedure) ~ 'pagó en el local'
                  and pg_get_functiondef('public.claude_acts_json_internal(uuid)'::regprocedure) ~ 'paid_gone'
                  and pg_get_functiondef('public.claude_act_set_v1(uuid,text,boolean)'::regprocedure) ~ 'paid_gone' then 1 else 0 end) as se_ve_y_se_apaga;
select 1 / (case when not has_function_privilege('authenticated', 'public.paid_gone_run_internal(timestamptz)', 'execute')
                  and not has_function_privilege('anon', 'public.paid_gone_pending_internal(timestamptz)', 'execute') then 1 else 0 end) as por_dentro;
