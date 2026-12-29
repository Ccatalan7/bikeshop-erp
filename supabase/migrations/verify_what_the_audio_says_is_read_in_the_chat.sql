select 1 / ((select count(*) from pg_trigger where not tgisinternal and tgenabled = 'O'
    and tgname in ('trg_messages_z_transcript_projection', 'trg_message_transcripts_reach_the_message')) = 2)::integer as triggers_ok;
select 1 / (pg_get_functiondef('public.chat_after_hours_context_internal(uuid)'::regprocedure) like '%''transcripcion''%')::integer
  as the_responder_reads_it;
select 1 / ((select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('chat_waiting_internal', 'agent_today_chats_internal',
      'chat_after_hours_overview_internal', 'chat_review_evidence_internal', 'chat_review_quoted_message_internal',
      'messaging_project_reply_v1', 'assistant_search_conversations_v1', 'customer_complained_internal')
      and pg_get_functiondef(p.oid) like '%message_said_internal%') = 8)::integer as every_reader_reads_it;
select 1 / (not exists (select 1 from public.message_transcripts t join public.messages m on m.id = t.message_id
    where t.state = 'done' and nullif(btrim(t.text), '') is not null
      and m.metadata #>> '{transcript,text}' is distinct from left(btrim(t.text), 4000)))::integer as every_audio_shows_its_text;
select 1 / (not has_function_privilege('authenticated', 'public.message_said_internal(text, jsonb)', 'execute')
    and not has_function_privilege('authenticated', 'public.messaging_project_transcript_v1()', 'execute')
    and not has_function_privilege('anon', 'public.message_transcript_reaches_the_message_internal()', 'execute'))::integer
  as closed_to_the_app;
