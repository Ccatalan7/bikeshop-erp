-- Una cartola sin movimientos se guarda como leída y una conciliación acepta
-- más de 24 (20261218002000).
select 1 / case when pg_get_functiondef('public.save_bank_statement_import_v1(text,text,text,uuid,jsonb,jsonb)'::regprocedure)
    like '%opening_balance%' then 1 else 0 end as guarda_la_que_cierra_como_abrio;

select 1 / case when pg_get_functiondef('public.open_bank_reconciliation_session_v1(uuid,uuid[])'::regprocedure)
    like '%between 1 and 200%' then 1 else 0 end as caben_todas;

select 1 / case when has_function_privilege('authenticated', 'public.save_bank_statement_import_v1(text,text,text,uuid,jsonb,jsonb)', 'execute')
    and has_function_privilege('authenticated', 'public.open_bank_reconciliation_session_v1(uuid,uuid[])', 'execute')
    and not has_function_privilege('anon', 'public.save_bank_statement_import_v1(text,text,text,uuid,jsonb,jsonb)', 'execute')
    and not has_function_privilege('anon', 'public.open_bank_reconciliation_session_v1(uuid,uuid[])', 'execute')
  then 1 else 0 end as la_usa_sólo_la_app;

select 1 / case when not exists (
    select 1 from public.bank_statement_imports imported
     where imported.status = 'reconciled'
       and exists (select 1 from public.bank_statement_rows statement_row where statement_row.import_id = imported.id)
       and not exists (select 1 from public.bank_reconciliation_row_decisions decision where decision.import_id = imported.id))
  then 1 else 0 end as ninguna_conciliada_sin_decidir;
