-- Vuelta atrás de 20261231045000: en un chat del equipo lo que dijo una nota de voz deja de llegar al mensaje. Lo
-- transcrito queda guardado en `message_transcripts`.
begin;
set local lock_timeout = '5s';
do $patch$
declare
  v_source text := pg_get_functiondef('public.messaging_project_transcript_v1()'::regprocedure);
begin
  execute replace(v_source, $b$  -- Sin dirección escriben el equipo y la página del cliente: sólo se muestra la del equipo.
  if new.message_direction is null
     and not exists (select from public.conversations chat where chat.id = new.conversation_id and chat.type = 'internal') then
    return new;
  end if;
$b$, '');
end
$patch$;
drop trigger if exists trg_messages_z_transcript_projection on public.messages;
create trigger trg_messages_z_transcript_projection
  before update of metadata on public.messages
  for each row
  when (new.message_direction = 'inbound' and new.type in ('file', 'audio'))
  execute function public.messaging_project_transcript_v1();
commit;
