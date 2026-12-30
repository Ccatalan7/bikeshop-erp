select 1 / (case when
  has_function_privilege('authenticated', 'public.transfers_received_v1(date,date,numeric)', 'execute')
  and not has_function_privilege('anon', 'public.transfers_received_v1(date,date,numeric)', 'execute')
  and not has_function_privilege('authenticated', 'public.transfer_bank_day_internal(timestamp without time zone)', 'execute')
  and (select p.provolatile = 's' and p.prosecdef from pg_proc p where p.oid = 'public.transfers_received_v1(date,date,numeric)'::regprocedure)
  and length(obj_description('public.transfers_received_v1(date,date,numeric)'::regprocedure, 'pg_proc')) <= 600
  and public.transfer_bank_day_internal('2026-12-29 13:59') = '2026-12-29'
  and public.transfer_bank_day_internal('2026-12-29 14:00') = '2026-12-30'
  and public.transfer_bank_day_internal('2026-12-30 15:04') = '2027-01-04'
then 1 else 0 end) as transfers_that_arrived_verified;
