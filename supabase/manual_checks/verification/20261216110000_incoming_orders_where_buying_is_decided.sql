-- Verificación de 20261216110000_incoming_orders_where_buying_is_decided: cada
-- consulta divide por cero si falta algo.

select 1 / case when (
  select count(*) from pg_proc p
   where p.oid in (
     'public.products_incoming_v1()'::regprocedure,
     'public.assistant_list_incoming_orders_v1(integer)'::regprocedure,
     'public.assistant_find_inventory_risks_v2(text, text, integer)'::regprocedure)
     and has_function_privilege('authenticated', p.oid, 'execute')
     and not has_function_privilege('anon', p.oid, 'execute')
) = 3 then 1 else 0 end as lecturas_de_la_app;

select 1 / case when (
  select count(*) from pg_proc p
   where p.oid in (
     'public.supplier_incoming_products_internal(uuid)'::regprocedure,
     'public.supplier_order_json_internal(public.supplier_orders)'::regprocedure,
     'assistant_runtime.assistant_tool_receipt_contract_internal_v1(text)'::regprocedure)
     and not has_function_privilege('anon', p.oid, 'execute')
     and not has_function_privilege('authenticated', p.oid, 'execute')
) = 3 then 1 else 0 end as puertas_cerradas;

-- El recibo de la herramienta nueva, y las treinta de antes.
select 1 / case when (
  select count(*) from unnest(array[
    'inspect_inventory_schema', 'search_inventory', 'rank_purchase_candidates', 'rank_purchase_suppliers',
    'check_supplier_stock', 'rank_basket_suppliers', 'build_purchase_scenarios', 'prepare_supply_request',
    'list_attention_items', 'get_business_snapshot', 'search_workshop_jobs', 'get_workshop_job_context',
    'inspect_diagnosis_schema', 'search_tasks', 'search_customers', 'search_suppliers', 'search_sales_invoices',
    'search_purchase_invoices', 'list_incoming_orders', 'find_inventory_risks', 'list_recent_expenses',
    'analyze_cash_and_receivables', 'analyze_sales_period', 'search_conversations', 'prepare_customer_contact',
    'research_public_web', 'prepare_task', 'prepare_diagnosis_update', 'prepare_workshop_item',
    'prepare_problem_report', 'report_capability_gap']) t(name)
   where exists (select 1 from assistant_runtime.assistant_tool_receipt_contract_internal_v1(t.name))
) = 31 then 1 else 0 end as recibos_completos;

-- Ningún producto cuenta como «en camino» dos veces ni con cantidad negativa.
select 1 / case when not exists (
  select 1 from public.tenants tenant
   cross join lateral public.supplier_incoming_products_internal(tenant.id) i
   where i.coming < 0 or i.on_site < 0 or i.coming + i.on_site = 0
) then 1 else 0 end as cantidades_sanas;
