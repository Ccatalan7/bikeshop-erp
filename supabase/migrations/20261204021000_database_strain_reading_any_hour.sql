-- La lectura de la base ahogada también responde por una hora pasada.
--
-- `database_strain_reading_internal` (20261204020000) lee sólo las últimas
-- 2.000 corridas, para no recorrer cada cinco minutos una tabla de una
-- semana. Con eso, preguntarle por una hora de ayer devolvía cero corridas, y
-- su comentario prometía lo contrario. Para una hora de hace más de 30
-- minutos recorre el historial entero (una vez, a mano); la pasada de cada
-- cinco minutos sigue leyendo sólo lo último.
--
-- Sirve para lo que hace falta después de cada atasco: preguntarle a la
-- misma regla que corre en producción si habría sonado y a qué hora.

create or replace function public.database_strain_reading_internal(
  p_now timestamptz default clock_timestamp()
)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public, cron
as $$
  with recent as (
    select d.start_time,
           (d.status = 'failed'
             or extract(epoch from d.start_time - date_trunc('minute', d.start_time)) > 3) as bad
      from cron.job_run_details d
      left join cron.job j on j.jobid = d.jobid
     where (p_now < clock_timestamp() - interval '30 minutes'
            or d.runid > (select coalesce(max(runid), 0) from cron.job_run_details) - 2000)
       and d.start_time >= p_now - interval '10 minutes'
       and d.start_time < p_now
       and coalesce(j.schedule, '') !~* 'second'
  ), counted as (
    select count(*)::integer as runs,
           (count(*) filter (where bad))::integer as bad,
           (count(*) filter (where start_time >= p_now - interval '5 minutes'))::integer as recent_runs,
           (count(*) filter (where bad and start_time >= p_now - interval '5 minutes'))::integer as recent_bad
      from recent
  )
  select jsonb_build_object(
           'at', p_now,
           'runs', runs,
           'bad', bad,
           'recent_runs', recent_runs,
           'recent_bad', recent_bad,
           'strained', public.database_strain_verdict_internal(runs, bad, recent_runs, recent_bad)
         )
    from counted
$$;

revoke all on function public.database_strain_reading_internal(timestamptz)
  from public, anon, authenticated;
