select 1 / (case when pg_get_functiondef('private.ai_claude_daily_use(uuid,timestamptz)'::regprocedure) like '%not call.ours%' then 1 else 0 end) as cuenta_lo_del_taller;
select 1 / (case when not has_function_privilege('authenticated', 'private.ai_claude_daily_use(uuid,timestamptz)', 'execute')
                   and not has_function_privilege('anon', 'private.ai_claude_daily_use(uuid,timestamptz)', 'execute') then 1 else 0 end) as sigue_cerrada;
