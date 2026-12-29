-- Vuelta atrás de 20261231170000: deja de anotar. Lo anotado queda (la tabla no se borra).
-- Más rápido y sin candados: company_settings.record_changes_mode = 'off'.
begin;
set local lock_timeout = '3s';
drop trigger if exists zz_record_change on public.mechanic_jobs;
drop trigger if exists zz_record_change on public.mechanic_job_items;
drop trigger if exists zz_record_change on public.products;
drop trigger if exists zz_record_change on public.company_settings;
commit;
