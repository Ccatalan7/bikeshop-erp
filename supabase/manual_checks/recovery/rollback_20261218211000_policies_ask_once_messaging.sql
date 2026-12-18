-- Vuelta atrás de 20261218211000_policies_ask_once_messaging.sql: cada política vuelve a su definición de antes.
-- Si esta migración no fue la última aplicada de su serie, se deshacen primero las siguientes.
begin;

set local lock_timeout = '3s';

-- Los candados de todas las tablas del lote, de una vez y sin esperar. Con tráfico,
-- tomarlos uno a uno en cada ALTER POLICY chocó con una consulta de la app que leía dos
-- de estas tablas (deadlock en el ensayo del 2026-12-18). Si alguna está ocupada, esto
-- falla al tiro sin cambiar nada y se reintenta: nunca se espera con otra tabla tomada.
lock table public."cash_counts",
  public."conversations",
  public."customer_workshop_notice_preferences",
  public."mail_mailboxes",
  public."mail_message_links",
  public."mail_messages",
  public."mail_senders",
  public."maintenance_reminders",
  public."messages",
  public."meta_channels",
  public."stock_counts",
  public."whatsapp_review_requests",
  public."whatsapp_template_reviews",
  public."whatsapp_webhook_events",
  public."workshop_customer_notices" in access exclusive mode nowait;

alter policy "cash_counts_read" on public."cash_counts"
  using (((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND ( SELECT messaging_is_staff_in_tenant(cash_counts.tenant_id) AS messaging_is_staff_in_tenant)));
alter policy "conversations_insert_scoped" on public."conversations"
  with check (((( SELECT auth.uid() AS uid) IS NOT NULL) AND (created_by = ( SELECT auth.uid() AS uid)) AND ((messaging_is_staff_in_tenant(tenant_id) AND (((type = 'internal'::text) AND (channel = 'internal'::text)) OR ((type = 'support'::text) AND (channel = 'website_portal'::text)))) OR ((type = 'support'::text) AND (channel = 'website_portal'::text) AND (status = 'pending'::text) AND (accepted_by IS NULL) AND (accepted_at IS NULL) AND messaging_is_customer_in_tenant(tenant_id) AND ((context_type IS NULL) OR ((context_id IS NOT NULL) AND messaging_customer_can_reference_context(context_type, context_id, tenant_id)))))));
alter policy "conversations_update_scoped" on public."conversations"
  using (messaging_can_manage_conversation(id))
  with check ((messaging_can_manage_conversation(id) AND (messaging_is_staff_in_tenant(tenant_id) OR messaging_is_conversation_participant(id))));
alter policy "customer_workshop_notice_preferences_staff_read" on public."customer_workshop_notice_preferences"
  using (messaging_is_staff_in_tenant(tenant_id));
alter policy "mail_mailboxes_staff_read" on public."mail_mailboxes"
  using (messaging_is_staff_in_tenant(tenant_id));
alter policy "mail_message_links_staff_read" on public."mail_message_links"
  using ((messaging_is_staff_in_tenant(tenant_id) AND (EXISTS ( SELECT 1
   FROM (mail_messages m
     JOIN mail_mailboxes mb ON (((mb.id = m.mailbox_id) AND mb.is_active)))
  WHERE (m.id = mail_message_links.message_id)))));
alter policy "mail_messages_staff_read" on public."mail_messages"
  using ((messaging_is_staff_in_tenant(tenant_id) AND (EXISTS ( SELECT 1
   FROM mail_mailboxes mb
  WHERE ((mb.id = mail_messages.mailbox_id) AND mb.is_active)))));
alter policy "mail_senders_staff_read" on public."mail_senders"
  using (messaging_is_staff_in_tenant(tenant_id));
alter policy "maintenance_reminders_read" on public."maintenance_reminders"
  using (((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND ( SELECT messaging_is_staff_in_tenant(maintenance_reminders.tenant_id) AS messaging_is_staff_in_tenant)));
alter policy "messages_insert_scoped" on public."messages"
  with check (((sender_id = ( SELECT auth.uid() AS uid)) AND (external_provider IS NULL) AND (external_message_id IS NULL) AND (external_status IS NULL) AND (message_direction IS NULL) AND (((type = 'text'::text) AND (NOT (COALESCE(metadata, '{}'::jsonb) ?| ARRAY['url'::text, 'media_url'::text, 'image_url'::text, 'file_url'::text, 'documentUrl'::text, 'document_url'::text, 'storage_url'::text, 'public_url'::text, 'whatsapp_media_url'::text, 'download_url'::text, 'storageBucket'::text, 'storage_bucket'::text, 'storagePath'::text, 'storage_path'::text, 'type'::text, 'action_type'::text, 'target_id'::text, 'status'::text, 'response_note'::text, 'quote_id'::text, 'quoteId'::text, 'invoice_id'::text, 'invoiceId'::text, 'job_id'::text, 'jobId'::text, 'quotation_operation_key'::text, 'quotationOperationKey'::text])) AND (jsonb_typeof(COALESCE(metadata, '{}'::jsonb)) = 'object'::text)) OR ((type = 'action_request'::text) AND messaging_is_staff_in_tenant(tenant_id))) AND messaging_can_write_conversation(conversation_id) AND (EXISTS ( SELECT 1
   FROM conversations c
  WHERE ((c.id = messages.conversation_id) AND (c.tenant_id = messages.tenant_id))))));
alter policy "meta_channels_staff_select" on public."meta_channels"
  using (messaging_is_staff_in_tenant(tenant_id));
alter policy "stock_counts_read" on public."stock_counts"
  using (((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND ( SELECT messaging_is_staff_in_tenant(stock_counts.tenant_id) AS messaging_is_staff_in_tenant)));
alter policy "whatsapp_review_requests_staff_read" on public."whatsapp_review_requests"
  using (messaging_is_staff_in_tenant(tenant_id));
alter policy "whatsapp_template_reviews_staff_read" on public."whatsapp_template_reviews"
  using (messaging_is_staff_in_tenant(tenant_id));
alter policy "whatsapp_webhook_events_staff_select" on public."whatsapp_webhook_events"
  using (messaging_is_staff_in_tenant(tenant_id));
alter policy "workshop_customer_notices_staff_read" on public."workshop_customer_notices"
  using (messaging_is_staff_in_tenant(tenant_id));

commit;
