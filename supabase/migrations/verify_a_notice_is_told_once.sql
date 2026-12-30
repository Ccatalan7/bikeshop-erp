-- Falla antes de 20261231191000 y pasa después, con los avisos de verdad.
with sent as (
  select n.tenant_id, count(distinct (n.job_id, n.kind, n.occurrence)) as notices, array_agg(distinct n.job_id) as jobs
    from public.workshop_customer_notices n
    join public.mechanic_jobs j on j.id = n.job_id and j.tenant_id = n.tenant_id
   where n.state = 'sent' and n.sent_at is not null group by n.tenant_id
), told as (
  select s.notices, (select count(*) from public.change_events_job_internal(s.tenant_id, s.jobs) e where e.aspect = 'notice') as rows
    from sent s
)
select 1/(case when bool_and(t.notices = t.rows) is not false then 1 else 0 end) as un_aviso_una_fila from told t;
-- Ninguna factura reciente se lee pagada antes de creada.
with recent as (
  select i.tenant_id, i.id from public.sales_invoices i order by i.created_at desc limit 200
), told as (
  select e.record_id, min(e.at) filter (where e.aspect = 'created') as born, min(e.at) filter (where e.aspect = 'payment' and e.what = 'paid') as paid
    from (select r.tenant_id, array_agg(r.id) as ids from recent r group by 1) g
    cross join lateral public.change_events_invoice_internal(g.tenant_id, g.ids) e group by 1
)
select 1/(case when count(*) filter (where t.paid < t.born) = 0 then 1 else 0 end) as creada_antes_del_pago from told t;
select 1/(case when position('(p.aspect = ''created'')' in pg_get_functiondef('public.change_history_v1(text,text,timestamptz,integer)'::regprocedure)) > 0
                and position('i.total' in pg_get_functiondef('public.change_events_order_internal(uuid,uuid[])'::regprocedure)) > 0
               then 1 else 0 end) as creada_al_final_y_el_monto;
select 1/(case when has_function_privilege('authenticated', 'public.change_history_v1(text,text,timestamptz,integer)', 'execute')
                and not has_function_privilege('anon', 'public.change_history_v1(text,text,timestamptz,integer)', 'execute')
                and not has_function_privilege('authenticated', 'public.change_events_job_internal(uuid,uuid[])', 'execute')
               then 1 else 0 end) as con_sus_permisos;
