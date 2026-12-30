-- Lee lo que dejó 20261231340000, sin tocar nada.
select 1/(case when has_function_privilege('service_role', 'public.ai_usage_record_v1(uuid,text,text,integer,integer,integer,integer,integer,bigint,text)', 'execute')
                and not has_function_privilege('authenticated', 'public.ai_usage_record_v1(uuid,text,text,integer,integer,integer,integer,integer,bigint,text)', 'execute')
                and not has_function_privilege('anon', 'public.ai_usage_record_v1(uuid,text,text,integer,integer,integer,integer,integer,bigint,text)', 'execute')
                and not has_function_privilege('authenticated', 'public.ai_claude_spend_by_day_internal(uuid,timestamptz)', 'execute') then 1 else 0 end) as permisos;
select 1/(case when (select count(*) from pg_proc where proname = 'ai_usage_record_v1') = 1 then 1 else 0 end) as una_sola;
-- El medidor da lo mismo que la suma por tarea y día.
select 1/(case when not exists (
    select 1 from public.ai_credit_settings s
     cross join lateral private.ai_claude_spend(s.tenant_id, date_trunc('month', clock_timestamp() at time zone 'UTC') at time zone 'UTC') spend
     cross join lateral (select coalesce(sum(day.microusd), 0) as total from public.ai_claude_spend_by_day_internal(s.tenant_id) day) days
     where spend.assistant + spend.chats + spend.erp_tasks <> days.total) then 1 else 0 end) as cuadra;
select 1/(case when (select prosrc from pg_proc where oid = 'private.ai_claude_calls(uuid,timestamptz)'::regprocedure) ~ 'supplier_chat_reads' then 1 else 0 end) as chats_de_proveedores;
