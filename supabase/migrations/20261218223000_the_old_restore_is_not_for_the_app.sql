-- La restauración en sitio deja de estar al alcance de la app (R-129, 2026-12-18).
--
-- La app restaura con `restore_backup_merge` y su `restore_backup_merge_preflight`
-- (`lib/shared/services/backup_service.dart`). `restore_backup` (en sitio) y
-- `restore_backup_preflight` seguían con `execute` para `authenticated`, sin ninguna
-- pantalla, función del servidor ni script que las llame: sólo pruebas. Medido el mismo
-- día: `pg_stat_statements` no registra ninguna llamada a una `restore_backup*` desde el
-- 4-dic. Con los datos de hoy la en sitio se niega casi siempre (el respaldo no guarda las
-- tablas nacidas después de su formato), así que tampoco servía como salida de
-- emergencia: para eso está la recuperación de la base completa
-- (`docs/runbooks/DATABASE_BACKUP_AND_RESTORE.md`). Revisado con GPT antes de hacerlo.
--
-- * `restore_backup` y `restore_backup_preflight`: sin `execute` para `public`, `anon` ni
--   `authenticated`. Las conserva `service_role`, y sus propias comprobaciones (servicio o
--   administrador activo del taller) siguen igual.
-- * `restore_backup_internal`: tampoco para `service_role`. Se salta las comprobaciones
--   del envoltorio (facturas contabilizadas, columnas antiguas) y nadie la llama de afuera.
--
-- Prueba: supabase/tests/auth_tenant_provisioning_hardening.sql.

begin;

set local lock_timeout = '3s';

revoke execute on function public.restore_backup(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.restore_backup_preflight(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.restore_backup_internal(uuid, uuid) from public, anon, authenticated, service_role;

notify pgrst, 'reload schema';

commit;
