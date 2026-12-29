-- 20261231012000 · Qué preguntó y desde cuándo, hasta qué hora empezar, lo viejo y lo ajeno. Sólo lectura: divide por cero si algo falta.
select 1 / (case when public.agent_today_asks_past_internal('¿Están abiertos hoy?', '2026-12-17 20:00+00', 'America/Santiago', '2026-12-18')
                  and not public.agent_today_asks_past_internal('a q hora voy por la bici', '2026-12-17 20:00+00', 'America/Santiago', '2026-12-18')
                  and not public.agent_today_asks_past_internal('Sábado hasta que hora atienden?', '2026-12-18 22:00+00', 'America/Santiago', '2026-12-19') then 1 else 0 end) as lo_vencido;
select 1 / (case when public.agent_today_points_internal('x', 'job_workshop', 'workshop', 3,
                        '{"job": {"stage": "taller", "step": "finish", "total": 6000}, "visit": {"from": "2026-12-16 21:30+00", "to": "2026-12-16 21:30+00"}}', '2026-12-16 18:00+00',
                        '{"zone": "America/Santiago", "day": "2026-12-16", "shown": {}}')->'why' @> '[{"c": "clock", "by": "2026-12-16T20:45:00+00:00"}]' then 1 else 0 end) as empezar_antes_de;
select 1 / (case when (public.agent_today_points_internal('x', 'job_quote', 'first', 3, '{"job": {"since": "2026-12-15 18:00+00", "without_bike": true}}', '2026-12-16 18:00+00',
                        '{"zone": "America/Santiago", "day": "2026-12-16", "shown": {}, "typical": 28000}')->>'score')::integer = 45 then 1 else 0 end) as cotizacion_sin_bici;
select 1 / (case when pg_get_functiondef('public.agent_today_work_internal(uuid, uuid, timestamptz)'::regprocedure) like '%agent_today_asked_internal%without_bike%'
                  and pg_get_functiondef('public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)'::regprocedure) like '%''stale''%'
                  and pg_get_functiondef('public.agent_today_weights_internal(uuid, uuid, timestamptz, jsonb)'::regprocedure) like '%not placed.taken%'
                  and pg_get_functiondef('public.agent_today_line_internal(text, jsonb, timestamptz, text)'::regprocedure) like '%empezarla antes de las%' then 1 else 0 end) as puestas;
select 1 / (case when not has_function_privilege('authenticated', 'public.agent_today_asked_internal(uuid, uuid, bigint, timestamptz)', 'execute')
                  and not has_function_privilege('anon', 'public.agent_today_asks_past_internal(text, timestamptz, text, date)', 'execute')
                  and not has_function_privilege('service_role', 'public.agent_today_asked_internal(uuid, uuid, bigint, timestamptz)', 'execute') then 1 else 0 end) as por_dentro;
