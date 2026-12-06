-- 20261206081000: Realtime reads the write-ahead log only for the chat (R-07
-- in docs/development/AGENT_ROOT_FIX_PLAN.md).
--
-- While one postgres_changes subscription is open, Realtime polls the
-- replication slot and reads the whole supabase_realtime publication on every
-- poll (20261204090000 measured it). Since that migration every other table
-- the ERP shows live says «this row changed» on a tenant-private Broadcast
-- topic, and the app listens there from 1.0.72 on. Only the chat still
-- listens through postgres_changes: messages, message_reactions,
-- conversations and conversation_participants, in the ERP
-- (messaging_service.dart) and in the store's customer portal
-- (portal_chat_script.dart). Yet the publication kept 21 tables, so each chat
-- subscription made the database decode the writes of 17 tables nobody hears
-- that way. Measured 2026-12-06 over the statistics since 2026-12-03 21:22
-- (Chile): the poll was still the largest single cost of the database, 24.4 %
-- of execution time (140,233 polls). With no subscription open the poll does
-- not run at all (its call count did not move for minutes that Sunday
-- morning): the cost is paid in shop hours, when the chat is open.
--
-- What stops hearing these tables through the log:
--   * every table below except smart_task_events and smart_task_user_state
--     has its Broadcast trigger (broadcast_table_changes, or
--     broadcast_erp_notification_change for erp_notifications); no app code
--     listens to those two;
--   * the app's postgres_changes fallback (tenant_table_changes.dart), used
--     only when the server refuses the first join of a table's topic. Every
--     topic exists since 20261204090000, so it has no reason to start, and
--     the app drops it in its next version. A refused join keeps retrying,
--     and table_changes_since_v1 tells what was missed once it joins;
--   * a device still on a version older than 1.0.72: it keeps its periodic
--     reloads. The shop's Mac saved from 1.0.76 on 2026-12-05.
--
-- Recovery:
--   alter publication supabase_realtime add table public.customers,
--     public.email_push_subscriptions, public.erp_notifications,
--     public.mechanic_job_tasks, public.mechanic_jobs, public.online_orders,
--     public.products, public.purchase_invoices, public.purchase_payments,
--     public.sales_invoices, public.sales_payments, public.smart_purchase_list,
--     public.smart_task_events, public.smart_task_user_state,
--     public.smart_tasks, public.stock_adjustments, public.stock_movements;
-- Locks: ALTER PUBLICATION ... DROP TABLE takes SHARE UPDATE EXCLUSIVE on each
-- table for an instant; reads and writes go on.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

do $realtime_chat_only$
declare
  v_table text;
begin
  foreach v_table in array array[
    'customers', 'email_push_subscriptions', 'erp_notifications',
    'mechanic_job_tasks', 'mechanic_jobs', 'online_orders', 'products',
    'purchase_invoices', 'purchase_payments', 'sales_invoices',
    'sales_payments', 'smart_purchase_list', 'smart_task_events',
    'smart_task_user_state', 'smart_tasks', 'stock_adjustments',
    'stock_movements'
  ] loop
    -- A database without the table in the publication (a fresh local one)
    -- has nothing to drop.
    if exists (
      select 1
      from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = v_table
    ) then
      execute format(
        'alter publication supabase_realtime drop table public.%I', v_table
      );
    end if;
  end loop;
end
$realtime_chat_only$;

commit;
