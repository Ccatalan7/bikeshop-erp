-- Read-back for 20261212200000_convert_product_to_set.sql.
-- Each check divides by a catalog-derived condition: an absent change fails
-- SQL (1 / 0) instead of returning a quiet row.
select 1 / (count(*) = 2)::integer as conversion_tables_exist_closed
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relname in ('product_set_conversions', 'product_set_conversion_lines')
  and c.relrowsecurity
  and not has_table_privilege('authenticated', c.oid, 'select')
  and not has_table_privilege('anon', c.oid, 'select');

select 1 / (count(*) = 2)::integer as commands_open_to_the_app_only
from pg_proc
where oid in (
    'public.convert_product_to_set_v1(uuid, text, uuid, text, jsonb, timestamptz, text)'::regprocedure,
    'public.product_set_conversion_preview_v1(uuid, uuid, jsonb, text)'::regprocedure
  )
  and prosecdef
  and has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute');

select 1 / (count(*) = 5)::integer as internals_stay_private
from pg_proc
where oid in (
    'private.convert_product_to_set_internal_v1(uuid, uuid, uuid, text, uuid, text, jsonb, timestamptz, text)'::regprocedure,
    'private.product_set_conversion_preview_internal_v1(uuid, uuid, uuid, jsonb, text)'::regprocedure,
    'private.product_set_cost_split_v1(numeric, jsonb)'::regprocedure,
    'private.product_set_pieces_receive_v1(uuid, uuid, integer, uuid, uuid, text, uuid, text)'::regprocedure,
    'private.product_set_join_identity_v1(uuid, uuid, uuid, uuid)'::regprocedure
  )
  and not has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute');

select 1 / (count(*) = 1)::integer as ledger_prices_conversion_from_its_lines
from pg_proc
where oid = 'private.product_cost_replay_v1(uuid, uuid[])'::regprocedure
  and pg_get_functiondef(oid) like '%product_set_conversion_lines%'
  and pg_get_functiondef(oid) like '%v_source := ''conversion''%';

select 1 / (count(*) = 1)::integer as ledger_accepts_conversion_source
from pg_constraint
where conrelid = 'public.product_cost_ledger'::regclass
  and conname = 'product_cost_ledger_cost_source_check'
  and pg_get_constraintdef(oid) like '%conversion%';

select 1 / (count(*) = 2)::integer as reversals_return_to_set_pieces
from pg_proc
where oid in (
    'public.restore_sales_invoice_inventory(public.sales_invoices)'::regprocedure,
    'public.restore_purchase_invoice_inventory(public.purchase_invoices)'::regprocedure
  )
  and pg_get_functiondef(oid) like '%product_set_components%';

select 1 / (count(*) = 1)::integer as merge_sweep_knows_sets
from pg_proc
where oid = 'private.product_merge_sweep_v1()'::regprocedure
  and pg_get_functiondef(oid) like '%product_set_pieces_receive_v1%';

select 1 / (count(*) = 1)::integer as merge_sweep_trigger_enabled
from pg_trigger
where tgrelid = 'public.stock_movements'::regclass
  and tgname = 'zzz_product_merge_sweep'
  and tgenabled <> 'D';
