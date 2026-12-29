-- El asistente contesta «¿cuánto puedo comprar?» con el presupuesto del mes.
--
-- `assistant_available_funds_v1` juzgaba una compra con el saldo proyectado de banco y caja. Desde
-- 20261230160000 el presupuesto sale del registro: la parte de lo que entra que el taller compra, menos lo
-- comprado y lo pedido este mes. La v2 dice eso, y mes a mes cuánto entró y cuánto se compró. Lo que hay en
-- banco y caja y lo que viene por pagar siguen igual, aparte: son otra pregunta.
--
-- La v1 queda hasta que la puerta de Claude use ésta; después se retira.
-- Prueba: supabase/tests/assistant_available_funds.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261230170000_the_assistant_says_the_month.sql

begin;

set local lock_timeout = '3s';

create function public.assistant_available_funds_v2(p_spend numeric default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
set statement_timeout to '4500ms'
as $$
declare
  v_tenant uuid;
  v_ahead jsonb;
  v_month jsonb;
  v_left bigint;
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
  -- Sin compras en tres meses no hay presupuesto, y lo que entró se dice igual.
  v_month := coalesce(v_ahead->'month', public.purchase_month_internal(v_tenant, statement_timestamp()));
  v_left := (v_month->>'left')::bigint;

  -- Los sueldos son uno por semana: se dicen una vez.
  with bills as (
    select bill.value as bill, bill.n, bill.value->>'kind' = 'wages' as wages, coalesce((bill.value->>'unclear')::boolean, false) as unseen,
           row_number() over (partition by bill.value->>'kind' = 'wages', bill.value ? 'estimated' order by bill.n) as turn
      from jsonb_array_elements(v_ahead->'bills') with ordinality bill(value, n)
  ), lines as (
    select bills.n, bills.unseen,
           concat_ws('|', bills.bill->>'on',
             case when bills.wages and bills.bill ? 'estimated' then 'Sueldos, cada lunes' when bills.wages then 'Sueldos de la semana' else replace(bills.bill->>'title', '|', ' ') end,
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
    'weeklyWages', (v_ahead->>'cushion')::bigint,
    'month', left(v_month->>'month', 7),
    'monthIncome', (v_month->>'income')::bigint,
    'monthIncomeExpected', (v_month->>'expected')::bigint,
    'monthBought', (v_month->>'bought')::bigint,
    'monthOrdered', (v_month->>'ordered')::bigint,
    'purchaseShare', (v_month->>'share')::numeric,
    'monthBudget', (v_month->>'budget')::bigint,
    'monthLeft', v_left,
    'nextMonthBudget', (v_month#>>'{next,budget}')::bigint,
    -- Mes, lo que entró, lo que se compró y qué parte es. El que corre va a medias.
    'purchasesByMonth', coalesce((
      select jsonb_agg(concat_ws('|', left(turn.item->>'month', 7), turn.item->>'income', turn.item->>'bought',
                                 round(100 * (turn.item->>'bought')::numeric / nullif((turn.item->>'income')::numeric, 0))) order by turn.item->>'month')
        from jsonb_array_elements(v_month->'history') turn(item)), '[]'::jsonb),
    'season', v_season,
    'coming', v_coming,
    'notSeenPaid', v_unseen,
    'spend', p_spend::bigint,
    'spendState', case when p_spend is not null and v_left is not null then case when p_spend <= v_left then 'fits' else 'over' end end,
    'spendLeaves', case when p_spend is not null then v_left - p_spend::bigint end)), false);
end;
$$;

revoke all on function public.assistant_available_funds_v2(numeric) from public, anon, authenticated, service_role;
grant execute on function public.assistant_available_funds_v2(numeric) to authenticated;

commit;
