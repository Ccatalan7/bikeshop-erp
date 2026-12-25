-- Sólo lectura. Falla antes de aplicar.
select 1 / (p.prosecdef and p.provolatile = 's'
    and not has_function_privilege('anon', p.oid, 'execute')
    and not has_function_privilege('authenticated', p.oid, 'execute')
    and not has_function_privilege('service_role', p.oid, 'execute'))::integer as the_rate_is_internal
from (select to_regprocedure('public.worked_hour_rate_internal(uuid, uuid, date)') as id) f left join pg_proc p on p.oid = f.id;

select 1 / (count(*) = 3)::integer as the_worked_hour_has_one_price
from pg_proc where pronamespace = 'public'::regnamespace
 and proname in ('business_cut_internal', 'business_result_internal', 'get_strategic_dashboard_metrics')
 and prosrc like '%worked_hour_rate_internal(%';

select 1 / (prosrc like '%employee_advances%' and not has_function_privilege('authenticated', oid, 'execute')
    and not has_function_privilege('service_role', oid, 'execute'))::integer as wages_owed_discount_open_advances
from pg_proc where oid = to_regprocedure('public.wages_owed_internal(uuid, timestamptz)');

-- Con datos reales: nunca más que la nómina ni menos que ella sin todos los anticipos vigentes.
select 1 / (case when bool_and(owed.amount between 0 and voucher.total_amount) is not false then 1 else 0 end) as owed_within_the_payroll
from public.payroll_vouchers voucher
cross join lateral public.wages_owed_internal(voucher.tenant_id, now()) owed
where owed.voucher_id = voucher.id;
