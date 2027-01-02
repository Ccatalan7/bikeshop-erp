-- Lo que tiene que quedar después de 20270102220000.
select 1 / (case when to_regprocedure('public.bike_fit_board_internal(uuid,uuid,text)') is not null and to_regprocedure('public.bike_fit_board_internal(uuid,uuid)') is null
  and to_regprocedure('public.bike_fit_board_v1(uuid,text)') is not null then 1 else 0 end) as funciones;
select 1 / (case when has_function_privilege('authenticated', 'public.bike_fit_board_v1(uuid,text)', 'execute') and not has_function_privilege('anon', 'public.bike_fit_board_v1(uuid,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.bike_fit_board_internal(uuid,uuid,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.fit_fact_label_internal(text)', 'execute') then 1 else 0 end) as permisos;
-- Cada dato que comparan las uniones tiene su nombre.
select 1 / (case when not exists (select from public.fit_unions u where u.is_active and public.fit_fact_label_internal(u.fact) is null) then 1 else 0 end) as nombres;
select 1 / (case when public.fit_phrase_internal('rearWheelBsdMm', '622', '{}') like 'Aro 29%(622)' then 1 else 0 end) as aro;
