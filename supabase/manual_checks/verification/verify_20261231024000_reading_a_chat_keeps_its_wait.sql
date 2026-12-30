-- 20261231024000 · Leer un chat no le quita la espera a la fila. Sólo lectura: divide por cero si algo falta.
with pesa as (
  select public.agent_today_points_internal('job:j:reply:7', 'job_reply', 'first', 20, chat.data || read.data, '2026-12-16 18:00+00',
           '{"day": "2026-12-16", "zone": "America/Santiago", "typical": 25000, "shown": {}}') as j, read.n
    from (select '{"job": {"stage": "taller", "step": "finish", "total": 30000, "since": "2026-12-15T18:00:00Z"}, "chat": {"at": "2026-12-16T17:27:00Z", "text": "¿Y cuánto saldría?", "from_customer": true}}'::jsonb as data) chat
   cross join (values (1, '{}'::jsonb), (2, '{"said": {"step": "finish", "at": "2026-12-16T17:50:00Z", "ask_id": "a1"}}'::jsonb)) read(n, data)
)
select 1 / (case when (select j from pesa where n = 1) = (select j from pesa where n = 2) and (select j->'why'->0->>'c' from pesa where n = 2) = 'waits' then 1 else 0 end) as la_espera_queda;
select 1 / (case when (public.agent_today_points_internal('ask:a1', 'job_workshop', 'first', 12,
    '{"job": {"stage": "taller", "step": "finish", "since": "2026-12-01T18:00:00Z"}, "said": {"step": "finish", "at": "2026-12-16T17:50:00Z", "ask_id": "a1"}}', '2026-12-16 18:00+00',
    '{"day": "2026-12-16", "zone": "America/Santiago", "typical": 25000, "shown": {}}')->'why'->0->>'c') = 'said' then 1 else 0 end) as la_lectura_tambien;
select 1 / (case when not exists (select 1 from unnest(array['anon', 'authenticated', 'service_role']) r
                                   where has_function_privilege(r, 'public.agent_today_points_internal(text, text, text, numeric, jsonb, timestamptz, jsonb)'::regprocedure, 'execute')) then 1 else 0 end) as por_dentro;
