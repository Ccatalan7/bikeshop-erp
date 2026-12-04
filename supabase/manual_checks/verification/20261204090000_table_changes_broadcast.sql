-- Read-back of 20261204090000. The first two fail before the migration and
-- pass after; the third holds before and after, and is what says no released
-- app version lost its live updates:
-- * the 20 tables the app listens to say their changes on insert, update and
--   delete, by statement, through the one function, with their routing
--   columns; the function is nobody's to call;
-- * a tenant member can join only the topic of their tenant and anyone only
--   their own user topic;
-- * every table that was published for postgres_changes still is.

with expected(table_name, routing) as (
  values
    ('mechanic_jobs', array[]::text[]),
    ('mechanic_job_bikes', array['job_id']),
    ('mechanic_job_tasks', array['job_id']),
    ('job_statuses', array[]::text[]),
    ('sales_invoices', array[]::text[]),
    ('sales_payments', array['invoice_id']),
    ('customers', array[]::text[]),
    ('stock_movements', array['product_id']),
    ('stock_adjustments', array['product_id']),
    ('email_push_subscriptions', array['user:user_id']),
    ('purchase_invoices', array[]::text[]),
    ('purchase_payments', array['invoice_id']),
    ('purchase_receipts', array[]::text[]),
    ('purchase_receipt_resolution_allocations', array[]::text[]),
    ('purchase_credit_notes', array[]::text[]),
    ('products', array['parent_set_id']),
    ('smart_purchase_list', array['product_id']),
    ('smart_tasks', array['user:assigned_to']),
    ('online_orders', array[]::text[]),
    ('message_reactions', array['conversation_id', 'message_id'])
), installed as (
  select count(*) as n
    from expected e
   cross join (values ('insert', 4), ('update', 16), ('delete', 8)) ev(name, bit)
    join pg_trigger t
      on t.tgrelid = to_regclass('public.' || quote_ident(e.table_name))
     and t.tgname = 'table_changes_broadcast_' || ev.name
   where not t.tgisinternal
     and t.tgenabled = 'O'
     and t.tgfoid = to_regprocedure('public.broadcast_table_changes()')
     and t.tgtype & 1 = 0
     and t.tgtype & 2 = 0
     and t.tgtype & (4 + 8 + 16) = ev.bit
     and coalesce(t.tgnewtable, t.tgoldtable) = 'changed_rows'
     and array(select part
                 from unnest(string_to_array(encode(t.tgargs, 'escape'), '\000')) part
                where part <> '') = e.routing
)
select 1 / (case when
  (select n from installed) = 60
  and (select bool_and(not has_function_privilege(r.role, 'public.broadcast_table_changes()', 'EXECUTE'))
         from (values ('anon'), ('authenticated'), ('service_role')) r(role))
  and (select p.prosecdef
          and position('to_jsonb(changed) -> routing.name' in p.prosrc) > 0
          and position('''table-changes:'' || v_group.tenant_id::text' in p.prosrc) > 0
          and position('''my-table-changes:'' || v_group.user_id' in p.prosrc) > 0
         from pg_proc p
        where p.oid = to_regprocedure('public.broadcast_table_changes()'))
then 1 else 0 end) as las_veinte_tablas_avisan_sus_cambios;

select 1 / (case when
  (select count(*) = 1
          and bool_and(pol.polcmd = 'r')
          and bool_and(pol.polroles::regrole[]::text[] = array['authenticated'])
          and bool_and(pg_get_expr(pol.polqual, pol.polrelid) like '%extension = ''broadcast''%')
          and bool_and(pg_get_expr(pol.polqual, pol.polrelid) like '%''table-changes:''%user_tenant_id()%')
          and bool_and(pg_get_expr(pol.polqual, pol.polrelid) not like '%private%')
     from pg_policy pol
    where pol.polrelid = 'realtime.messages'::regclass
      and pol.polname = 'Tenant members receive table change broadcasts')
  and (select count(*) = 1
          and bool_and(pol.polcmd = 'r')
          and bool_and(pol.polroles::regrole[]::text[] = array['authenticated'])
          and bool_and(pg_get_expr(pol.polqual, pol.polrelid) like '%extension = ''broadcast''%')
          and bool_and(pg_get_expr(pol.polqual, pol.polrelid) like '%''my-table-changes:''%auth.uid()%')
          and bool_and(pg_get_expr(pol.polqual, pol.polrelid) not like '%private%')
     from pg_policy pol
    where pol.polrelid = 'realtime.messages'::regclass
      and pol.polname = 'Users receive their own table change broadcasts')
then 1 else 0 end) as cada_quien_entra_solo_a_su_tema;

-- The publication is untouched: app versions that still subscribe to
-- postgres_changes keep receiving. Emptying it is a later, separate step.
select 1 / (case when
  (select count(*) = 21
     from pg_publication_rel pr
     join pg_publication p on p.oid = pr.prpubid
    where p.pubname = 'supabase_realtime')
  and (select count(*) = 16
     from pg_publication_rel pr
     join pg_publication p on p.oid = pr.prpubid
    where p.pubname = 'supabase_realtime'
      and pr.prrelid in (
        'public.mechanic_jobs'::regclass, 'public.mechanic_job_tasks'::regclass,
        'public.sales_invoices'::regclass, 'public.sales_payments'::regclass,
        'public.customers'::regclass, 'public.stock_movements'::regclass,
        'public.stock_adjustments'::regclass, 'public.email_push_subscriptions'::regclass,
        'public.purchase_invoices'::regclass, 'public.purchase_payments'::regclass,
        'public.products'::regclass, 'public.smart_purchase_list'::regclass,
        'public.smart_tasks'::regclass, 'public.online_orders'::regclass,
        'public.message_reactions'::regclass, 'public.messages'::regclass))
then 1 else 0 end) as lo_publicado_para_las_versiones_anteriores_sigue_publicado;
