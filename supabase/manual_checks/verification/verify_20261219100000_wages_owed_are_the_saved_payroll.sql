-- Sólo lectura. Los sueldos por pagar salen de la nómina guardada: la regla está puesta, cerrada
-- para las sesiones, y la leen «Disponible», «Hoy» y el asistente.
select 1 / (
    p.prosecdef and p.provolatile = 's' and p.proretset
    and p.proconfig = array['search_path=pg_catalog, public']
    and not has_function_privilege('anon', p.oid, 'execute')
    and not has_function_privilege('authenticated', p.oid, 'execute')
    and not has_function_privilege('service_role', p.oid, 'execute')
  )::integer as wages_owed_is_internal
from pg_proc p
where p.oid = to_regprocedure('public.wages_owed_internal(uuid, timestamptz)');

select 1 / (
    prosrc like '%left join public.wages_owed_internal(p_tenant_id, p_now) owed on owed.week = turn.monday::date%'
    and prosrc not like '%ended.total_amount%'
    and not has_function_privilege('anon', oid, 'execute')
    and not has_function_privilege('authenticated', oid, 'execute')
  )::integer as available_reads_the_saved_payroll
from pg_proc
where oid = to_regprocedure('public.cash_ahead_internal(uuid, integer, timestamptz)');

select 1 / (
    prosrc like '%public.wages_owed_internal(p_tenant_id, p_now) owed%'
    and not has_function_privilege('anon', oid, 'execute')
    and not has_function_privilege('authenticated', oid, 'execute')
  )::integer as today_names_the_wages
from pg_proc
where oid = to_regprocedure('public.agent_today_bills_internal(uuid, uuid, timestamptz)');

select 1 / (
    prosrc like '%Sueldos de la semana%' and not has_function_privilege('anon', oid, 'execute')
  )::integer as the_assistant_says_the_saved_week
from pg_proc
where pronamespace = 'public'::regnamespace and proname = 'assistant_available_funds_v1';

-- Lo que falta de una nómina es lo que dice Nóminas, y una pagada no se debe.
select 1 / (case when count(*) filter (where voucher.status = 'paid' and voucher.paid_at <= now() and owed.amount <> 0) = 0
                  and count(*) filter (where voucher.status = 'draft' and owed.amount <> voucher.total_amount) = 0
             then 1 else 0 end) as owed_matches_the_payroll
from public.payroll_vouchers voucher
join public.tenants tenant on tenant.id = voucher.tenant_id
cross join lateral public.wages_owed_internal(voucher.tenant_id, now()) owed
where owed.voucher_id = voucher.id;
