-- Vuelta atrás de 20261231044000: un mensaje escrito con el taller cerrado vuelve a no sonar. Con la función
-- push-notification nueva puesta los mensajes suenan igual (si `team_message_devices_v1` no está, pregunta en
-- `notice_devices_v1`).
begin;
set local lock_timeout = '5s';
create function pg_temp.unpatch_function(p_function regprocedure, p_edits jsonb)
returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if position(v_edit->>1 in v_source) > 0 then
      v_source := replace(v_source, v_edit->>1, v_edit->>0);
    end if;
  end loop;
  execute v_source;
end
$$;
drop trigger if exists work_wake_team_messages on public.attendances;
drop trigger if exists work_wake_team_messages on public.web_push_devices;
drop trigger if exists work_wake_team_messages on public.user_fcm_tokens;
drop trigger if exists trg_messages_team_notices on public.messages;
select pg_temp.unpatch_function('public.work_workers_internal()', jsonb_build_array(jsonb_build_array('', $b$    'team_messages',
$b$)));
select pg_temp.unpatch_function('public.work_next_due_internal(text, timestamptz)', jsonb_build_array(jsonb_build_array('', $b$    when 'team_messages' then
      return public.team_message_next_due_internal(p_now);
$b$)));
select pg_temp.unpatch_function('public.work_run_internal(text)', jsonb_build_array(jsonb_build_array('', $b$    when 'team_messages' then
      return public.team_message_run_internal(clock_timestamp());
$b$)));
select pg_temp.unpatch_function('public.mark_conversation_read(uuid, uuid)', jsonb_build_array(jsonb_build_array('', $b$  if v_conversation.type = 'internal' then
    update public.team_message_notices notice set seen_at = clock_timestamp()
     where notice.conversation_id = v_conversation.id and notice.user_id = v_user_id and notice.seen_at is null
       and notice.message_sequence <= v_target_message.message_sequence;
  end if;

$b$)));
delete from public.work_wakeups where worker = 'team_messages';
drop function if exists public.team_message_run_internal(timestamptz);
drop function if exists public.team_message_words_internal(uuid, uuid[]);
drop function if exists public.team_message_next_due_internal(timestamptz);
drop function if exists public.team_message_plan_internal(timestamptz);
drop function if exists public.team_message_rang_v1(uuid[], uuid[], uuid[]);
drop function if exists public.team_message_notices_from_message();
drop function if exists public.team_message_devices_v1(uuid, uuid[]);
do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
begin
  execute replace(source, $more$
    ('A quién se le avisó de un mensaje del equipo y cuándo lo vio; los mensajes no son de un trabajo.',
       array['team_message_notices']),$more$, '');
end
$policy$;
drop table if exists public.team_message_notices;
-- `notice_devices_v1` sigue apoyada en `notice_devices_internal`: responde lo mismo que antes.
commit;
