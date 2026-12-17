-- Una sola regla para venta, entrega y ciclo (20261217220000).
-- Que nadie más decida lo comprueba deploy_invariants.sql.
select 1 / case when set_config('request.jwt.claims', json_build_object('sub', (
    select profile.user_id from public.user_profiles profile
     where profile.tenant_id = '5443b130-cc28-45af-a420-cd500b288890' and profile.is_active
     order by (profile.role = 'admin') desc, profile.created_at limit 1),
    'role', 'authenticated')::text, true) like '%sub%' then 1 else 0 end as signed_in;
-- Inicio dice de noviembre lo mismo que Métricas, cifra por cifra.
select 1 / case when inicio #> '{flow,deliveredCount}' = metricas #> '{coverage,ready,delivered}'
    and (inicio #>> '{flow,approvalMedianHours}')::numeric = (metricas #>> '{path,decision,median}')::numeric
    and (inicio #>> '{flow,startMedianHours}')::numeric = (metricas #>> '{path,cola,median}')::numeric
    and (inicio #>> '{flow,executionMedianHours}')::numeric = (metricas #>> '{path,paso,median}')::numeric
    and (inicio #>> '{flow,totalMedianHours}')::numeric = (metricas #>> '{stay,median_days}')::numeric * 24
    and (inicio #>> '{flow,decisionSamples}')::integer
      = (metricas #>> '{quotes,approved}')::integer + (metricas #>> '{quotes,rejected}')::integer
  then 1 else 0 end as inicio_is_metricas
  from public.get_strategic_dashboard_metrics('2026-11-01 03:00:00+00', '2026-12-01 03:00:00+00') inicio,
       public.workshop_operation_metrics_internal_v1('5443b130-cc28-45af-a420-cd500b288890', '2026-11-01', '2026-11-30') metricas;
-- Las lecturas de ventas siguen contestando.
select 1 / case when (select count(*) from public.product_units_sold_internal_v1('5443b130-cc28-45af-a420-cd500b288890', 90)) > 0
    and (select count(*) from public.catalog_web_items_v1('5443b130-cc28-45af-a420-cd500b288890')) > 0
    and (select count(*) from public.service_prices_now_internal('5443b130-cc28-45af-a420-cd500b288890')) > 0
    and public.catalog_hidden_details_v1('5443b130-cc28-45af-a420-cd500b288890') is not null
    and public.business_result_internal('5443b130-cc28-45af-a420-cd500b288890', 3, now()) is not null
    and not has_function_privilege('anon', 'public.sales_invoice_is_sale_internal(text, timestamptz)', 'execute')
  then 1 else 0 end as sales_readers_answer;
