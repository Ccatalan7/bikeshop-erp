-- Lo que mueve un pendiente distingue «responder» de «mandar algo» (R-128, segunda
-- mitad, 2026-12-18).
--
-- Un pendiente de «Hoy» se vuelve a mirar cuando pasa algo que podría cerrarlo
-- (20261218185000): para «responderle» miraba cualquier saliente de una persona
-- (`message_out`). Desde R-128 hay tres clases de saliente, y una factura mandada
-- desde la caja no responde una pregunta: provocaba otra revisión inútil. GPT
-- propuso separar `message_out` (cualquier envío de una persona: en el chat o desde
-- otra pantalla, como el aviso de que llegó el repuesto) de `message_reply` (sólo lo
-- escrito en el chat).
--
-- * `agent_open_watch_internal`: «responder» escucha `message_reply`; lo demás que
--   escuchaba `message_out` lo sigue escuchando.
-- * `agent_open_evidence_internal`: quien escucha `message_reply` recibe sólo lo
--   escrito en el chat. El rótulo de la evidencia sigue siendo `message_out` para
--   todo saliente: cambiarlo movía la huella de 3 pendientes abiertos y pedía
--   revisarlos de nuevo sin que nada hubiera pasado (ensayo contra producción).
--
-- Prueba: supabase/tests/each_pending_knows_what_moves_it.sql.

begin;

set local lock_timeout = '3s';
set local statement_timeout = '60s';

do $patch$
declare
  v_patch record;
  v_body text;
  v_count integer;
begin
  for v_patch in
    select * from (values
      ('public.agent_open_watch_internal(text,jsonb,text,boolean)',
       $l$             || case when read.closes = 'reply' then array['message_out', 'message_in'] else '{}'::text[] end$l$,
       $l$             || case when read.closes = 'reply' then array['message_reply', 'message_in'] else '{}'::text[] end$l$),
      ('public.agent_open_evidence_internal(uuid,text)',
       $l$     where conv.id is not null and items.kinds && array['message_in', 'message_out']$l$,
       $l$     where conv.id is not null and items.kinds && array['message_in', 'message_out', 'message_reply']$l$),
      ('public.agent_open_evidence_internal(uuid,text)',
       $l$          or (m.message_direction = 'outbound' and 'message_out' = any (items.kinds)
              and not public.chat_after_hours_is_automatic_internal(m.metadata)))$l$,
       $l$          or (m.message_direction = 'outbound' and 'message_out' = any (items.kinds)
              and not public.chat_after_hours_is_automatic_internal(m.metadata))
          or (m.message_direction = 'outbound' and 'message_reply' = any (items.kinds)
              and public.chat_message_class_internal(m.metadata) = 'chat'))$l$)
    ) as p(signature, old_text, new_text)
  loop
    v_body := pg_get_functiondef(v_patch.signature::regprocedure);
    v_count := (length(v_body) - length(replace(v_body, v_patch.old_text, ''))) / length(v_patch.old_text);
    if v_count <> 1 then
      raise exception 'R-128: % no es la que se revisó (% coincidencias)', v_patch.signature, v_count;
    end if;
    execute replace(v_body, v_patch.old_text, v_patch.new_text);
  end loop;
end
$patch$;

notify pgrst, 'reload schema';

commit;
