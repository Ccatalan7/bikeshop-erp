-- Read-back of 20261202200000. Fails before the migration and passes after:
-- * the quote notice can go out as taller_presupuesto_pdf_v3 with
--   review_quote, only where company_settings switches it on;
-- * «Revisar y aprobar» and «Todavía no» are actions the database applies,
--   and the summary card approves the template card too;
-- * the replies carry the approved texts;
-- * the new helpers are closed and the action stays service-only.

select 1 / (case when
  position('taller_presupuesto_pdf_v3' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
  and position('workshop_quote_review_step_internal' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
  and position('then ''review_quote'' else ''approve_quote'' end' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
then 1 else 0 end) as aviso_v3_con_revisar;

select 1 / (case when
  position('''review_quote'', ''defer_quote''' in pg_get_functiondef(
    'public.apply_whatsapp_job_action(uuid,text,text,jsonb,text,bigint)'::regprocedure)) > 0
  and position('whatsapp_quote_confirmation_internal' in pg_get_functiondef(
    'public.apply_whatsapp_job_action(uuid,text,text,jsonb,text,bigint)'::regprocedure)) > 0
  and position('parent_card_message_id' in pg_get_functiondef(
    'public.apply_whatsapp_job_action(uuid,text,text,jsonb,text,bigint)'::regprocedure)) > 0
then 1 else 0 end) as accion_en_dos_toques;

select 1 / (case when
  position('quedó aprobado el presupuesto de %s' in pg_get_functiondef(
    'public.whatsapp_card_reply_internal(uuid,uuid,uuid,text,uuid,text,text)'::regprocedure)) > 0
  and position('El presupuesto queda guardado tal cual' in pg_get_functiondef(
    'public.whatsapp_card_reply_internal(uuid,uuid,uuid,text,uuid,text,text)'::regprocedure)) > 0
  and position('quote_confirmation' in pg_get_functiondef(
    'public.whatsapp_card_question_reply_v1()'::regprocedure)) > 0
then 1 else 0 end) as respuestas_aprobadas;

-- Without the setting nobody gets it: the test number is set after the deploy.
select 1 / (case when
  not public.workshop_quote_review_step_internal('00000000-0000-4000-8000-000000000000', '56900000000')
then 1 else 0 end) as apagado_sin_clave;

select 1 / (case when
  not has_function_privilege('authenticated', 'public.whatsapp_quote_confirmation_internal(uuid,uuid,uuid,text,uuid,uuid,text)', 'EXECUTE')
  and not has_function_privilege('service_role', 'public.whatsapp_quote_confirmation_internal(uuid,uuid,uuid,text,uuid,uuid,text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.workshop_quote_review_step_internal(uuid,text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.workshop_quote_review_summary_internal(public.mechanic_jobs,text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)', 'EXECUTE')
  and has_function_privilege('service_role', 'public.apply_whatsapp_job_action(uuid,text,text,jsonb,text,bigint)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.apply_whatsapp_job_action(uuid,text,text,jsonb,text,bigint)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.apply_whatsapp_job_action(uuid,text,text,jsonb,text,bigint)', 'EXECUTE')
then 1 else 0 end) as permisos_cerrados;
