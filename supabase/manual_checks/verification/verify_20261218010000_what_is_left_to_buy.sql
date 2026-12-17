-- Cuánto hay, qué viene y cuánto queda para comprar (20261218010000).
select 1 / case when (select bool_and(relrowsecurity) from pg_class where oid in ('public.planned_bills'::regclass, 'public.bill_settlements'::regclass))
    and not has_table_privilege('authenticated', 'public.planned_bills', 'insert')
    and not has_table_privilege('authenticated', 'public.bill_settlements', 'insert')
    and not has_table_privilege('anon', 'public.planned_bills', 'select')
    and not has_table_privilege('anon', 'public.bill_settlements', 'select')
  then 1 else 0 end as los_pagos_se_leen_y_no_se_tocan;

select 1 / case when (
    select bool_and(has_function_privilege('authenticated', f::regprocedure, 'execute')
                    and not has_function_privilege('anon', f::regprocedure, 'execute'))
      from unnest(array['public.cash_ahead_v1(integer)', 'public.save_planned_bill_v1(uuid, text, numeric, date, integer, boolean)',
        'public.settle_bill_v1(text, numeric, date, text)', 'public.undo_bill_settlement_v1(text)']) f)
  and (select not bool_or(has_function_privilege('authenticated', f::regprocedure, 'execute'))
      from unnest(array['public.cash_ahead_internal(uuid, integer, timestamptz)', 'public.funds_now_internal(uuid, timestamptz)',
        'public.bills_ahead_internal(uuid, date, timestamptz)', 'public.contribution_account_internal(uuid)',
        'public.agent_today_bills_internal(uuid, uuid, timestamptz)']) f)
  then 1 else 0 end as permisos;

select 1 / case when pg_get_functiondef('public.agent_today_list_internal(uuid, uuid, timestamptz)'::regprocedure) like '%''cash'', ''bills''%'
    and pg_get_functiondef('public.agent_today_line_internal(text, jsonb, timestamptz, text)'::regprocedure) like '%no aparece pagado%'
  then 1 else 0 end as hoy_trae_los_pagos;

select 1 / case when pg_get_functiondef('public.generate_f29_from_accounting_internal(uuid, integer, integer)'::regprocedure) like '%vat_months_internal%'
  then 1 else 0 end as el_f29_usa_la_misma_cuenta;

-- En cada taller con ventas, lo que queda una semana sale de la anterior, más lo
-- que entra, menos lo que sale.
with shops as (
  select distinct payment.tenant_id from public.sales_payments payment where payment.date > now() - interval '60 days' limit 5
), ahead as materialized (
  select shops.tenant_id, public.cash_ahead_internal(shops.tenant_id, 6, now()) as j from shops
), weeks as (
  select ahead.tenant_id, w.n, (w.week->>'balance')::bigint as balance,
         coalesce(lag((w.week->>'balance')::bigint) over (partition by ahead.tenant_id order by w.n), (ahead.j->>'total')::bigint)
           + (w.week->>'income')::bigint - (w.week->>'others')::bigint - (w.week->>'bills')::bigint as adds_up
    from ahead cross join lateral jsonb_array_elements(ahead.j->'weeks') with ordinality w(week, n)
)
select 1 / case when (select bool_and(abs(weeks.balance - weeks.adds_up) <= 3) from weeks)
    and (select count(*) from weeks) = 6 * (select count(*) from ahead)
    and (select bool_and((ahead.j->>'budget')::bigint >= 0) from ahead)
  then 1 else 0 end as cada_semana_suma;
