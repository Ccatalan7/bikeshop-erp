-- Verifica 20261231520000_a_business_row_says_its_shop.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Las 36 exigen su taller.
select 1 / (case when count(*) = 36 then 1 else 0 end) as las_36_exigen_su_taller
  from pg_attribute a
  join pg_class c on c.oid = a.attrelid
 where c.relnamespace = 'public'::regnamespace and a.attname = 'tenant_id' and a.attnotnull
   and c.relname in (
    'accounts', 'attendances', 'bikes', 'customer_addresses', 'customers',
    'expense_attachments', 'expense_lines', 'expense_payments', 'expenses',
    'journal_entries', 'journal_lines', 'mechanic_job_items', 'mechanic_job_timeline',
    'mechanic_jobs', 'online_orders', 'payment_integrity_backfill_audit', 'payment_methods',
    'product_catalog_sync_events', 'product_categories', 'products', 'purchase_invoices',
    'purchase_payments', 'sales_payments', 'suppliers', 'web_presence_runs', 'website_blocks',
    'website_settings',
    'categories', 'contracts', 'departments', 'order_items', 'orders', 'payments',
    'product_images', 'warehouses', 'work_orders');

-- De la sombra no queda nada.
select 1 / (case when not exists (select from pg_trigger where tgname = 'zz_row_without_tenant_shadow')
                  and to_regclass('private.rows_without_tenant') is null
                  and to_regclass('private.rows_without_tenant_switch') is null
                  and to_regprocedure('private.note_row_without_tenant()') is null
             then 1 else 0 end) as la_sombra_se_fue;

-- Sólo 16 siguen aceptando una fila sin taller, y son las compartidas y las de máquina.
select 1 / (case when count(*) = 16 then 1 else 0 end) as quedan_16_a_proposito
  from pg_attribute a
  join pg_class c on c.oid = a.attrelid
 where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p')
   and a.attname = 'tenant_id' and not a.attisdropped and not a.attnotnull;

-- Las dos funciones sin uso se fueron, y la que anota una venta sigue.
select 1 / (case when to_regprocedure('public.create_mechanic_job_journal_entry(uuid)') is null
                  and to_regprocedure('public.create_sales_invoice_journal_entry(jsonb)') is null
                  and to_regprocedure('public.create_sales_invoice_journal_entry(public.sales_invoices)') is not null
             then 1 else 0 end) as las_dos_funciones_se_fueron;
