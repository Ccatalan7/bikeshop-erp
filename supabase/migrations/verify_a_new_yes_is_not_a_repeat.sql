-- Comprobación de 20261231127000: cada línea se divide por cero si no se cumple.
select 1 / (case when pg_get_functiondef('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure) ~ 'chat_review_repeats_internal\(v_review, v_kind, v_job_id, v_step, v_task_kind'
                  and pg_get_functiondef('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure) !~ 'previous\.evidence_message_ids && v_evidence'
                  and pg_get_functiondef('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure) ~ 'chat_review_supersedes_internal\(fresh, previous\)'
                  and pg_get_functiondef('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure) ~ '''botadas'', v_thrown' then 1 else 0 end) as compara_lo_que_es;
select 1 / (case when pg_get_functiondef('public.claude_act_hold_internal(public.chat_review_actions)'::regprocedure) ~ 'ya_se_deshizo' then 1 else 0 end) as deshecho_pregunta;
select 1 / (case when pg_get_functiondef('public.agent_today_work_internal(uuid,uuid,timestamptz)'::regprocedure) ~ 'chat_review_said_after_internal\(p_tenant_id, action\.review_id\)'
                  and pg_get_functiondef('public.agent_today_work_internal(uuid,uuid,timestamptz)'::regprocedure) ~ '''after'', said\.said_after'
                  and pg_get_functiondef('public.agent_today_line_internal(text,jsonb,timestamptz,text)'::regprocedure) ~ 'y después escribió' then 1 else 0 end) as se_ve_lo_que_escribio;
-- Lo que es sólo gracias, y lo que puede ser un sí.
select 1 / (case when bool_and(public.chat_only_thanks_internal(said.text) = said.thanks) then 1 else 0 end) as gracias_no_es_un_si
  from (values ('Gracias', true), ('Muchas gracias!!', true), ('Hola, muchas gracias por todo', true), ('gracias a ustedes 🙌', true),
               ('Ya ok dale.....', false), ('ok gracias', false), ('gracias, hágale', false), ('👍', false), ('sí', false), ('', false),
               ('gracias, ¿cuándo puedo ir?', false)) said(text, thanks);
select 1 / (case when count(*) = 5 and not bool_or(has_function_privilege('authenticated', oid, 'execute') or has_function_privilege('anon', oid, 'execute')
                                                   or has_function_privilege('service_role', oid, 'execute')) then 1 else 0 end) as por_dentro
  from pg_proc where pronamespace = 'public'::regnamespace
   and proname in ('chat_only_thanks_internal', 'chat_review_same_lines_internal', 'chat_review_repeats_internal', 'chat_review_supersedes_internal',
                   'chat_review_said_after_internal');
-- Dos cosas por el mismo precio son dos; la misma, dicha junta o separada, es una.
select 1 / (case when not public.chat_review_same_lines_internal('{"lineas":[{"nombre":"Cadena 8v","cantidad":1,"precio":15000}]}', '{"lineas":[{"nombre":"Pastillas","cantidad":1,"precio":15000}]}')
                  and public.chat_review_same_lines_internal('{"lineas":[{"nombre":"Pastillas y disco","cantidad":1,"precio":22000}]}',
                        '{"lineas":[{"nombre":"Pastillas de freno","cantidad":1,"precio":8000},{"nombre":"Disco","cantidad":1,"precio":14000}],"cambios":null}')
                  and public.chat_review_same_lines_internal('{"tarea_tipo":"otra"}', '{"lineas":null,"cambios":null}') then 1 else 0 end) as mismas_lineas;
