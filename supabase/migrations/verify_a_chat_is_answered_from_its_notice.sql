-- Lectura de 20261231480000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when (select relrowsecurity from pg_class where oid = 'public.chat_notice_keys'::regclass)
  and not has_table_privilege('anon', 'public.chat_notice_keys', 'select')
  and not has_table_privilege('authenticated', 'public.chat_notice_keys', 'select')
  and not has_table_privilege('service_role', 'public.chat_notice_keys', 'select') then 1 else 0 end) as la_huella_no_se_lee;
select 1 / (case when count(*) = 3
  and bool_and(has_function_privilege('service_role', named.f, 'execute') and not has_function_privilege('anon', named.f, 'execute')
               and not has_function_privilege('authenticated', named.f, 'execute')) then 1 else 0 end) as solo_la_funcion_las_llama
  from (values ('public.chat_notice_key_v1(uuid, uuid, text)'), ('public.chat_notice_read_v1(text)'), ('public.chat_notice_reply_v1(text, uuid, text)')) named(f);
select 1 / (case when not has_function_privilege('service_role', 'public.chat_notice_use_internal(text, boolean)', 'execute')
  and not has_function_privilege('anon', 'public.chat_notice_use_internal(text, boolean)', 'execute')
  and not has_function_privilege('authenticated', 'public.chat_notice_use_internal(text, boolean)', 'execute') then 1 else 0 end) as nadie_se_hace_pasar_por_otro;
-- Por donde sale una respuesta sigue estando.
select 1 / (case when to_regprocedure('public.enqueue_whatsapp_message_v1(jsonb)') is not null
  and to_regprocedure('public.begin_meta_outbound_send(uuid, uuid, text, text, text)') is not null
  and to_regprocedure('public.mark_conversation_read(uuid, uuid)') is not null
  and public.chat_message_class_internal('{"client_message_id": "temp-wa-1"}') = 'chat' then 1 else 0 end) as sale_por_donde_siempre;
