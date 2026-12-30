-- Vuelta atrás de 20261231046000. Para apagarlo sin esto: `company_settings.team_chat_mode` = 'off'.
-- Lo que se preguntó sigue en sus mensajes; se pierde sólo cuáles esperaban respuesta.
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
drop trigger if exists trg_messages_team_questions on public.messages;
drop trigger if exists trg_team_message_notices_broadcast on public.team_message_notices;
drop trigger if exists work_wake_team_messages on public.team_message_notices;
select pg_temp.unpatch_function('public.team_people_v1()', jsonb_build_array(
  jsonb_build_array('', $b$'chat', public.team_chat_mode_internal(shop) = 'on', $b$)));
select pg_temp.unpatch_function('public.team_message_next_due_internal(timestamptz)', jsonb_build_array(
  jsonb_build_array($a$  select min(plan.due_at) from public.team_message_plan_internal(p_now) plan$a$,
                    $b$  select min(due.at) from (select plan.due_at as at from public.team_message_plan_internal(p_now) plan
                            union all select again.due_at from public.team_question_again_internal(p_now) again) due$b$)));
create or replace function public.team_message_run_internal(p_now timestamptz)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  v_plan record;
  v_words record;
  v_asked integer := 0;
  v_host text := public.bike_portrait_host_internal();
  v_secret text;
begin
  for v_plan in select * from public.team_message_plan_internal(p_now) plan where plan.due_at <= p_now loop
    -- Quien lo anota pedido es quien avisa: dos pasadas juntas no avisan dos veces.
    update public.team_message_notices notice set asked = notice.asked + 1, asked_at = p_now
     where notice.user_id = v_plan.user_id and notice.message_id = any (v_plan.messages)
       and notice.rang_at is null and notice.seen_at is null
       and (notice.asked_at is null or notice.asked_at <= p_now - interval '5 minutes');
    if not found then continue; end if;
    select * into v_words from public.team_message_words_internal(v_plan.tenant_id, v_plan.messages);
    if v_words.title is null then continue; end if;
    if v_secret is null then
      select kept.decrypted_secret into v_secret from vault.decrypted_secrets kept
       where kept.name = 'push_notification_webhook_secret' and nullif(kept.decrypted_secret, '') is not null
       order by kept.created_at desc limit 1;
    end if;
    if v_secret is null or v_host is null then continue; end if;
    perform net.http_post(
      url := v_host || '/functions/v1/push-notification',
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-webhook-secret', v_secret),
      body := jsonb_build_object('type', 'TEAM_MESSAGES', 'table', 'messages', 'schema', 'public',
        'record', jsonb_build_object('tenant_id', v_plan.tenant_id, 'user_id', v_plan.user_id, 'message_ids', to_jsonb(v_plan.messages),
          'title', v_words.title, 'body', v_words.body, 'route', v_words.route, 'tag', v_words.tag)),
      timeout_milliseconds := 8000);
    v_asked := v_asked + 1;
  end loop;
  return jsonb_build_object('asked', v_asked);
end
$$;
revoke all on function public.team_message_run_internal(timestamptz) from public, anon, authenticated, service_role;
drop function if exists public.team_message_post_internal(uuid, uuid, uuid[], text);
drop function if exists public.team_question_again_internal(timestamptz);
drop function if exists public.team_inbox_v1();
drop function if exists public.team_chat_v1(uuid);
drop function if exists public.team_question_v1(uuid, text);
drop function if exists public.team_question_json_internal(public.team_questions, uuid);
drop function if exists public.team_questions_from_message();
drop function if exists public.team_chat_mate_internal(uuid, uuid);
do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
begin
  execute replace(source, $more$
    ('Lo que alguien del equipo le preguntó a otro; los mensajes no son de un trabajo.',
       array['team_questions']),$more$, '');
end
$policy$;
drop table if exists public.team_questions;
drop function if exists public.team_chat_mode_internal(uuid);
commit;
