-- Vuelta atrás: la app sigue igual (cuenta en silencio y no espera respuesta).
begin;
drop function if exists public.note_screen_opens_v1(jsonb);
do $policy$
begin
  execute replace(pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure), ', ''screen_opens''', '');
end
$policy$;
drop table if exists public.screen_opens;
commit;
