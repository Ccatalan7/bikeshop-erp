-- La pregunta que decide, y el recibo de «qué le sirve» para el asistente.
--
-- Con tres motores en stock que sólo se diferencian en el largo del eje, preguntar el ancho de la caja no ayuda: se pregunta
-- el dato que falta y que más separa a los que hay. Una cámara de válvula francesa en una llanta de auto dice su reductor.
begin;
set local lock_timeout = '4s';

do $read$
declare
  v_source text := pg_get_functiondef('public.bike_fit_board_v1(uuid,text,jsonb,uuid[])'::regprocedure);
  pair jsonb;
begin
  for pair in select value from jsonb_array_elements(jsonb_build_array(
    jsonb_build_array($old$             'ask', f ->> 'ask',$old$, $new$             'ask', coalesce(case when v_open then (
               select rule ->> 'asks' from (
                 select c ->> 'check' as key, count(distinct public.fit_part_says_internal(rows_out.family, c)) as kinds
                   from jsonb_array_elements(f -> 'products') p cross join lateral jsonb_array_elements(p #> '{answer,checks}') c
                  where p -> 'hit' = 'true' and c ->> 'says' = 'missing' and c ->> 'who' = 'bike'
                    and ((p ->> 'stock')::integer > 0 or not exists (select from jsonb_array_elements(f -> 'products') o where o -> 'hit' = 'true' and (o ->> 'stock')::integer > 0))
                  group by 1) q
                 join jsonb_array_elements(public.fit_rules_internal(rows_out.family, side)) rule on rule ->> 'key' = q.key
                where q.kinds > 1 order by q.kinds desc, (rule ->> 'place')::integer limit 1) end, f ->> 'ask'),$new$),
    jsonb_build_array($old$'solve', case when c ->> 'says' in ('no', 'with') then c ->> 'solve' end$old$,
                      $new$'solve', case when c ->> 'needs' = 'valve_reducer' then 'Lleva un reductor en el agujero de la llanta.' when c ->> 'says' in ('no', 'with') then c ->> 'solve' end$new$))) loop
    if (length(v_source) - length(replace(v_source, pair ->> 0, ''))) / length(pair ->> 0) <> 1 then raise exception 'La lectura no es la esperada: %', left(pair ->> 0, 80); end if;
    v_source := replace(v_source, pair ->> 0, pair ->> 1);
  end loop;
  execute v_source;
end $read$;

-- El gateway ofrece «what_fits»: sin esta fila la base rechaza su recibo y el turno muere con la llamada ya pagada.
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
    ('list_today', 'read', 'allowed', 20),
    ('list_stock_needs', 'read', 'allowed', 20),
    ('read_fitment_guide', 'read', 'allowed', 3),
    ('what_fits', 'read', 'allowed', 68),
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
    ('analyze_business_result', 'read', 'allowed', 6),
    ('cut_business', 'read', 'allowed', 62),
    ('check_available_funds', 'read', 'allowed', 1),
    ('analyze_cash_and_receivables', 'read', 'allowed', 10),
    ('analyze_sales_period', 'read', 'allowed', 1),
    ('search_conversations', 'read', 'allowed', 10),
    ('read_chats', 'read', 'allowed', 5),
    ('prepare_customer_contact', 'read', 'allowed', 5),
    ('explore_data', 'read', 'allowed', 20),
    ('query_data', 'read', 'allowed', 200),
    ('research_public_web', 'public_research', 'allowed', 10),
    ('prepare_task', 'draft', 'approval_required', 10),
    ('prepare_diagnosis_update', 'draft', 'approval_required', 1),
    ('prepare_workshop_item', 'draft', 'approval_required', 1),
    ('prepare_stock_event', 'draft', 'approval_required', 1),
    ('prepare_problem_report', 'draft', 'approval_required', 1),
    ('report_capability_gap', 'read', 'allowed', 10)
  ) contract(tool_name, risk, policy_decision, max_result_count)
  where contract.tool_name = p_tool_name;
$function$;

commit;
