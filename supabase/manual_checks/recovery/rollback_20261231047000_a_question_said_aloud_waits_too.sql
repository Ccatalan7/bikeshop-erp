-- Vuelta atrás de 20261231047000: sólo espera respuesta lo que la app marcó, y lo citado en un mensaje queda como su
-- nombre. Lo que ya se anotó sigue esperando.
begin;
set local lock_timeout = '5s';
drop trigger if exists trg_messages_team_voice_question on public.messages;
create or replace trigger trg_messages_team_questions after insert on public.messages
  for each row when (new.external_provider is null and new.message_direction is null and new.sender_id is not null
                     and (new.metadata ? 'awaits_reply' or new.metadata ? 'reply_to'))
  execute function public.team_questions_from_message();
create or replace function public.team_questions_from_message()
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
create or replace function public.team_question_json_internal(p_question public.team_questions, p_me uuid)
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

create or replace function public.team_question_v1(p_message_id uuid, p_action text)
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

create or replace function public.team_inbox_v1()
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

create or replace function public.team_message_words_internal(p_tenant_id uuid, p_messages uuid[])
returns table (title text, body text, route text, tag text)
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  with said as (
    select message.conversation_id, message.message_sequence,
           coalesce(nullif(split_part(btrim(coalesce(public.erp_actor_display_name(message.sender_id, p_tenant_id), '')), ' ', 1), ''), 'Equipo') as who,
           regexp_replace(btrim(coalesce(nullif(btrim(message.metadata #>> '{transcript,text}'), ''),
             nullif(btrim(message.metadata ->> 'caption'), ''),
             case when message.type = 'image' then 'Foto'
                  when lower(coalesce(message.metadata ->> 'content_type', message.metadata ->> 'mime_type', '')) like 'audio/%' then 'Nota de voz'
                  when message.type = 'file' then coalesce(nullif(btrim(coalesce(message.metadata ->> 'filename', message.metadata ->> 'file_name')), ''), 'Archivo') end,
             message.content)), '\s+', ' ', 'g') as words
      from public.messages message where message.tenant_id = p_tenant_id and message.id = any (p_messages)
  ), told as (
    select said.*, row_number() over (order by said.message_sequence) as n, count(*) over () as total,
           (select count(distinct one.who) from said one) as people
      from said
  )
  select case when max(told.people) > 1 then 'Mensajes del equipo · ' || max(told.total)
              when max(told.total) > 1 then max(told.who) || ' · ' || max(told.total) || ' mensajes'
              else max(told.who) end,
         string_agg(case when told.people > 1 then told.who || ': ' else '' end
           || case when length(told.words) > 90 then rtrim(left(told.words, 88)) || '…' else told.words end, E'\n' order by told.n) filter (where told.n <= 3)
           || case when max(told.total) > 3 then E'\ny ' || (max(told.total) - 3) || ' más' else '' end,
         '/chat?conversation=' || (array_agg(told.conversation_id order by told.n desc))[1],
         (array_agg(told.conversation_id order by told.n desc))[1]::text
    from told having count(*) > 0
$$;
drop function if exists public.team_cards_v1(jsonb);
drop function if exists public.team_question_from_voice();
drop function if exists public.team_message_said_internal(text, text, jsonb);
drop function if exists public.team_asks_back_internal(text);
drop function if exists public.team_asks_internal(text);
commit;
