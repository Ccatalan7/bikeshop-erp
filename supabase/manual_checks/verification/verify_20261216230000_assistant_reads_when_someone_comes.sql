-- El asistente sabe qué hora es en el taller y cuándo viene cada uno
-- (20261216230000).
select 1 / case when public.agent_today_visit_internal('{"from": "2026-12-16T13:30:00Z", "to": "2026-12-16T16:00:00Z"}', '2026-12-16T13:00:00Z', 'America/Santiago') = 'viene hoy en la mañana'
    and public.agent_today_visit_internal('{"from": "2026-12-16T20:00:00Z", "to": "2026-12-16T20:00:00Z"}', '2026-12-16T21:00:00Z', 'America/Santiago') = 'quedó de venir hoy a las 17:00'
    and public.agent_today_visit_internal(null, now(), 'America/Santiago') is null
  then 1 else 0 end as the_visit_is_said_with_its_hour;
select 1 / case when public.agent_today_line_internal('job_pickup',
      '{"customer": {"name": "Persona Uno"}, "job": {"number": "PG-1", "balance": 1000}, "visit": {"from": "2026-12-16T20:00:00Z", "to": "2026-12-16T20:00:00Z", "said": "mañana paso"}}',
      '2026-12-16T13:00:00Z', 'America/Santiago') = 'Persona retira su bicicleta · PG-1 · viene hoy a las 17:00 · debe $1.000'
  then 1 else 0 end as and_not_with_old_words;
select 1 / case when not exists (
      select 1 from unnest(array['anon', 'authenticated', 'service_role']) r
       where has_function_privilege(r, 'public.agent_today_visit_internal(jsonb,timestamptz,text)'::regprocedure, 'execute')
          or has_function_privilege(r, 'public.agent_today_line_internal(text,jsonb,timestamptz,text)'::regprocedure, 'execute'))
  then 1 else 0 end as nobody_calls_it_from_outside;
select 1 / case when (select string_agg(r, ', ' order by r) from unnest(array['anon', 'authenticated', 'service_role']) r
       where has_function_privilege(r, 'public.assistant_shop_clock_v1()'::regprocedure, 'execute')) = 'authenticated'
    and (select p.prosecdef and 'statement_timeout=1500ms' = any (p.proconfig) from pg_proc p where p.oid = 'public.assistant_shop_clock_v1()'::regprocedure)
  then 1 else 0 end as the_clock_is_for_whoever_signed_in;
