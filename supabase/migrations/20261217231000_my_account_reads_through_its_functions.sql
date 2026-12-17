-- «Mi cuenta» recibe sus trabajos y sus bicicletas por sus funciones (2026-12-17).
--
-- `list_my_workshop_jobs_v1` y `list_my_bikes_v1` (20261217230000) le dan a la cuenta de un
-- cliente lo que la página muestra. La fila entera de un trabajo o de una bicicleta, con lo que
-- el taller anota para sí, la lee sólo quien trabaja en la tienda.
--
-- Va después de desplegar la tienda que usa esas funciones. Vuelta atrás:
-- supabase/manual_checks/recovery/rollback_20261217231000_my_account_reads_through_its_functions.sql

begin;

set local lock_timeout = '5s';

drop policy public_mechanic_jobs_select_own on public.mechanic_jobs;
drop policy public_bikes_select_own on public.bikes;

commit;
