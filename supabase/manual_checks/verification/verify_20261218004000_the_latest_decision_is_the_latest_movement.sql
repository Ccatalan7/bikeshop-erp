-- Las decisiones anteriores van por la fecha del movimiento (20261218004000).
select 1 / case when pg_get_functiondef('public.get_bank_reconciliation_candidates_v2(uuid,date,date)'::regprocedure)
    like '%order by statement_row.booking_date desc, decision.decided_at desc%' then 1 else 0 end as por_la_fecha_del_movimiento;

select 1 / case when has_function_privilege('authenticated', 'public.get_bank_reconciliation_candidates_v2(uuid,date,date)', 'execute')
    and not has_function_privilege('anon', 'public.get_bank_reconciliation_candidates_v2(uuid,date,date)', 'execute')
  then 1 else 0 end as la_usa_solo_la_app;
