-- Sólo lectura, después de 20261231047000.
select
  1 / (case when has_function_privilege('authenticated', 'public.team_cards_v1(jsonb)', 'execute')
    and not has_function_privilege('anon', 'public.team_cards_v1(jsonb)', 'execute')
    and not has_function_privilege('authenticated', 'public.team_asks_internal(text)', 'execute')
    and not has_function_privilege('authenticated', 'public.team_message_said_internal(text, text, jsonb)', 'execute')
    and has_function_privilege('authenticated', 'public.team_question_v1(uuid, text)', 'execute')
    and has_function_privilege('authenticated', 'public.team_inbox_v1()', 'execute')
    and not has_function_privilege('authenticated', 'public.team_message_words_internal(uuid, uuid[])', 'execute')
    then 1 else 0 end) as para_quien,
  1 / (case when (select count(*) from pg_trigger t where t.tgrelid = 'public.messages'::regclass and t.tgenabled = 'O'
      and t.tgname in ('trg_messages_team_questions', 'trg_messages_team_voice_question')) = 2 then 1 else 0 end) as los_dos_disparadores,
  1 / (case when public.team_asks_internal('Cuánto le falta a la roja') and not public.team_asks_internal('me avisas cuando llegue')
    and public.team_asks_back_internal('¿Cuál?') and not public.team_asks_back_internal('Lista, ¿le aviso?') then 1 else 0 end) as que_pregunta,
  1 / (case when public.team_message_said_internal('text', '¿Quedó lista?', '{"about": {"label": "Crown verde"}}') = 'Crown verde · ¿Quedó lista?'
    then 1 else 0 end) as dice_de_que,
  1 / (case when position('team_message_said_internal' in pg_get_functiondef('public.team_message_words_internal(uuid, uuid[])'::regprocedure)) > 0
    and position('team_message_said_internal' in pg_get_functiondef('public.team_inbox_v1()'::regprocedure)) > 0
    and position('team_message_said_internal' in pg_get_functiondef('public.team_question_json_internal(public.team_questions, uuid)'::regprocedure)) > 0
    then 1 else 0 end) as las_mismas_palabras;
