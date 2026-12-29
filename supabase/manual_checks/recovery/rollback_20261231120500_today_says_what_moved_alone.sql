-- Vuelta atrás de 20261231120500: «Automático» vuelve a leer sólo lo que Claude aplicó de un chat.
begin;
set local lock_timeout = '3s';
do $$
declare
  v_source text := pg_get_functiondef('public.agent_today_v1()'::regprocedure);
  v_new text := $new$        select did.item, did.at from public.claude_did_internal(v_tenant, v_now - interval '24 hours') did
$new$;
begin
  if (length(v_source) - length(replace(v_source, v_new, ''))) / length(v_new) <> 1 then
    raise exception 'agent_today_v1: la lista de lo automático no calza una vez';
  end if;
  execute replace(v_source, v_new, $old$        select jsonb_strip_nulls(jsonb_build_object('what', 'chat', 'kind', action.kind, 'at', action.applied_at,
                 'title', action.payload->>'tarea_titulo', 'action_id', action.id,
                 'conversation_id', action.conversation_id)), action.applied_at
          from public.chat_review_actions action
         where action.tenant_id = v_tenant and action.state = 'applied' and action.applied_auto
           and action.applied_at > v_now - interval '24 hours'
$old$);
end;
$$;
drop function public.claude_did_internal(uuid, timestamptz);
commit;
