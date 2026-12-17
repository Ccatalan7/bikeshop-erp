-- El asistente contesta cuánto hay, qué viene y si una compra alcanza (2026-12-17).
--
-- «¿Puedo comprar esto?» sólo tenía el saldo de los libros, que no sabe del IVA
-- ni de los sueldos del lunes. La cuenta es la de Contabilidad › Disponible
-- (`cash_ahead_internal`, 20261218010000): una sola, se pregunte donde se pregunte.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Cómo queda el taller con una compra hoy. Es la misma regla que aplica la app
-- mientras se escribe el monto (`CashAhead.spendOutcome`); las dos se prueban con
-- los mismos casos.
create or replace function public.cash_ahead_spend_internal(p_ahead jsonb, p_amount numeric)
returns jsonb
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $function$
  with weeks as (
    select (turn.week->>'to')::date as last, (turn.week->>'balance')::numeric as balance, turn.n
      from jsonb_array_elements(p_ahead->'weeks') with ordinality turn(week, n)
  ), facts as (
    select coalesce((p_ahead->>'cushion')::numeric, 0) as cushion, coalesce((p_ahead->>'budget')::numeric, 0) as budget,
           (select weeks.last from weeks order by weeks.n limit 1) as sunday
  ), tightest as (
    select weeks.last, weeks.balance - p_amount as remains from weeks order by weeks.balance, weeks.n limit 1
  )
  select jsonb_build_object(
      'state', case when tightest.remains < 0 then 'short' when tightest.remains < facts.cushion then 'tight' else 'enough' end,
      'left', tightest.remains::bigint, 'on', tightest.last,
      -- Desde el lunes: con una compra hoy, esta semana no se compra nada más. Y
      -- comprar nunca sube lo que queda por semana.
      'per_week', case when tightest.remains >= facts.cushion then
        (floor(least(facts.budget, (select min((weeks.balance - p_amount - facts.cushion) * 7 / (weeks.last - facts.sunday))
                                      from weeks where weeks.n > 1)) / 1000) * 1000)::bigint end)
    from facts cross join tightest
   where p_amount > 0
$function$;

create or replace function public.assistant_available_funds_v1(p_spend numeric default null)
returns jsonb
language plpgsql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '4500ms'
as $function$
declare
  v_tenant uuid;
  v_ahead jsonb;
  v_spend jsonb;
  v_coming jsonb;
  v_unseen jsonb;
  v_season jsonb;
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.accounting') authority;
  if p_spend is not null and (p_spend <> trunc(p_spend) or p_spend not between 1 and 99999999) then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  v_ahead := public.cash_ahead_internal(v_tenant, 6, statement_timestamp());
  v_spend := public.cash_ahead_spend_internal(v_ahead, p_spend);

  -- Los sueldos son uno por semana: se dicen una vez.
  with bills as (
    select bill.value as bill, bill.n, bill.value->>'kind' = 'wages' as wages, coalesce((bill.value->>'unclear')::boolean, false) as unseen,
           row_number() over (partition by bill.value->>'kind' = 'wages' order by bill.n) as turn
      from jsonb_array_elements(v_ahead->'bills') with ordinality bill(value, n)
  ), lines as (
    select bills.n, bills.unseen,
           concat_ws('|', bills.bill->>'on',
             case when bills.wages then 'Sueldos, cada lunes' else replace(bills.bill->>'title', '|', ' ') end,
             bills.bill->>'amount', case when (bills.bill->>'estimated')::boolean then 'estimado' end) as line
      from bills where not bills.wages or bills.turn = 1
  )
  select coalesce(jsonb_agg(lines.line order by lines.n) filter (where not lines.unseen and lines.n <= 40), '[]'::jsonb),
         coalesce(jsonb_agg(lines.line order by lines.n) filter (where lines.unseen and lines.n <= 40), '[]'::jsonb)
    into v_coming, v_unseen from lines;

  -- Qué meses venden distinto, en porcentaje contra las últimas ocho semanas.
  select coalesce(jsonb_agg(turn.month || '|' || turn.season order by turn.month), '[]'::jsonb) into v_season
    from (-- Una semana es del mes de su jueves, igual que en la cuenta.
          select distinct on (to_char((week->>'to')::date - 3, 'YYYY-MM')) to_char((week->>'to')::date - 3, 'YYYY-MM') as month,
                 (week->>'season')::integer as season
            from jsonb_array_elements(v_ahead->'weeks') week
           where abs((week->>'season')::integer) >= 5 order by 1, (week->>'to')::date) turn;

  return public.assistant_tool_envelope_internal_v1(v_tenant, jsonb_build_array(jsonb_build_object(
    'total', (v_ahead->>'total')::bigint,
    'cash', (v_ahead#>>'{funds,cash}')::bigint,
    'cashCountedOn', ((v_ahead#>>'{funds,cash_at}')::timestamptz at time zone public.workshop_time_zone_internal(v_tenant))::date,
    'bank', (v_ahead#>>'{funds,bank}')::bigint,
    'bankStatementThrough', v_ahead#>>'{funds,bank_at}',
    'cardsToArrive', coalesce((v_ahead#>>'{funds,cards}')::bigint, 0),
    'takenToBankNotArrived', coalesce((v_ahead#>>'{funds,outside}')::bigint, 0),
    'weeklyPurchases', (v_ahead->>'budget')::bigint,
    'through', v_ahead#>>array['weeks', (jsonb_array_length(v_ahead->'weeks') - 1)::text, 'to'],
    'usualWeeklyPurchases', (v_ahead#>>'{normal,purchases}')::bigint,
    'usualWeeklySales', (v_ahead#>>'{normal,income}')::bigint,
    'weeklyWages', (v_ahead->>'cushion')::bigint,
    'shortBy', (v_ahead->>'short')::bigint,
    'season', v_season,
    'coming', v_coming,
    'notSeenPaid', v_unseen,
    'spend', p_spend::bigint,
    'spendState', v_spend->>'state',
    'spendLeaves', (v_spend->>'left')::bigint,
    'spendLeavesOn', v_spend->>'on',
    'weeklyPurchasesAfterSpend', (v_spend->>'per_week')::bigint)), false);
end;
$function$;

-- Los recibos: una herramienta nueva (cuerpo de 20261217090000).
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

revoke all on function public.cash_ahead_spend_internal(jsonb, numeric) from public, anon, authenticated, service_role;
revoke all on function public.assistant_available_funds_v1(numeric) from public, anon, authenticated, service_role;
revoke all on function assistant_runtime.assistant_tool_receipt_contract_internal_v1(text) from public, anon, authenticated, service_role;
grant execute on function public.assistant_available_funds_v1(numeric) to authenticated;

comment on function public.assistant_available_funds_v1(numeric) is
  'Cuánto hay, qué pagos vienen y cuánto se puede comprar, para el asistente. Con un monto dice cómo queda el taller. La misma cuenta de cash_ahead_v1.';

notify pgrst, 'reload schema';

commit;
