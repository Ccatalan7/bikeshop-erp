-- La lista de compras por código se retiró (20261216200000).
select 1 / case when not exists (
  select 1 from pg_trigger t join pg_proc p on p.oid = t.tgfoid
   where not t.tgisinternal and (pg_get_functiondef(p.oid) ilike '%smart_purchase_list%' or t.tgrelid = 'public.smart_purchase_list'::regclass)
  ) then 1 else 0 end as nothing_fills_it;
select 1 / case when not exists (
  select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname in ('public', 'private') and p.prokind = 'f'
     and pg_get_functiondef(p.oid) ~ 'refresh_product_set_purchase_list|purchase_list_on_order_only_internal_v1|auto_add_low_stock_to_purchase_list'
  ) then 1 else 0 end as nobody_calls_what_left;
select 1 / case when to_regclass('public.smart_purchase_list') is not null then 1 else 0 end as history_stays;
-- El stock sigue copiándose entre sus dos columnas por su dueño.
select 1 / case when exists (
  select 1 from pg_trigger t where t.tgrelid = 'public.products'::regclass and t.tgname = 'trg_sync_inventory_columns' and t.tgenabled = 'O')
  and not exists (select 1 from public.products p where p.inventory_qty is distinct from p.stock_quantity)
  then 1 else 0 end as stock_columns_agree;
