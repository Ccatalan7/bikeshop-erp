-- 20261223510000: un solo lector de la ficha, para la tienda y para el taller.
select 1 / (case when
  to_regprocedure('public.product_sheet_v1(uuid)') is not null
  and has_function_privilege('authenticated', 'public.product_sheet_v1(uuid)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.product_sheet_v1(uuid)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.product_sheet_rows_internal_v1(uuid,uuid,boolean)', 'EXECUTE')
  and has_function_privilege('anon', 'public.get_public_product_technical_specs(uuid,uuid)', 'EXECUTE')
  and (select prosrc from pg_proc where oid = 'public.get_public_product_technical_specs(uuid,uuid)'::regprocedure) like '%product_sheet_rows_internal_v1%'
  and exists (select 1 from public.products p cross join lateral public.get_public_product_technical_specs(p.tenant_id, p.id) s
               where p.sku = 'C004' or p.sku = 'AE0292' limit 1)
then 1 else 0 end) as ok;
