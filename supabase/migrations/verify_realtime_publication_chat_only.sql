-- Read-back for 20261206081000_realtime_publication_chat_only.sql.
-- Each denominator is catalog-derived: an absent change fails SQL.

-- The publication holds the four chat tables and nothing else.
select 1 / count(*)::integer as realtime_publishes_only_the_chat
from (
  select array_agg(schemaname || '.' || tablename order by schemaname, tablename) as published
  from pg_publication_tables
  where pubname = 'supabase_realtime'
) p
where p.published = array[
  'public.conversation_participants',
  'public.conversations',
  'public.message_reactions',
  'public.messages'
];

-- Every table the app still shows live keeps its Broadcast trigger: leaving
-- the publication must not leave a table without a live path.
select 1 / (count(*) = 15)::integer as every_live_table_still_broadcasts
from (
  select c.relname
  from pg_trigger t
  join pg_class c on c.oid = t.tgrelid
  join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public'
  join pg_proc f on f.oid = t.tgfoid
  where not t.tgisinternal
    and f.proname in ('broadcast_table_changes', 'broadcast_erp_notification_change')
    and c.relname in (
      'customers', 'email_push_subscriptions', 'erp_notifications',
      'mechanic_job_tasks', 'mechanic_jobs', 'online_orders', 'products',
      'purchase_invoices', 'purchase_payments', 'sales_invoices',
      'sales_payments', 'smart_purchase_list', 'smart_tasks',
      'stock_adjustments', 'stock_movements'
    )
  group by c.relname
) live;
