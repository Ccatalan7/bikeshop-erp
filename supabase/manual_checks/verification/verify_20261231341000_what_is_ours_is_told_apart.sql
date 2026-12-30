-- Lee lo que dejó 20261231341000, sin tocar nada.
select 1/(case when not has_function_privilege('service_role', 'private.ai_claude_calls(uuid,timestamptz)', 'execute')
                and not has_function_privilege('authenticated', 'private.ai_claude_calls(uuid,timestamptz)', 'execute')
                and not has_function_privilege('authenticated', 'public.ai_claude_spend_by_day_internal(uuid,timestamptz)', 'execute')
                and not has_function_privilege('anon', 'public.ai_claude_spend_by_day_internal(uuid,timestamptz)', 'execute') then 1 else 0 end) as permisos;
-- El medidor suma lo mismo que lo del taller y lo nuestro juntos, y de cada gasto se sabe de quién es.
select 1/(case when not exists (
    select 1 from public.ai_credit_settings s
     cross join lateral private.ai_claude_spend(s.tenant_id, date_trunc('month', clock_timestamp() at time zone 'UTC') at time zone 'UTC') spend
     cross join lateral (select coalesce(sum(day.microusd), 0) as total, count(*) filter (where day.ours is null) as nadie
                           from public.ai_claude_spend_by_day_internal(s.tenant_id) day) days
     where spend.assistant + spend.chats + spend.erp_tasks <> days.total or days.nadie > 0) then 1 else 0 end) as cuadra;
-- Los exámenes nunca salen como gasto del taller.
select 1/(case when not exists (
    select 1 from public.ai_credit_settings s cross join lateral public.ai_claude_spend_by_day_internal(s.tenant_id) day
     where day.task in ('model_exam', 'chat_review_cases') and not day.ours) then 1 else 0 end) as examenes_aparte;
