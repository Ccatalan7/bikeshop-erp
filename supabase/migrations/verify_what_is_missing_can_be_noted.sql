-- Lo que tiene que quedar después de 20270102260000.
select 1 / (case when pg_get_functiondef('public.bike_fit_board_v1(uuid,text,jsonb,uuid[])'::regprocedure) like '%''missing_facts''%' then 1 else 0 end) as anotable;
select 1 / (case when has_function_privilege('authenticated', 'public.bike_fit_board_v1(uuid,text,jsonb,uuid[])', 'execute') and not has_function_privilege('anon', 'public.bike_fit_board_v1(uuid,text,jsonb,uuid[])', 'execute') then 1 else 0 end) as permisos;
-- Lo que falta de cada unión se puede guardar en la ficha con ese nombre.
select 1 / (case when not exists (select from public.fit_unions u where u.is_active and public.fit_fact_label_internal(u.fact) is null) then 1 else 0 end) as nombres;
