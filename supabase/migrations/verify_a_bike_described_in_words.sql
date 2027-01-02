-- Lo que tiene que quedar después de 20270102230000.
select 1 / (case when to_regprocedure('public.bike_fit_board_v1(uuid,text,jsonb,uuid[])') is not null and to_regprocedure('public.bike_fit_board_v1(uuid,text)') is null
  and to_regprocedure('public.bike_fit_board_internal(uuid,uuid,text,jsonb,uuid[])') is not null and to_regprocedure('public.bike_fit_board_internal(uuid,uuid,text)') is null then 1 else 0 end) as funciones;
select 1 / (case when has_function_privilege('authenticated', 'public.bike_fit_board_v1(uuid,text,jsonb,uuid[])', 'execute') and not has_function_privilege('anon', 'public.bike_fit_board_v1(uuid,text,jsonb,uuid[])', 'execute')
  and not has_function_privilege('authenticated', 'public.bike_fit_board_internal(uuid,uuid,text,jsonb,uuid[])', 'execute')
  and not has_function_privilege('authenticated', 'public.fit_told_internal(uuid,jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.bike_models_named_internal(uuid,text)', 'execute') then 1 else 0 end) as permisos;
-- Un aro dicho se entiende como una medida posible de las dos ruedas.
select 1 / (case when public.fit_told_internal(null, '{"wheel":"29"}') @> '{"frontWheelBsdMm":[{"v":622}],"rearWheelBsdMm":[{"v":622}]}' then 1 else 0 end) as aro;
