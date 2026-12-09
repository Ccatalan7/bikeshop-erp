-- R-32: the workshop backup keeps the customer's approvals and what they did
-- not accept (docs/development/AGENT_ROOT_FIX_PLAN.md).
--
-- Since B1.3 (2026-12-07) the customer's yes lives in
-- `mechanic_job_approvals`, and since B3.1 each line they did not accept in
-- `mechanic_job_declined_items`. The backup (`workshop_backup_scope_internal`,
-- 71 tables) captured neither, and the recovery behind «Restaurar respaldo»
-- (`workshop_restore_tables_internal`) did not know them: a job brought back
-- from a backup came back without its approval, its lines as «por aprobar»,
-- and without the record of what was declined. Both tables lose their rows
-- with the job (ON DELETE CASCADE), so nothing else kept them.
--
-- The delivery receipt of a job (`mechanic_job_delivery_documents`, 73 rows,
-- the warranty the customer took home) was left out the same way.
--
-- Now the three are captured and come back as members of their job, like the
-- job's other members: only with their job, the approval before the declined line that
-- points to it, byte for byte. Their effects stay off while recovering
-- (B6.4 hooked them): the parts-wait shadow does not run, and the bike's
-- observation of a declined line comes back with the bike's memory instead
-- of being written twice. A declined line may only point to a bike and a
-- job bike of the same shop.
--
-- The legacy `restore_backup` keeps its own list, as with the private photo
-- copies (20260930181000): the app does not call it, and it refuses when a
-- job has rows outside that list.
--
-- Requires 20261207230000 (R-31: a hook is the WHEN clause itself).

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
  -- R-32 (2026-12-07): the customer's yes and what they did not accept.
  union all select 201, 'mechanic_job_approvals', 'tenant_id = p_tenant_id'
  union all select 202, 'mechanic_job_declined_items', 'tenant_id = p_tenant_id'
  union all select 203, 'mechanic_job_delivery_documents', 'tenant_id = p_tenant_id'
$function$;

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
$function$;

CREATE OR REPLACE FUNCTION public.workshop_restore_table_label(p_table text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select case p_table
    when 'workshop_legacy_asset_copies' then 'copias privadas de fotos del trabajo'
    when 'mechanic_job_approvals' then 'aprobaciones del cliente'
    when 'mechanic_job_declined_items' then 'líneas que el cliente no aceptó'
    when 'mechanic_job_delivery_documents' then 'comprobantes de entrega'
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
    ('workshop_command_attempts', 'job_id', 'mechanic_jobs'),
    -- R-32 (2026-12-07).
    ('mechanic_job_declined_items', 'bike_id', 'bikes'),
    ('mechanic_job_declined_items', 'job_bike_id', 'mechanic_job_bikes')
$function$;

revoke all on function public.workshop_backup_scope_internal(),
  public.workshop_restore_tables_internal(),
  public.workshop_restore_table_label(text),
  public.workshop_restore_soft_links_internal()
  from public, anon, authenticated, service_role;

-- Each new member has its job as root and only reviewed effects.
do $contract$
declare
  v_table text;
begin
  foreach v_table in array array['mechanic_job_approvals', 'mechanic_job_declined_items',
                                 'mechanic_job_delivery_documents'] loop
    if not exists (select 1 from public.workshop_backup_scope_internal() s
                    where s.table_name = v_table and s.predicate = 'tenant_id = p_tenant_id')
       or not exists (select 1 from public.workshop_restore_tables_internal() t
                       where t.table_name = v_table and t.policy = 'member'
                         and t.root_table = 'mechanic_jobs' and t.root_column = 'job_id')
       or public.workshop_restore_effects_review_internal(to_regclass('public.' || v_table)) is not null then
      raise exception 'R-32: the recovery contract of % is not reviewed', v_table;
    end if;
  end loop;
end;
$contract$;

commit;
