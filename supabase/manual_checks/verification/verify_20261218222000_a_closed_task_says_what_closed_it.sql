-- Verifica 20261218222000_a_closed_task_says_what_closed_it.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- La función que nombra el mensaje del cierre, fuera del alcance de la app.
select 1 / (to_regprocedure('public.chat_review_closing_message_internal(public.chat_review_actions,text)') is not null
            and not has_function_privilege('authenticated', 'public.chat_review_closing_message_internal(public.chat_review_actions,text)', 'execute')
            and not has_function_privilege('anon', 'public.chat_review_closing_message_internal(public.chat_review_actions,text)', 'execute'))::integer
       as funcion_cerrada;

-- El cierre la usa al saltar una propuesta y al cerrar una tarea.
select 1 / ((length(pg_get_functiondef('public.chat_review_settle_action_internal(uuid)'::regprocedure))
             - length(replace(pg_get_functiondef('public.chat_review_settle_action_internal(uuid)'::regprocedure),
                              'chat_review_closing_message_internal(v_action, v_reason)', '')))
            / length('chat_review_closing_message_internal(v_action, v_reason)') = 2)::integer
       as el_cierre_la_usa;
