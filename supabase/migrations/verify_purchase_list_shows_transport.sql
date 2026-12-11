-- Read-back for 20261211203000_purchase_list_shows_transport.sql.

-- The list read model carries both columns, still as the caller (RLS).
select 1 / (case when
    (select count(*) from information_schema.columns
      where table_schema = 'public'
        and table_name = 'purchase_invoice_list_read_model_v2'
        and ((column_name = 'transport_carriers' and data_type = 'ARRAY')
          or (column_name = 'freight_in_invoice' and data_type = 'boolean'))) = 2
    and (select c.reloptions @> array['security_invoker=true']
           from pg_class c
          where c.oid = 'public.purchase_invoice_list_read_model_v2'::regclass)
  then 1 else 0 end) as list_reads_transport_as_the_caller;

-- Only signed-in staff and the service read it, as before.
select 1 / (case when
    has_table_privilege('authenticated', 'public.purchase_invoice_list_read_model_v2', 'SELECT')
    and not has_table_privilege('anon', 'public.purchase_invoice_list_read_model_v2', 'SELECT')
    and not has_table_privilege('authenticated', 'public.purchase_invoice_list_read_model_v2', 'INSERT')
  then 1 else 0 end) as list_grants_unchanged;

-- Every invoice with a live transport expense linked says so, and no other.
select 1 / (case when
    (select count(*) from public.purchase_invoice_list_read_model_v2
      where cardinality(transport_carriers) > 0)
    = (select count(distinct (link.tenant_id, link.purchase_invoice_id))
         from public.expense_links link
         join public.expenses expense
           on expense.tenant_id = link.tenant_id and expense.id = link.expense_id
         join public.purchase_invoice_list_read_model_v2 listed
           on listed.tenant_id = link.tenant_id and listed.id = link.purchase_invoice_id
        where lower(btrim(link.link_kind)) in ('delivery', 'freight')
          and coalesce(expense.posting_status, 'draft') <> 'void'
          and coalesce(expense.approval_status, 'pending') <> 'rejected')
  then 1 else 0 end) as transport_matches_linked_expenses;

-- Linking or unlinking a transport expense tells the store's topic.
select 1 / (case when (
    select count(*) from pg_trigger t
     where t.tgrelid = 'public.expense_links'::regclass
       and not t.tgisinternal
       and t.tgname in ('table_changes_broadcast_insert',
                        'table_changes_broadcast_update',
                        'table_changes_broadcast_delete')
  ) = 3 then 1 else 0 end) as expense_links_broadcast;
