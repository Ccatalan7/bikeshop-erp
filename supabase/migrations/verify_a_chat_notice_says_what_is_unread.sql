-- Lectura de 20261231430000 (plain SQL, runs in a READ ONLY transaction).
select 1 / (case when has_function_privilege('service_role', 'public.chat_notice_v1(uuid, uuid[])', 'execute')
  and not has_function_privilege('authenticated', 'public.chat_notice_v1(uuid, uuid[])', 'execute')
  and not has_function_privilege('anon', 'public.chat_notice_v1(uuid, uuid[])', 'execute') then 1 else 0 end) as solo_la_funcion_lo_lee;
-- El último mensaje de un cliente trae a todo el taller, con ese mensaje al final.
select 1 / (case when count(*) = 0 or bool_and(jsonb_array_length(told.notice -> 'people') > 0
    and told.notice -> 'people' -> 0 -> 'messages' -> -1 ->> 'id' = told.id::text
    and (told.notice -> 'people' -> 0 ->> 'unread')::integer >= 1) then 1 else 0 end) as dice_lo_que_falta
  from (select last.id, public.chat_notice_v1(last.id, (select array_agg(person.user_id) from public.user_profiles person
                                                         where person.tenant_id = last.tenant_id and person.is_active)) as notice
          from (select message.id, message.tenant_id from public.messages message
                 where message.message_direction = 'inbound' and coalesce(message.type, 'text') <> 'system'
                 order by message.message_sequence desc limit 1) last) told;
select 1 / (case when (select data_type from information_schema.columns
                        where table_schema = 'public' and table_name = 'user_fcm_tokens' and column_name = 'app_build') = 'integer'
  and has_column_privilege('authenticated', 'public.user_fcm_tokens', 'app_build', 'insert')
  and has_column_privilege('authenticated', 'public.user_fcm_tokens', 'app_build', 'update') then 1 else 0 end) as el_telefono_dice_su_version;
select 1 / (case when (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                        where n.nspname = 'public' and p.proname in ('notice_devices_internal', 'notice_devices_v1', 'team_message_devices_v1')
                          and pg_get_function_result(p.oid) like '%app_build integer)') = 3
  and has_function_privilege('service_role', 'public.notice_devices_v1(uuid, uuid[], text)', 'execute')
  and has_function_privilege('service_role', 'public.team_message_devices_v1(uuid, uuid[])', 'execute')
  and not has_function_privilege('authenticated', 'public.notice_devices_v1(uuid, uuid[], text)', 'execute')
  and not has_function_privilege('authenticated', 'public.team_message_devices_v1(uuid, uuid[])', 'execute')
  and not has_function_privilege('service_role', 'public.notice_devices_internal(uuid, uuid[], text, timestamptz, boolean)', 'execute')
  then 1 else 0 end) as las_que_dicen_a_quien_le_suena_tambien;
-- Con los teléfonos de hoy: contestan, y ninguno dice todavía su versión o la dice bien.
select 1 / (case when coalesce(bool_and(device.app_build is null or device.app_build > 0), true) then 1 else 0 end) as contestan
  from public.tenants shop cross join lateral public.notice_devices_v1(shop.id,
    (select array_agg(person.user_id) from public.user_profiles person where person.tenant_id = shop.id and person.is_active)) device;
select 1 / (case when exists (select from pg_trigger where tgname = 'trg_conversation_participants_read_signal'
    and tgrelid = 'public.conversation_participants'::regclass and tgenabled = 'O')
  and not has_function_privilege('authenticated', 'public.invoke_push_notification_for_team_read()', 'execute') then 1 else 0 end) as leido_en_uno;
select 1 / (case when pg_get_functiondef('public.team_message_post_internal(uuid, uuid, uuid[], text)'::regprocedure) like '%''note''%' then 1 else 0 end) as lo_que_vuelve_a_sonar;
