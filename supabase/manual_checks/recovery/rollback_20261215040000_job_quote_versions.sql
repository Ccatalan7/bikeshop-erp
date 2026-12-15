-- Vuelta atrás de 20261215040000_job_quote_versions: deja el respaldo y la
-- restauración como estaban, quita los disparadores, la lectura y la columna
-- del sí, y bota la tabla de versiones. Lo que se pierde es la historia de
-- las versiones; los avisos, los mensajes y las aprobaciones quedan.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

drop trigger if exists trg_workshop_notices_quote_version on public.workshop_customer_notices;
drop trigger if exists trg_mechanic_job_approvals_quote_version on public.mechanic_job_approvals;
drop function if exists public.workshop_notice_record_quote_version();
drop function if exists public.mechanic_job_approval_quote_version();
drop function if exists public.mechanic_job_quote_versions_v1(uuid[]);
drop function if exists public.mechanic_job_quote_diff_internal(jsonb, jsonb);
drop function if exists public.mechanic_job_record_quote_version_internal(uuid, uuid, uuid, uuid, uuid, timestamptz);
drop function if exists public.mechanic_job_quote_content_hash_internal(jsonb);
alter table public.mechanic_job_approvals drop column if exists quote_version_id;
drop table if exists public.mechanic_job_quote_versions;
drop function if exists public.mechanic_job_quote_versions_guard();

-- Los cuerpos leídos en producción el 2026-12-15, antes de la migración.
CREATE OR REPLACE FUNCTION public.workshop_backup_scope_internal()
 RETURNS TABLE(ord integer, table_name text, predicate text)
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select * from public.workshop_backup_scope_without_private_copies_internal()
  union all select 200, 'workshop_legacy_asset_copies', 'tenant_id = p_tenant_id'
  -- R-32 (2026-12-07): the customer's yes and what they did not accept.
  union all select 201, 'mechanic_job_approvals', 'tenant_id = p_tenant_id'
  union all select 202, 'mechanic_job_declined_items', 'tenant_id = p_tenant_id'
  union all select 203, 'mechanic_job_delivery_documents', 'tenant_id = p_tenant_id'
$function$

;

CREATE OR REPLACE FUNCTION public.workshop_restore_tables_internal()
 RETURNS TABLE(ord integer, table_name text, policy text, root_table text, root_column text)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select * from public.workshop_restore_tables_without_private_copies_internal()
  union all select 41, 'workshop_legacy_asset_copies', 'member', 'mechanic_jobs', 'job_id'
  -- R-32 (2026-12-07): members of the job; the approval before the line
  -- that points to it.
  union all select 42, 'mechanic_job_approvals', 'member', 'mechanic_jobs', 'job_id'
  union all select 43, 'mechanic_job_declined_items', 'member', 'mechanic_jobs', 'job_id'
  -- After its delivery event (24), which it points to.
  union all select 44, 'mechanic_job_delivery_documents', 'member', 'mechanic_jobs', 'job_id'
$function$

;

commit;
