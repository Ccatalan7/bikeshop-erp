-- Vuelta atrás de 20261220080000. El formato anterior no captura las
-- tres claves nuevas. La mezcla las reconoce como preserve para poder
-- abrir también una copia hecha mientras regía la migración.
begin;
set local lock_timeout = '5s';

-- No perder decisiones agregadas por migraciones posteriores.
do $check$
declare changed text;
begin
  select string_agg(signature, ', ') into changed
    from (values
      ('public.workshop_backup_policy_internal()', 'c4ac77c314187178c11a9f094528ab00'),
      ('public.workshop_backup_policy_issues_internal()', '06a8f8bee1af92292adf04740b0a2e8d'),
      ('public.workshop_backup_scope_internal()', '13a33c3c3458967cf6f4aa4bb9ac47fc'),
      ('public.workshop_restore_table_label(text)', '2a29b77e8795396b71860905fb27a39f'),
      ('public.workshop_restore_tables_internal()', 'f5f8ec676c9062d8169d3bfc89e93349')
    ) v(signature, fingerprint)
   where md5(pg_get_functiondef(to_regprocedure(signature))) is distinct from fingerprint;
  if changed is not null then
    raise exception 'No se revirtió. Revisar las definiciones posteriores de %', changed;
  end if;
end;
$check$;

CREATE OR REPLACE FUNCTION public.workshop_backup_scope_without_private_copies_internal()
 RETURNS TABLE(ord integer, table_name text, predicate text)
 LANGUAGE sql
 IMMUTABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select * from public.restore_backup_covered_scope()
  union all
  select 100 + addition.ord, addition.table_name,
         'tenant_id = p_tenant_id'::text
  from (values
    (1, 'bike_profiles'),
    (2, 'bike_events'),
    (3, 'bike_observations'),
    (4, 'bike_component_lifecycles'),
    (5, 'bike_interventions'),
    (6, 'bike_system_states'),
    (7, 'bike_technical_fact_patches'),
    (8, 'bike_aggregate_save_operations'),
    (9, 'mechanic_job_bikes'),
    (10, 'mechanic_job_creations'),
    (11, 'mechanic_job_line_saves'),
    (12, 'supply_needs'),
    (13, 'mechanic_job_archive_events'),
    (14, 'mechanic_job_delivery_events'),
    (15, 'mechanic_job_mode_events'),
    (16, 'mechanic_job_status_transition_events'),
    (17, 'mechanic_job_status_transitions'),
    (18, 'mechanic_job_task_preferences'),
    (19, 'mechanic_job_tasks'),
    (20, 'smart_tasks'),
    (21, 'smart_task_attachments'),
    (22, 'smart_task_job_items'),
    (23, 'smart_task_job_item_notes'),
    (24, 'smart_task_events'),
    (25, 'smart_task_command_receipts'),
    (26, 'smart_task_message_channels'),
    (27, 'smart_task_user_state'),
    (28, 'workshop_command_attempts'),
    (29, 'mechanic_job_warranty_claim_events'),
    (30, 'job_statuses'),
    (31, 'job_subjects'),
    (32, 'service_packages')
  ) addition(ord, table_name)
$function$;

