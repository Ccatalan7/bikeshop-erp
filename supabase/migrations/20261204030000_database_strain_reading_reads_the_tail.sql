-- El que vigila la base lee sólo lo último, de verdad.
--
-- 20261204021000 juntó dos caminos en una condición con `or`: «la pasada en
-- vivo mira las últimas 2.000 corridas» y «una hora pasada mira el historial
-- entero». Un `or` así no puede usar la llave de la tabla, y la pasada de cada
-- cinco minutos quedó recorriendo `cron.job_run_details` completa: 94.000
-- filas, 22 MB, 3.158 bloques por pasada.
--
-- Medido esa misma noche, en las 31 pasadas siguientes: 423 ms de promedio y
-- hasta 1.957 ms, contra 35 y 53 ms de las dos que corrieron con la versión
-- anterior. En una máquina sin memoria, recorrer 22 MB que nadie más usa es
-- traerlos desde el swap: el que vigila la memoria la estaba gastando.
--
-- Ahora son dos caminos de verdad, elegidos antes de leer:
--
-- * En vivo (una hora de hace menos de 30 minutos): las últimas 2.000
--   corridas por su número, que es la llave de la tabla. Diez minutos son ~85.
-- * Una hora pasada, a mano, después de un atasco: el historial entero.
--
-- La cuenta y el veredicto son los mismos; cambia cuánto se lee para llegar.

create or replace function public.database_strain_reading_internal(
  p_now timestamptz default clock_timestamp()
)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, cron
as $$
declare
  v_from bigint := 0;
  v_reading jsonb;
begin
  if p_now >= clock_timestamp() - interval '30 minutes' then
    select coalesce(max(d.runid), 0) - 2000
      into v_from
      from cron.job_run_details d;
  end if;

  -- Una corrida «mala» es una que no pudo partir (`failed`) o que partió más
  -- de 3 segundos después de su minuto. Sólo cuentan las tareas con horario
  -- de cron: una de «cada N segundos» parte a cualquier segundo.
  with recent as (
    select d.start_time,
           (d.status = 'failed'
             or extract(epoch from d.start_time - date_trunc('minute', d.start_time)) > 3) as bad
      from cron.job_run_details d
      left join cron.job j on j.jobid = d.jobid
     where d.runid > v_from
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
    into v_reading
    from counted;

  return v_reading;
end;
$$;

comment on function public.database_strain_reading_internal(timestamptz) is
  'Cuántas tareas programadas corrieron en los 10 minutos antes de p_now y cuántas partieron tarde (más de 3 s) o no partieron, con el veredicto. En vivo lee sólo las últimas 2.000 corridas por su llave; para una hora de hace más de 30 minutos recorre el historial entero (a mano, después de un atasco).';

revoke all on function public.database_strain_reading_internal(timestamptz)
  from public, anon, authenticated;
