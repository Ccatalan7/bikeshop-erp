-- Sólo lectura, después de 20261231045000.
select
  1 / (case when position('chat.type = ''internal''' in pg_get_functiondef('public.messaging_project_transcript_v1()'::regprocedure)) > 0
    then 1 else 0 end) as solo_la_del_equipo,
  1 / (case when (select t.tgenabled = 'O' and position('external_provider IS NULL' in pg_get_triggerdef(t.oid)) > 0
                    from pg_trigger t where t.tgname = 'trg_messages_z_transcript_projection') then 1 else 0 end) as puesto,
  -- Los de los clientes siguen con lo suyo.
  1 / (case when not exists (
      select from public.message_transcripts t join public.messages m on m.id = t.message_id
       where t.state = 'done' and nullif(btrim(t.text), '') is not null and m.message_direction = 'inbound'
         and m.metadata #>> '{transcript,text}' is distinct from left(btrim(t.text), 4000)) then 1 else 0 end) as los_de_clientes_igual,
  1 / (case when not exists (
      select from public.messages m join public.conversations c on c.id = m.conversation_id
       where m.metadata ? 'transcript' and m.message_direction is distinct from 'inbound' and c.type <> 'internal') then 1 else 0 end) as ninguno_de_mas;
