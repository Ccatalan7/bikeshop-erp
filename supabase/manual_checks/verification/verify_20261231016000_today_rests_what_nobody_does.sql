-- 20261231016000 · Lo que nadie hace sale de «Hoy» o descansa. Sólo lectura: divide por cero si algo falta.
select 1 / (case when public.agent_today_put_away_internal('tasks_old', 'calm', '{}', '{}', true)
                  and public.agent_today_put_away_internal('week_review', 'calm', '{}', '{}', false)
                  and not public.agent_today_put_away_internal('week_review', 'calm', '{}', '{}', true)
                  and public.agent_today_put_away_internal('cash_count', 'calm', '{"cash": {"last_difference": 0}}', '{}', true)
                  and not public.agent_today_put_away_internal('cash_count', 'calm', '{"cash": {"last_difference": -9000}}', '{}', true)
                  and not public.agent_today_put_away_internal('cash_count', 'first', '{"cash": {"last_difference": 0}}', '{cash_count}', true)
                  and public.agent_today_put_away_internal('stock_check', 'calm', '{}', '{stock_check}', true)
                  and not public.agent_today_put_away_internal('stock_count', 'calm', '{}', '{stock_check}', true) then 1 else 0 end) as la_regla;
select 1 / (case when pg_get_functiondef('public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)'::regprocedure) like '%case when v_quiet then public.agent_today_put_away_internal%'
                  and pg_get_functiondef('public.assistant_list_today_v1(integer)'::regprocedure) like '%aparte, sólo si preguntan por la semana pasada%' then 1 else 0 end) as puestas;
select 1 / (case when not has_function_privilege('authenticated', 'public.agent_today_quiet_mode_internal(uuid)', 'execute')
                  and not has_function_privilege('anon', 'public.agent_today_resting_internal(uuid, date)', 'execute')
                  and not has_function_privilege('service_role', 'public.agent_today_put_away_internal(text, text, jsonb, text[], boolean)', 'execute') then 1 else 0 end) as por_dentro;
