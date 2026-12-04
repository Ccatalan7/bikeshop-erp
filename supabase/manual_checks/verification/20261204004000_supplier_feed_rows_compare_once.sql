-- Read-back of 20261204004000. Fails before the migration and passes after:
-- * the supplier feed's rows are compared once, beside the stored row
--   (`joined`), and no longer through a second CTE crossed four times;
-- * what it writes and answers is still there: the new rows, the stock
--   movements, the price count and the codes that need their content;
-- * it is still the service's alone, with its search path pinned.

select 1 / (case when
  position('joined as materialized' in pg_get_functiondef(
    'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)'::regprocedure)) > 0
  and position('left join public.supplier_catalog_feed_items item' in pg_get_functiondef(
    'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)'::regprocedure)) > 0
  -- The CTE that was crossed four times is gone.
  and position('before as (' in pg_get_functiondef(
    'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)'::regprocedure)) = 0
  and position('join before' in pg_get_functiondef(
    'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)'::regprocedure)) = 0
  and position('from before' in pg_get_functiondef(
    'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)'::regprocedure)) = 0
then 1 else 0 end) as cada_fila_se_compara_una_vez;

select 1 / (case when
  position('where not joined.known' in pg_get_functiondef(
    'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)'::regprocedure)) > 0
  and position('joined.old_stock is distinct from joined.stock' in pg_get_functiondef(
    'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)'::regprocedure)) > 0
  and position('joined.old_content_hash is distinct from joined.content_hash' in pg_get_functiondef(
    'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)'::regprocedure)) > 0
  and position('insert into public.supplier_catalog_feed_stock_events' in pg_get_functiondef(
    'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)'::regprocedure)) > 0
  and position('on conflict (feed_id, supplier_sku) do nothing' in pg_get_functiondef(
    'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)'::regprocedure)) > 0
  and position('''need_content'', v_need' in pg_get_functiondef(
    'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)'::regprocedure)) > 0
then 1 else 0 end) as guarda_y_responde_lo_mismo;

select 1 / (case when
  has_function_privilege('service_role', 'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)', 'EXECUTE')
  and (select p.prosecdef
         and p.proconfig @> array['search_path=public, pg_temp']
         from pg_proc p
        where p.oid = 'public.apply_supplier_catalog_feed_rows_v1(uuid,jsonb)'::regprocedure)
then 1 else 0 end) as sigue_siendo_del_servicio;
