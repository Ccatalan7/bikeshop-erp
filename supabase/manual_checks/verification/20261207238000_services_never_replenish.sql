-- Read-back of 20261207238000_services_never_replenish.sql (R-36).
-- Plain selects: deploy_migration.sh runs read-backs through the remote
-- read-only path, which refuses DO blocks. The 1/(case …) divides by zero,
-- and so fails, when a service or a non-stock product can still be auto-added.
select 1/(case
  when position('coalesce(NEW.track_stock, true) = false then'
                in pg_get_functiondef('public.auto_add_low_stock_to_purchase_list()'::regprocedure)) > 0
   and position('coalesce(NEW.is_service, false)'
                in pg_get_functiondef('public.auto_add_low_stock_to_purchase_list()'::regprocedure)) > 0
   and position('purchase_list_on_order_only_internal_v1'
                in pg_get_functiondef('public.auto_add_low_stock_to_purchase_list()'::regprocedure)) > 0
  then 1 else 0 end) as servicio_y_sin_stock_no_se_reponen;

select 'R-36 verified: services and non-stock products are never auto-added' as result;
