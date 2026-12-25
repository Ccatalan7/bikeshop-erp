-- Lectura después de aplicar 20261225120000_a_reply_from_the_phone_is_in_the_chat.sql.
select 1/(case when public.chat_message_class_internal('{"source":"meta_app"}') = 'chat'
  and public.chat_message_class_internal('{"source":"flutter_erp"}') = 'elsewhere'
  and public.chat_message_class_internal('{}') = 'automatic' then 1 else 0 end) as la_escribio_una_persona;
select 1/(case when pg_get_functiondef('public.record_meta_echo_event(text,text,text,text,text,timestamptz,jsonb)'::regprocedure) like '%store_meta_app_reply_internal%'
  and pg_get_functiondef('public.enforce_messaging_tenant_consistency()'::regprocedure) like '%message_echo%'
  and pg_get_functiondef('public.update_conversation_timestamp()'::regprocedure) like '%meta_app%'
  and pg_get_functiondef('public.finalize_meta_outbound_send(uuid,text,jsonb)'::regprocedure) like '%message.metadata - ''source''%' then 1 else 0 end) as el_eco_crea_el_mensaje;
select 1/(case when not has_function_privilege('authenticated', 'public.store_meta_app_reply_internal(uuid)', 'execute')
  and not has_function_privilege('service_role', 'public.store_meta_app_reply_internal(uuid)', 'execute') then 1 else 0 end) as nadie_la_llama_de_afuera;
-- No queda un chat abierto que termine en una respuesta sin mensaje.
select 1/(case when not exists (
  select 1 from public.meta_webhook_events event
    join public.meta_conversation_bindings binding
      on binding.channel_id = event.channel_id and binding.external_user_id = event.external_user_id
    join public.conversations conversation
      on conversation.id = binding.conversation_id and conversation.status in ('pending', 'active')
   where event.event_type = 'message_echo' and event.message_id is null
     and event.occurred_at < now() - interval '10 minutes'
     and not exists (select 1 from public.messages message
                      where message.conversation_id = binding.conversation_id and message.created_at > event.occurred_at)
) then 1 else 0 end) as ninguno_queda_sin_su_respuesta;