CREATE OR REPLACE FUNCTION public.workshop_restore_tables_without_private_copies_internal()
 RETURNS TABLE(ord integer, table_name text, policy text, root_table text, root_column text)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  values
    (1, 'customers', 'standalone', null, null),
    (2, 'bike_brands', 'standalone', null, null),
    (3, 'bike_models', 'standalone', null, null),
    (4, 'job_statuses', 'standalone', null, null),
    (5, 'job_subjects', 'standalone', null, null),
    (6, 'service_packages', 'standalone', null, null),
    (7, 'bikes', 'root', null, null),
    (8, 'bike_profiles', 'member', 'bikes', 'bike_id'),
    (45, 'bike_component_lifecycles', 'member', 'bikes', 'bike_id'),
    (46, 'bike_events', 'member', 'bikes', 'bike_id'),
    (47, 'bike_observations', 'member', 'bikes', 'bike_id'),
    (48, 'bike_interventions', 'member', 'bikes', 'bike_id'),
    (49, 'bike_system_states', 'member', 'bikes', 'bike_id'),
    (14, 'mechanic_jobs', 'root', null, null),
    (15, 'bike_technical_fact_patches', 'member', 'bikes', 'bike_id'),
    (16, 'bike_aggregate_save_operations', 'member', 'bikes', 'bike_id'),
    (17, 'mechanic_job_timeline', 'member', 'mechanic_jobs', 'job_id'),
    (18, 'mechanic_job_bikes', 'member', 'mechanic_jobs', 'job_id'),
    (19, 'mechanic_job_items', 'member', 'mechanic_jobs', 'job_id'),
    (20, 'mechanic_job_tasks', 'member', 'mechanic_jobs', 'job_id'),
    (21, 'mechanic_job_creations', 'member', 'mechanic_jobs', 'job_id'),
    (22, 'mechanic_job_line_saves', 'member', 'mechanic_jobs', 'job_id'),
    (23, 'mechanic_job_archive_events', 'member', 'mechanic_jobs', 'job_id'),
    (24, 'mechanic_job_delivery_events', 'member', 'mechanic_jobs', 'job_id'),
    (25, 'mechanic_job_mode_events', 'member', 'mechanic_jobs', 'job_id'),
    (26, 'mechanic_job_status_transition_events', 'member', 'mechanic_jobs', 'job_id'),
    (27, 'mechanic_job_status_transitions', 'member', 'mechanic_jobs', 'job_id'),
    (28, 'mechanic_job_task_preferences', 'member', 'mechanic_jobs', 'job_id'),
    (29, 'mechanic_job_warranty_claim_events', 'member', 'mechanic_jobs', 'warranty_job_id'),
    (30, 'supply_needs', 'member', 'mechanic_jobs', 'mechanic_job_id'),
    (31, 'smart_tasks', 'root', null, null),
    (32, 'smart_task_attachments', 'member', 'smart_tasks', 'task_id'),
    (33, 'smart_task_job_items', 'member', 'smart_tasks', 'task_id'),
    (34, 'smart_task_job_item_notes', 'member', 'smart_tasks', 'task_id'),
    (35, 'smart_task_events', 'member', 'smart_tasks', 'task_id'),
    (36, 'smart_task_user_state', 'member', 'smart_tasks', 'task_id'),
    (38, 'smart_task_command_receipts', 'member', 'smart_tasks', 'task_id'),
    (39, 'workshop_command_attempts', 'standalone', null, null),
    (40, 'mechanic_job_line_gate_deferrals', 'transient', null, null),
    (101, 'journal_lines', 'preserve', null, null),
    (102, 'online_order_items', 'preserve', null, null),
    (103, 'employee_contracts', 'preserve', null, null),
    (104, 'attendance_records', 'preserve', null, null),
    (105, 'messages', 'preserve', null, null),
    (106, 'conversation_contexts', 'preserve', null, null),
    (107, 'conversation_participants', 'preserve', null, null),
    (108, 'whatsapp_conversation_bindings', 'preserve', null, null),
    (109, 'whatsapp_webhook_events', 'preserve', null, null),
    (110, 'journal_entries', 'preserve', null, null),
    (111, 'sales_payments', 'preserve', null, null),
    (112, 'purchase_payments', 'preserve', null, null),
    (113, 'online_orders', 'preserve', null, null),
    (114, 'stock_movements', 'preserve', null, null),
    (115, 'conversations', 'preserve', null, null),
    (116, 'whatsapp_channels', 'preserve', null, null),
    (117, 'sales_invoices', 'preserve', null, null),
    (118, 'purchase_invoices', 'preserve', null, null),
    (119, 'featured_products', 'preserve', null, null),
    (120, 'website_blocks', 'preserve', null, null),
    (121, 'website_content', 'preserve', null, null),
    (122, 'website_banners', 'preserve', null, null),
    (123, 'website_settings', 'preserve', null, null),
    (124, 'company_settings', 'preserve', null, null),
    (125, 'payment_methods', 'preserve', null, null),
    (126, 'products', 'preserve', null, null),
    (127, 'employees', 'preserve', null, null),
    (128, 'accounts', 'preserve', null, null),
    (129, 'product_categories', 'preserve', null, null),
    (130, 'product_brands', 'preserve', null, null),
    (131, 'suppliers', 'preserve', null, null),
    -- The shared task chat channel is messaging configuration (it hangs from
    -- a conversation), not a member of a task.
    (132, 'smart_task_message_channels', 'preserve', null, null)
$function$;

revoke all on function public.workshop_backup_scope_without_private_copies_internal(),
  public.workshop_restore_tables_without_private_copies_internal()
  from public, anon, authenticated, service_role;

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
  -- Flujo, bloque 2 (2026-12-15): what the customer saw of each quote.
  union all select 204, 'mechanic_job_quote_versions', 'tenant_id = p_tenant_id'
$function$;

CREATE OR REPLACE FUNCTION public.workshop_restore_tables_internal()
 RETURNS TABLE(ord integer, table_name text, policy text, root_table text, root_column text)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select * from public.workshop_restore_tables_without_private_copies_internal()
  -- Flujo, bloque 2 (2026-12-15): member of the job, before the approval that
  -- points to it.
  union all select 37, 'mechanic_job_quote_versions', 'member', 'mechanic_jobs', 'job_id'
  union all select 41, 'workshop_legacy_asset_copies', 'member', 'mechanic_jobs', 'job_id'
  -- R-32 (2026-12-07): members of the job; the approval before the line
  -- that points to it.
  union all select 42, 'mechanic_job_approvals', 'member', 'mechanic_jobs', 'job_id'
  union all select 43, 'mechanic_job_declined_items', 'member', 'mechanic_jobs', 'job_id'
  -- After its delivery event (24), which it points to.
  union all select 44, 'mechanic_job_delivery_documents', 'member', 'mechanic_jobs', 'job_id'
  -- Sólo lectura de copias tomadas entre el cambio y la reversión.
  union all select 133, 'job_part_tells', 'preserve', null, null
  union all select 134, 'wheel_builds', 'preserve', null, null
  union all select 135, 'loyalty', 'preserve', null, null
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

drop function public.workshop_backup_policy_issues_internal();
drop function public.workshop_backup_policy_internal();
commit;
