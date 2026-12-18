-- Vuelta atrás de 20261218223000_the_old_restore_is_not_for_the_app.sql: devuelve los
-- permisos que tenían.

begin;

grant execute on function public.restore_backup(uuid, uuid) to authenticated;
grant execute on function public.restore_backup_preflight(uuid, uuid) to authenticated;
grant execute on function public.restore_backup_internal(uuid, uuid) to service_role;

notify pgrst, 'reload schema';

commit;
