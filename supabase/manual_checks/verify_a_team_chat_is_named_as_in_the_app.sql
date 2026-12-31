-- Lectura de 20261231500000: el aviso nombra a cada uno como el directorio del chat.
select 1 / (case when not has_function_privilege('authenticated', 'public.team_member_name_internal(uuid, uuid)', 'execute')
  and not has_function_privilege('anon', 'public.team_member_name_internal(uuid, uuid)', 'execute')
  and pg_get_functiondef('public.chat_notice_v1(uuid, uuid[])'::regprocedure) like '%team_member_name_internal(told.sender_id%'
  and pg_get_functiondef('public.chat_notice_v1(uuid, uuid[])'::regprocedure) not like '%erp_actor_display_name%' then 1 else 0 end) as con_el_nombre_del_chat;
-- El último mensaje del equipo se titula con el nombre de quien lo escribió, y el de un cliente sigue sin título de la base.
select 1 / (case when count(*) = 0 or bool_and(chat.is_group or nullif(btrim(public.chat_notice_v1(last.id, array[last.sender_id])->>'title'), '') is not distinct from public.team_member_name_internal(last.sender_id, last.tenant_id)) then 1 else 0 end) as titulado
  from (select message.id, message.sender_id, message.tenant_id, message.conversation_id from public.messages message
          join public.conversations talk on talk.id = message.conversation_id and talk.type = 'internal'
         where message.sender_id is not null and coalesce(message.type, 'text') <> 'system' order by message.message_sequence desc limit 5) last
  join public.conversations chat on chat.id = last.conversation_id;
