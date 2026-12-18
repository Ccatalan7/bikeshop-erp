-- Verifica 20261218187000_what_the_customer_said_in_audio.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Las tablas existen, con RLS y sin nada para la app.
select 1 / (to_regclass('public.message_transcripts') is not null
            and to_regclass('public.message_transcript_runtime') is not null
            and (select bool_and(c.relrowsecurity) from pg_class c
                  where c.oid in ('public.message_transcripts'::regclass, 'public.message_transcript_runtime'::regclass))
            and not exists (
              select 1
                from unnest(array['public.message_transcripts', 'public.message_transcript_runtime']) t
                cross join unnest(array['anon', 'authenticated']) r
                cross join unnest(array['select', 'insert', 'update', 'delete']) a
               where has_table_privilege(r, t, a)))::integer as tablas_privadas;

-- Se pide a la función nueva, en la misma base que la lectura del chat.
select 1 / (select count(*) = 1 and bool_and(runtime.endpoint ~ '^https://[a-z0-9]+\.supabase\.co/functions/v1/message-transcribe$')
              from public.message_transcript_runtime runtime where runtime.singleton)::integer as a_donde_se_pide;

-- Canjear y entregar son de la función; lo demás, de nadie.
select 1 / (has_function_privilege('service_role', 'public.redeem_message_transcript(uuid,text)', 'execute')
            and has_function_privilege('service_role',
                  'public.finish_message_transcript(uuid,integer,text,numeric,text,text,text,boolean)', 'execute')
            and not exists (
              select 1
                from unnest(array['redeem_message_transcript(uuid,text)',
                                  'finish_message_transcript(uuid,integer,text,numeric,text,text,text,boolean)']) f
                cross join unnest(array['anon', 'authenticated']) r
               where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
            and not exists (
              select 1
                from unnest(array['audio_transcripts_mode_internal(uuid)', 'dispatch_message_transcripts(uuid,uuid[])',
                                  'message_transcript_on_attachment_internal()']) f
                cross join unnest(array['anon', 'authenticated', 'service_role']) r
               where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')))::integer as permisos;

-- El disparador está en los adjuntos y el barrido programado.
select 1 / (exists (select 1 from pg_trigger t
                     where t.tgrelid = 'public.messaging_attachments'::regclass
                       and t.tgname = 'trg_messaging_attachments_transcript' and not t.tgisinternal)
            and exists (select 1 from cron.job where jobname = 'vinabike_message_transcripts'
                          and schedule = '*/2 * * * *'))::integer as disparador_y_barrido;

-- Los tres lectores conocen la transcripción.
select 1 / (position('''transcripcion''' in pg_get_functiondef('public.chat_review_message_json_internal(public.messages)'::regprocedure)) > 0
            and position('listening.state in' in pg_get_functiondef('public.dispatch_chat_reviews(uuid[],boolean,boolean)'::regprocedure)) > 0
            and position('heard.state = ''done''' in pg_get_functiondef('public.agent_open_evidence_internal(uuid,text)'::regprocedure)) > 0
           )::integer as lectores;

-- El interruptor responde en todos los talleres, y sin fila está apagado.
select 1 / (select bool_and(public.audio_transcripts_mode_internal(tenant.id) in ('on', 'off'))
              from public.tenants tenant)::integer as interruptor;

-- Nadie quedó a medias.
select 1 / (not exists (select 1 from public.message_transcripts transcript
                          where transcript.state in ('dispatched', 'running')
                            and transcript.lease_until < clock_timestamp() - interval '10 minutes'))::integer as nada_colgado;
