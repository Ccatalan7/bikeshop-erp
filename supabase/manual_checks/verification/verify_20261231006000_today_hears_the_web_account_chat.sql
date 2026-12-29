-- 20261231006000 · «Hoy» oye el chat de «Mi cuenta». Sólo lectura: divide por cero si algo falta.
select 1 / (case when pg_get_functiondef('public.agent_today_chats_internal(uuid, timestamptz)'::regprocedure) like '%conv.channel = ''website_portal''%sender_id = any (staff.ids)%'
                  and pg_get_functiondef('public.agent_today_chats_internal(uuid, timestamptz)'::regprocedure) not like '%agent_today_is_question_internal%' then 1 else 0 end) as oye_la_web;
select 1 / (case when pg_get_functiondef('public.agent_today_person_internal(uuid, uuid, timestamptz)'::regprocedure) like '%shop_person_at_internal%'
                  and pg_get_functiondef('public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)'::regprocedure) like '%shop_people_here_internal%' then 1 else 0 end) as una_regla_de_quien_esta;
select 1 / (case when public.agent_today_asks_internal('estará lista la bici') = 1 and public.agent_today_asks_internal('gracias Marta') = 0
                  and public.agent_today_asks_internal('nos vemos en un rato') = 0.2 and public.agent_today_asks_internal('aprobado') = 0.6 then 1 else 0 end) as entiende_mejor;
select 1 / (case when bool_or(has_function_privilege(r, f, 'execute')) then 0 else 1 end) as cerradas
  from unnest(array['anon', 'authenticated', 'service_role']) r
 cross join unnest(array['public.agent_today_person_internal(uuid, uuid, timestamptz)', 'public.agent_today_asks_internal(text)', 'public.agent_today_chats_internal(uuid, timestamptz)',
                         'public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)']) f;
