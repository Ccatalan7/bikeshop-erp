-- Lo que quedó sin hacer no es deuda (20261217130000).
select 1 / case when not exists (
    select 1 from unnest(array['agent_today_pending_internal(uuid,uuid[])', 'agent_today_line_internal(text,jsonb,timestamptz,text)']) f
     cross join unnest(array['anon', 'authenticated', 'service_role']) r
     where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
  then 1 else 0 end as still_internal;
select 1 / case when public.agent_today_line_internal('job_pickup', '{
    "customer": {"name": "Persona Retira"}, "job": {"number": "PG-1", "balance": 52000},
    "pending": {"count": 2, "total": 36000, "lines": [
      {"name": "Cadena", "total": 16000, "reason": "Gastada al 60 %", "told": true}, {"name": "Centrado de rueda", "total": 20000, "told": false}]}}',
    now(), 'America/Santiago')
  = 'Persona retira su bicicleta · PG-1 · debe $52.000 · quedó sin hacer: Cadena (Gastada al 60 %), Centrado de rueda, costaría $36.000'
  then 1 else 0 end as the_debt_and_the_undone_apart;
-- En cada taller, lo que tiene un motivo va antes que lo que no.
select 1 / case when not exists (
    select 1 from public.tenants t
     cross join lateral jsonb_array_elements(public.agent_today_rows_internal(t.id, null, now())) r(item)
     cross join lateral jsonb_array_elements(coalesce(r.item#>'{data,pending,lines}', '[]')) with ordinality a(line, n)
     cross join lateral jsonb_array_elements(coalesce(r.item#>'{data,pending,lines}', '[]')) with ordinality b(line, n)
     where t.is_active and a.n < b.n and not a.line ? 'reason' and b.line ? 'reason')
  then 1 else 0 end as what_has_a_reason_goes_first;
