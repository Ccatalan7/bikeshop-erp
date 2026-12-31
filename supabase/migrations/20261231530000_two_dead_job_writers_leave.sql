-- Dos funciones que escribían el estado de un trabajo sin su comando, y nadie llama (R-26).
--
-- `mark_whatsapp_job_quote_sent` pasaba un trabajo a «Esperando aprobación» sin pasar por
-- `transition_mechanic_job_status`; la reemplazó la que conoce la conversación.
-- `migrate_job_statuses` llenó una vez el estado de los trabajos antiguos.
-- Ninguna aparece en la app, en las funciones Edge, en un reloj ni en otra función, y
-- `pg_stat_statements` no registra una sola llamada. En la app se fue lo mismo: la página
-- `pegas_list_page.dart`, que ninguna ruta abría y traía su propia regla de «activo».
--
-- Propuesta del repaso del 2026-12-28 (`docs/development/INSPECCION_DEL_ERP.md`).
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231530000_two_dead_job_writers_leave.sql

begin;

set local lock_timeout = '3s';

do $callers$
begin
  if exists (
    select from pg_proc p
     where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
       and p.proname not in ('migrate_job_statuses', 'mark_whatsapp_job_quote_sent')
       and (p.prosrc like '%migrate_job_statuses%' or p.prosrc like '%mark_whatsapp_job_quote_sent%'))
     or exists (
    select from pg_trigger t join pg_proc p on p.oid = t.tgfoid
     where p.proname in ('migrate_job_statuses', 'mark_whatsapp_job_quote_sent')) then
    raise exception 'something still calls one of the two functions: read it first';
  end if;
end;
$callers$;

drop function if exists public.mark_whatsapp_job_quote_sent(uuid, text, jsonb);
drop function if exists public.migrate_job_statuses();

commit;
