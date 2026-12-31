-- R-130 · Toda fila del negocio dice de qué taller es (2026-12-30).
--
-- Una fila sin taller queda escondida para todos por RLS, sin error ni aviso. Doce días en
-- sombra (20261218224000 y 20261218225000), con el taller trabajando, y en 27 tablas no
-- entró ni una. Desde aquí la base no las acepta:
--   - esas 27, con su historia entera ya revisada;
--   - nueve más que están vacías y nadie escribe. Se cierran igual, para que la primera
--     fila que alguien ponga ahí ya diga de quién es.
-- La sombra ya cumplió: se va con su tabla, su interruptor y su función.
-- Se van también las dos únicas funciones que escribían asientos sin decir el taller. Son de
-- 2025 y nadie las llama: `create_mechanic_job_journal_entry` no aparece en ninguna parte, y
-- `create_sales_invoice_journal_entry(jsonb)` escribía en columnas que ya no existen (todos
-- le pasan la factura entera, que es la otra, con el mismo nombre).
--
-- Siguen aceptando una fila sin taller, a propósito: lo que comparten todos (fichas
-- técnicas, perfiles de servicio, marcas, palabras de búsqueda, categorías de gasto), los
-- eventos del proveedor de correo, y dos de máquina (`transactional_email_worker_runtime`,
-- `job_quote_capture_failures`). La lista está en la prueba, y una tabla nueva que no exija
-- su taller la hace fallar.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231520000_a_business_row_says_its_shop.sql

begin;

set local lock_timeout = '3s';

-- Los candados de una vez y sin esperar detrás del tráfico: si alguno está tomado, falla
-- entera sin sellar y se reintenta. La tabla más grande tiene unas 11 mil filas.
lock table
  public.accounts, public.attendances, public.bikes, public.customer_addresses,
  public.customers, public.expense_attachments, public.expense_lines,
  public.expense_payments, public.expenses, public.journal_entries, public.journal_lines,
  public.mechanic_job_items, public.mechanic_job_timeline, public.mechanic_jobs,
  public.online_orders, public.payment_integrity_backfill_audit, public.payment_methods,
  public.product_catalog_sync_events, public.product_categories, public.products,
  public.purchase_invoices, public.purchase_payments, public.sales_payments,
  public.suppliers, public.web_presence_runs, public.website_blocks, public.website_settings,
  public.categories, public.contracts, public.departments, public.order_items, public.orders,
  public.payments, public.product_images, public.warehouses, public.work_orders
  in access exclusive mode nowait;

do $guard$
begin
  -- Si algo entró sin taller mientras tanto, primero se arregla el camino que lo escribió.
  if to_regclass('private.rows_without_tenant') is not null
     and exists (select from private.rows_without_tenant) then
    raise exception 'R-130: something wrote a row without its shop; read private.rows_without_tenant first';
  end if;
end;
$guard$;

do $do$
declare
  v_table text;
begin
  foreach v_table in array array[
    'accounts', 'attendances', 'bikes', 'customer_addresses', 'customers',
    'expense_attachments', 'expense_lines', 'expense_payments', 'expenses',
    'journal_entries', 'journal_lines', 'mechanic_job_items', 'mechanic_job_timeline',
    'mechanic_jobs', 'online_orders', 'payment_integrity_backfill_audit', 'payment_methods',
    'product_catalog_sync_events', 'product_categories', 'products', 'purchase_invoices',
    'purchase_payments', 'sales_payments', 'suppliers', 'web_presence_runs', 'website_blocks',
    'website_settings',
    'categories', 'contracts', 'departments', 'order_items', 'orders', 'payments',
    'product_images', 'warehouses', 'work_orders'
  ] loop
    execute format('drop trigger if exists zz_row_without_tenant_shadow on public.%I', v_table);
    execute format('alter table public.%I alter column tenant_id set not null', v_table);
  end loop;
end;
$do$;

-- Nadie más las nombra; si alguien lo hiciera, la migración no sigue.
do $callers$
begin
  if exists (
    select from pg_proc p
     where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
       and p.proname <> 'create_mechanic_job_journal_entry'
       and p.prosrc like '%create_mechanic_job_journal_entry%') then
    raise exception 'R-130: something calls create_mechanic_job_journal_entry';
  end if;
end;
$callers$;
drop function if exists public.create_mechanic_job_journal_entry(uuid);
drop function if exists public.create_sales_invoice_journal_entry(jsonb);

drop function if exists private.note_row_without_tenant();
drop table if exists private.rows_without_tenant;
drop table if exists private.rows_without_tenant_switch;

commit;
