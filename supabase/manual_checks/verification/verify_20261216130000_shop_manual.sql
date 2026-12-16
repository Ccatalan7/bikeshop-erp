-- Verificación de 20261216130000_shop_manual: cada consulta divide por cero si
-- falta algo.

select 1 / case when (
  select count(*) from pg_class c
   where c.oid in ('public.shop_manual_entries'::regclass, 'public.shop_manual_questions'::regclass)
     and c.relrowsecurity
     and has_table_privilege('authenticated', c.oid, 'select')
     and not has_table_privilege('authenticated', c.oid, 'insert, update, delete, truncate')
     and not has_table_privilege('anon', c.oid, 'select, insert, update, delete')
) = 2 then 1 else 0 end as tablas_cerradas;

select 1 / case when (
  select count(*) from pg_proc p
   where p.oid in (
     'public.shop_manual_v1(text, text)'::regprocedure,
     'public.save_shop_manual_entry_v1(jsonb, uuid)'::regprocedure,
     'public.review_shop_manual_entry_v1(uuid, text)'::regprocedure,
     'public.shop_manual_questions_today_v1()'::regprocedure,
     'public.answer_shop_manual_question_v1(uuid, text)'::regprocedure,
     'public.assistant_search_shop_manual_v1(text, integer)'::regprocedure)
     and has_function_privilege('authenticated', p.oid, 'execute')
     and not has_function_privilege('anon', p.oid, 'execute')
) = 6 then 1 else 0 end as comandos_del_equipo;

select 1 / case when (
  select count(*) from pg_proc p
   where p.oid in (
     'public.shop_manual_words_internal(text)'::regprocedure,
     'public.shop_manual_search_internal(uuid, text, text, integer)'::regprocedure,
     'public.shop_manual_tenant_internal()'::regprocedure,
     'public.shop_manual_entry_json_internal(public.shop_manual_entries)'::regprocedure,
     'assistant_runtime.assistant_tool_receipt_contract_internal_v1(text)'::regprocedure)
     and not has_function_privilege('anon', p.oid, 'execute')
     and not has_function_privilege('authenticated', p.oid, 'execute')
) = 5 then 1 else 0 end as puertas_cerradas;

-- El recibo de la herramienta nueva, y las treinta y una de antes.
select 1 / case when (
  select count(*) from unnest(array[
    'inspect_inventory_schema', 'search_inventory', 'rank_purchase_candidates', 'rank_purchase_suppliers',
    'check_supplier_stock', 'rank_basket_suppliers', 'build_purchase_scenarios', 'prepare_supply_request',
    'list_attention_items', 'get_business_snapshot', 'search_workshop_jobs', 'get_workshop_job_context',
    'inspect_diagnosis_schema', 'search_tasks', 'search_shop_manual', 'search_customers', 'search_suppliers',
    'search_sales_invoices', 'search_purchase_invoices', 'list_incoming_orders', 'find_inventory_risks',
    'list_recent_expenses', 'analyze_cash_and_receivables', 'analyze_sales_period', 'search_conversations',
    'prepare_customer_contact', 'research_public_web', 'prepare_task', 'prepare_diagnosis_update',
    'prepare_workshop_item', 'prepare_problem_report', 'report_capability_gap']) t(name)
   where exists (select 1 from assistant_runtime.assistant_tool_receipt_contract_internal_v1(t.name))
) = 32 then 1 else 0 end as recibos_completos;

-- Buscar no mezcla la plata con los platos.
select 1 / case when not (
  public.shop_manual_words_internal('la plata') @@ to_tsquery('spanish', 'plato')
) then 1 else 0 end as plata_no_es_plato;
