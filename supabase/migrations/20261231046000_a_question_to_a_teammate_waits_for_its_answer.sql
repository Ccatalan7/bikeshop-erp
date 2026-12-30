-- Una pregunta a un compañero queda esperando hasta que esa persona la contesta (dueño, 2026-12-29).
--
-- En el chat del taller dos personas contestaban con la misma cara: una pregunta quedó sin respuesta porque
-- quien la hizo se fue y otro siguió la conversación, y el visto lo marcaba el computador. En un chat directo:
--
-- 1. `team_questions`: un mensaje que espera respuesta (`metadata.awaits_reply`, o puesto después). La contesta
--    el mensaje con que esa persona le responde citándola; «Lo reviso» y «Estoy atendiendo»
--    (`metadata.team_quick = 'on_it'`) dicen que la vio y viene, y sigue esperando. Quien preguntó puede soltarla
--    o decir que falta.
-- 2. `team_chat_v1`: en un chat directo, si lo que escribí se avisó y cuándo lo vio, y las preguntas.
-- 3. `team_inbox_v1`: una fila por compañero con lo último, lo que me espera y lo que espero.
-- 4. La que sigue sin contestar vuelve a sonar una vez, a los diez minutos, si no dijo que viene.
-- 5. Los cambios de una pregunta y la hora del aviso llegan por la señal en vivo de los chats.
--
-- Interruptor `company_settings.team_chat_mode` (`off` / `on`); sin fila, apagado: nada se anota y las tres
-- funciones contestan `{"mode": "off"}`.
--
-- Prueba: supabase/tests/a_question_to_a_teammate_waits_for_its_answer.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231046000_a_question_to_a_teammate_waits_for_its_answer.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void language plpgsql as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits) loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end
$$;

create table public.team_questions (
  message_id uuid primary key references public.messages(id) on delete cascade,
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  asked_by uuid not null references auth.users(id) on delete cascade,
  asked_to uuid not null references auth.users(id) on delete cascade,
  asked_at timestamptz not null default clock_timestamp(),
  -- «Lo reviso», «Estoy atendiendo»: la vio y viene.
  on_it_at timestamptz,
  answered_at timestamptz,
  answer_id uuid references public.messages(id) on delete set null,
  -- Quien preguntó ya no la espera.
  dropped_at timestamptz,
  rang_again_at timestamptz,
  check (asked_by <> asked_to)
);
create index team_questions_open on public.team_questions (tenant_id, asked_to, asked_at)
  where answered_at is null and dropped_at is null;
create index team_questions_by_chat on public.team_questions (conversation_id, asked_at desc);
comment on table public.team_questions is
  'Lo que alguien del equipo le preguntó a otro y si ya se lo contestó (20261231046000).';
alter table public.team_questions enable row level security;
revoke all on public.team_questions from public, anon, authenticated, service_role;

do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  anchor text := 'excluded(why, names) as (values';
begin
  if cardinality(string_to_array(source, anchor)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, anchor, anchor || $more$
    ('Lo que alguien del equipo le preguntó a otro; los mensajes no son de un trabajo.',
       array['team_questions']),$more$);
end
$policy$;

create function public.team_chat_mode_internal(p_tenant_id uuid)
returns text language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select coalesce((select case when lower(btrim(setting.value)) = 'on' then 'on' else 'off' end
                     from public.company_settings setting
                    where setting.tenant_id = p_tenant_id and setting.key = 'team_chat_mode' limit 1), 'off')
$$;

-- La otra persona de un chat directo del equipo; nulo en uno de grupo, de tareas o con un cliente.
create function public.team_chat_mate_internal(p_conversation_id uuid, p_user_id uuid)
returns uuid language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select case when count(*) = 2 and bool_or(member.user_id = p_user_id)
              then (array_agg(member.user_id) filter (where member.user_id <> p_user_id))[1] end
    from public.conversations chat
    join public.conversation_participants member on member.conversation_id = chat.id and member.tenant_id = chat.tenant_id
   where chat.id = p_conversation_id and chat.type = 'internal' and coalesce(chat.is_group, false) is false
$$;

