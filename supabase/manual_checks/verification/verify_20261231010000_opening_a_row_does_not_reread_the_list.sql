-- 20261231010000 · Abrir una fila de «Hoy» no hace releer la lista. Sólo lectura: divide por cero si algo falta.
select 1 / (case when has_function_privilege('authenticated', 'public.agent_today_marks_v1(timestamptz)', 'execute')
                  and not has_function_privilege('anon', 'public.agent_today_marks_v1(timestamptz)', 'execute')
                  and not has_function_privilege('authenticated', 'public.agent_today_doing_internal(uuid, uuid, timestamptz)', 'execute') then 1 else 0 end) as solo_el_equipo;
select 1 / (case when pg_get_functiondef('public.agent_today_rows_internal(uuid, uuid, timestamptz)'::regprocedure) like '%busy as materialized%agent_today_doing_internal%cross join busy%'
                  and pg_get_functiondef('public.agent_today_rows_internal(uuid, uuid, timestamptz)'::regprocedure) not like '%busy.at%' then 1 else 0 end) as una_regla;
select 1 / (case when provolatile = 's' then 1 else 0 end) as es_lectura from pg_proc where oid = 'public.agent_today_marks_v1(timestamptz)'::regprocedure;
