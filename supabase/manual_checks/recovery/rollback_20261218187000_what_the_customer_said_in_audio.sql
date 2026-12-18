-- Deshace 20261218187000_what_the_customer_said_in_audio.sql.
--
-- Para dejar de transcribir basta el interruptor:
--   company_settings.audio_transcripts_mode = 'off'
-- Esto, en cambio, borra también lo que ya se transcribió.
--
-- Correr con:
--   VINABIKE_DB_WRITE_CONFIRM=production bash scripts/db/query.sh production --write \
--     --file supabase/manual_checks/recovery/rollback_20261218187000_what_the_customer_said_in_audio.sql

begin;

set local lock_timeout = '5s';

do $$
begin
  if exists (select 1 from cron.job where jobname = 'vinabike_message_transcripts') then
    perform cron.unschedule('vinabike_message_transcripts');
  end if;
end
$$;

drop trigger if exists trg_messaging_attachments_transcript on public.messaging_attachments;

-- Los tres lectores vuelven a lo de antes.
do $json$
declare
  v_def text := pg_get_functiondef('public.chat_review_message_json_internal(public.messages)'::regprocedure);
  v_was constant text := $a$    'boton', nullif(p_message.metadata->'whatsapp_job_action'->>'action', ''),
$a$;
  v_now constant text := $b$    'boton', nullif(p_message.metadata->'whatsapp_job_action'->>'action', ''),
    'transcripcion', (
      select jsonb_strip_nulls(jsonb_build_object(
               'texto', left(transcript.text, 1500), 'automatica', true,
               'calidad', case when transcript.quality <> 'usable' then transcript.quality end))
        from public.message_transcripts transcript
       where transcript.message_id = p_message.id and transcript.tenant_id = p_message.tenant_id
         and transcript.state = 'done' and nullif(transcript.text, '') is not null),
$b$;
begin
  if position(v_now in v_def) > 0 then
    execute replace(v_def, v_now, v_was);
  end if;
end;
$json$;

do $wait$
declare
  v_def text := pg_get_functiondef('public.dispatch_chat_reviews(uuid[],boolean,boolean)'::regprocedure);
  v_now constant text := $b$
       and (p_force or not exists (
         select 1
           from public.message_transcripts listening
          where listening.conversation_id = binding.conversation_id
            and listening.state in ('pending', 'dispatched', 'running')
            and listening.created_at > clock_timestamp() - interval '3 minutes'
       ))$b$;
begin
  if position(v_now in v_def) > 0 then
    execute replace(v_def, v_now, '');
  end if;
end;
$wait$;

do $evidence$
declare
  v_def text := pg_get_functiondef('public.agent_open_evidence_internal(uuid,text)'::regprocedure);
  v_was constant text := $a$'m:' || m.id, coalesce(m.external_status, '') || '/' || coalesce(m.metadata->>'whatsapp_status', ''), m.created_at$a$;
  v_now constant text := $b$'m:' || m.id, coalesce(m.external_status, '') || '/' || coalesce(m.metadata->>'whatsapp_status', '')
           || case when exists (select 1 from public.message_transcripts heard
                                 where heard.message_id = m.id and heard.state = 'done'
                                   and nullif(heard.text, '') is not null) then '/t' else '' end,
         m.created_at$b$;
begin
  if position(v_now in v_def) > 0 then
    execute replace(v_def, v_now, v_was);
  end if;
end;
$evidence$;

drop function if exists public.finish_message_transcript(uuid, integer, text, numeric, text, text, text, boolean);
drop function if exists public.redeem_message_transcript(uuid, text);
drop function if exists public.message_transcript_on_attachment_internal();
drop function if exists public.dispatch_message_transcripts(uuid, uuid[]);
drop function if exists public.audio_transcripts_mode_internal(uuid);
drop table if exists public.message_transcript_runtime;
drop table if exists public.message_transcripts;

notify pgrst, 'reload schema';

commit;
