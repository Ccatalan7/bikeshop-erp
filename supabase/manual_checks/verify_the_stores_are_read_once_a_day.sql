-- Después de 20261231236000: lo que falta se puede leer una vez al día en su tienda, y parte apagado.
select 1 / (case when to_regclass('public.supplier_store_daily_reads') is not null
                  and (select relrowsecurity from pg_class where oid = 'public.supplier_store_daily_reads'::regclass)
                  and not has_table_privilege('authenticated', 'public.supplier_store_daily_reads', 'SELECT')
             then 1 else 0 end) as registro_cerrado;
select 1 / (case when has_function_privilege('authenticated', 'public.supplier_store_next_read_v1(text, integer)', 'execute')
                  and has_function_privilege('authenticated', 'public.supplier_store_read_done_v1(uuid, text, jsonb, text, text, text, text)', 'execute')
                  and not has_function_privilege('anon', 'public.supplier_store_next_read_v1(text, integer)', 'execute')
                  and not has_function_privilege('anon', 'public.supplier_store_read_done_v1(uuid, text, jsonb, text, text, text, text)', 'execute')
                  and not has_function_privilege('authenticated', 'public.supplier_store_daily_plan_internal(uuid, text)', 'execute')
             then 1 else 0 end) as puertas;
select 1 / (case when not exists (select 1 from public.company_settings where key = 'supplier_store_daily' and value = 'on') then 1 else 0 end) as parte_apagada;
select 1 / (case when pg_get_functiondef('public.stock_prices_known_internal(uuid, jsonb)'::regprocedure) like '%shelves as materialized%'
                  and pg_get_functiondef('public.stock_prices_known_internal(uuid, jsonb)'::regprocedure) like '%p.stock_day%' then 1 else 0 end) as stock_de_su_tienda;
select 1 / (case when pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%supplier_store_daily_reads%' then 1 else 0 end) as recuperacion;
-- Ninguna tienda con archivo propio ni AliExpress entra al plan.
select 1 / (case when not exists (
  select 1 from public.tenants tenant
   cross join lateral public.supplier_store_daily_plan_internal(tenant.id) plan
    join public.suppliers supplier on supplier.id = plan.supplier_id and supplier.tenant_id = tenant.id
   where tenant.is_active and (public.stock_cart_ali_internal(supplier.website, supplier.name)
      or exists (select 1 from public.supplier_catalog_feeds feed where feed.tenant_id = tenant.id and feed.supplier_id = supplier.id and feed.enabled)))
  then 1 else 0 end) as solo_lo_que_no_tiene_otra_via;
