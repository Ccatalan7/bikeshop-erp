-- Read-back de 20261205003000_problem_reports.
select 1 / (case when to_regclass('public.problem_reports') is not null
  and (select relrowsecurity from pg_class where oid = 'public.problem_reports'::regclass)
then 1 else 0 end) as la_tabla_existe_con_rls;

select 1 / (case when has_table_privilege('authenticated', 'public.problem_reports', 'select')
  and not has_table_privilege('authenticated', 'public.problem_reports', 'insert')
  and not has_table_privilege('authenticated', 'public.problem_reports', 'update')
  and not has_table_privilege('authenticated', 'public.problem_reports', 'delete')
  and not has_table_privilege('anon', 'public.problem_reports', 'select')
then 1 else 0 end) as la_app_solo_lee;

select 1 / (case when pg_get_constraintdef((
  select oid from pg_constraint where conname = 'assistant_approvals_action_name_check'
)) like '%create_problem_report%' then 1 else 0 end) as la_aprobacion_conoce_el_reporte;

select 1 / (case when public.assistant_cards_valid_v1(jsonb_build_array(jsonb_build_object(
  'kind', 'problem_report_preview', 'title', 'Nada pide la fecha de entrega',
  'destination', 'problem_reports', 'chips', jsonb_build_array('16 de 19 sin fecha'),
  'description', 'Después del diagnóstico nada pide poner la fecha de entrega.',
  'approvalRef', jsonb_build_object('id', gen_random_uuid(), 'action', 'create_problem_report',
    'state', 'pending', 'expiresAt', '2026-12-05T01:00:00.000000Z')
))) and public.assistant_cards_valid_v1(jsonb_build_array(jsonb_build_object(
  'kind', 'problem_report', 'title', 'Reporte 1', 'destination', 'problem_reports',
  'chips', '[]'::jsonb,
  'entityRef', jsonb_build_object('kind', 'problemReport', 'id', gen_random_uuid())
))) and not public.assistant_cards_valid_v1(jsonb_build_array(jsonb_build_object(
  'kind', 'problem_report_preview', 'title', 'x', 'destination', 'problem_reports',
  'chips', '[]'::jsonb,
  'approvalRef', jsonb_build_object('id', gen_random_uuid(), 'action', 'create_task',
    'state', 'pending', 'expiresAt', '2026-12-05T01:00:00.000000Z')
))) and public.assistant_cards_valid_v1(jsonb_build_array(jsonb_build_object(
  'kind', 'task', 'title', 'Una tarea', 'destination', 'tasks', 'chips', '[]'::jsonb
))) then 1 else 0 end) as las_tarjetas_nuevas_valen_y_las_viejas_siguen;

select 1 / (case when (
  select count(*) from assistant_runtime.assistant_tool_receipt_contract_internal_v1('prepare_problem_report')
  where risk = 'draft' and policy_decision = 'approval_required'
) = 1 and (
  select count(*) from assistant_runtime.assistant_tool_receipt_contract_internal_v1('prepare_task')
) = 1 then 1 else 0 end) as el_recibo_conoce_la_herramienta;

select 1 / (case when pg_get_functiondef('public.assistant_apply_approval_v2(uuid,text,uuid)'::regprocedure)
  like '%assistant_apply_problem_report_approval_v1%'
  and has_function_privilege('authenticated', 'public.assistant_apply_approval_v2(uuid,text,uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.assistant_apply_problem_report_approval_v1(uuid,text,uuid)', 'execute')
  and has_function_privilege('authenticated', 'public.assistant_prepare_problem_report_v1(text,text,text,jsonb,jsonb,uuid,integer,text,text)', 'execute')
  and has_function_privilege('authenticated', 'public.problem_report_feedback_v1(uuid,text,text)', 'execute')
  and not has_function_privilege('authenticated', 'private.problem_report_claim_v1(uuid,text,integer)', 'execute')
  and not has_function_privilege('service_role', 'private.problem_report_finish_v1(uuid,uuid,text,text,text,text)', 'execute')
then 1 else 0 end) as cada_funcion_tiene_su_dueno;

select 1 / (case when (
  select count(*) from pg_trigger
  where tgrelid = 'public.problem_reports'::regclass and not tgisinternal
    and tgname in ('table_changes_broadcast_insert', 'table_changes_broadcast_update',
      'table_changes_broadcast_delete', 'problem_reports_wake_insert',
      'problem_reports_wake_update', 'problem_reports_updated_at')
) = 6 then 1 else 0 end) as los_avisos_estan_puestos;

select 1 / (case when private.problem_report_draft_valid(jsonb_build_object(
  'kind', 'broken', 'title', 'Nada pide la fecha', 'statement', 'Después del diagnóstico nada pide la fecha.',
  'evidence', jsonb_build_array('16 de 19 sin fecha'),
  'context', jsonb_build_object('screen', 'Taller › Calendario', 'route', '/bikeshop/calendar',
    'appVersion', '1.0.74+613', 'platform', 'macos')
)) and not private.problem_report_draft_valid(jsonb_build_object(
  'kind', 'broken', 'title', 'Nada pide la fecha', 'statement', 'Después del diagnóstico nada pide la fecha.',
  'evidence', jsonb_build_array('16 de 19 sin fecha'),
  'context', jsonb_build_object('screen', 'Taller', 'route', 'sin barra', 'appVersion', '1.0.74', 'platform', 'macos')
)) then 1 else 0 end) as el_borrador_se_valida;
