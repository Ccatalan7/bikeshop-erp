-- Vuelta atrás de 20261216220000: «Hoy» lee otra vez su lista por sí misma y el
-- asistente se queda sin las tres lecturas nuevas. Antes de correrla hay que
-- volver a desplegar el `ai-agent-gateway` anterior: el actual las llama.
begin;
set local lock_timeout = '5s';

do $hoy$
declare
  v_function regprocedure := 'public.agent_today_v1()'::regprocedure;
  v_body text := pg_get_functiondef(v_function);
  v_line text := '  v_rows := public.agent_today_rows_internal(v_tenant, v_actor, v_now);';
  v_before text := $antes$  select coalesce(jsonb_agg(l.item || jsonb_build_object('later_until', case when mark.decision = 'later' then mark.until end)), '[]'::jsonb)
    into v_rows
    from jsonb_array_elements(public.agent_today_list_internal(v_tenant, v_actor, v_now)) l(item)
    left join lateral (
      select m.decision, m.until from public.agent_today_marks m
       where m.tenant_id = v_tenant and m.item_key = l.item->>'item_key' and m.decision <> 'acted'
         and m.created_at >= coalesce((l.item->>'fresh_at')::timestamptz, '-infinity')
       order by m.created_at desc limit 1) mark on true
   where coalesce(mark.decision, '') not in ('done', 'dismissed');$antes$;
begin
  if position(v_line in v_body) = 0 then
    raise exception 'agent_today_v1 no es la que se revisó';
  end if;
  execute replace(v_body, v_line, v_before);
end;
$hoy$;

CREATE OR REPLACE FUNCTION assistant_runtime.assistant_tool_receipt_contract_internal_v1(p_tool_name text)
 RETURNS TABLE(risk text, policy_decision text, max_result_count integer)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
  select contract.risk, contract.policy_decision, contract.max_result_count
  from (values
    ('inspect_inventory_schema', 'read', 'allowed', 40),
    ('search_inventory', 'read', 'allowed', 10),
    ('rank_purchase_candidates', 'read', 'allowed', 10),
    ('rank_purchase_suppliers', 'read', 'allowed', 5),
    ('check_supplier_stock', 'read', 'allowed', 10),
    ('rank_basket_suppliers', 'read', 'allowed', 5),
    ('build_purchase_scenarios', 'read', 'allowed', 3),
    ('prepare_supply_request', 'read', 'allowed', 8),
    ('list_attention_items', 'read', 'allowed', 10),
    ('get_business_snapshot', 'read', 'allowed', 10),
    ('search_workshop_jobs', 'read', 'allowed', 10),
    ('get_workshop_job_context', 'read', 'allowed', 10),
    ('inspect_diagnosis_schema', 'read', 'allowed', 40),
    ('search_tasks', 'read', 'allowed', 10),
    ('search_shop_manual', 'read', 'allowed', 10),
    ('search_customers', 'read', 'allowed', 10),
    ('search_suppliers', 'read', 'allowed', 10),
    ('search_sales_invoices', 'read', 'allowed', 10),
    ('search_purchase_invoices', 'read', 'allowed', 10),
    ('list_incoming_orders', 'read', 'allowed', 10),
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
  ) contract(tool_name, risk, policy_decision, max_result_count)
  where contract.tool_name = p_tool_name;
$function$;

drop function public.assistant_analyze_sales_period_v3(text, text, text, text, text, text);
drop function public.assistant_list_stock_needs_v1(text, text, integer);
drop function public.assistant_list_today_v1(integer);
drop function public.agent_today_line_internal(text, jsonb, timestamptz, text);
drop function public.agent_money_internal(numeric);
drop function public.agent_today_ago_internal(timestamptz, timestamptz, text);
drop function public.agent_today_rows_internal(uuid, uuid, timestamptz);

commit;