-- ── La pregunta nace y se contesta con los mensajes ────────────────────────────────────────────────
create function public.team_questions_from_message()
returns trigger language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  v_mate uuid;
  v_answers uuid := case when new.metadata #>> '{reply_to,message_id}' ~* '^[0-9a-f-]{36}$'
                         then (new.metadata #>> '{reply_to,message_id}')::uuid end;
begin
  if public.team_chat_mode_internal(new.tenant_id) <> 'on' then
    return null;
  end if;
  v_mate := public.team_chat_mate_internal(new.conversation_id, new.sender_id);
  if v_mate is null then
    return null;
  end if;
  if v_answers is not null then
    if new.metadata ->> 'team_quick' = 'on_it' then
      update public.team_questions question set on_it_at = clock_timestamp()
       where question.message_id = v_answers and question.asked_to = new.sender_id
         and question.answered_at is null and question.dropped_at is null;
    else
      update public.team_questions question set answered_at = clock_timestamp(), answer_id = new.id
       where question.message_id = v_answers and question.asked_to = new.sender_id
         and question.answered_at is null and question.dropped_at is null;
    end if;
  end if;
  if new.metadata ->> 'awaits_reply' = 'true' then
    insert into public.team_questions (message_id, tenant_id, conversation_id, asked_by, asked_to)
    values (new.id, new.tenant_id, new.conversation_id, new.sender_id, v_mate)
    on conflict (message_id) do nothing;
  end if;
  return null;
exception when others then
  -- La pregunta es aparte: nunca impide guardar el mensaje.
  raise warning 'team question: %', sqlstate;
  return null;
end
$$;
create trigger trg_messages_team_questions after insert on public.messages
  for each row when (new.external_provider is null and new.message_direction is null and new.sender_id is not null
                     and (new.metadata ? 'awaits_reply' or new.metadata ? 'reply_to'))
  execute function public.team_questions_from_message();

create function public.team_question_json_internal(p_question public.team_questions, p_me uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', p_question.message_id, 'chat_id', p_question.conversation_id, 'mine', nullif(p_question.asked_by = p_me, false),
    'at', p_question.asked_at, 'on_it_at', p_question.on_it_at, 'answered_at', p_question.answered_at,
    'answer_id', p_question.answer_id,
    'words', (select left(regexp_replace(btrim(coalesce(
                case when message.type = 'image' then coalesce(nullif(btrim(message.metadata ->> 'caption'), ''), 'Foto') end,
                case when message.type = 'file' and not message.metadata ? 'transcript'
                     then case when lower(coalesce(message.metadata ->> 'content_type', message.metadata ->> 'mime_type', '')) like 'audio/%' then 'Nota de voz' else 'Archivo' end end,
                public.message_said_internal(message.content, message.metadata))), '\s+', ' ', 'g'), 240)
              from public.messages message where message.id = p_question.message_id)))
$$;

-- `ask`: espera respuesta (se puede poner en cualquier mensaje propio). `drop`: ya no. `again`: lo que contestó no
-- alcanza. Sólo quien la hizo.
create function public.team_question_v1(p_message_id uuid, p_action text)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  me uuid := auth.uid();
  shop uuid := public.erp_member_tenant_id();
  v_message public.messages%rowtype;
  v_mate uuid;
  v_question public.team_questions%rowtype;
begin
  if me is null or shop is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  if public.team_chat_mode_internal(shop) <> 'on' then
    return jsonb_build_object('mode', 'off');
  end if;
  if p_action not in ('ask', 'drop', 'again') then
    raise exception 'Acción desconocida' using errcode = '22023';
  end if;
  select * into v_message from public.messages message
   where message.id = p_message_id and message.tenant_id = shop and message.sender_id = me;
  v_mate := public.team_chat_mate_internal(v_message.conversation_id, me);
  if v_mate is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  if p_action = 'ask' then
    insert into public.team_questions as question (message_id, tenant_id, conversation_id, asked_by, asked_to)
    values (v_message.id, shop, v_message.conversation_id, me, v_mate)
    on conflict (message_id) do update set dropped_at = null;
  elsif p_action = 'drop' then
    update public.team_questions set dropped_at = clock_timestamp() where message_id = p_message_id and dropped_at is null;
  else
    update public.team_questions set answered_at = null, answer_id = null, on_it_at = null, dropped_at = null, rang_again_at = null
     where message_id = p_message_id;
  end if;
  insert into public.work_wakeups (worker) values ('team_messages');
  select * into v_question from public.team_questions question where question.message_id = p_message_id;
  return jsonb_build_object('mode', 'on') || case when v_question.message_id is null or v_question.dropped_at is not null then '{}'::jsonb
    else jsonb_build_object('question', public.team_question_json_internal(v_question, me)) end;
