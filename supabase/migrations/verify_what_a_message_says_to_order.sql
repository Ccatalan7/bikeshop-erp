-- Sólo lectura, después de 20261231048000.
select
  1 / (case when has_function_privilege('authenticated', 'public.team_need_v1(uuid, uuid, text, uuid, numeric)', 'execute')
    and has_function_privilege('authenticated', 'public.team_about_v1(uuid, jsonb)', 'execute')
    and not has_function_privilege('anon', 'public.team_need_v1(uuid, uuid, text, uuid, numeric)', 'execute')
    and not has_function_privilege('anon', 'public.team_about_v1(uuid, jsonb)', 'execute')
    and not has_function_privilege('authenticated', 'public.team_needs_internal(uuid, uuid, uuid)', 'execute')
    then 1 else 0 end) as para_quien,
  1 / (case when (select c.relrowsecurity from pg_class c where c.oid = 'public.team_message_needs'::regclass)
    and not has_table_privilege('authenticated', 'public.team_message_needs', 'select')
    and not has_table_privilege('anon', 'public.team_message_needs', 'select') then 1 else 0 end) as nadie_la_lee_directo,
  1 / (case when position('team_needs_internal' in pg_get_functiondef('public.team_chat_v1(uuid)'::regprocedure)) > 0
    and has_function_privilege('authenticated', 'public.team_chat_v1(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.team_chat_v1(uuid)', 'execute') then 1 else 0 end) as el_chat_los_trae,
  1 / (case when exists (select 1 from pg_trigger t where t.tgrelid = 'public.team_message_needs'::regclass and t.tgenabled = 'O'
    and t.tgname = 'trg_team_message_needs_broadcast') then 1 else 0 end) as se_avisa_en_vivo,
  1 / (case when position('team_message_needs' in pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure)) > 0 then 1 else 0 end) as respaldo,
  1 / (case when (select count(*) from public.team_message_needs) = 0 or public.team_chat_mode_internal((select tenant_id from public.team_message_needs limit 1)) = 'on'
    then 1 else 0 end) as apagado_no_anota;
