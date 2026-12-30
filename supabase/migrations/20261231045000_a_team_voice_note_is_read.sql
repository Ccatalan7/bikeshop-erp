-- Una nota de voz del equipo se lee escrita (dueño, 2026-12-29: casi todo lo dicta, y largo).
--
-- La transcripción ya se pedía para el audio de un chat interno, pero sólo la de un cliente o un proveedor
-- llegaba al mensaje (20261230020000): la del equipo quedaba guardada y nadie la veía. Ahora lo que dijo va al
-- mensaje también ahí: se lee bajo la nota, en la lista y en el aviso del teléfono.
--
-- Los chats de los clientes no cambian: a quién se le pide la transcripción sigue igual, y el audio de un chat
-- de la página del cliente (sin dirección, como los del equipo) sigue sin mostrarla.
--
-- Prueba: supabase/tests/a_team_voice_note_is_read.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231045000_a_team_voice_note_is_read.sql
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

do $patch$
declare
  v_source text := pg_get_functiondef('public.messaging_project_transcript_v1()'::regprocedure);
  v_was constant text := $a$begin
  select jsonb_strip_nulls($a$;
begin
  if cardinality(string_to_array(v_source, v_was)) <> 2 then
    raise exception 'messaging_project_transcript_v1 no es la que se revisó';
  end if;
  execute replace(v_source, v_was, $b$begin
  -- Sin dirección escriben el equipo y la página del cliente: sólo se muestra la del equipo.
  if new.message_direction is null
     and not exists (select from public.conversations chat where chat.id = new.conversation_id and chat.type = 'internal') then
    return new;
  end if;
  select jsonb_strip_nulls($b$);
end
$patch$;

drop trigger trg_messages_z_transcript_projection on public.messages;
create trigger trg_messages_z_transcript_projection
  before update of metadata on public.messages
  for each row
  when ((new.message_direction = 'inbound' or (new.message_direction is null and new.external_provider is null))
        and new.type in ('file', 'audio'))
  execute function public.messaging_project_transcript_v1();

-- Las del equipo que ya estaban transcritas.
update public.messages message set metadata = message.metadata
  from public.message_transcripts transcript, public.conversations chat
 where transcript.message_id = message.id and transcript.tenant_id = message.tenant_id
   and chat.id = message.conversation_id and chat.type = 'internal'
   and transcript.state = 'done' and nullif(btrim(transcript.text), '') is not null
   and not coalesce(message.metadata, '{}'::jsonb) ? 'transcript';

commit;
