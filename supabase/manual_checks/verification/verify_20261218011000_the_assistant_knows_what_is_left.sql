-- El asistente sabe cuánto hay, qué viene y si una compra alcanza (20261218011000).
select 1 / case when (select string_agg(f || ': ' || r, ', ' order by f, r)
      from unnest(array['cash_ahead_spend_internal(jsonb,numeric)', 'assistant_available_funds_v1(numeric)']) f
     cross join unnest(array['anon', 'authenticated', 'service_role']) r
     where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
    = 'assistant_available_funds_v1(numeric): authenticated'
  then 1 else 0 end as only_one_door;
select 1 / case when (select risk || ' ' || policy_decision || ' ' || max_result_count
      from assistant_runtime.assistant_tool_receipt_contract_internal_v1('check_available_funds')) = 'read allowed 1'
  then 1 else 0 end as receipt_known;
-- En cada taller, una compra del monto que queda por semana no puede ser «no
-- alcanza», y lo que deja nunca es más de lo que había.
select 1 / case when not exists (
    select 1 from public.tenants t
     cross join lateral (select public.cash_ahead_internal(t.id, 6, now()) as ahead) a
     cross join lateral (select public.cash_ahead_spend_internal(a.ahead, nullif((a.ahead->>'budget')::numeric, 0)) as spend) s
     where t.is_active and s.spend is not null
       and (s.spend->>'state' = 'short' or coalesce((s.spend->>'per_week')::numeric, 0) > (a.ahead->>'budget')::numeric))
  then 1 else 0 end as a_purchase_is_judged;
