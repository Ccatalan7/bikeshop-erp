-- Lo que dijo un audio se lee donde se oye (2026-12-29).
--
-- La transcripción quedaba lista a los cinco segundos, y no la veía nadie que atiende: en el
-- chat, en la lista y en «Hoy» seguía diciendo «Audio recibido». Tampoco el contestador: su
-- instrucción la nombraba y el contexto no la traía, así que a una pregunta hecha en audio le
-- respondía que la revisaba el equipo.
--
-- `message_transcripts` sigue siendo la dueña. Lo que dijo se proyecta en `metadata.transcript`
-- del mensaje, como ya se hace con la respuesta citada: así llega por el mismo aviso, queda en
-- la copia del equipo y lo lee cualquiera que lea el mensaje.

-- ---------------------------------------------------------------------------
-- 1. Lo que dijo el mensaje, puesto en el mensaje
-- ---------------------------------------------------------------------------

create or replace function public.message_said_internal(p_content text, p_metadata jsonb)
returns text
language sql
immutable
set search_path to 'pg_catalog'
as $function$
  select coalesce(nullif(btrim(p_metadata #>> '{transcript,text}'), ''), p_content)
$function$;

comment on function public.message_said_internal(text, jsonb) is
  'Lo que dijo un mensaje: si fue un audio ya transcrito, sus palabras; si no, su texto.';

-- Quien guarda el archivo escribe `metadata` entera, con la copia que leyó antes: se vuelve a
-- derivar en cada escritura y no se pierde.
create or replace function public.messaging_project_transcript_v1()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
declare
  v_heard jsonb;
begin
  select jsonb_strip_nulls(jsonb_build_object(
           'text', left(btrim(transcript.text), 4000),
           'quality', case when transcript.quality <> 'usable' then transcript.quality end))
    into v_heard
    from public.message_transcripts transcript
   where transcript.message_id = new.id and transcript.tenant_id = new.tenant_id
     and transcript.state = 'done' and nullif(btrim(transcript.text), '') is not null;
  new.metadata := (coalesce(new.metadata, '{}'::jsonb) - 'transcript')
    || case when v_heard is null then '{}'::jsonb else jsonb_build_object('transcript', v_heard) end;
  return new;
end;
$function$;

create or replace function public.message_transcript_reaches_the_message_internal()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public'
as $function$
begin
  -- Que no se pueda mostrar no bota lo transcrito.
  begin
    update public.messages message set metadata = message.metadata
     where message.id = new.message_id and message.tenant_id = new.tenant_id;
  exception when others then
    raise warning 'message transcript not shown: %', sqlstate;
  end;
  return null;
end;
$function$;

revoke all on function public.message_said_internal(text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.messaging_project_transcript_v1() from public, anon, authenticated, service_role;
revoke all on function public.message_transcript_reaches_the_message_internal() from public, anon, authenticated, service_role;

drop trigger if exists trg_messages_z_transcript_projection on public.messages;
create trigger trg_messages_z_transcript_projection
  before update of metadata on public.messages
  for each row
  when (new.message_direction = 'inbound' and new.type in ('file', 'audio'))
  execute function public.messaging_project_transcript_v1();

drop trigger if exists trg_message_transcripts_reach_the_message on public.message_transcripts;
create trigger trg_message_transcripts_reach_the_message
  after insert or update of state, text, quality on public.message_transcripts
  for each row
  when (new.state = 'done')
  execute function public.message_transcript_reaches_the_message_internal();

-- ---------------------------------------------------------------------------
-- 2. Quien lee un mensaje lee lo que dijo
-- ---------------------------------------------------------------------------

do $patch$
declare
  v_edit record;
  v_old text;
begin
  for v_edit in
    select * from (values
      -- El contestador: la misma forma que ya lee la revisión del chat.
      (1, 'public.chat_after_hours_context_internal(uuid)',
       E'                             then nullif(left(btrim(coalesce(message.content, '''')), 1200), '''') end\n             )) as message\n',
       E'                             then nullif(left(btrim(coalesce(message.content, '''')), 1200), '''') end,\n'
       '               ''transcripcion'', case when message.metadata ? ''transcript'' then jsonb_strip_nulls(jsonb_build_object(\n'
       '                 ''texto'', left(message.metadata #>> ''{transcript,text}'', 1500), ''automatica'', true,\n'
       '                 ''calidad'', message.metadata #>> ''{transcript,quality}'')) end\n'
       '             )) as message\n', 1),
      -- «Gracias» dicho en un audio tampoco espera respuesta.
      (2, 'public.chat_waiting_internal(uuid,uuid,timestamptz)',
       'public.agent_today_is_question_internal(message.content)',
       'public.agent_today_is_question_internal(public.message_said_internal(message.content, message.metadata))', 2),
      (3, 'public.agent_today_chats_internal(uuid,timestamptz)',
       'select m.created_at, m.content, m.message_direction',
       'select m.created_at, public.message_said_internal(m.content, m.metadata) as content, m.message_direction', 1),
      (4, 'public.agent_today_chats_internal(uuid,timestamptz)',
       'select m.message_sequence, m.created_at, m.content',
       'select m.message_sequence, m.created_at, public.message_said_internal(m.content, m.metadata) as content', 1),
      (5, 'public.agent_today_chats_internal(uuid,timestamptz)',
       'public.agent_today_is_question_internal(m.content)',
       'public.agent_today_is_question_internal(public.message_said_internal(m.content, m.metadata))', 1),
      -- «Claude en los chats»: lo que preguntó, no «Archivo».
      (6, 'public.chat_after_hours_overview_internal(uuid,boolean)',
       E'''text'', case when message.type = ''text''\n',
       E'''text'', case when message.type = ''text'' or message.metadata ? ''transcript''\n', 1),
      (7, 'public.chat_after_hours_overview_internal(uuid,boolean)',
       'then left(btrim(coalesce(message.content, '''')), 400) end,',
       'then left(btrim(coalesce(public.message_said_internal(message.content, message.metadata), '''')), 400) end,', 1),
      (8, 'public.chat_after_hours_overview_internal(uuid,boolean)',
       E'''kind'', case when message.type = ''image'' then ''foto''\n',
       E'''kind'', case when message.type = ''image'' then ''foto''\n'
       '                                           when message.metadata->>''content_type'' like ''audio/%'' then ''audio''\n', 1),
      -- La prueba de un acuerdo y el mensaje citado muestran sus palabras.
      (9, 'public.chat_review_evidence_internal(uuid,uuid[],text)',
       'regexp_replace(coalesce(message.content, '''')',
       'regexp_replace(coalesce(public.message_said_internal(message.content, message.metadata), '''')', 1),
      (10, 'public.chat_review_quoted_message_internal(uuid,uuid[],text)',
       'lower(coalesce(message.content, ''''))',
       'lower(coalesce(public.message_said_internal(message.content, message.metadata), ''''))', 1),
      (11, 'public.messaging_project_reply_v1()',
       '''content'', left(v_original.content, 1024)',
       '''content'', left(public.message_said_internal(v_original.content, v_original.metadata), 1024)', 1),
      -- El asistente busca en los chats también lo que se dijo hablando.
      (12, 'public.assistant_search_conversations_v1(text,text,text,text,boolean,boolean,integer,integer)',
       'select message.content, message.created_at, message.type,',
       'select public.message_said_internal(message.content, message.metadata) as content, message.created_at, message.type,', 1),
      -- A quien reclamó en un audio tampoco se le pide una reseña.
      (13, 'public.customer_complained_internal(uuid,uuid,timestamptz,timestamptz)',
       'coalesce(m.content, '''')',
       'coalesce(public.message_said_internal(m.content, m.metadata), '''')', 1)
    ) as edits(step, signature, was, becomes, times)
    order by step
  loop
    v_old := pg_get_functiondef(v_edit.signature::regprocedure);
    if position(v_edit.becomes in v_old) > 0 then
      continue;
    end if;
    if cardinality(string_to_array(v_old, v_edit.was)) - 1 <> v_edit.times then
      raise exception 'Revisar % (paso %): cambió desde que se leyó', v_edit.signature, v_edit.step;
    end if;
    execute replace(v_old, v_edit.was, v_edit.becomes);
  end loop;
end
$patch$;

-- ---------------------------------------------------------------------------
-- 3. Los que ya estaban transcritos
-- ---------------------------------------------------------------------------

update public.messages message set metadata = message.metadata
  from public.message_transcripts transcript
 where transcript.message_id = message.id and transcript.tenant_id = message.tenant_id
   and transcript.state = 'done' and nullif(btrim(transcript.text), '') is not null
   and not message.metadata ? 'transcript';
