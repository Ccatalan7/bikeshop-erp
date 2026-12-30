-- Una pregunta dicha también espera, y lo que se cita en un mensaje del equipo tiene cara (dueño, 2026-12-29).
--
-- 1. El dueño dicta. `team_asks_internal` sabe si unas palabras piden respuesta: el mismo patrón con que la caja de
--    escribir pone «Espera respuesta» (`team_asks.dart`). Lo usa la base cuando quien escribió no lo dijo: una nota
--    de voz, que se lee después de enviada; una foto con su texto; un mensaje de una versión anterior de la app.
-- 2. Preguntar de vuelta («¿cuál?») no contesta: `team_asks_back_internal`. La primera sigue esperando y la nueva
--    queda para quien preguntó.
-- 3. «Hay que pedirle dos cámaras»: ¿a cuál? Un mensaje puede citar un trabajo, una bici, un producto o un cliente
--    (`metadata.about` = clase, id y nombre). `team_cards_v1` da su nombre de taller, su foto y en qué está, a cada
--    uno lo que puede ver. El aviso, la lista y «Hoy» lo dicen antes que el mensaje.
--
-- Prueba: supabase/tests/a_question_said_aloud_waits_too.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231047000_a_question_said_aloud_waits_too.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create function public.team_asks_internal(p_words text)
returns boolean language sql immutable parallel safe set search_path = pg_catalog as $$
  select coalesce(regexp_replace(btrim(lower(p_words)), '[ \t]+', ' ', 'g') ~ $re$[¿?]|(^|[.,;:!\n] ?)((y|oye|hola|ya|pero|entonces|oiga) )*(qué|cuál|cuáles|cual|cuales|cu[aá]nt[oa]s?|cuándo|d[oó]nde|quién|quiénes|quien|cómo|por qué|a qué|en qué|para qué|como (va|van|vas|está|están|quedó|quedaron|estamos|anda)|puedes|puede|podrías|podrás|puedo|podemos|alcanzas|alcanzaste|sabes|viste)( |$)|(^|[ .,;:!\n])(dime|cu[eé]ntame|conf[ií]rmame|resp[oó]ndeme|cont[eé]stame|m[aá]ndame|env[ií]ame|mu[eé]strame|me (cuentas|confirmas|respondes|contestas|mandas|envías)|necesito saber|quiero saber|(av[ií]same|me avisas|me dices)(?! (cuando|apenas|si|en cuanto|después|luego|mañana)))( |[.,;:!\n]|$)$re$, false)
$$;

create function public.team_asks_back_internal(p_words text)
returns boolean language sql immutable parallel safe set search_path = pg_catalog, public as $$
  select public.team_asks_internal((regexp_split_to_array(btrim(p_words), '[.,;:!\n]'))[1])
$$;

