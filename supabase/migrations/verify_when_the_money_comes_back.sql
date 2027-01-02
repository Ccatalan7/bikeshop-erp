select 1 / (case when public.stock_payback_internal(
  '[{"key":"a","cash":{"units":4,"monthly":2,"ahead":1,"price":1190,"cost":2500}}]', 0.8)
  = '[{"key":"a","payback_months":1.5,"margin_per_peso":1,"order_months":1.5}]'::jsonb then 1 else 0 end);

select 1 / (case when public.stock_payback_internal(
  '[{"key":"b","cash":{"units":1,"monthly":0,"ahead":0,"price":1190,"cost":500}}]', 1)
  = '[{"key":"b"}]'::jsonb then 1 else 0 end);

select 1 / (case when position('stock_payback_internal' in pg_get_functiondef('public.stock_orders_internal(uuid,jsonb,timestamptz)'::regprocedure)) > 0
  and position('order_months' in pg_get_functiondef('public.stock_needs_v1()'::regprocedure)) > 0
  and position('margin_per_peso' in pg_get_functiondef('public.purchase_brief_internal(uuid,timestamptz)'::regprocedure)) > 0
  and position('not_worth' in pg_get_functiondef('public.purchase_picks_basis_internal(uuid,text,jsonb,numeric,boolean)'::regprocedure)) > 0
  then 1 else 0 end);

select 1 / (case when not exists (
  select from pg_proc p cross join unnest(array['anon','authenticated','service_role']) r
   where p.pronamespace = 'public'::regnamespace and p.proname in
     ('stock_payback_internal','stock_sale_price_internal','stock_orders_internal','purchase_brief_internal','purchase_basis_internal','purchase_picks_basis_internal')
     and has_function_privilege(r, p.oid, 'execute'))
  then 1 else 0 end);

select 1 / (case when (select proisstrict from pg_proc where oid = 'public.aliexpress_found_cost_internal(jsonb)'::regprocedure)
  and public.aliexpress_found_cost_internal(null) is null then 1 else 0 end);
