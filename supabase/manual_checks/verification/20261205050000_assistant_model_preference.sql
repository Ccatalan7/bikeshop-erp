-- Read-back de 20261205050000_assistant_model_preference.
select 1 / (case when (select relrowsecurity from pg_class where oid = 'public.assistant_preferences'::regclass)
  and not has_table_privilege('authenticated', 'public.assistant_preferences', 'select')
  and not has_table_privilege('anon', 'public.assistant_preferences', 'select')
then 1 else 0 end) as la_preferencia_no_se_lee_directo;

select 1 / (case when has_function_privilege('authenticated', 'public.assistant_preferences_v1()', 'execute')
  and has_function_privilege('authenticated', 'public.assistant_model_choice_set_v1(text)', 'execute')
  and not has_function_privilege('anon', 'public.assistant_preferences_v1()', 'execute')
  and not has_function_privilege('anon', 'public.assistant_model_choice_set_v1(text)', 'execute')
then 1 else 0 end) as la_app_la_lee_y_guarda_con_sesion;
