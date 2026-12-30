-- Sólo lectura, después de 20261231046000.
select
  1 / (case when has_function_privilege('authenticated', 'public.team_question_v1(uuid, text)', 'execute')
    and has_function_privilege('authenticated', 'public.team_chat_v1(uuid)', 'execute')
    and has_function_privilege('authenticated', 'public.team_inbox_v1()', 'execute')
    and has_function_privilege('authenticated', 'public.team_people_v1()', 'execute')
    and not has_function_privilege('anon', 'public.team_question_v1(uuid, text)', 'execute')
    and not has_function_privilege('anon', 'public.team_chat_v1(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.team_inbox_v1()', 'execute')
    and not has_function_privilege('authenticated', 'public.team_chat_mode_internal(uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.team_question_again_internal(timestamptz)', 'execute')
    and not has_function_privilege('authenticated', 'public.team_message_post_internal(uuid, uuid, uuid[], text)', 'execute')
    and not has_function_privilege('authenticated', 'public.team_message_run_internal(timestamptz)', 'execute')
    then 1 else 0 end) as para_quien,
  1 / (case when (select c.relrowsecurity from pg_class c where c.oid = 'public.team_questions'::regclass)
    and not has_table_privilege('authenticated', 'public.team_questions', 'select')
    and not has_table_privilege('service_role', 'public.team_questions', 'select') then 1 else 0 end) as la_tabla_cerrada,
  1 / (case when (select count(*) from pg_trigger t where t.tgenabled = 'O' and (t.tgname in ('trg_messages_team_questions',
      'trg_team_questions_broadcast', 'trg_team_message_notices_broadcast')
      or (t.tgname = 'work_wake_team_messages' and t.tgrelid = 'public.team_message_notices'::regclass))) = 4
    then 1 else 0 end) as los_cuatro_disparadores,
  1 / (case when position('team_questions' in pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure)) > 0
    then 1 else 0 end) as fuera_del_respaldo_de_un_trabajo,
  -- Nadie lo encendió: nada se anota y nada vuelve a sonar.
  1 / (case when (select count(*) from public.company_settings s where s.key = 'team_chat_mode' and lower(btrim(s.value)) = 'on') = 0
      or exists (select from public.team_questions) then 1 else 0 end) as apagado,
  1 / (case when (select public.team_chat_mode_internal('5443b130-cc28-45af-a420-cd500b288890')) = 'on'
      or not exists (select from public.team_question_again_internal(now())) then 1 else 0 end) as no_insiste;
