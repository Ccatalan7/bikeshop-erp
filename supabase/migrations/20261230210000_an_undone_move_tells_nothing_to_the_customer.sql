-- «En qué va mi bici» no cuenta un cambio de estado que alguien deshizo.
--
-- Con el taller cerrado, Claude le contesta al cliente en qué va su bici (20261223280000). Leía el
-- registro completo de cambios: si alguien marcaba «Terminado» sin querer y lo deshacía, ese ir y volver
-- contaba como un movimiento de hoy, y un trabajo quieto hacía semanas volvía a contarse solo. Lo que le
-- pasó de verdad a un trabajo está en `mechanic_job_standing_moves`, como lo leen todos los demás.
--
-- Ver supabase/tests/undone_moves_leave_no_trace.sql («nadie más cuenta un movimiento deshecho»).
begin;
set local lock_timeout = '5s';
do $patch$
declare
  source text := pg_get_functiondef('public.job_progress_for_customer_internal(uuid,uuid,timestamptz)'::regprocedure);
  old text := 'from public.mechanic_job_status_transitions move';
begin
  if cardinality(string_to_array(source, old)) <> 3 then
    raise exception 'job_progress_for_customer_internal ya no es la que se revisó';
  end if;
  execute replace(source, old, 'from public.mechanic_job_standing_moves move');
end
$patch$;
commit;