end
$$;

-- ── Un chat directo: qué pasó con lo que escribí, y las preguntas ──────────────────────────────────
create function public.team_chat_v1(p_conversation_id uuid)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  me uuid := auth.uid();
  shop uuid := public.erp_member_tenant_id();
begin
  if me is null or shop is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  if public.team_chat_mode_internal(shop) <> 'on' or public.team_chat_mate_internal(p_conversation_id, me) is null then
    return jsonb_build_object('mode', 'off');
  end if;
  return jsonb_build_object('mode', 'on',
    'sent', (select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                      'id', told.message_id, 'rang_at', told.rang_at, 'seen_at', told.seen_at, 'waits', nullif(told.waits and told.rang_at is null, false)))
                    order by told.message_sequence), '[]'::jsonb)
               from (select notice.* from public.team_message_notices notice
                      join public.messages message on message.id = notice.message_id and message.sender_id = me
                     where notice.conversation_id = p_conversation_id and notice.tenant_id = shop
                     order by notice.message_sequence desc limit 60) told),
    'questions', (select coalesce(jsonb_agg(public.team_question_json_internal(question, me) order by question.asked_at), '[]'::jsonb)
                    from public.team_questions question
                   where question.conversation_id = p_conversation_id and question.tenant_id = shop and question.dropped_at is null
                     and (question.answered_at is null or question.answered_at > now() - interval '14 days')));
end
$$;

-- ── Los compañeros, una fila cada uno ──────────────────────────────────────────────────────────────
create function public.team_inbox_v1()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  me uuid := auth.uid();
  shop uuid := public.erp_member_tenant_id();
  v_team jsonb;
