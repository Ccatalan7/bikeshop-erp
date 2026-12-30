-- Vuelta atrás de 20261231215000. Las preguntas y sus respuestas quedan en el chat de cada dos; sólo se pierde desde qué
-- fila de «Hoy» salieron.
begin;
set local lock_timeout = '5s';
do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  added text := 'array[''team_questions'', ''team_message_needs'', ''today_asks'']';
begin
  if cardinality(string_to_array(source, added)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, added, 'array[''team_questions'', ''team_message_needs'']');
end
$policy$;
drop function public.today_ask_read_v1(uuid);
drop function public.today_ask_v1(uuid, text, uuid, text);
drop function public.today_asks_v1();
drop function public.today_asks_internal(uuid, uuid, uuid);
drop table public.today_asks;
commit;
