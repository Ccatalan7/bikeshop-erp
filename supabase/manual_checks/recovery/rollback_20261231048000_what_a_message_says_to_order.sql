-- Vuelta atrás de 20261231048000. Los repuestos anotados desde un mensaje quedan en su trabajo; el mensaje deja de
-- mostrarlos. Se pierde sólo de qué mensaje salió cada uno.
begin;
set local lock_timeout = '5s';
do $chat$
declare
  source text := pg_get_functiondef('public.team_chat_v1(uuid)'::regprocedure);
  added text := '
    ''needs'', public.team_needs_internal(shop, p_conversation_id, me),';
begin
  if cardinality(string_to_array(source, added)) <> 2 then
    raise exception 'team_chat_v1 cambió después: revisar antes de volver atrás';
  end if;
  execute replace(source, added, '');
end
$chat$;
do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  added text := 'array[''team_questions'', ''team_message_needs'']';
begin
  if cardinality(string_to_array(source, added)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, added, 'array[''team_questions'']');
end
$policy$;
drop function public.team_about_v1(uuid, jsonb);
drop function public.team_need_v1(uuid, uuid, text, uuid, numeric);
drop function public.team_needs_internal(uuid, uuid, uuid);
drop table public.team_message_needs;
commit;
