-- Read-back de 20261230130000.
select 1 / (not public.cash_count_due_internal('2026-12-10 15:00-03', '2026-12-16', 'America/Santiago')
        and public.cash_count_due_internal('2026-12-10 23:50-03', '2026-12-17', 'America/Santiago')
        and public.cash_count_due_internal(null, '2026-12-17', 'America/Santiago'))::integer as una_vez_por_semana;
select 1 / (not has_function_privilege('authenticated', 'public.cash_count_due_internal(timestamptz,date,text)', 'execute')
        and not has_function_privilege('anon', 'public.cash_count_days_internal(timestamptz,date,text)', 'execute')
        and not has_function_privilege('authenticated', 'public.agent_today_cash_internal(uuid,uuid,timestamptz)', 'execute'))::integer as solo_el_servidor;
select 1 / ((select prosrc from pg_proc where pronamespace = 'public'::regnamespace and proname = 'agent_today_cash_internal') ~ 'cash_count_due_internal'
        and (select prosrc from pg_proc where pronamespace = 'public'::regnamespace and proname = 'day_close_cash_internal') ~ 'cash_count_due_internal'
        and (select prosrc from pg_proc where pronamespace = 'public'::regnamespace and proname = 'day_close_notice_internal') ~ 'días sin contar')::integer as hoy_y_el_cierre_preguntan_lo_mismo;
