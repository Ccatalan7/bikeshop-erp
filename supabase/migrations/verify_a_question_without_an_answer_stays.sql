-- Una pregunta sin respuesta sigue en la conversación (20261229234000).
select 1/(case when pg_get_functiondef('public.assistant_run_snapshot_internal_v1(uuid,boolean,uuid,bigint,timestamptz)'::regprocedure) like '%assistant_question_left_out_internal_v1(message.id)%'
  and pg_get_functiondef('public.assistant_run_snapshot_internal_v1(uuid,boolean,uuid,bigint,timestamptz)'::regprocedure) not like '%terminal_run%' then 1 else 0 end) as la_conversacion_la_trae;
select 1/(case when pg_get_functiondef('public.assistant_turn_references_v1(uuid,jsonb)'::regprocedure) like '%assistant_question_left_out_internal_v1(message.id)%'
  and pg_get_functiondef('public.assistant_turn_references_v1(uuid,jsonb)'::regprocedure) not like '%public.assistant_runs failed%' then 1 else 0 end) as lo_que_citaba_tambien;
select 1/(case when has_function_privilege('authenticated', 'public.assistant_turn_references_v1(uuid,jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.assistant_turn_references_v1(uuid,jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.assistant_run_snapshot_internal_v1(uuid,boolean,uuid,bigint,timestamptz)', 'execute')
  and not has_function_privilege('authenticated', 'public.assistant_question_left_out_internal_v1(uuid)', 'execute')
  and not has_function_privilege('anon', 'public.assistant_question_left_out_internal_v1(uuid)', 'execute') then 1 else 0 end) as mismos_permisos;
