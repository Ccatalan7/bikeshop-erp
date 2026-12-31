-- Lectura de 20261231630000: una sola función dice qué marcas dejó cada proveedor, y la leen todos los que proponen comprar.
select 1 / (case when count(*) = 0 then 1 else 0 end) as es_de_adentro
  from unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, 'public.supplier_left_brands_internal(uuid)', 'execute');
select 1 / (case when count(*) = 2 then 1 else 0 end) as la_leen_la_lista_y_los_repuestos
  from pg_proc p where p.oid in ('public.stock_costs_internal(uuid, jsonb)'::regprocedure, 'public.job_parts_display_internal(uuid, uuid[], timestamptz, boolean)'::regprocedure)
   and p.prosrc like '%public.supplier_left_brands_internal(p_tenant_id)%';
select 1 / (case when p.prosrc like '%> 0 and not costs.gone%' then 1 else 0 end) as no_se_le_ofrece
  from pg_proc p where p.oid = 'public.stock_order_offers_internal(uuid, timestamptz)'::regprocedure;
select 1 / (case when p.prosrc like '%'' ya no trae ''%' then 1 else 0 end) as el_asistente_lo_dice
  from pg_proc p where p.oid = 'public.assistant_list_stock_needs_v1(text, text, integer)'::regprocedure;
select 1 / (case when p.prosrc like '%not need.buy ? ''gone_brand''%' then 1 else 0 end) as su_tienda_no_se_lee_por_eso
  from pg_proc p where p.oid = 'public.supplier_store_daily_plan_internal(uuid, text)'::regprocedure;
-- Con los datos de verdad: lo marcado por una marca es exactamente lo de un proveedor que la dejó.
select 1 / (case when count(*) = 0 then 1 else 0 end) as marca_justo_lo_que_corresponde
  from public.tenants tenant
 cross join lateral public.stock_costs_internal(tenant.id) today
  join public.products product on product.id = today.product_id and product.tenant_id = tenant.id
 where (today.said ? 'gone_brand') is distinct from exists (
         select 1 from public.supplier_brands carried
          where carried.tenant_id = tenant.id and carried.supplier_id = today.supplier_id and carried.brand_id = product.brand_id and carried.removed_at <= clock_timestamp());
