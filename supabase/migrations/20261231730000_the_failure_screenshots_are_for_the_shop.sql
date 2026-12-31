-- Las capturas de fallas son del taller (R-378).
--
-- R-377 dejó `bug-screenshots` en manos de su equipo. Faltaba una regla de lectura de febrero de 2026: la puso un
-- guion a mano (manual_checks/archive/DEPLOY_BUG_REPORTS.sql) y no una migración, así que sólo está en producción.
--
-- El espacio pasa a privado. Ninguna pantalla muestra esas capturas, que son de `bug_reports`, la tabla anterior a
-- `problem_reports`; el equipo las sigue abriendo con su cuenta. Los archivos no se tocan.
--
-- Prueba: supabase/tests/the_failure_screenshots_are_for_the_shop.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231730000_the_failure_screenshots_are_for_the_shop.sql

begin;

set local lock_timeout = '3s';

drop policy if exists bug_screenshots_public_read on storage.objects;
update storage.buckets set public = false where id = 'bug-screenshots' and public;

commit;
