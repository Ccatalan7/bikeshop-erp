-- Comprobación de 20261231126000: cada línea se divide por cero si no se cumple.
select 1 / (case when count(*) = 4 and bool_and(has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute') and p.prosecdef)
                 then 1 else 0 end) as cuatro_puertas
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('bill_sheet_v1', 'wages_sheet_v1', 'wages_paid_v1', 'wages_unpaid_v1');
select 1 / (case when count(*) = 3 and not bool_or(has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute')) then 1 else 0 end) as por_dentro
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('wages_people_internal', 'wages_from_today_on_internal', 'wages_paid_json_internal');
-- Lo que se le paga a cada uno suma lo mismo que «Disponible» y la fila de «Hoy», semana por semana.
select 1 / (case when count(*) filter (where asked.amount is distinct from round(owed.amount)) = 0 then 1 else 0 end) as la_misma_cifra
  from public.payroll_vouchers voucher
  join lateral public.wages_owed_internal(voucher.tenant_id, now()) owed on owed.voucher_id = voucher.id
  cross join lateral (select coalesce(sum(person.to_pay), 0) as amount from public.wages_people_internal(voucher.tenant_id, voucher.id) person) asked
 where voucher.status in ('draft', 'confirmed', 'partial') and voucher.period_end < current_date;