begin
  if me is null or shop is null then
    raise exception 'No autorizado' using errcode = '42501';
  end if;
  if public.team_chat_mode_internal(shop) <> 'on' then
    return jsonb_build_object('mode', 'off');
  end if;
  v_team := public.team_people_v1();
  return v_team || jsonb_build_object('mode', 'on', 'people', (
    select coalesce(jsonb_agg(person.value || jsonb_strip_nulls(jsonb_build_object(
             'chat_id', chat.id, 'unread', nullif(chat.unread, 0), 'last', chat.last,
             'asks_me', nullif(waiting.asks_me, '[]'::jsonb), 'i_ask', nullif(waiting.i_ask, '[]'::jsonb),
             'unseen', case when unseen.how_many > 0 then jsonb_build_object('count', unseen.how_many, 'from', unseen.from_name, 'at', unseen.at) end))
             order by coalesce(jsonb_array_length(waiting.asks_me), 0) > 0 desc, chat.last_at desc nulls last, person.ordinality), '[]'::jsonb)
      from jsonb_array_elements(v_team -> 'people') with ordinality person
      left join lateral (
        select direct.id,
               (select count(*) from public.team_message_notices notice
                 where notice.conversation_id = direct.id and notice.user_id = me and notice.seen_at is null) as unread,
               latest.created_at as last_at,
               jsonb_strip_nulls(jsonb_build_object('at', latest.created_at, 'mine', nullif(latest.sender_id = me, false),
                 'words', case when latest.type = 'image' then coalesce(nullif(btrim(latest.metadata ->> 'caption'), ''), 'Foto')
                               when latest.type = 'file' and not latest.metadata ? 'transcript'
                                 then case when lower(coalesce(latest.metadata ->> 'content_type', latest.metadata ->> 'mime_type', '')) like 'audio/%' then 'Nota de voz' else 'Archivo' end
                               else left(regexp_replace(btrim(coalesce(public.message_said_internal(latest.content, latest.metadata), '')), '\s+', ' ', 'g'), 160) end)) as last
          from public.conversations direct
          join public.conversation_participants mine on mine.conversation_id = direct.id and mine.user_id = me
          join public.conversation_participants theirs on theirs.conversation_id = direct.id and theirs.user_id = (person.value ->> 'user_id')::uuid
          left join lateral (select message.created_at, message.sender_id, message.type, message.metadata, message.content
                               from public.messages message
                              where message.conversation_id = direct.id and coalesce(message.type, 'text') <> 'system'
                              order by message.message_sequence desc limit 1) latest on true
         where direct.tenant_id = shop and direct.type = 'internal' and coalesce(direct.is_group, false) is false
           and direct.status in ('active', 'pending') and (person.value ->> 'user_id')::uuid <> me
           and public.team_chat_mate_internal(direct.id, me) = (person.value ->> 'user_id')::uuid
         order by latest.created_at desc nulls last, direct.created_at limit 1) chat on true
      left join lateral (
        select coalesce(jsonb_agg(public.team_question_json_internal(question, me) order by question.asked_at) filter (where question.asked_to = me), '[]'::jsonb) as asks_me,
               coalesce(jsonb_agg(public.team_question_json_internal(question, me) order by question.asked_at) filter (where question.asked_by = me), '[]'::jsonb) as i_ask
          from public.team_questions question
         where question.tenant_id = shop and question.answered_at is null and question.dropped_at is null
           and ((question.asked_to = me and question.asked_by = (person.value ->> 'user_id')::uuid)
                or (question.asked_by = me and question.asked_to = (person.value ->> 'user_id')::uuid))) waiting on true
      -- Quien está en el taller y no ha visto lo que le escribieron: de quién y desde cuándo, nunca qué dice.
      left join lateral (
        select count(*) as how_many, min(notice.created_at) as at,
               (array_agg(split_part(btrim(coalesce(public.erp_actor_display_name(message.sender_id, shop), 'Equipo')), ' ', 1) order by notice.message_sequence desc))[1] as from_name
          from public.team_message_notices notice join public.messages message on message.id = notice.message_id
         where person.value ? 'here' and not person.value ? 'me' and notice.tenant_id = shop
           and notice.user_id = (person.value ->> 'user_id')::uuid and notice.seen_at is null and notice.created_at > now() - interval '2 days'
           and message.sender_id <> me) unseen on true));
end
$$;

