-- Qué cartola del correo está importada, y que un movimiento que otra cartola ya
-- trajo no se contabilice dos veces (20261218000000).
select 1 / case when to_regprocedure('public.mail_statement_until_internal(text,timestamptz)') is not null
    and to_regprocedure('public.bank_statement_row_repeat_internal(uuid,uuid)') is not null
    and not has_function_privilege('authenticated', 'public.bank_statement_row_repeat_internal(uuid,uuid)', 'execute')
    and not has_function_privilege('anon', 'public.bank_statement_row_repeat_internal(uuid,uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.mail_statement_until_internal(text,timestamptz)', 'execute')
    and not has_function_privilege('authenticated',
      'public.apply_bank_reconciliation_actions_without_terminal_settlements(uuid,bigint,text,jsonb)', 'execute')
    and has_function_privilege('authenticated', 'public.get_bank_reconciliation_candidates_v2(uuid,date,date)', 'execute')
    and has_function_privilege('authenticated',
      'public.save_bank_statement_import_v1(text,text,text,uuid,jsonb,jsonb)', 'execute')
  then 1 else 0 end as permisos;

select 1 / case when pg_get_functiondef('public.apply_bank_reconciliation_actions_without_terminal_settlements(uuid,bigint,text,jsonb)'::regprocedure)
      like '%bank_statement_row_repeat_internal%'
    and pg_get_functiondef('public.get_bank_reconciliation_candidates_v2(uuid,date,date)'::regprocedure) like '%''mailed''%'
    and pg_get_functiondef('public.save_bank_statement_import_v1(text,text,text,uuid,jsonb,jsonb)'::regprocedure)
      like '%A better reading of the same file%'
    and pg_get_functiondef('public.mail_message_state_parts_internal(uuid)'::regprocedure)
      like '%mail_statement_until_internal%'
  then 1 else 0 end as reglas_nuevas;
