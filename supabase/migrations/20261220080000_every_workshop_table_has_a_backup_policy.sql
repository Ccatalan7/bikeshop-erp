-- R-129. Una decisión por tabla del taller. Ninguna regla por prefijo.
-- Las migraciones que agregan tablas con tenant_id actualizan esta función.
-- Sólo se reponen filas ausentes. El historial de un trabajo vivo no se rebobina.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261220080000_every_workshop_table_has_a_backup_policy.sql
begin;
set local lock_timeout = '5s';

-- La proyección nueva debe conservar incluso el orden y los filtros heredados.
create temporary table previous_capture on commit drop as select * from public.workshop_backup_scope_internal();
-- Al volver a avanzar tras una reversión, las claves aceptadas sólo para
-- leer copias más recientes (preserve sin captura) vuelven a ser activas.
create temporary table previous_merge on commit drop as
  select t.* from public.workshop_restore_tables_internal() t
   where t.policy <> 'preserve' or exists (
     select from pg_temp.previous_capture b where b.table_name = t.table_name);

create or replace function public.workshop_backup_policy_internal()
returns table (table_name text, disposition text, reason text, capture_ord integer,
               merge_ord integer, policy text, root_table text, root_column text)
language sql immutable
set search_path = pg_catalog, public, pg_temp
as $policy$
  -- Tabla, orden de captura, orden de mezcla, tratamiento, raíz, enlace y razón.
  -- transient reconoce una clave histórica sin capturar ni restaurar sus filas.
  with included(rel, capture_at, merge_at, action, parent, link, why) as (values
    ('customers', 37, 1, 'standalone', null, null,
     'Contacto necesario para identificar la bicicleta y el trabajo.'),
    ('bike_brands', 36, 2, 'standalone', null, null,
     'Identifica la marca de las bicicletas recuperadas.'),
    ('bike_models', 32, 3, 'standalone', null, null,
     'Identifica el modelo de las bicicletas recuperadas.'),
    ('job_statuses', 130, 4, 'standalone', null, null,
     'Los trabajos usan los estados del taller.'),
    ('job_subjects', 131, 5, 'standalone', null, null,
     'Identifica los componentes recibidos sin bicicleta.'),
    ('service_packages', 132, 6, 'standalone', null, null,
     'Conserva la composición de los servicios del taller.'),
    ('bikes', 16, 7, 'root', null, null,
     'Raíz de la ficha y la historia de la bicicleta.'),
    ('bike_profiles', 101, 8, 'member', 'bikes', 'bike_id',
     'Memoria de la bicicleta. No deshacer cambios de una ficha viva.'),
    ('mechanic_jobs', 15, 14, 'root', null, null,
     'Raíz del trabajo, sus líneas y sus decisiones.'),
    ('bike_technical_fact_patches', 107, 15, 'member', 'bikes', 'bike_id',
     'Memoria de la bicicleta. No deshacer cambios de una ficha viva.'),
    ('bike_aggregate_save_operations', 108, 16, 'member', 'bikes', 'bike_id',
     'Memoria de la bicicleta. No deshacer cambios de una ficha viva.'),
    ('mechanic_job_timeline', 3, 17, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_bikes', 109, 18, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_items', 2, 19, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_tasks', 119, 20, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_creations', 110, 21, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_line_saves', 111, 22, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_archive_events', 113, 23, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_delivery_events', 114, 24, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_mode_events', 115, 25, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_status_transition_events', 116, 26, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_status_transitions', 117, 27, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_task_preferences', 118, 28, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_warranty_claim_events', 129, 29, 'member', 'mechanic_jobs', 'warranty_job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('supply_needs', 112, 30, 'member', 'mechanic_jobs', 'mechanic_job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('smart_tasks', 120, 31, 'root', null, null,
     'Raíz de la tarea y de su historial.'),
    ('smart_task_attachments', 121, 32, 'member', 'smart_tasks', 'task_id',
     'Parte de la tarea. No deshacer ediciones de una tarea viva.'),
    ('smart_task_job_items', 122, 33, 'member', 'smart_tasks', 'task_id',
     'Parte de la tarea. No deshacer ediciones de una tarea viva.'),
    ('smart_task_job_item_notes', 123, 34, 'member', 'smart_tasks', 'task_id',
     'Parte de la tarea. No deshacer ediciones de una tarea viva.'),
    ('smart_task_events', 124, 35, 'member', 'smart_tasks', 'task_id',
     'Parte de la tarea. No deshacer ediciones de una tarea viva.'),
    ('smart_task_user_state', 127, 36, 'member', 'smart_tasks', 'task_id',
     'Parte de la tarea. No deshacer ediciones de una tarea viva.'),
    ('mechanic_job_quote_versions', 204, 37, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('smart_task_command_receipts', 125, 38, 'member', 'smart_tasks', 'task_id',
     'Parte de la tarea. No deshacer ediciones de una tarea viva.'),
    ('workshop_command_attempts', 128, 39, 'standalone', null, null,
     'Evita repetir un guardado ya realizado.'),
    ('mechanic_job_line_gate_deferrals', null, 40, 'transient', null, null,
     'Aplazamiento de una transacción. Sólo se reconoce la clave de copias antiguas.'),
    ('workshop_legacy_asset_copies', 200, 41, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_approvals', 201, 42, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_declined_items', 202, 43, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('mechanic_job_delivery_documents', 203, 44, 'member', 'mechanic_jobs', 'job_id',
     'Historia del trabajo. Sólo vuelve junto al trabajo perdido.'),
    ('bike_component_lifecycles', 104, 45, 'member', 'bikes', 'bike_id',
     'Memoria de la bicicleta. No deshacer cambios de una ficha viva.'),
    ('bike_events', 102, 46, 'member', 'bikes', 'bike_id',
     'Memoria de la bicicleta. No deshacer cambios de una ficha viva.'),
    ('bike_observations', 103, 47, 'member', 'bikes', 'bike_id',
     'Memoria de la bicicleta. No deshacer cambios de una ficha viva.'),
    ('bike_interventions', 105, 48, 'member', 'bikes', 'bike_id',
     'Memoria de la bicicleta. No deshacer cambios de una ficha viva.'),
    ('bike_system_states', 106, 49, 'member', 'bikes', 'bike_id',
     'Memoria de la bicicleta. No deshacer cambios de una ficha viva.'),
    ('job_part_tells', 205, 50, 'member', 'mechanic_jobs', 'mechanic_job_id',
     'La fecha prometida se pierde con el trabajo y sólo vale junto al mensaje del chat.'),
    ('wheel_builds', 206, 51, 'standalone', null, null,
     'Recuperar medidas y notas de armados borrados, incluso los hechos sin trabajo.'),
    ('loyalty', 207, 52, 'standalone', null, null,
     'Saldo de puntos del cliente. Se borra con él y nadie más lo guarda.'),
    ('journal_lines', 1, 101, 'preserve', null, null,
     'Conservar el libro actual. No duplicar asientos.'),
    ('online_order_items', 4, 102, 'preserve', null, null,
     'La venta, compra o pago actual conserva sus efectos y saldo.'),
    ('employee_contracts', 5, 103, 'preserve', null, null,
     'El personal y la asistencia actuales prevalecen.'),
    ('attendance_records', 6, 104, 'preserve', null, null,
     'El personal y la asistencia actuales prevalecen.'),
    ('messages', 7, 105, 'preserve', null, null,
     'Mantener el chat y sus canales vivos sin reproducir envíos.'),
    ('conversation_contexts', 8, 106, 'preserve', null, null,
     'Mantener el chat y sus canales vivos sin reproducir envíos.'),
    ('conversation_participants', 9, 107, 'preserve', null, null,
     'Mantener el chat y sus canales vivos sin reproducir envíos.'),
    ('whatsapp_conversation_bindings', 10, 108, 'preserve', null, null,
     'Mantener el chat y sus canales vivos sin reproducir envíos.'),
    ('whatsapp_webhook_events', 11, 109, 'preserve', null, null,
     'Mantener el chat y sus canales vivos sin reproducir envíos.'),
    ('journal_entries', 12, 110, 'preserve', null, null,
     'Conservar el libro actual. No duplicar asientos.'),
    ('sales_payments', 13, 111, 'preserve', null, null,
     'La venta, compra o pago actual conserva sus efectos y saldo.'),
    ('purchase_payments', 14, 112, 'preserve', null, null,
     'La venta, compra o pago actual conserva sus efectos y saldo.'),
    ('online_orders', 17, 113, 'preserve', null, null,
     'La venta, compra o pago actual conserva sus efectos y saldo.'),
    ('stock_movements', 18, 114, 'preserve', null, null,
     'Mantener el catálogo y las existencias actuales.'),
    ('conversations', 19, 115, 'preserve', null, null,
     'Mantener el chat y sus canales vivos sin reproducir envíos.'),
    ('whatsapp_channels', 20, 116, 'preserve', null, null,
     'Mantener el chat y sus canales vivos sin reproducir envíos.'),
    ('sales_invoices', 21, 117, 'preserve', null, null,
     'La venta, compra o pago actual conserva sus efectos y saldo.'),
    ('purchase_invoices', 22, 118, 'preserve', null, null,
     'La venta, compra o pago actual conserva sus efectos y saldo.'),
    ('featured_products', 23, 119, 'preserve', null, null,
     'Conservar lo publicado y la configuración de la tienda.'),
    ('website_blocks', 24, 120, 'preserve', null, null,
     'Conservar lo publicado y la configuración de la tienda.'),
    ('website_content', 25, 121, 'preserve', null, null,
     'Conservar lo publicado y la configuración de la tienda.'),
    ('website_banners', 26, 122, 'preserve', null, null,
     'Conservar lo publicado y la configuración de la tienda.'),
    ('website_settings', 27, 123, 'preserve', null, null,
     'Conservar lo publicado y la configuración de la tienda.'),
    ('company_settings', 28, 124, 'preserve', null, null,
     'Mantener la configuración del taller vigente.'),
    ('payment_methods', 29, 125, 'preserve', null, null,
     'La venta, compra o pago actual conserva sus efectos y saldo.'),
    ('products', 30, 126, 'preserve', null, null,
     'Mantener el catálogo y las existencias actuales.'),
    ('employees', 31, 127, 'preserve', null, null,
     'El personal y la asistencia actuales prevalecen.'),
    ('accounts', 33, 128, 'preserve', null, null,
     'Conservar el libro actual. No duplicar asientos.'),
    ('product_categories', 34, 129, 'preserve', null, null,
     'Mantener el catálogo y las existencias actuales.'),
    ('product_brands', 35, 130, 'preserve', null, null,
     'Mantener el catálogo y las existencias actuales.'),
    ('suppliers', 38, 131, 'preserve', null, null,
     'Mantener el catálogo y las existencias actuales.'),
    ('smart_task_message_channels', 126, 132, 'preserve', null, null,
     'Mantener el chat y sus canales vivos sin reproducir envíos.')
  ), excluded(why, names) as (values
    ('Al borrar el trabajo la acción queda en el chat. Reponerla puede repetir una decisión.', array[
      'chat_review_actions']),
    ('La clave del portal caduca y su uso no se deshace.', array[
      'customer_portal_claim_codes']),
    ('La visita sobrevive y la agenda puede tener ya otra fecha.', array[
      'customer_visits']),
    ('Foto de la hoja para evaluar propuestas. El diagnóstico vigente viaja con el trabajo.', array[
      'job_diagnosis_snapshots']),
    ('Registro técnico de errores de captura, sin efecto en el presupuesto.', array[
      'job_quote_capture_failures']),
    ('Muestra del primer envío para comparar propuestas. Las versiones reales se recuperan.', array[
      'job_quote_first_sends']),
    ('Sugerencias de prueba, sin aceptación del cliente.', array[
      'job_quote_proposals']),
    ('La fecha y el permiso caducan. Una copia podría reactivar un aviso revocado o enviado.', array[
      'maintenance_reminders']),
    ('La espera sobrevive al trabajo. La situación de los repuestos puede haber cambiado.', array[
      'mechanic_job_parts_waits']),
    ('El envío de la solicitud de reseña sigue registrado. No repetirlo.', array[
      'whatsapp_review_requests']),
    ('El historial de avisos permanece. No reponer la cola ni enviar dos veces.', array[
      'workshop_customer_notices']),
    ('Evidencia histórica del ajuste financiero. No repetir el ajuste.', array[
      'workshop_financial_backfill_rows']),
    ('Auditoría de facturación independiente de la vida del trabajo.', array[
      'workshop_invoice_control_events']),
    ('Evidencia de corrección de identidades. No reconstruir enlaces históricos.', array[
      'workshop_line_identity_backfill_rows']),
    ('Acceso temporal a un documento. No resucitar un enlace usado o vencido.', array[
      'workshop_notice_document_tokens']),
    ('Auditoría de pertenencia al taller. Mantener la evidencia original.', array[
      'workshop_tenant_graph_backfill_audit']),
    ('La propiedad se comprueba de nuevo. No recuperar verificaciones ni intentos.', array[
      'customer_portal_claim_attempts', 'customer_portal_phone_verifications',
      'customer_portal_verified_phones']),
    ('Permiso de contacto vigente. Una baja posterior siempre prevalece.', array[
      'customer_workshop_notice_preferences']),
    ('Cada pedido web guarda la suya. La del cliente la vuelve a escribir él.', array[
      'customer_addresses']),
    ('Clave de acceso temporal. No recuperar credenciales.', array[
      'customer_quote_access_tokens', 'employee_portal_accounts', 'meta_channel_credentials',
      'meta_oauth_states', 'online_order_access_tokens', 'supplier_credentials',
      'supplier_order_document_tokens']),
    ('La cotización de venta sigue su propio pedido y negociación comercial.', array[
      'customer_quote_events', 'customer_quote_lines', 'customer_quote_messages',
      'customer_quote_offer_lines', 'customer_quote_offers', 'customer_quote_purchase_orders',
      'customer_quote_settings', 'customer_quote_sold_out_brands',
      'customer_quote_supplier_tasks', 'customer_quotes']),
    ('Revisión y evidencia del asistente ligadas al chat vivo.', array[
      'chat_after_hours_replies', 'chat_review_case_runs', 'chat_review_cases', 'chat_reviews']),
    ('La revisión se hace con la evidencia actual. No repetir cierres.', array[
      'agent_open_cases', 'agent_open_check_items', 'agent_open_checks', 'agent_open_verdicts']),
    ('La agenda diaria y sus marcas siguen los hechos vigentes.', array[
      'agent_today_items', 'agent_today_marks', 'day_closes', 'week_reviews']),
    ('El uso, los permisos y la ejecución del asistente siguen vigentes.', array[
      'ai_credit_settings', 'ai_usage_events', 'assistant_approvals',
      'assistant_message_images', 'assistant_messages', 'assistant_preferences',
      'assistant_provider_attempts', 'assistant_quota_buckets', 'assistant_run_leases',
      'assistant_runs', 'assistant_threads', 'assistant_tool_receipts']),
    ('Conciliación y extractos bancarios independientes del trabajo.', array[
      'bank_reconciliation_allocations', 'bank_reconciliation_operations',
      'bank_reconciliation_row_decisions', 'bank_reconciliation_rules',
      'bank_reconciliation_sessions', 'bank_statement_imports', 'bank_statement_rows',
      'company_bank_accounts']),
    ('Los respaldos y su programación no se incluyen a sí mismos.', array[
      'backup_schedules', 'database_backups', 'reset_configurations',
      'workshop_restore_invocations']),
    ('Estado de la aplicación o sesión en cada equipo.', array[
      'app_files', 'app_installations', 'app_versions_seen', 'home_preferences',
      'user_activity_log']),
    ('Acceso y pertenencia se administran fuera del respaldo del taller.', array[
      'user_invitations', 'user_profiles', 'users_profiles']),
    ('Historia laboral y turnos. No reescribir asistencia ni permisos.', array[
      'attendances', 'contracts', 'departments', 'employee_advance_allocations',
      'employee_advance_evidence', 'employee_advances', 'employee_default_shift_blocks',
      'employee_planning_roles', 'employment_contracts', 'job_roles', 'leave_requests',
      'medical_leaves', 'planned_shifts', 'planning_roles', 'shift_change_requests', 'shifts',
      'work_schedules']),
    ('Liquidación y pago de remuneraciones fuera de la recuperación operativa.', array[
      'payroll_beneficiary_aliases', 'payroll_entries', 'payroll_money_command_contexts',
      'payroll_money_operation_movements', 'payroll_money_operations',
      'payroll_payment_statement_allocations', 'payroll_payment_workspace_concept_dispositions',
      'payroll_payment_workspace_legs', 'payroll_payment_workspace_v2_operations',
      'payroll_payment_workspaces', 'payroll_records', 'payroll_runs',
      'payroll_statement_account_mappings', 'payroll_statement_allocations',
      'payroll_statement_command_contexts', 'payroll_statement_decisions',
      'payroll_statement_import_operations', 'payroll_statement_imports',
      'payroll_statement_rows', 'payroll_voucher_confirmation_batch_operations',
      'payroll_voucher_draft_operations', 'payroll_voucher_lines', 'payroll_vouchers']),
    ('El cierre, el impuesto y el asiento vigente mandan.', array[
      'accounting_source_identity_backfill_rows', 'accounting_source_identity_backfill_runs',
      'cash_counts', 'document_sequences', 'f29_declarations', 'journal_supersession_evidence',
      'month_closings', 'posted_document_purge_authorizations', 'received_tax_documents',
      'tenant_sii_boleta_emission_model_events']),
    ('Gasto, vencimiento y pago conservan su respaldo contable actual.', array[
      'bill_settlements', 'expense_aggregate_save_operations', 'expense_attachments',
      'expense_categories', 'expense_lines', 'expense_links', 'expense_payments',
      'expense_supplier_links', 'expense_templates', 'expenses', 'planned_bills']),
    ('Compras y recepciones ya tienen movimientos propios. No repetirlos.', array[
      'aliexpress_sku_reservation_receipts', 'purchase_credit_note_control_settings',
      'purchase_credit_note_lines', 'purchase_credit_notes', 'purchase_invoice_lines',
      'purchase_invoice_source_components', 'purchase_invoice_source_resolutions',
      'purchase_order_items', 'purchase_orders', 'purchase_payment_edit_events',
      'purchase_plan_events', 'purchase_plan_lines', 'purchase_plans',
      'purchase_priority_batch_receipts', 'purchase_receipt_compatibility_events',
      'purchase_receipt_control_settings', 'purchase_receipt_line_movements',
      'purchase_receipt_lines', 'purchase_receipt_resolution_allocations',
      'purchase_receipt_resolution_cases', 'purchase_receipts',
      'purchase_supplier_refund_control_settings', 'purchase_supplier_refunds',
      'purchase_supplier_return_line_movements', 'purchase_supplier_return_lines',
      'purchase_supplier_returns', 'smart_purchase_list']),
    ('Relación con el proveedor y pedidos comerciales vigentes.', array[
      'supplier_accounting_evidence', 'supplier_accounting_policies',
      'supplier_accounting_policy_versions', 'supplier_accounting_rules',
      'supplier_availability_checks', 'supplier_brands', 'supplier_capability_definitions',
      'supplier_catalog_feed_items', 'supplier_catalog_feed_runs',
      'supplier_catalog_feed_stock_events', 'supplier_catalog_feeds',
      'supplier_classification_candidates',
      'supplier_classification_definition_command_receipts',
      'supplier_contact_command_receipts', 'supplier_contacts',
      'supplier_credential_access_events', 'supplier_credential_command_receipts',
      'supplier_data_quality_candidates', 'supplier_engagement_versions',
      'supplier_engagements', 'supplier_need_portal_searches',
      'supplier_ocr_template_command_receipts', 'supplier_order_dispatches',
      'supplier_order_events', 'supplier_order_lines', 'supplier_order_reads',
      'supplier_orders', 'supplier_portal_probes', 'supplier_product_aliases',
      'supplier_profile_command_receipts', 'supplier_relationship_capabilities',
      'supplier_relationship_roles', 'supplier_relationship_tags', 'supplier_role_definitions',
      'supplier_sales_rep_command_receipts', 'supplier_store_read_requests',
      'supplier_store_readings', 'supplier_store_sources', 'supplier_tag_definitions',
      'supplier_variant_resolution_corrections', 'supplier_variant_resolution_edges',
      'supplier_variant_resolution_revisions']),
    ('El vínculo comercial de la necesidad sigue a la compra actual.', array[
      'supply_need_batch_receipts', 'supply_need_commercial_revisions', 'supply_need_events',
      'supply_need_interpretation_revisions', 'supply_need_links']),
    ('Pago y conciliación del terminal se resuelven en Caja.', array[
      'payment_integrity_backfill_audit', 'payment_terminal_profile_operations',
      'payment_terminal_profiles', 'payment_terminal_settlements', 'payment_terminal_terms',
      'payments']),
    ('Ventas, devoluciones y sus movimientos se mantienen en su libro.', array[
      'order_items', 'orders', 'sales_channel_payment_events',
      'sales_channel_payment_processing', 'sales_channel_payment_processing_attempts',
      'sales_credit_note_control_settings', 'sales_credit_note_lines', 'sales_credit_notes',
      'sales_customer_refund_control_settings', 'sales_customer_refunds', 'sales_order_items',
      'sales_orders', 'sales_payment_command_receipts', 'sales_payment_edit_events',
      'sales_return_control_settings', 'sales_return_line_movements', 'sales_return_lines',
      'sales_return_quarantine', 'sales_return_quarantine_resolution_movements',
      'sales_return_quarantine_resolutions', 'sales_returns',
      'workshop_invoice_control_settings']),
    ('Reserva, despacho y cobro del pedido web siguen su propio estado.', array[
      'online_order_correction_events', 'online_order_corrections', 'online_order_events',
      'online_order_inventory_reservation_events', 'online_order_inventory_reservations',
      'online_order_official_documents', 'online_order_payment_preferences',
      'online_order_payment_settlements', 'online_order_shipments',
      'online_order_storefront_snapshots', 'online_shipping_bike_categories',
      'online_shipping_rate_tiers', 'online_shipping_zones']),
    ('Conteos, reservas y compromisos actuales. Recuperar el trabajo no mueve stock.', array[
      'direct_product_stock_trace_pending', 'inventory_accounting_checkpoints',
      'inventory_accounting_operations', 'inventory_adjustments', 'inventory_cost_settlements',
      'stock_adjustments', 'stock_counts', 'stock_need_asks', 'stock_need_checks',
      'stock_need_choices', 'stock_need_products', 'stock_need_runs', 'stock_needs',
      'warehouses', 'workshop_inventory_commitment_events', 'workshop_inventory_commitments']),
    ('El catálogo y sus costos siguen al inventario vigente.', array[
      'catalog_issue_dismissals', 'categories', 'category_tech_mappings',
      'product_bulk_edit_history', 'product_catalog_sync_events', 'product_cost_ledger',
      'product_cost_ledger_failures', 'product_cost_openings', 'product_duplicate_groups',
      'product_gama_overrides', 'product_images', 'product_import_stock_commands',
      'product_merge_sweep_failures', 'product_merges', 'product_model_members',
      'product_models', 'product_on_order_terms', 'product_price_changes',
      'product_set_components', 'product_set_conversion_lines', 'product_set_conversions',
      'product_spec_member_profile_events', 'product_spec_member_profiles',
      'product_spec_research_applications', 'product_spec_research_readiness',
      'product_spec_research_receipts', 'product_spec_research_revocations',
      'product_spec_save_receipts', 'product_spec_values', 'product_tax_classification_batches',
      'product_tax_classification_events', 'product_unmerges', 'product_url_aliases',
      'wheel_hubs', 'wheel_rims', 'wheel_spokes']),
    ('Índice y señales de búsqueda derivados del catálogo actual.', array[
      'catalog_part_affinity', 'catalog_product_popularity', 'catalog_search_documents',
      'catalog_search_documents_pending', 'catalog_search_misses', 'catalog_search_terms',
      'catalog_search_words']),
    ('Las definiciones técnicas siguen el catálogo y su vocabulario actual.', array[
      'spec_definition_values', 'spec_definitions', 'spec_fact_expert_fills',
      'spec_fact_readings', 'spec_facts', 'spec_template_fields', 'spec_templates']),
    ('El tarifario y las plantillas de servicio evolucionan por separado.', array[
      'service_market_prices', 'service_price_proposals', 'service_product_profile_mappings',
      'service_profile_part_rules', 'service_profile_questions', 'service_profile_targets',
      'service_profile_task_templates', 'service_profiles']),
    ('Las cuentas, el buzón y sus enlaces siguen al correo actual.', array[
      'email_accounts', 'email_push_subscriptions', 'mail_mailboxes', 'mail_message_links',
      'mail_message_states', 'mail_message_states_pending', 'mail_messages',
      'mail_morning_push_log', 'mail_senders']),
    ('No repetir entregas de correo ni deshacer una baja.', array[
      'transactional_email_delivery_phase_events', 'transactional_email_outbox',
      'transactional_email_provider_events', 'transactional_email_settings',
      'transactional_email_suppressions', 'transactional_email_worker_runtime']),
    ('Canal y entregas actuales. No reponer mensajes pendientes ni sesiones.', array[
      'meta_channel_sweep_tickets', 'meta_channels', 'meta_conversation_bindings',
      'meta_instagram_media_checks', 'meta_outbound_send_attempts', 'meta_webhook_events',
      'whatsapp_outbox', 'whatsapp_template_reviews']),
    ('Referencias auxiliares del chat vivo. No reproducir envíos ni adjuntos.', array[
      'message_reactions', 'message_transcripts', 'messaging_attachments',
      'messaging_command_receipts', 'messaging_context_projection_reconciliation_audit',
      'messaging_counterparty_moves', 'messaging_participant_reconciliation_audit']),
    ('La notificación y su estado de lectura siguen vigentes.', array[
      'erp_notifications']),
    ('El sitio y su publicación tienen su propio ciclo de cambios.', array[
      'business_sites', 'content_items', 'content_media', 'public_image_thumbnails',
      'storefront_publication_attempts', 'storefront_publication_requests',
      'storefront_publication_targets', 'website_backups', 'website_navigation', 'website_pages']),
    ('Métricas y campañas independientes del trabajo.', array[
      'analytics_snapshots', 'campaign_metrics', 'campaigns',
      'web_presence_events_daily', 'web_presence_funnel', 'web_presence_index_daily',
      'web_presence_instagram_daily', 'web_presence_instagram_media',
      'web_presence_items_daily', 'web_presence_landing_daily', 'web_presence_notes',
      'web_presence_readings', 'web_presence_runs', 'web_presence_search_daily',
      'web_presence_search_terms', 'web_presence_settings', 'web_presence_traffic_daily',
      'web_presence_urls']),
    ('Reportes técnicos que no forman parte del trabajo.', array[
      'bug_reports', 'problem_reports']),
    ('El calendario y sus previsiones se consultan al día.', array[
      'weather_forecast_cache', 'weather_places', 'workshop_calendar_days']),
    ('Documentación y consultas internas independientes de la ficha.', array[
      'shop_manual_entries', 'shop_manual_questions', 'spreadsheets']),
    ('Identidades comerciales y fiscales vigentes.', array[
      'companies', 'external_parties', 'external_party_identifiers']),
    ('Módulo anterior, distinto de los trabajos de bicicleta.', array[
      'vehicles', 'work_order_items', 'work_orders']),
    ('La auditoría de cambios de estado o saneamientos no se reproduce.', array[
      'job_status_supply_capability_events', 'workshop_financial_backfill_runs',
      'workshop_line_identity_backfill_runs']),
    ('Clasificación contable vigente de las operaciones.', array[
      'operational_nature_definitions'])
  )
  select rel, case action when 'preserve' then 'preserve' when 'transient' then 'exclude'
                         else 'restore' end, why, capture_at, merge_at, action, parent, link
    from included
  union all
  select unnest(names), 'exclude', why, null, null, null, null, null from excluded
$policy$;

revoke all on function public.workshop_backup_policy_internal() from public, anon, authenticated, service_role;

-- Los siete filtros por padre deben seguir siendo idénticos a los del formato
-- anterior. Esa función sólo aporta el predicado, nunca decide qué entra.
create or replace function public.workshop_backup_scope_internal()
returns table (ord integer, table_name text, predicate text)
language sql immutable security definer
set search_path = pg_catalog, public, pg_temp
as $scope$
  select p.capture_ord, p.table_name, coalesce(legacy.predicate, 'tenant_id = p_tenant_id')
    from public.workshop_backup_policy_internal() p
    left join public.restore_backup_covered_scope() legacy using (table_name)
   where p.disposition in ('restore', 'preserve')
$scope$;

create or replace function public.workshop_restore_tables_internal()
returns table (ord integer, table_name text, policy text, root_table text, root_column text)
language sql immutable
set search_path = pg_catalog, public, pg_temp
as $merge$
  select p.merge_ord, p.table_name, p.policy, p.root_table, p.root_column
    from public.workshop_backup_policy_internal() p
   where p.policy is not null
$merge$;

-- Las dos listas anteriores ya no tienen consumidores.
drop function if exists public.workshop_backup_scope_without_private_copies_internal();
drop function if exists public.workshop_restore_tables_without_private_copies_internal();

CREATE OR REPLACE FUNCTION public.workshop_restore_table_label(p_table text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select case p_table
    when 'job_part_tells' then 'fechas de repuestos comunicadas por chat'
    when 'wheel_builds' then 'armados de ruedas'
    when 'workshop_legacy_asset_copies' then 'copias privadas de fotos del trabajo'
    when 'mechanic_job_approvals' then 'aprobaciones del cliente'
    when 'mechanic_job_declined_items' then 'líneas que el cliente no aceptó'
    when 'mechanic_job_delivery_documents' then 'comprobantes de entrega'
    else public.workshop_restore_table_label_without_private_copies_internal(p_table) end
$function$;

-- Lo usa la prueba fija de cada copia y la verificación de la migración.
-- Se comparan ambos sentidos, incluidos cambios de nombre y tablas particionadas.
create or replace function public.workshop_backup_policy_issues_internal()
returns table (table_name text, issue text)
language sql stable
set search_path = pg_catalog, public, pg_temp
as $issues$
  with actual as (
    select c.oid, c.relname::text as rel
    from pg_class c join pg_attribute a on a.attrelid = c.oid
    where c.relnamespace = 'public'::regnamespace and c.relkind in ('r','p')
      and a.attname = 'tenant_id' and a.attnum > 0 and not a.attisdropped
  ), policy as materialized (
    select p.*,
           count(*) over (partition by p.table_name) as entries,
           count(*) over (partition by p.capture_ord) as captures,
           count(*) over (partition by p.merge_ord) as merges
    from public.workshop_backup_policy_internal() p
  ), checked as (
    select coalesce(a.rel, p.table_name) as rel,
           case
             when a.oid is null then 'ya no existe con tenant_id'
             when p.table_name is null then 'sin clase'
             when p.entries <> 1 then 'más de una decisión'
             when nullif(btrim(p.reason), '') is null then 'sin motivo'
             when p.disposition is null or p.disposition not in ('restore','preserve','exclude') then 'sin clase válida'
             when p.disposition = 'exclude' and p.capture_ord is not null then 'exclusión con captura'
             when p.disposition <> 'exclude' and (p.capture_ord is null or p.captures <> 1) then 'orden de captura ausente o repetido'
             when p.policy is not null and (p.merge_ord is null or p.merges <> 1) then 'orden de mezcla ausente o repetido'
             when p.disposition = 'restore' and coalesce(p.policy,'') not in ('root','member','standalone') then 'política de mezcla inválida'
             when p.policy = 'member' and not exists (
               select from policy parent join pg_attribute link on link.attrelid = a.oid
                where parent.table_name = p.root_table and parent.policy = 'root'
                  and parent.merge_ord < p.merge_ord and link.attname = p.root_column
                  and link.atttypid = 'uuid'::regtype and not link.attisdropped
             ) then 'raíz o enlace de recuperación inválido'
           end as problem
      from actual a full join policy p on p.table_name = a.rel
  )
  select rel, problem from checked where problem is not null
  union all
  select child.table_name, 'debe ir después de ' || parent.table_name
    from pg_constraint fk
    join actual c on c.oid = fk.conrelid
    join actual r on r.oid = fk.confrelid
    join policy child on child.table_name = c.rel and child.disposition = 'restore'
    join policy parent on parent.table_name = r.rel and parent.disposition = 'restore'
   where fk.contype = 'f' and child.merge_ord < parent.merge_ord
$issues$;
revoke all on function public.workshop_backup_policy_issues_internal() from public, anon, authenticated, service_role;

do $verify$
declare
  v_issues text;
begin
  select string_agg(table_name || ' (' || issue || ')', ', ' order by table_name)
    into v_issues from public.workshop_backup_policy_issues_internal();
  if v_issues is not null then
    raise exception 'Revisar workshop_backup_policy_internal() y anotar la razón de cada tabla: %', v_issues;
  end if;
  if exists (table pg_temp.previous_capture except select * from public.workshop_backup_scope_internal())
     or exists (table pg_temp.previous_merge except select * from public.workshop_restore_tables_internal()) then
    raise exception 'Cambió una regla anterior de captura o recuperación';
  end if;
end;
$verify$;

commit;
