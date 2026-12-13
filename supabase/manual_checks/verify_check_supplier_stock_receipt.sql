-- Read-back de 20261213040000_check_supplier_stock_receipt.sql.
-- Cada fila debe decir ok = true.

select 'check_supplier_stock tiene su fila de recibo' as check_name,
       (select count(*) = 1
          and bool_and(contract.risk = 'read'
            and contract.policy_decision = 'allowed'
            and contract.max_result_count = 10)
        from assistant_runtime.assistant_tool_receipt_contract_internal_v1(
          'check_supplier_stock') contract) as ok
union all
select 'las herramientas anteriores siguen con su misma fila',
       (select bool_and(found.risk = expected.risk
          and found.policy_decision = expected.policy_decision
          and found.max_result_count = expected.max_result_count)
          and count(*) = 29
        from (values
          ('inspect_inventory_schema', 'read', 'allowed', 40),
          ('search_inventory', 'read', 'allowed', 10),
          ('rank_purchase_candidates', 'read', 'allowed', 10),
          ('rank_purchase_suppliers', 'read', 'allowed', 5),
          ('rank_basket_suppliers', 'read', 'allowed', 5),
          ('build_purchase_scenarios', 'read', 'allowed', 3),
          ('prepare_supply_request', 'read', 'allowed', 8),
          ('list_attention_items', 'read', 'allowed', 10),
          ('get_business_snapshot', 'read', 'allowed', 10),
          ('search_workshop_jobs', 'read', 'allowed', 10),
          ('get_workshop_job_context', 'read', 'allowed', 10),
          ('inspect_diagnosis_schema', 'read', 'allowed', 40),
          ('search_tasks', 'read', 'allowed', 10),
          ('search_customers', 'read', 'allowed', 10),
          ('search_suppliers', 'read', 'allowed', 10),
          ('search_sales_invoices', 'read', 'allowed', 10),
          ('search_purchase_invoices', 'read', 'allowed', 10),
          ('find_inventory_risks', 'read', 'allowed', 10),
          ('list_recent_expenses', 'read', 'allowed', 10),
          ('analyze_cash_and_receivables', 'read', 'allowed', 10),
          ('analyze_sales_period', 'read', 'allowed', 1),
          ('search_conversations', 'read', 'allowed', 10),
          ('prepare_customer_contact', 'read', 'allowed', 5),
          ('research_public_web', 'public_research', 'allowed', 10),
          ('prepare_task', 'draft', 'approval_required', 10),
          ('prepare_diagnosis_update', 'draft', 'approval_required', 1),
          ('prepare_workshop_item', 'draft', 'approval_required', 1),
          ('prepare_problem_report', 'draft', 'approval_required', 1),
          ('report_capability_gap', 'read', 'allowed', 10)
        ) expected(tool_name, risk, policy_decision, max_result_count)
        cross join lateral
          assistant_runtime.assistant_tool_receipt_contract_internal_v1(
            expected.tool_name) found)
union all
select 'la lista sigue cerrada a los clientes',
       not has_function_privilege('authenticated',
         'assistant_runtime.assistant_tool_receipt_contract_internal_v1(text)', 'execute')
       and not has_function_privilege('anon',
         'assistant_runtime.assistant_tool_receipt_contract_internal_v1(text)', 'execute');
