-- El asistente sabe si el negocio gana o pierde (20261217070000).
select 1 / case when (select string_agg(f || ': ' || r, ', ' order by f, r)
      from unnest(array['business_result_internal(uuid,integer,timestamptz)', 'assistant_business_result_v1(integer)']) f
     cross join unnest(array['anon', 'authenticated', 'service_role']) r
     where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
    = 'assistant_business_result_v1(integer): authenticated'
  then 1 else 0 end as only_one_door;
select 1 / case when (select risk || ' ' || policy_decision || ' ' || max_result_count
      from assistant_runtime.assistant_tool_receipt_contract_internal_v1('analyze_business_result')) = 'read allowed 6'
  then 1 else 0 end as receipt_known;
-- En cada taller, el resultado de cada mes es la suma de sus partes y lo que
-- vendió calza con los libros.
select 1 / case when not exists (
    select 1 from public.tenants t
     cross join lateral jsonb_array_elements(public.business_result_internal(t.id, 4, now())->'months') m
     where t.is_active
       and (abs((m->>'netSales')::numeric - (m->>'goodsCost')::numeric - (m->>'rent')::numeric - (m->>'wages')::numeric
                - (m->>'otherExpenses')::numeric - (m->>'result')::numeric) > 5
         or abs((m->>'netSales')::numeric - coalesce((
              select sum(l.credit_amount - l.debit_amount) from public.journal_lines l
                join public.journal_entries e on e.id = l.entry_id and e.tenant_id = l.tenant_id
                join public.accounts a on a.id = l.account_id and a.tenant_id = l.tenant_id
               where l.tenant_id = t.id and lower(e.status) = 'posted' and a.category = 'operatingIncome' and a.type in ('income', 'expense')
                 and to_char(e.entry_date, 'YYYY-MM') = m->>'month' and e.entry_date <= (now() at time zone coalesce(nullif(btrim(t.timezone), ''), 'America/Santiago'))::date), 0)) > 1))
  then 1 else 0 end as each_month_adds_up;
