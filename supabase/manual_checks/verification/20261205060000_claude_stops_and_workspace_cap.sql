-- Read-back de 20261205060000_claude_stops_and_workspace_cap.
select 1 / (case when exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'ai_credit_settings'
       and column_name = 'workspace_cap_microusd')
  and not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'chat_review_runtime'
       and column_name = 'monthly_cap_usd')
then 1 else 0 end) as el_tope_vive_en_un_solo_lugar;

select 1 / (case when not exists (
    select 1 from public.ai_credit_settings settings
     where settings.workspace_cap_microusd is null)
then 1 else 0 end) as cada_taller_con_medidor_tiene_su_tope;

select 1 / (case when has_function_privilege('authenticated', 'public.ai_credit_cap_set_v1(numeric)', 'execute')
  and not has_function_privilege('anon', 'public.ai_credit_cap_set_v1(numeric)', 'execute')
  and has_function_privilege('service_role', 'public.ai_claude_stopped_v1(uuid,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.ai_claude_stopped_v1(uuid,text)', 'execute')
  and not has_function_privilege('anon', 'public.ai_claude_stopped_v1(uuid,text)', 'execute')
then 1 else 0 end) as el_tope_lo_cambia_quien_administra_y_el_aviso_solo_el_servidor;

select 1 / (case when exists (
    select 1 from pg_trigger
     where tgrelid = 'public.assistant_provider_attempts'::regclass
       and tgname = 'trg_assistant_attempt_claude_stop'
       and not tgisinternal)
then 1 else 0 end) as el_asistente_avisa_cuando_claude_se_detiene;

select 1 / (case when (select spend.assistant >= 0 and spend.chats >= 0 and spend.erp_tasks >= 0
                         from private.ai_claude_spend(gen_random_uuid(), now()) spend)
then 1 else 0 end) as el_gasto_por_fuente_se_lee;

select 1 / (case when pg_get_functiondef('public.chat_review_overview_v1(uuid)'::regprocedure)
    like '%tope_mensual%'
  and pg_get_functiondef('public.chat_review_overview_v1(uuid)'::regprocedure)
    like '%month_chats_cost_usd%'
then 1 else 0 end) as la_pagina_de_chats_compara_todo_el_erp_con_el_tope;
