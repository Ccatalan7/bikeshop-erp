-- Lo que va a quedar se dice en miles (2026-12-17).
--
-- Es una proyección que cambia con cada minuto que pasa: el asistente escribió
-- $169.921 y la tarjeta de abajo, leída unos segundos después, $169.891. Las dos
-- redondean igual (`aheadAbout` en la app). Si alcanza o no se sigue decidiendo con
-- la cifra exacta.

begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Cuerpo de 20261218011000: cambian `shortBy` y `spendLeaves`.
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
    'shortBy', round((v_ahead->>'short')::numeric, -3)::bigint,
    'season', v_season,
    'coming', v_coming,
    'notSeenPaid', v_unseen,
    'spend', p_spend::bigint,
    'spendState', v_spend->>'state',
    'spendLeaves', round((v_spend->>'left')::numeric, -3)::bigint,
    'spendLeavesOn', v_spend->>'on',
    'weeklyPurchasesAfterSpend', (v_spend->>'per_week')::bigint)), false);
end;
$function$;

revoke all on function public.assistant_available_funds_v1(numeric) from public, anon, authenticated, service_role;
grant execute on function public.assistant_available_funds_v1(numeric) to authenticated;

notify pgrst, 'reload schema';

commit;
