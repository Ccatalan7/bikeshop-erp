-- Vuelta atrás de 20261231430000_a_chat_notice_says_what_is_unread.sql.
--
-- Antes: subir la función push-notification anterior y no publicar una app que mande `app_build`. Un teléfono con esa app
-- no se registra sin la columna: por eso la columna se deja, vacía, y sólo se rehace lo demás.
begin;
set local lock_timeout = '3s';

drop trigger if exists trg_conversation_participants_read_signal on public.conversation_participants;
drop function if exists public.invoke_push_notification_for_team_read();
drop function if exists public.chat_notice_v1(uuid, uuid[]);

do $$
declare
  v_internal text := pg_get_functiondef('public.notice_devices_internal(uuid, uuid[], text, timestamptz, boolean)'::regprocedure);
  v_notices text := pg_get_functiondef('public.notice_devices_v1(uuid, uuid[], text)'::regprocedure);
  v_team text := pg_get_functiondef('public.team_message_devices_v1(uuid, uuid[])'::regprocedure);
  v_post text := pg_get_functiondef('public.team_message_post_internal(uuid, uuid, uuid[], text)'::regprocedure);
begin
  drop function public.notice_devices_v1(uuid, uuid[], text);
  drop function public.team_message_devices_v1(uuid, uuid[]);
  drop function public.notice_devices_internal(uuid, uuid[], text, timestamptz, boolean);
  execute replace(replace(replace(v_internal, ', app_build integer)', ')'), ', token.app_build', ''),
                  'device.updated_at, people.rings_until, null', 'device.updated_at, people.rings_until');
  execute replace(v_notices, ', app_build integer)', ')');
  execute replace(v_team, ', app_build integer)', ')');
  execute replace(v_post, ', ''note'', nullif(ltrim(p_prefix, '' ·''), '''')', '');
end
$$;
revoke all on function public.notice_devices_internal(uuid, uuid[], text, timestamptz, boolean) from public, anon, authenticated, service_role;
revoke all on function public.notice_devices_v1(uuid, uuid[], text) from public, anon, authenticated;
revoke all on function public.team_message_devices_v1(uuid, uuid[]) from public, anon, authenticated;
grant execute on function public.notice_devices_v1(uuid, uuid[], text) to service_role;
grant execute on function public.team_message_devices_v1(uuid, uuid[]) to service_role;

commit;
