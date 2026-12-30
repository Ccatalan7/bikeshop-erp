-- Vuelta atrás de 20261231216000. Sólo se pierde hasta cuándo miró «Hoy» cada uno.
begin;
set local lock_timeout = '5s';
do $policy$
declare
  source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  added text := 'array[''staff_browser_notices'', ''today_looks'']';
begin
  if cardinality(string_to_array(source, added)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(source, added, 'array[''staff_browser_notices'']');
end
$policy$;
drop function public.today_since_v1(timestamptz);
drop function public.today_since_internal(uuid, uuid, timestamptz, timestamptz);
drop table public.today_looks;
commit;