-- Lo que dice un mensaje del equipo en una línea, con lo que cita por delante: «Crown verde · ¿Quedó lista?».
create function public.team_message_said_internal(p_type text, p_content text, p_metadata jsonb)
returns text language sql immutable parallel safe set search_path = pg_catalog, public as $$
  select concat_ws(' · ', nullif(btrim(left(p_metadata #>> '{about,label}', 80)), ''),
    regexp_replace(btrim(coalesce(
      nullif(btrim(p_metadata #>> '{transcript,text}'), ''),
      nullif(btrim(p_metadata ->> 'caption'), ''),
      case when p_type = 'image' then 'Foto'
           when lower(coalesce(p_metadata ->> 'content_type', p_metadata ->> 'mime_type', '')) like 'audio/%' then 'Nota de voz'
           when p_type = 'file' then coalesce(nullif(btrim(coalesce(p_metadata ->> 'filename', p_metadata ->> 'file_name')), ''), 'Archivo') end,
      p_content, '')), '\s+', ' ', 'g'))
$$;

create or replace function public.team_questions_from_message()
returns trigger language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  v_mate uuid;
  v_answers uuid := case when new.metadata #>> '{reply_to,message_id}' ~* '^[0-9a-f-]{36}$'
                         then (new.metadata #>> '{reply_to,message_id}')::uuid end;
  -- El nombre de un archivo no es algo que alguien dijo.
  v_typed text := case when coalesce(new.type, 'text') = 'text' then new.content else new.metadata ->> 'caption' end;
begin
  if public.team_chat_mode_internal(new.tenant_id) <> 'on' then
    return null;
  end if;
  v_mate := public.team_chat_mate_internal(new.conversation_id, new.sender_id);
  if v_mate is null then
    return null;
  end if;
  if v_answers is not null then
    -- «¿Cuál?» no contesta: la pregunta sigue, y ahora hay otra de vuelta.
    if new.metadata ->> 'team_quick' = 'on_it' or public.team_asks_back_internal(v_typed) then
      update public.team_questions question set on_it_at = clock_timestamp()
       where question.message_id = v_answers and question.asked_to = new.sender_id
         and question.answered_at is null and question.dropped_at is null;
    else
      update public.team_questions question set answered_at = clock_timestamp(), answer_id = new.id
       where question.message_id = v_answers and question.asked_to = new.sender_id
         and question.answered_at is null and question.dropped_at is null;
    end if;
  end if;
  -- Quien escribe decide. Si no lo dijo (una versión anterior, una foto, una nota de voz), lo dicen sus palabras.
  if coalesce(new.metadata ->> 'awaits_reply' = 'true', public.team_asks_internal(v_typed)) then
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
create or replace trigger trg_messages_team_questions after insert on public.messages
  for each row when (new.external_provider is null and new.message_direction is null and new.sender_id is not null
                     and coalesce(new.type, 'text') <> 'system')
  execute function public.team_questions_from_message();

-- Una nota de voz se lee unos segundos después de enviada.
create function public.team_question_from_voice()
returns trigger language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  v_mate uuid;
begin
  if public.team_chat_mode_internal(new.tenant_id) <> 'on' or new.metadata ? 'awaits_reply'
     or not public.team_asks_internal(new.metadata #>> '{transcript,text}') then
    return null;
  end if;
  v_mate := public.team_chat_mate_internal(new.conversation_id, new.sender_id);
  if v_mate is not null then
    insert into public.team_questions (message_id, tenant_id, conversation_id, asked_by, asked_to, asked_at)
    values (new.id, new.tenant_id, new.conversation_id, new.sender_id, v_mate, new.created_at)
    on conflict (message_id) do nothing;
  end if;
  return null;
exception when others then
  raise warning 'team voice question: %', sqlstate;
  return null;
end
$$;
create trigger trg_messages_team_voice_question after update of metadata on public.messages
  for each row when (new.external_provider is null and new.message_direction is null and new.sender_id is not null
                     and new.metadata ? 'transcript' and not coalesce(old.metadata, '{}'::jsonb) ? 'transcript')
  execute function public.team_question_from_voice();

create or replace function public.team_question_json_internal(p_question public.team_questions, p_me uuid)
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', p_question.message_id, 'chat_id', p_question.conversation_id, 'mine', nullif(p_question.asked_by = p_me, false),
    'at', p_question.asked_at, 'on_it_at', p_question.on_it_at, 'answered_at', p_question.answered_at,
    'answer_id', p_question.answer_id,
    'words', (select left(public.team_message_said_internal(message.type, message.content, message.metadata), 240)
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
    -- También antes de que se lea su nota de voz: entonces ya no se anota sola.
    insert into public.team_questions as question (message_id, tenant_id, conversation_id, asked_by, asked_to, dropped_at)
    values (v_message.id, shop, v_message.conversation_id, me, v_mate, clock_timestamp())
    on conflict (message_id) do update set dropped_at = coalesce(question.dropped_at, excluded.dropped_at);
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
                 'words', left(public.team_message_said_internal(latest.type, latest.content, latest.metadata), 160))) as last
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

-- El aviso que esperó dice lo mismo que la lista.
do $patch$
declare
  v_source text := pg_get_functiondef('public.team_message_words_internal(uuid, uuid[])'::regprocedure);
  v_start integer := position($a$regexp_replace(btrim(coalesce(nullif(btrim(message.metadata #>> '{transcript,text}'), ''),$a$ in v_source);
  v_end constant text := $a$message.content)), '\s+', ' ', 'g') as words$a$;
begin
  if v_start = 0 or cardinality(string_to_array(v_source, v_end)) <> 2 then
    raise exception 'team_message_words_internal no es la que se revisó';
  end if;
  execute left(v_source, v_start - 1)
    || 'public.team_message_said_internal(message.type, message.content, message.metadata) as words'
    || substr(v_source, position(v_end in v_source) + length(v_end));
end
$patch$;

-- ── Lo que se cita, con su cara ────────────────────────────────────────────────────────────────────
create function public.team_cards_v1(p_refs jsonb)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare
  v_reader record;
begin
  select reader.tenant_id, reader.capabilities into strict v_reader
    from public.assistant_require_capability_internal_v1('ai.read.operational') reader;
  if not public.assistant_refs_valid_internal_v1(p_refs, 40) then
    raise exception 'Referencias inválidas' using errcode = '22023';
  end if;
  return (select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'kind', shown.kind, 'id', shown.id,
             'title', upper(left(coalesce(bike.title, shown.title), 1)) || substr(coalesce(bike.title, shown.title), 2),
             'sub', nullif(concat_ws(' · ', case shown.kind when 'workshopJob' then owner.name when 'product' then null else shown.subtitle end,
                      shown.status), ''),
             'number', case when shown.kind = 'workshopJob' then shown.title end,
             'photo', coalesce(bike.photo, thing.photo)))), '[]'::jsonb)
    from public.assistant_reference_rows_internal_v1(v_reader.tenant_id, v_reader.capabilities, p_refs) shown
    left join public.mechanic_jobs job on shown.kind = 'workshopJob' and job.id = shown.id and job.tenant_id = v_reader.tenant_id
    left join public.customers owner on owner.id = job.customer_id and owner.tenant_id = v_reader.tenant_id
    left join lateral (
      select concat_ws(' ', coalesce(public.bike_name_for_customer_internal(one.brand, one.model), 'Bici'),
                       case when length(btrim(one.color)) between 3 and 16 then lower(btrim(one.color)) end)
               || case when one.how_many > 1 then ' y ' || (one.how_many - 1) || ' más' else '' end as title,
             coalesce(nullif(btrim(one.image_url), ''), one.image_urls[1]) as photo
        from (select its.*, count(*) over () as how_many, row_number() over (order by its.place, its.id) as n
                from (select kept.id, kept.brand, kept.model, kept.color, kept.image_url, kept.image_urls, coalesce(link.order_index, 0) as place
                        from public.mechanic_job_bikes link join public.bikes kept on kept.id = link.bike_id and kept.tenant_id = link.tenant_id
                       where shown.kind = 'workshopJob' and link.job_id = shown.id and link.tenant_id = v_reader.tenant_id
                      union all
                      select kept.id, kept.brand, kept.model, kept.color, kept.image_url, kept.image_urls, 0
                        from public.bikes kept where shown.kind = 'bike' and kept.id = shown.id and kept.tenant_id = v_reader.tenant_id) its) one
       where one.n = 1) bike on true
    left join lateral (
      select coalesce(nullif(product.image_url_optimized, ''), nullif(product.image_url, '')) as photo
        from public.products product
       where shown.kind = 'product' and product.id = shown.id and product.tenant_id = v_reader.tenant_id) thing on true);
end
$$;
comment on function public.team_cards_v1(jsonb) is
  'Lo que se cita en un mensaje del equipo: nombre de taller, foto y en qué está, con los permisos de quien lee (20261231047000).';

revoke all on function public.team_asks_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.team_asks_back_internal(text) from public, anon, authenticated, service_role;
revoke all on function public.team_message_said_internal(text, text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.team_question_from_voice() from public, anon, authenticated, service_role;
revoke all on function public.team_cards_v1(jsonb) from public, anon, authenticated, service_role;
grant execute on function public.team_cards_v1(jsonb) to authenticated;

commit;
