-- Read-back of 20261204020000. Fails before the migration and passes after:
-- * the verdict answers the measured cases (a normal ten minutes, the
--   afternoon of 2026-12-03, one bad stretch alone, too few runs);
-- * the reading works on the live scheduled-job history;
-- * the four functions are definer-owned where they read `cron` or write
--   notices, and nobody outside the database can run them;
-- * the pass is scheduled every five minutes, off the busy minutes.

select 1 / (case when
  public.database_strain_verdict_internal(84, 0, 42, 0) is false
  and public.database_strain_verdict_internal(84, 76, 42, 38) is true
  and public.database_strain_verdict_internal(84, 10, 42, 10) is false
  and public.database_strain_verdict_internal(84, 30, 42, 2) is false
  and public.database_strain_verdict_internal(10, 10, 5, 5) is false
then 1 else 0 end) as el_veredicto_responde_los_casos_medidos;

select 1 / (case when
  (select (r->>'runs')::integer >= 0
          and (r->>'bad')::integer >= 0
          and (r->>'bad')::integer <= (r->>'runs')::integer
          and jsonb_typeof(r->'strained') = 'boolean'
     from (select public.database_strain_reading_internal() as r) reading)
then 1 else 0 end) as la_lectura_funciona_sobre_el_historial_vivo;

select 1 / (case when
  (select count(*) = 4
          and bool_and(not has_function_privilege('anon', p.oid, 'EXECUTE'))
          and bool_and(not has_function_privilege('authenticated', p.oid, 'EXECUTE'))
          and bool_and(p.prosecdef) filter (where p.proname <> 'database_strain_verdict_internal')
          and bool_and(not has_function_privilege('service_role', p.oid, 'EXECUTE'))
                filter (where p.proname in ('database_strain_alert_internal', 'database_strain_watch_v1'))
     from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.proname in (
        'database_strain_verdict_internal', 'database_strain_reading_internal',
        'database_strain_alert_internal', 'database_strain_watch_v1'))
then 1 else 0 end) as nadie_de_afuera_las_corre;

select 1 / (case when
  (select count(*) = 1
          and bool_and(j.active)
          and bool_and(j.schedule = '2-59/5 * * * *')
          and bool_and(position('public.database_strain_watch_v1()' in j.command) > 0)
     from cron.job j
    where j.jobname = 'vinabike_database_strain_watch')
then 1 else 0 end) as la_pasada_esta_programada;
