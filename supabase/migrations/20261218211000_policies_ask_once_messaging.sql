-- Las políticas preguntan una vez por consulta: mensajería y caja (R-121, 2026-12-18).
--
-- Estas políticas llamaban una ayudante con el `tenant_id` de la fila
-- (`is_active_tenant_member(tenant_id)` y sus hermanas), y Postgres la evaluaba en cada
-- fila. La lista de clientes como la pide la app (1.843 filas) tardaba 43 ms en la base,
-- con 3.808 lecturas de bloques; con la lista de talleres calculada una vez, 3 ms y 50.
-- Supabase recomienda lo mismo: comparar la columna contra datos fijos calculados una vez
-- (https://supabase.com/docs/guides/troubleshooting/rls-performance-and-best-practices-Z5Jjwv).
--
-- Cada llamada `ayudante(x)` se reemplaza por `COALESCE((x = ANY ((SELECT public.rls_lista())::uuid[])), false)`
-- (o `= (SELECT public.rls_uno())` donde la ayudante sólo podía responder un taller). Nada más de
-- la política cambia: ni los OR, ni el `with check`, ni las restrictivas. Las ayudantes
-- viejas quedan, porque las llaman funciones.
--   - Generado desde `pg_policies` de producción; antes de cambiar nada se comprueba la
--     huella de cada definición y, si una cambió, no se aplica ninguna.
--   - La equivalencia está probada ayudante por ayudante para cada tipo de usuario
--     (supabase/tests/policies_ask_once.sql) y el texto, carácter por carácter, al generarlo.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261218211000_policies_ask_once_messaging.sql

begin;

set local lock_timeout = '3s';

-- Las definiciones siguen siendo las que se leyeron al generar esto.
do $guard$
declare
  v record;
begin
  for v in select * from (values
      ('cash_counts', 'cash_counts_read', '7bf735e0b9af7a943b7505bd4937a77d', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('conversations', 'conversations_insert_scoped', 'd41d8cd98f00b204e9800998ecf8427e', '1502c80db02fcfe3bce7db3bcecf67af'),
      ('conversations', 'conversations_update_scoped', '252a96137f817581acad0e11437c240a', '85bf2100fb1e1919b4ab5e95a6a02f68'),
      ('customer_workshop_notice_preferences', 'customer_workshop_notice_preferences_staff_read', '0e048850b94579844cd246088865be5b', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('mail_mailboxes', 'mail_mailboxes_staff_read', '0e048850b94579844cd246088865be5b', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('mail_message_links', 'mail_message_links_staff_read', 'ad3ff4ec739670da4c58ce6b79d7ac42', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('mail_messages', 'mail_messages_staff_read', '9f6eb8a65f211313acfaea439414874b', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('mail_senders', 'mail_senders_staff_read', '0e048850b94579844cd246088865be5b', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('maintenance_reminders', 'maintenance_reminders_read', 'e81836f7e44f3bfc5692b284e1646eaa', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('messages', 'messages_insert_scoped', 'd41d8cd98f00b204e9800998ecf8427e', '6fb9cf57405fdeb999bc7d3c5bbe1011'),
      ('meta_channels', 'meta_channels_staff_select', '0e048850b94579844cd246088865be5b', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('stock_counts', 'stock_counts_read', 'ab88dee17e64a6606b0d7007d023b4b1', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('whatsapp_review_requests', 'whatsapp_review_requests_staff_read', '0e048850b94579844cd246088865be5b', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('whatsapp_template_reviews', 'whatsapp_template_reviews_staff_read', '0e048850b94579844cd246088865be5b', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('whatsapp_webhook_events', 'whatsapp_webhook_events_staff_select', '0e048850b94579844cd246088865be5b', 'd41d8cd98f00b204e9800998ecf8427e'),
      ('workshop_customer_notices', 'workshop_customer_notices_staff_read', '0e048850b94579844cd246088865be5b', 'd41d8cd98f00b204e9800998ecf8427e')
    ) expected(tbl, pol, q_md5, w_md5)
  loop
    if not exists (
      select 1 from pg_policies p
       where p.schemaname = 'public' and p.tablename = v.tbl and p.policyname = v.pol
         and md5(coalesce(p.qual, '')) = v.q_md5 and md5(coalesce(p.with_check, '')) = v.w_md5) then
      raise exception '20261218211000_policies_ask_once_messaging: la política % de % cambió desde que se generó', v.pol, v.tbl;
    end if;
  end loop;
end
$guard$;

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
  using (((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND ( SELECT COALESCE((cash_counts.tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false) AS messaging_is_staff_in_tenant)));
alter policy "conversations_insert_scoped" on public."conversations"
  with check (((( SELECT auth.uid() AS uid) IS NOT NULL) AND (created_by = ( SELECT auth.uid() AS uid)) AND ((COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false) AND (((type = 'internal'::text) AND (channel = 'internal'::text)) OR ((type = 'support'::text) AND (channel = 'website_portal'::text)))) OR ((type = 'support'::text) AND (channel = 'website_portal'::text) AND (status = 'pending'::text) AND (accepted_by IS NULL) AND (accepted_at IS NULL) AND messaging_is_customer_in_tenant(tenant_id) AND ((context_type IS NULL) OR ((context_id IS NOT NULL) AND messaging_customer_can_reference_context(context_type, context_id, tenant_id)))))));
alter policy "conversations_update_scoped" on public."conversations"
  using (messaging_can_manage_conversation(id))
  with check ((messaging_can_manage_conversation(id) AND (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false) OR messaging_is_conversation_participant(id))));
alter policy "customer_workshop_notice_preferences_staff_read" on public."customer_workshop_notice_preferences"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "mail_mailboxes_staff_read" on public."mail_mailboxes"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "mail_message_links_staff_read" on public."mail_message_links"
  using ((COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false) AND (EXISTS ( SELECT 1
   FROM (mail_messages m
     JOIN mail_mailboxes mb ON (((mb.id = m.mailbox_id) AND mb.is_active)))
  WHERE (m.id = mail_message_links.message_id)))));
alter policy "mail_messages_staff_read" on public."mail_messages"
  using ((COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false) AND (EXISTS ( SELECT 1
   FROM mail_mailboxes mb
  WHERE ((mb.id = mail_messages.mailbox_id) AND mb.is_active)))));
alter policy "mail_senders_staff_read" on public."mail_senders"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "maintenance_reminders_read" on public."maintenance_reminders"
  using (((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND ( SELECT COALESCE((maintenance_reminders.tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false) AS messaging_is_staff_in_tenant)));
alter policy "messages_insert_scoped" on public."messages"
  with check (((sender_id = ( SELECT auth.uid() AS uid)) AND (external_provider IS NULL) AND (external_message_id IS NULL) AND (external_status IS NULL) AND (message_direction IS NULL) AND (((type = 'text'::text) AND (NOT (COALESCE(metadata, '{}'::jsonb) ?| ARRAY['url'::text, 'media_url'::text, 'image_url'::text, 'file_url'::text, 'documentUrl'::text, 'document_url'::text, 'storage_url'::text, 'public_url'::text, 'whatsapp_media_url'::text, 'download_url'::text, 'storageBucket'::text, 'storage_bucket'::text, 'storagePath'::text, 'storage_path'::text, 'type'::text, 'action_type'::text, 'target_id'::text, 'status'::text, 'response_note'::text, 'quote_id'::text, 'quoteId'::text, 'invoice_id'::text, 'invoiceId'::text, 'job_id'::text, 'jobId'::text, 'quotation_operation_key'::text, 'quotationOperationKey'::text])) AND (jsonb_typeof(COALESCE(metadata, '{}'::jsonb)) = 'object'::text)) OR ((type = 'action_request'::text) AND COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false))) AND messaging_can_write_conversation(conversation_id) AND (EXISTS ( SELECT 1
   FROM conversations c
  WHERE ((c.id = messages.conversation_id) AND (c.tenant_id = messages.tenant_id))))));
alter policy "meta_channels_staff_select" on public."meta_channels"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "stock_counts_read" on public."stock_counts"
  using (((tenant_id = ( SELECT user_tenant_id() AS user_tenant_id)) AND ( SELECT COALESCE((stock_counts.tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false) AS messaging_is_staff_in_tenant)));
alter policy "whatsapp_review_requests_staff_read" on public."whatsapp_review_requests"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "whatsapp_template_reviews_staff_read" on public."whatsapp_template_reviews"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "whatsapp_webhook_events_staff_select" on public."whatsapp_webhook_events"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));
alter policy "workshop_customer_notices_staff_read" on public."workshop_customer_notices"
  using (COALESCE((tenant_id = ANY ((SELECT public.rls_member_tenant_ids())::uuid[])), false));

commit;
