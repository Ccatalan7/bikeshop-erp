-- Vuelta atrás de 20261218221000_a_reply_is_written_in_the_chat.sql: «responder» vuelve a
-- escuchar cualquier saliente de una persona (`message_out`).

begin;

set local lock_timeout = '3s';

do $undo$
declare
  v_patch record;
  v_body text;
begin
  for v_patch in
    select * from (values
      ('public.agent_open_evidence_internal(uuid,text)',
       $l$
          or (m.message_direction = 'outbound' and 'message_reply' = any (items.kinds)
              and public.chat_message_class_internal(m.metadata) = 'chat'))$l$,
       $l$)$l$),
      ('public.agent_open_evidence_internal(uuid,text)',
       $l$     where conv.id is not null and items.kinds && array['message_in', 'message_out', 'message_reply']$l$,
       $l$     where conv.id is not null and items.kinds && array['message_in', 'message_out']$l$),
      ('public.agent_open_watch_internal(text,jsonb,text,boolean)',
       $l$             || case when read.closes = 'reply' then array['message_reply', 'message_in'] else '{}'::text[] end$l$,
       $l$             || case when read.closes = 'reply' then array['message_out', 'message_in'] else '{}'::text[] end$l$)
    ) as p(signature, new_text, old_text)
  loop
    v_body := pg_get_functiondef(v_patch.signature::regprocedure);
    if position(v_patch.new_text in v_body) > 0 then
      execute replace(v_body, v_patch.new_text, v_patch.old_text);
    end if;
  end loop;
end
$undo$;

notify pgrst, 'reload schema';

commit;
