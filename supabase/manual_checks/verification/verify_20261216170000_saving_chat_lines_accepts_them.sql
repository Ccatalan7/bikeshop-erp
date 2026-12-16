-- Guardar las líneas acepta la propuesta (20261216170000), y el comando sigue
-- alcanzable sólo para el equipo.
select 1 / case when pg_get_functiondef('public.chat_review_action_command_v1(uuid,uuid,text)'::regprocedure)
  like '%Guardar sus líneas es aceptarla%' then 1 else 0 end as saving_accepts;
select 1 / case when has_function_privilege('authenticated', 'public.chat_review_action_command_v1(uuid,uuid,text)', 'execute')
   and not has_function_privilege('anon', 'public.chat_review_action_command_v1(uuid,uuid,text)', 'execute')
  then 1 else 0 end as only_the_team;
