-- Verifica 20261218112000_what_waits_for_the_expert.sql.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- La lectura interna nueva no se llama desde afuera.
select 1 / (not has_function_privilege('authenticated', 'public.counter_cover_waits_internal(uuid, timestamptz, timestamptz)', 'execute')
            and not has_function_privilege('anon', 'public.counter_cover_waits_internal(uuid, timestamptz, timestamptz)', 'execute'))::integer
       as internal_closed;

-- La medición semanal la devuelve en «cover», con sus dos partes.
select 1 / (public.counter_work_share_internal(
              (select a.tenant_id from public.attendances a group by a.tenant_id order by count(*) desc limit 1),
              clock_timestamp() - interval '56 days', clock_timestamp())->'cover' ?& array['quotes', 'replies'])::integer
       as share_has_cover;
