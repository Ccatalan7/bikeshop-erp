-- Verifica 20261218211000_policies_ask_once_messaging.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Ninguna política del lote llama ya una ayudante con una columna de la fila.
select 1 / (not exists (
  select 1 from pg_policies p
   where p.schemaname = 'public'
     and (p.tablename, p.policyname) in (values
       ('cash_counts', 'cash_counts_read'),
       ('conversations', 'conversations_insert_scoped'),
       ('conversations', 'conversations_update_scoped'),
       ('customer_workshop_notice_preferences', 'customer_workshop_notice_preferences_staff_read'),
       ('mail_mailboxes', 'mail_mailboxes_staff_read'),
       ('mail_message_links', 'mail_message_links_staff_read'),
       ('mail_messages', 'mail_messages_staff_read'),
       ('mail_senders', 'mail_senders_staff_read'),
       ('maintenance_reminders', 'maintenance_reminders_read'),
       ('messages', 'messages_insert_scoped'),
       ('meta_channels', 'meta_channels_staff_select'),
       ('stock_counts', 'stock_counts_read'),
       ('whatsapp_review_requests', 'whatsapp_review_requests_staff_read'),
       ('whatsapp_template_reviews', 'whatsapp_template_reviews_staff_read'),
       ('whatsapp_webhook_events', 'whatsapp_webhook_events_staff_select'),
       ('workshop_customer_notices', 'workshop_customer_notices_staff_read'))
     and coalesce(p.qual, '') || ' ' || coalesce(p.with_check, '') ~
         '(is_active_tenant_member|messaging_is_staff_in_tenant|can_manage_tenant_accounting|can_edit_tenant_settings|can_manage_tenant_hr|can_manage_tenant_payroll)\([a-z_.]*tenant_id\)'))::integer
       as sin_llamadas_por_fila;

-- Las 16 siguen ahí, con las listas.
select 1 / (count(*) = 16)::integer as todas_con_lista
  from pg_policies p
 where p.schemaname = 'public'
   and (p.tablename, p.policyname) in (values
     ('cash_counts', 'cash_counts_read'),
     ('conversations', 'conversations_insert_scoped'),
     ('conversations', 'conversations_update_scoped'),
     ('customer_workshop_notice_preferences', 'customer_workshop_notice_preferences_staff_read'),
     ('mail_mailboxes', 'mail_mailboxes_staff_read'),
     ('mail_message_links', 'mail_message_links_staff_read'),
     ('mail_messages', 'mail_messages_staff_read'),
     ('mail_senders', 'mail_senders_staff_read'),
     ('maintenance_reminders', 'maintenance_reminders_read'),
     ('messages', 'messages_insert_scoped'),
     ('meta_channels', 'meta_channels_staff_select'),
     ('stock_counts', 'stock_counts_read'),
     ('whatsapp_review_requests', 'whatsapp_review_requests_staff_read'),
     ('whatsapp_template_reviews', 'whatsapp_template_reviews_staff_read'),
     ('whatsapp_webhook_events', 'whatsapp_webhook_events_staff_select'),
     ('workshop_customer_notices', 'workshop_customer_notices_staff_read'))
   and coalesce(p.qual, '') || ' ' || coalesce(p.with_check, '') ~ '\mrls_(member|accounting|settings|hr|payroll)_';

-- Las listas existen y sólo las ejecuta authenticated.
select 1 / (count(*) = 5 and bool_and(has_function_privilege('authenticated', p.oid, 'execute'))
            and not bool_or(has_function_privilege('anon', p.oid, 'execute')))::integer as listas
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname in ('rls_member_tenant_ids', 'rls_accounting_tenant_ids',
                                              'rls_settings_tenant_ids', 'rls_hr_tenant_id', 'rls_payroll_tenant_id');
