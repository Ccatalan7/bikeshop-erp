-- Comprobación de 20261231218000: cada línea se divide por cero si no se cumple.
select 1 / (case when (select relrowsecurity from pg_class where oid = 'public.today_claude_work'::regclass)
                  and not has_table_privilege('authenticated', 'public.today_claude_work', 'select') and not has_table_privilege('anon', 'public.today_claude_work', 'select')
                  and (select count(*) from pg_trigger where tgrelid = 'public.today_claude_work'::regclass and tgname like 'table_changes_broadcast_%') = 2 then 1 else 0 end) as la_tabla;
select 1 / (case when pg_get_functiondef('public.agent_today_v1()'::regprocedure) ~ 'today_claude_internal\(v_tenant, v_now\)'
                  and pg_get_functiondef('public.chat_reply_propose_v1(uuid)'::regprocedure) ~ 'chat_reply_ask_internal'
                  and pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) ~ 'today_claude_work'
                  and exists (select 1 from pg_trigger where tgrelid = 'public.chat_after_hours_replies'::regclass and tgname = 'today_claude_reply_done') then 1 else 0 end) as enganchada;
select 1 / (case when (select string_agg(p.proname, ' ' order by p.proname) from pg_proc p
                        where p.pronamespace = 'public'::regnamespace and p.proname like 'today_claude%' and has_function_privilege('authenticated', p.oid, 'execute'))
                      = 'today_claude_drop_v1 today_claude_quote_add_v1 today_claude_quote_undo_v1 today_claude_take_v1'
                  and not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'today_claude%' or p.proname = 'chat_reply_ask_internal')
                                     and has_function_privilege('anon', p.oid, 'execute'))
                  and has_function_privilege('service_role', 'public.today_claude_redeem_v1(uuid,text)', 'execute')
                  and has_function_privilege('service_role', 'public.today_claude_finish_v1(uuid,text,jsonb,text,numeric)', 'execute') then 1 else 0 end) as quien_puede;
select 1 / (case when exists (select 1 from public.claude_model_routes where route = 'today_prepare') then 1 else 0 end) as su_modelo;
