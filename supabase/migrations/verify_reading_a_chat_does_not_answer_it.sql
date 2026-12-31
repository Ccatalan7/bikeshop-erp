-- Sólo lectura: 20261231460000 quedó puesta y las dos funciones siguen cerradas para la app.
select 1/(case when public.agent_today_asks_internal('Hola, cuéntame') = 1 and public.agent_today_asks_internal('Muchas gracias') = 0
               and public.agent_today_asks_internal('Voy en camino') = 0.2 then 1 else 0 end) as cuentame_es_pregunta;
select 1/(case when pg_get_functiondef('public.agent_today_chats_internal(uuid, timestamptz)'::regprocedure) like '%job.delivered_at > asked.created_at%'
               then 1 else 0 end) as leer_no_contesta;
select 1/(case when not exists (select 1 from unnest(array['anon', 'authenticated']) r
                 cross join unnest(array['public.agent_today_chats_internal(uuid, timestamptz)', 'public.agent_today_asks_internal(text)']) f
                where has_function_privilege(r, f::regprocedure, 'execute')) then 1 else 0 end) as siguen_cerradas;
