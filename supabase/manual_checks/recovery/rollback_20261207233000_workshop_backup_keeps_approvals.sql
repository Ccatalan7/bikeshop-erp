-- Rollback of 20261207233000_workshop_backup_keeps_approvals.sql (R-32).
-- Puts back the four definitions exactly as production had them on
-- 2026-12-07: the backup again leaves out the customer's approvals and the
-- declined lines. Backups taken meanwhile keep those keys; the recovery
-- then ignores them.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '30s';

CREATE OR REPLACE FUNCTION public.workshop_backup_scope_internal()
 RETURNS TABLE(ord integer, table_name text, predicate text)
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select * from public.workshop_backup_scope_without_private_copies_internal()
  union all select 200, 'workshop_legacy_asset_copies', 'tenant_id = p_tenant_id'
$function$;

CREATE OR REPLACE FUNCTION public.workshop_restore_tables_internal()
 RETURNS TABLE(ord integer, table_name text, policy text, root_table text, root_column text)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select * from public.workshop_restore_tables_without_private_copies_internal()
  union all select 41, 'workshop_legacy_asset_copies', 'member', 'mechanic_jobs', 'job_id'
$function$;

CREATE OR REPLACE FUNCTION public.workshop_restore_table_label(p_table text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select case when p_table = 'workshop_legacy_asset_copies'
    then 'copias privadas de fotos del trabajo'
    else public.workshop_restore_table_label_without_private_copies_internal(p_table) end
$function$;

CREATE OR REPLACE FUNCTION public.workshop_restore_soft_links_internal()
 RETURNS TABLE(table_name text, column_name text, parent_table text)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  values
    ('bike_component_lifecycles', 'job_id', 'mechanic_jobs'),
    ('bike_component_lifecycles', 'job_bike_id', 'mechanic_job_bikes'),
    ('bike_component_lifecycles', 'mechanic_job_item_id', 'mechanic_job_items'),
    ('bike_events', 'job_id', 'mechanic_jobs'),
    ('bike_interventions', 'job_id', 'mechanic_jobs'),
    ('bike_interventions', 'job_bike_id', 'mechanic_job_bikes'),
    ('bike_interventions', 'mechanic_job_item_id', 'mechanic_job_items'),
    ('bike_observations', 'job_id', 'mechanic_jobs'),
    ('bike_observations', 'job_bike_id', 'mechanic_job_bikes'),
    ('bike_observations', 'mechanic_job_item_id', 'mechanic_job_items'),
    ('bike_system_states', 'job_id', 'mechanic_jobs'),
    ('bike_system_states', 'job_bike_id', 'mechanic_job_bikes'),
    ('mechanic_job_status_transition_events', 'from_status_id', 'job_statuses'),
    ('mechanic_job_status_transition_events', 'to_status_id', 'job_statuses'),
    ('mechanic_job_status_transitions', 'from_status_id', 'job_statuses'),
    ('mechanic_job_status_transitions', 'to_status_id', 'job_statuses'),
    ('smart_task_command_receipts', 'task_id', 'smart_tasks'),
    ('smart_task_job_item_notes', 'job_item_id', 'mechanic_job_items'),
    ('smart_task_job_items', 'job_item_id', 'mechanic_job_items'),
    ('smart_task_job_items', 'job_id', 'mechanic_jobs'),
    ('smart_task_job_items', 'job_bike_id', 'mechanic_job_bikes'),
    ('workshop_command_attempts', 'bike_id', 'bikes'),
    ('workshop_command_attempts', 'job_id', 'mechanic_jobs')
$function$;

commit;
