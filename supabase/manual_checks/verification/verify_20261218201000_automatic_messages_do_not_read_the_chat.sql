-- Verifica 20261218201000_automatic_messages_do_not_read_the_chat.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- El disparador de los mensajes exige que lo haya escrito una persona para leer el chat.
select 1 / (count(*) = 1)::integer as solo_lo_humano_lee
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
   and p.proname = 'update_conversation_timestamp'
   and p.prosecdef
   and p.prosrc like '%public.chat_message_written_by_a_person_internal(new.metadata)%'
   and p.proconfig::text = '{"search_path=public, pg_temp"}';

-- La regla: sólo la llave del compositor del chat, fuera del alcance de la app.
select 1 / (public.chat_message_written_by_a_person_internal('{"client_message_id": "temp-wa-1"}')
            and not public.chat_message_written_by_a_person_internal('{"client_message_id": "workshop-notice:1", "source": "flutter_erp"}')
            and not public.chat_message_written_by_a_person_internal(null)
            and not has_function_privilege('authenticated', 'public.chat_message_written_by_a_person_internal(jsonb)', 'execute')
            and not has_function_privilege('anon', 'public.chat_message_written_by_a_person_internal(jsonb)', 'execute'))::integer as la_regla;

-- Las dos mediciones del mesón la usan.
select 1 / (position('chat_message_written_by_a_person_internal(m.metadata)' in
              pg_get_functiondef('public.counter_work_share_internal(uuid,timestamptz,timestamptz)'::regprocedure)) > 0
            and position('chat_message_written_by_a_person_internal(o.metadata)' in
              pg_get_functiondef('public.counter_cover_waits_internal(uuid,timestamptz,timestamptz)'::regprocedure)) > 0
            and position('chat_message_written_by_a_person_internal(p.metadata)' in
              pg_get_functiondef('public.counter_cover_waits_internal(uuid,timestamptz,timestamptz)'::regprocedure)) > 0)::integer
       as mediciones_del_meson;

-- Sigue siendo el disparador de los mensajes.
select 1 / (count(*) = 1)::integer as disparador_vivo
  from pg_trigger t
 where t.tgname = 'trg_update_conversation_timestamp'
   and t.tgrelid = 'public.messages'::regclass
   and not t.tgisinternal
   and t.tgenabled = 'O';

-- Ningún chat de atención tiene escondido, de los últimos 7 días, un mensaje del cliente
-- que ninguna persona leyó ni contestó, con el cursor puesto por un mensaje automático.
select 1 / (count(*) = 0)::integer as nada_escondido_por_un_aviso
  from public.conversations c
  join public.messages m on m.conversation_id = c.id and m.tenant_id = c.tenant_id
 where c.type = 'support'
   and c.staff_last_read_message_sequence is not null
   and m.message_sequence <= c.staff_last_read_message_sequence
   and m.created_at > now() - interval '7 days'
   and coalesce(m.type, 'text') <> 'system'
   and (m.message_direction = 'inbound' or (m.message_direction is null and m.sender_id is null))
   and m.message_sequence > coalesce(greatest(
         (select max(p.last_read_message_sequence)
            from public.conversation_participants p
            join public.user_profiles up on up.user_id = p.user_id and up.tenant_id = c.tenant_id
           where p.conversation_id = c.id and p.tenant_id = c.tenant_id),
         (select max(h.message_sequence)
            from public.messages h
           where h.conversation_id = c.id and h.tenant_id = c.tenant_id
             and coalesce(h.type, 'text') <> 'system'
             and coalesce(h.message_direction, 'outbound') <> 'inbound'
             and public.chat_message_written_by_a_person_internal(h.metadata)
             and exists (select 1 from public.user_profiles up
                          where up.user_id = h.sender_id and up.tenant_id = h.tenant_id))), 0);
