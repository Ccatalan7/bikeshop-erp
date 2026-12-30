-- Comprobación de 20261231128000: cada línea se divide por cero si no se cumple.
select 1 / (case when pg_get_functiondef('public.chat_after_hours_context_internal(uuid)'::regprocedure) ~ 'chat_reply_jobs_internal\(v_reply\)'
                  and pg_get_functiondef('public.chat_after_hours_finish_internal(uuid,jsonb,jsonb,text,numeric,text,timestamptz)'::regprocedure) ~ 'if v_reply\.for_team then'
                  and pg_get_functiondef('public.claude_exam_queue_internal(uuid,timestamptz)'::regprocedure) ~ 'not reply\.for_team'
                  and pg_get_functiondef('public.claude_exam_spent_internal(uuid,timestamptz)'::regprocedure) ~ 'not reply\.for_team' then 1 else 0 end) as la_misma_funcion_escribe_las_dos;
select 1 / (case when count(*) = 1 then 1 else 0 end) as una_propuesta_no_sale from pg_constraint
 where conrelid = 'public.chat_after_hours_replies'::regclass and conname = 'chat_after_hours_replies_for_team_never_leaves' and convalidated;
select 1 / (case when not exists (select 1 from public.chat_after_hours_replies where for_team and (not replay or state in ('sending', 'sent') or message_id is not null)) then 1 else 0 end) as nada_enviado;
select 1 / (case when has_function_privilege('authenticated', 'public.chat_reply_sheet_v1(uuid)', 'execute') and has_function_privilege('authenticated', 'public.chat_reply_propose_v1(uuid)', 'execute')
                  and not has_function_privilege('anon', 'public.chat_reply_sheet_v1(uuid)', 'execute') and not has_function_privilege('anon', 'public.chat_reply_propose_v1(uuid)', 'execute') then 1 else 0 end) as quien_puede;
select 1 / (case when count(*) = 5 and not bool_or(has_function_privilege('authenticated', oid, 'execute') or has_function_privilege('anon', oid, 'execute')
                                                   or has_function_privilege('service_role', oid, 'execute')) then 1 else 0 end) as por_dentro
  from pg_proc where pronamespace = 'public'::regnamespace
   and proname in ('chat_reply_proposal_on_internal', 'chat_reply_waiting_internal', 'chat_reply_jobs_internal', 'chat_reply_check_internal', 'chat_reply_proposal_json_internal');
