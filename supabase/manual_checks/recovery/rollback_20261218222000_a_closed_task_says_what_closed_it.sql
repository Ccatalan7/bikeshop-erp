-- Vuelta atrás de 20261218222000_a_closed_task_says_what_closed_it.sql: el cierre deja de
-- nombrar el mensaje. Lo ya guardado en `result` se queda: es historia, no regla.

begin;

set local lock_timeout = '3s';

do $undo$
declare
  v_body text := pg_get_functiondef('public.chat_review_settle_action_internal(uuid)'::regprocedure);
  v_line text := $l$
               || coalesce(public.chat_review_closing_message_internal(v_action, v_reason), '{}'::jsonb)$l$;
  v_line2 text := $l$
             || coalesce(public.chat_review_closing_message_internal(v_action, v_reason), '{}'::jsonb)$l$;
begin
  if position('chat_review_closing_message_internal' in v_body) > 0 then
    execute replace(replace(v_body, v_line, ''), v_line2, '');
  end if;
end
$undo$;

drop function if exists public.chat_review_closing_message_internal(public.chat_review_actions, text);

notify pgrst, 'reload schema';

commit;
