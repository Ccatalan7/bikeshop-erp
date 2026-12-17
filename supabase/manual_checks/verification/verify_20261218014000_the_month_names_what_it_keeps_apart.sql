-- El mes dice qué es lo que pone aparte (20261218014000).
select 1 / case when pg_get_functiondef('public.month_details_internal(uuid, jsonb, timestamptz)'::regprocedure) like '%Sin contabilizar%'
    and not has_function_privilege('authenticated', 'public.month_details_internal(uuid, jsonb, timestamptz)', 'execute')
  then 1 else 0 end as con_su_nombre_y_sin_abrirse;

-- En cada taller con ventas y en cada mes del año, lo de adentro sigue sumando lo
-- vendido, y lo de la bodega su ajuste.
with shops as (
  select distinct payment.tenant_id from public.sales_payments payment where payment.date > now() - interval '60 days' limit 5
), months as materialized (
  select shops.tenant_id, one || jsonb_build_object('cardVat', coalesce(r.result->'cardVat'->(one->>'month'), '0'::jsonb)) as one
    from shops cross join lateral (select public.business_result_internal(shops.tenant_id, 13, now()) as result) r
   cross join lateral jsonb_array_elements(r.result->'months') one where (one->>'netSales')::numeric > 0
)
select 1 / case when (select bool_and(abs((months.one->>'netSales')::numeric
      - (select sum(d.value) from public.month_details_internal(months.tenant_id, months.one, now()) d where d.part = 'sales')) <= 100
      and abs((months.one->>'stockCorrections')::numeric
      - coalesce((select sum(d.value) from public.month_details_internal(months.tenant_id, months.one, now()) d where d.part = 'warehouse'), 0)) <= 5) from months)
  then 1 else 0 end as lo_de_adentro_suma;
