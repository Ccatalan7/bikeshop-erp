-- Read-back of 20261204021000. Fails before the migration and passes after:
-- the reading asks the whole history for a past hour and only the latest
-- runs for now, and it is still nobody's to call from outside.

select 1 / (case when
  position('p_now < clock_timestamp() - interval ''30 minutes''' in pg_get_functiondef(
    'public.database_strain_reading_internal(timestamptz)'::regprocedure)) > 0
  and position('- 2000' in pg_get_functiondef(
    'public.database_strain_reading_internal(timestamptz)'::regprocedure)) > 0
  and not has_function_privilege('anon', 'public.database_strain_reading_internal(timestamptz)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.database_strain_reading_internal(timestamptz)', 'EXECUTE')
then 1 else 0 end) as la_lectura_responde_por_cualquier_hora;

-- An hour ago had scheduled runs: the history answers for the past.
select 1 / (case when
  (public.database_strain_reading_internal(clock_timestamp() - interval '1 hour')->>'runs')::integer > 0
then 1 else 0 end) as una_hora_atras_tiene_corridas;
