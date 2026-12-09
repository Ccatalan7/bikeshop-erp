-- Rollback of 20261207237000_tenant_keys_never_clear_the_tenant.sql (R-35).
-- Restores the three definitions exactly as production had them on
-- 2026-12-07 (read with pg_get_constraintdef before the deploy). Run with
-- scripts/db/query.sh production --write and VINABIKE_DB_WRITE_CONFIRM=production.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

alter table public.mechanic_jobs
  drop constraint mechanic_jobs_status_id_fkey;
alter table public.mechanic_jobs
  add constraint mechanic_jobs_status_id_fkey
  foreign key (tenant_id, status_id)
  references public.job_statuses (tenant_id, id)
  on delete set null;

alter table public.expense_categories
  drop constraint expense_categories_tenant_required;
alter table public.expense_categories
  drop constraint expense_categories_default_account_id_fkey;
alter table public.expense_categories
  add constraint expense_categories_default_account_id_fkey
  foreign key (tenant_id, default_account_id)
  references public.accounts (tenant_id, id)
  on delete set null;
commit;
