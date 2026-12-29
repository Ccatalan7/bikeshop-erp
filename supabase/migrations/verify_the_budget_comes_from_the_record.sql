-- Comprobación de 20261230160000: cada línea se divide por cero si no se cumple.
select 1 / (not has_function_privilege('authenticated', 'public.purchase_month_internal(uuid, timestamptz)', 'execute')
            and not has_function_privilege('anon', 'public.purchase_month_internal(uuid, timestamptz)', 'execute')
            and not has_function_privilege('authenticated', 'public.purchases_on_order_internal(uuid)', 'execute')
            and has_function_privilege('authenticated', 'public.purchase_budget_v1()', 'execute')
            and not has_function_privilege('anon', 'public.purchase_budget_v1()', 'execute'))::integer as one_door;
select 1 / (select bool_and((m->>'left')::bigint = (m->>'budget')::bigint - (m->>'bought')::bigint - (m->>'ordered')::bigint
                            and (m->>'share')::numeric between 1 and 90)
              from public.tenants t cross join lateral (select public.purchase_month_internal(t.id) as m) month
             where t.is_active and m ? 'budget')::integer as what_is_left_adds_up;
select 1 / (select bool_and((a->>'budget')::bigint = (a#>>'{month,week}')::bigint)
              from public.tenants t cross join lateral (select public.cash_ahead_internal(t.id) as a) ahead
             where t.is_active and a ? 'month')::integer as the_page_buys_at_that_pace;