-- La app pregunta una vez y sabe si estas pantallas están puestas.
select pg_temp.patch_function('public.team_people_v1()', jsonb_build_array(
  jsonb_build_array($a$  return jsonb_build_object('open', closes is not null, 'people', ($a$,
                    $b$  return jsonb_build_object('open', closes is not null, 'chat', public.team_chat_mode_internal(shop) = 'on', 'people', ($b$)));

-- ── Vuelve a sonar una vez ─────────────────────────────────────────────────────────────────────────
create function public.team_question_again_internal(p_now timestamptz)
returns table (tenant_id uuid, user_id uuid, messages uuid[], due_at timestamptz)
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select question.tenant_id, question.asked_to, array_agg(question.message_id order by question.asked_at),
         -- Con el taller cerrado no insiste: suena al abrir, con lo demás que espere.
         max(notice.rang_at) + interval '10 minutes'
    from public.team_questions question
    join public.team_message_notices notice on notice.message_id = question.message_id and notice.user_id = question.asked_to
   where question.answered_at is null and question.dropped_at is null and question.on_it_at is null and question.rang_again_at is null
     and notice.rang_at is not null and notice.rang_at > p_now - interval '12 hours'
     and public.team_chat_mode_internal(question.tenant_id) = 'on'
     and exists (select from public.notice_devices_internal(question.tenant_id, array[question.asked_to], null, p_now, true))
   group by question.tenant_id, question.asked_to
$$;

select pg_temp.patch_function('public.team_message_next_due_internal(timestamptz)', jsonb_build_array(
  jsonb_build_array($a$  select min(plan.due_at) from public.team_message_plan_internal(p_now) plan$a$,
                    $b$  select min(due.at) from (select plan.due_at as at from public.team_message_plan_internal(p_now) plan
                            union all select again.due_at from public.team_question_again_internal(p_now) again) due$b$)));

create function public.team_message_post_internal(p_tenant_id uuid, p_user_id uuid, p_messages uuid[], p_prefix text default '')
returns boolean language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  v_words record;
  v_host text := public.bike_portrait_host_internal();
  v_secret text;
begin
  select * into v_words from public.team_message_words_internal(p_tenant_id, p_messages);
  select kept.decrypted_secret into v_secret from vault.decrypted_secrets kept
   where kept.name = 'push_notification_webhook_secret' and nullif(kept.decrypted_secret, '') is not null
   order by kept.created_at desc limit 1;
  if v_words.title is null or v_secret is null or v_host is null then
    return false;
  end if;
  perform net.http_post(
    url := v_host || '/functions/v1/push-notification',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-webhook-secret', v_secret),
    body := jsonb_build_object('type', 'TEAM_MESSAGES', 'table', 'messages', 'schema', 'public',
      'record', jsonb_build_object('tenant_id', p_tenant_id, 'user_id', p_user_id, 'message_ids', to_jsonb(p_messages),
        'title', v_words.title || p_prefix, 'body', v_words.body, 'route', v_words.route, 'tag', v_words.tag)),
    timeout_milliseconds := 8000);
  return true;
end
$$;

create or replace function public.team_message_run_internal(p_now timestamptz)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  v_plan record;
  v_asked integer := 0;
  v_again integer := 0;
begin
  for v_plan in select * from public.team_message_plan_internal(p_now) plan where plan.due_at <= p_now loop
    -- Quien lo anota pedido es quien avisa: dos pasadas juntas no avisan dos veces.
    update public.team_message_notices notice set asked = notice.asked + 1, asked_at = p_now
     where notice.user_id = v_plan.user_id and notice.message_id = any (v_plan.messages)
       and notice.rang_at is null and notice.seen_at is null
       and (notice.asked_at is null or notice.asked_at <= p_now - interval '5 minutes');
    if not found then continue; end if;
    if public.team_message_post_internal(v_plan.tenant_id, v_plan.user_id, v_plan.messages) then
      v_asked := v_asked + 1;
    end if;
  end loop;
  for v_plan in select * from public.team_question_again_internal(p_now) again where again.due_at <= p_now loop
    update public.team_questions question set rang_again_at = p_now
     where question.message_id = any (v_plan.messages) and question.rang_again_at is null
       and question.answered_at is null and question.dropped_at is null and question.on_it_at is null;
    if not found then continue; end if;
    if public.team_message_post_internal(v_plan.tenant_id, v_plan.user_id, v_plan.messages, ' · espera respuesta') then
      v_again := v_again + 1;
    end if;
  end loop;
  return jsonb_build_object('asked', v_asked) || case when v_again > 0 then jsonb_build_object('again', v_again) else '{}'::jsonb end;
end
$$;

-- Se avisó: diez minutos después toca mirar si contestó.
create trigger work_wake_team_messages after update of rang_at on public.team_message_notices
  for each row when (old.rang_at is null and new.rang_at is not null) execute function public.work_wake_from_row('team_messages');

-- Quien tiene el chat a la vista lo ve cambiar: la señal de siempre, que sólo dice cuál chat.
create trigger trg_team_questions_broadcast after insert or update on public.team_questions
  for each row execute function public.broadcast_messaging_change();
create trigger trg_team_message_notices_broadcast after update of rang_at on public.team_message_notices
  for each row when (old.rang_at is null and new.rang_at is not null and public.team_chat_mode_internal(new.tenant_id) = 'on')
  execute function public.broadcast_messaging_change();

revoke all on function public.team_chat_mode_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.team_chat_mate_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.team_questions_from_message() from public, anon, authenticated, service_role;
revoke all on function public.team_question_json_internal(public.team_questions, uuid) from public, anon, authenticated, service_role;
revoke all on function public.team_question_again_internal(timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.team_message_post_internal(uuid, uuid, uuid[], text) from public, anon, authenticated, service_role;
revoke all on function public.team_message_run_internal(timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.team_question_v1(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.team_chat_v1(uuid) from public, anon, authenticated, service_role;
revoke all on function public.team_inbox_v1() from public, anon, authenticated, service_role;
grant execute on function public.team_question_v1(uuid, text) to authenticated;
grant execute on function public.team_chat_v1(uuid) to authenticated;
grant execute on function public.team_inbox_v1() to authenticated;

commit;
