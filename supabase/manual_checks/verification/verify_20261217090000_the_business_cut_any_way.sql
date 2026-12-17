-- El negocio, cortado por donde haga falta (20261217090000).
select 1 / case when (select string_agg(p.proname || ': ' || r, ', ' order by p.proname, r)
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'public'
     cross join unnest(array['anon', 'authenticated', 'service_role']) r
     where (p.proname like 'business\_%cut%' or p.proname = 'assistant_cut_business_v1') and has_function_privilege(r, p.oid, 'execute'))
    = 'assistant_cut_business_v1: authenticated, business_cut_v1: authenticated'
  then 1 else 0 end as two_doors;
select 1 / case when (select risk || ' ' || policy_decision || ' ' || max_result_count
      from assistant_runtime.assistant_tool_receipt_contract_internal_v1('cut_business')) = 'read allowed 62'
  then 1 else 0 end as receipt_known;
-- En cada taller, lo vendido en noventa días es el total de sus facturas, se
-- corte como se corte, y lo cobrado es la suma de sus pagos.
select 1 / case when not exists (
    select 1 from public.tenants t
     cross join lateral (select public.workshop_time_zone_internal(t.id) as zone) z
     cross join lateral (select (now() at time zone z.zone)::date as today) d
     cross join unnest(array['category', 'month', 'hour', 'customer']) by
     cross join lateral public.business_cut_internal(t.id, 'sold', by, null, d.today - 89, d.today, '[]', 'none', 62, now()) c
     where t.is_active
       and ((c->>'total')::numeric <> coalesce((
              select round(sum(i.total)) from public.sales_invoices i
               where i.tenant_id = t.id and i.voided_at is null and (i.date at time zone z.zone)::date between d.today - 89 and d.today
                 and lower(coalesce(i.status, '')) not in ('draft', 'borrador', 'cancelled', 'canceled', 'cancelado', 'cancelada', 'anulado', 'anulada')), 0)
         or abs((select coalesce(sum((r->>'value')::numeric), 0) from jsonb_array_elements(c->'rows') r) + (c->>'restValue')::numeric - (c->>'total')::numeric) > 62))
  then 1 else 0 end as every_cut_adds_up;
-- Y las partes de cada mes suman su resultado.
select 1 / case when not exists (
    select 1 from public.tenants t
     cross join lateral (select (now() at time zone public.workshop_time_zone_internal(t.id))::date as today) d
     cross join lateral jsonb_array_elements(public.business_cut_internal(t.id, 'result', 'month', null, d.today - 150, d.today, '[]', 'none', 12, now())->'rows') m
     cross join lateral (select to_date((m->>'key') || '-01', 'YYYY-MM-DD') as first) f
     cross join lateral public.business_cut_internal(t.id, 'result', 'part', null, f.first, (f.first + interval '1 month')::date - 1, '[]', 'none', 12, now()) p
     where t.is_active and abs((select sum((r->>'value')::numeric) from jsonb_array_elements(p->'rows') r) - (m->>'value')::numeric) > 5)
  then 1 else 0 end as each_month_adds_up;
-- Un mes se abre también en días, aunque el gráfico cubra medio año.
select 1 / case when (
    select string_agg(tab->>'by', ' ' order by n)
      from jsonb_array_elements(public.business_cut_into_internal('{"measure":"sold","by":"month","start":"2026-06-01","end":"2026-11-30"}', '{"key":"2026-09"}', null)->'tabs')
           with ordinality x(tab, n)) = 'category day product customer record'
  then 1 else 0 end as a_month_opens_in_days;
