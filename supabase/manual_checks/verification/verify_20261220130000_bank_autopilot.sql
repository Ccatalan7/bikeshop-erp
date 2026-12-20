-- Lectura de control de 20261220130000. Una función ausente, un cuerpo
-- distinto o un permiso de ejecución de más hacen fallar la comprobación.
-- Sin huella van las que comparten otros módulos. Se comprueba qué hacen.
with expected(signature,digest,staff,worker) as (values
    ('private.apply_bank_reconciliation_actions_without_terminal_settlements(uuid,uuid,uuid,bigint,text,jsonb)','5334f47a9614ac91a03665f86842374c',false,false),
    ('public.agent_today_bank_internal(uuid,uuid,timestamp with time zone)','8498e60e775fd22d6c1fa3194936d265',false,false),
    ('public.agent_today_line_internal(text,jsonb,timestamp with time zone,text)',null,false,false),
    ('public.agent_today_list_internal(uuid,uuid,timestamp with time zone)',null,false,false),
    ('public.agent_today_title_internal(text,jsonb)',null,false,false),
    ('public.agent_today_v1()',null,true,false),
    ('public.answer_bank_question_v1(uuid,integer,text,text)','279641b04ca515c69be970c095f42728',true,false),
    ('public.apply_bank_autopilot_v1(uuid,uuid,text,jsonb,text)','72a54a7c38ada20b0092f9d7d8e7e3f6',false,true),
    ('public.apply_bank_reconciliation_actions_without_terminal_settlements(uuid,bigint,text,jsonb)','23733dd821e9c97aadc37134160e8c54',false,false),
    ('public.bank_accept_commission_internal(uuid,uuid,uuid,text)','aed04f8faaa0c7f787ca37a12b09d5b7',false,false),
    ('public.bank_actions_internal(uuid,uuid,jsonb)','5d1d27657cd694e3faf970d0862d56cf',false,false),
    ('public.bank_actor_internal()','fea81855262bf54de99fa743ea6bfcec',false,false),
    ('public.bank_assert_action_internal(uuid,uuid,jsonb)','47d1ab775d15e88b564a66487ec6b40b',false,false),
    ('public.bank_busy_internal(uuid,uuid)','a73c42f2c82e9c134f6fffa9d679779f',false,false),
    ('public.bank_candidates_base_internal(uuid,uuid,uuid,date,date)','bea665dd16b2e3c2e570053cba981643',false,false),
    ('public.bank_candidates_expenses_internal(uuid,uuid,uuid,date,date)','28adab5d19374ade5f9941a191a98e65',false,false),
    ('public.bank_candidates_internal(uuid,uuid,uuid,date,date)','8a5f57018a64a683d19b81c3551b719e',false,false),
    ('public.bank_candidates_terminal_internal(uuid,uuid,uuid,date,date)','d491347c4bf875d1123c6fae54a1220c',false,false),
    ('public.bank_clearing_internal(uuid,uuid)','e68567ca706e2bdef43ce91be7eca82e',false,false),
    ('public.bank_clock_internal()','456d08056efbc8bd774b6445a0ade9c1',false,false),
    ('public.bank_commissions_internal(uuid)','2642988065a6a934fe3d9767ec0970b5',false,false),
    ('public.bank_descriptor_internal(text)','d8dcfeddf725f7d4afe2980d9bf109c1',false,false),
    ('public.bank_digest_internal(jsonb)','c13b77328b6b82fd43d09968903df38d',false,false),
    ('public.bank_dispatch_internal(uuid)','2c3246d210f120590b60a7fd5ce74597',false,false),
    ('public.bank_drafted_internal(uuid,bank_statement_rows)','b9c5bc2e51f09d348346d4b8282e2351',false,false),
    ('public.bank_enabled_internal()','40f763d1ca5022e983629964fdc71472',false,false),
    ('public.bank_execute_internal(bank_autopilot_jobs,uuid,jsonb,jsonb)','714620a9bda2c2d1383cb40a05b47b0b',false,false),
    ('public.bank_facts_internal(uuid,uuid)','1ca3fc25fe01d1745b1e6f669ea346fb',false,false),
    ('public.bank_finish_internal(bank_autopilot_jobs,text,interval)','2f198aba9e9b2f13db462131ccd7a14d',false,false),
    ('public.bank_held_internal(uuid,uuid,bank_statement_rows)','080b9f8c5c8b6cd8c177ce849ffb6414',false,false),
    ('public.bank_import_internal(bank_autopilot_jobs,jsonb)','4a2a5e4c36f5bc762459ba1117e679c1',false,false),
    ('public.bank_lease_internal(uuid,uuid)','07c1eb6ec37f820f5b72c8834cb71093',false,false),
    ('public.bank_lock_internal(uuid)','4a228e694f4c37dd3dbf28bd3cd97ac1',false,false),
    ('public.bank_mail_internal()','e1762fa177168728f4c8a042e158d52f',false,false),
    ('public.bank_mode_internal(uuid)','0f2bd1d51ff1bc2416c8cca328870622',false,false),
    ('public.bank_open_internal(uuid,uuid,uuid,uuid[])','d7dca0d135eab607b336d78d6c57de32',false,false),
    ('public.bank_pattern_internal(text,text)','ab691f43b3184a7d9144621fc7b517ab',false,false),
    ('public.bank_periods_internal(uuid,uuid)','334613034620994044bbe03b746b421d',false,false),
    ('public.bank_prepare_internal(bank_autopilot_jobs)','1ea30c15128bcfd8080e206de5071003',false,false),
    ('public.bank_public_question_internal(bank_questions)','ac0039b35565870dad19c1a9e7dd6a92',false,false),
    ('public.bank_questions_internal(uuid)','815b50540460ab4fa458167935a5810d',false,false),
    ('public.bank_reconciliation_can_undo_internal(bank_reconciliation_row_decisions)','31d5a00ff3f449c30559cd77cbb2832b',false,false),
    ('public.bank_reconciliation_target_snapshot(uuid,uuid,text,uuid)','e19ff8fc8d711f56a0b23bdad200c796',false,false),
    ('public.bank_request_look_internal(uuid,uuid,text)','d92488cb1ce92b7c833ae8cd4e436d23',false,false),
    ('public.bank_reverse_journal_internal(uuid,uuid,text,text)','df54049cb19344202cef061ff3914054',false,false),
    ('public.bank_rule_changed_internal()','47039e34ccfea477fb0114e801c424b8',false,false),
    ('public.bank_save_internal(uuid,uuid,text,text,text,uuid,jsonb,jsonb)','97b057dab991dcc2f23f623df37d3947',false,false),
    ('public.bank_setting_internal()','6fe3e97e2bfa2fcd3814a5e822aa5e8a',false,false),
    ('public.bank_started_internal()','3b1922c63e2ae0a795cefcf55d1cab0b',false,false),
    ('public.bank_statement_row_repeat_internal(uuid,uuid)','8fe51caea24e0e91c28fbb3fd800b87c',false,true),
    ('public.bank_statement_valid_internal(jsonb)','0ca58b6ad7bedf9a31635a2926939cb2',false,false),
    ('public.bank_target_live_internal(uuid,text,uuid)','905ec55881911d389ee853b79bd524ef',false,false),
    ('public.bank_undo_immutable_internal()','bfbcd83edffd1daa4bd0a5d06a504600',false,false),
    ('public.bank_undone_internal(uuid,uuid,bank_statement_rows)','e25354df82afaf1523b00a1f0dfcf6a0',false,false),
    ('public.bank_same_amount_internal(uuid,uuid,numeric[])','5886c19696423e0da762d385babb946a',false,false),
    ('public.bank_watch_internal(uuid,uuid)','f8e1c02e8e57c081d4746571fc5775cc',false,false),
    ('public.check_bank_statement_v1(uuid)','098e1f181d244e7df3b328eaee95727c',true,false),
    ('public.claim_bank_autopilot_v1(uuid,text)','b819a50701f9a920ab1e88650392aaf0',false,true),
    ('public.delete_bank_reconciliation_rule_v1(uuid)','72db01971ea2ffb2c9743fb0072d7ade',true,false),
    ('public.fail_bank_autopilot_v1(uuid,uuid,text)','0a1c5711695bab8baa16e5569b54cb8f',false,true),
    ('public.get_bank_autopilot_facts_v1(uuid)','0a6e2df7b99eec4dc6b5ce0714fbb0b4',true,false),
    ('public.get_bank_autopilot_v1(uuid[])','0407144716b65f69501e1f9bed41c033',true,false),
    ('public.get_bank_reconciliation_candidates_v1(uuid,date,date)','8b5a679b88db39af7b49d9e64068f8ea',true,true),
    ('public.get_bank_reconciliation_candidates_v2(uuid,date,date)','98464005bf0958d543dcf79ae8bda41f',true,true),
    ('public.get_bank_reconciliation_candidates_without_legacy_expenses(uuid,date,date)','b5d4a1f1c05ba1bdd447cfe9b9abdd33',false,false),
    ('public.get_bank_reconciliation_candidates_without_terminal_profiles(uuid,date,date)','334edef85d16867f35a33b09db45fd57',false,false),
    ('public.get_bank_statement_check_v1(uuid)','4dc41d76ae5597fb3fac43dd6ac5b863',true,false),
    ('public.open_bank_reconciliation_session_v1(uuid,uuid[])','ef4346df37037e3eaba668df03dcf9d1',true,false),
    ('public.read_bank_autopilot_v1(uuid,uuid,jsonb)','adc39408b48580845e3664525713c5bb',false,true),
    ('public.save_bank_reconciliation_rule_v1(text,text,text,uuid,text)','4b71a94423ade49d5305ce28204904ba',true,false),
    ('public.save_bank_reconciliation_session_draft_v1(uuid,bigint,jsonb)','65a2587724a61a9bda053701e356e413',true,false),
    ('public.save_bank_statement_import_v1(text,text,text,uuid,jsonb,jsonb)','03c0aae0c3c6e2f3e856da6328d29191',true,true),
    ('public.undo_bank_reconciliation_v1(uuid,text,text)','5e6100b78011428f0220be3eefd0917a',true,false),
    ('public.workshop_backup_policy_internal()',null,false,false)
), installed as (
  select e.*,p.oid,p.prosrc from expected e left join pg_proc p on p.oid=to_regprocedure(e.signature)
), sealed(rel) as (values
    ('public.bank_autopilot_runtime'),('public.bank_mail_seen'),('public.bank_autopilot_jobs'),('public.bank_autopilot_looks'),('public.bank_questions'),
    ('public.bank_answers'),('public.bank_watch'),('public.bank_reconciliation_undos')
)
select 1 / ((
  not exists(select from installed i where i.oid is null or md5(i.prosrc)<>i.digest
    or has_function_privilege('anon',i.oid,'EXECUTE')
    or has_function_privilege('authenticated',i.oid,'EXECUTE') is distinct from i.staff
    or has_function_privilege('service_role',i.oid,'EXECUTE') is distinct from i.worker)
  and not exists (select from sealed s left join pg_class c on c.oid=to_regclass(s.rel)
    where not coalesce(c.relrowsecurity,false) or exists (select from
      unnest(array['anon','authenticated','service_role']) r
      where has_table_privilege(r,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE')))
  and not has_function_privilege('authenticated',
    'public.apply_bank_reconciliation_v1(uuid,bigint,text,jsonb,jsonb)','EXECUTE')
  and exists(select from pg_trigger where tgname='bank_started' and tgrelid='public.bank_autopilot_looks'::regclass and tgenabled='O')
  and exists(select from public.bank_autopilot_runtime where singleton)
  and exists(select from pg_trigger where tgname='bank_mail' and tgrelid='public.mail_messages'::regclass and tgenabled='O')
  and exists(select from pg_trigger where tgname='bank_accounting_setting'
    and tgrelid='public.company_settings'::regclass and tgenabled='O')
  and exists(select from pg_trigger where tgname='bank_rule_changed'
    and tgrelid='public.bank_reconciliation_rules'::regclass and tgenabled='O')
  and exists(select from cron.job where jobname='vinabike_bank_autopilot' and schedule='*/5 * * * *'
    and command='select public.bank_clock_internal()')
  and (select count(*)=5 from pg_constraint where conrelid in (
    'public.bank_statement_imports'::regclass,'public.bank_reconciliation_sessions'::regclass,
    'public.bank_reconciliation_row_decisions'::regclass,'public.bank_reconciliation_allocations'::regclass,
    'public.bank_reconciliation_operations'::regclass) and contype='c' and convalidated
     and pg_get_constraintdef(oid) like '%automatic = (%IS NULL%')
)::integer) as bank_autopilot;

-- Los tres puntos de extensión del libro conservan los guardas de anulación.
with expected(signature,digest) as (values
    ('public.process_expense_change()','f8ab73a7653e2fd048b61183049c8d9d'),
    ('public.complete_expense_row_trace()','14aae4d1a8eb32c213969cfef306ff0d'),
    ('public.apply_bank_reconciliation_actions_v2(uuid,bigint,text,jsonb)','c1393ea99a1026d5973ced32be5b955b')
)
select 1 / ((
  not exists (select from expected e left join pg_proc p on p.oid=to_regprocedure(e.signature)
    where md5(p.prosrc) is distinct from e.digest)
  and exists (select from pg_trigger where tgrelid='public.bank_reconciliation_undos'::regclass
    and tgname='bank_undo_immutable' and tgenabled='O'
    and tgfoid='public.bank_undo_immutable_internal()'::regprocedure)
  and exists (select from pg_index where indexrelid='public.bank_active_terminal_settlement'::regclass
    and indisunique and indisvalid and pg_get_expr(indpred,indrelid)='(reversed_at IS NULL)')
  and exists (select from pg_index where indexrelid='public.bank_reversal_by_original'::regclass and indisvalid)
)::integer) as bank_undo_and_commission;

-- Lo que el banco agrega a las funciones compartidas de «Hoy» y del respaldo.
select 1 / ((
  (select prosrc ~ $re$foreach v_source in array array\[[^]]*, 'bank'\]$re$ from pg_proc
    where oid='public.agent_today_list_internal(uuid,uuid,timestamptz)'::regprocedure)
  and (select position($q$n.kind not in ('bank_closed','bank_question','bank_unread','bank_commission')$q$ in prosrc)>0
    from pg_proc where oid='public.agent_today_v1()'::regprocedure)
  and (select bool_and(public.agent_today_title_internal(k,'{"title":"Banco","detail":"Uno"}')='Banco'
      and public.agent_today_line_internal(k,'{"title":"Banco","detail":"Uno"}',now(),'America/Santiago')='Banco · Uno')
    from unnest(array['bank_closed','bank_question','bank_unread','bank_commission']) k)
  and (select count(*)=6 and bool_and(disposition='exclude') from public.workshop_backup_policy_internal()
    where table_name in ('bank_answers','bank_autopilot_jobs','bank_autopilot_looks','bank_questions',
      'bank_reconciliation_undos','bank_watch'))
  and not exists (select from public.workshop_backup_policy_issues_internal() where table_name like 'bank%')
)::integer) as bank_in_shared_functions;
