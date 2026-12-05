-- Read-back de 20261205070000_assistant_haiku_and_fable.
select 1 / (case when pg_get_constraintdef((select oid from pg_constraint
      where conname = 'assistant_runs_model_role_check')) like '%frontier%'
  and pg_get_constraintdef((select oid from pg_constraint
      where conname = 'assistant_provider_attempts_model_role_check')) like '%light%'
  and pg_get_constraintdef((select oid from pg_constraint
      where conname = 'assistant_preferences_model_role_check')) like '%frontier%'
then 1 else 0 end) as las_tablas_aceptan_haiku_y_fable;

select 1 / (case when pg_get_functiondef('public.assistant_begin_run_v1(uuid,text,text,text,uuid,integer,integer,integer,text,integer)'::regprocedure)
    like '%''light'', ''frontier''%'
  and pg_get_functiondef('public.assistant_model_choice_set_v1(text)'::regprocedure)
    like '%''light'', ''frontier''%'
then 1 else 0 end) as una_respuesta_y_una_eleccion_aceptan_los_roles_nuevos;

select 1 / (case when has_function_privilege('authenticated',
    'public.assistant_begin_run_v1(uuid,text,text,text,uuid,integer,integer,integer,text,integer)', 'execute')
  and not has_function_privilege('anon',
    'public.assistant_begin_run_v1(uuid,text,text,text,uuid,integer,integer,integer,text,integer)', 'execute')
then 1 else 0 end) as iniciar_una_respuesta_sigue_con_sesion;
