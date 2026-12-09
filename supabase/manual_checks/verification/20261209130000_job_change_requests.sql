-- Read-back of 20261209130000_job_change_requests.sql (B3.3): «Pedir
-- aprobación» y «Notificar» un cambio después del sí. Plain selects: each
-- 1/(case …) fails when its promise does not hold.

select 1/(case when exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'workshop_customer_notices'
       and column_name = 'details' and data_type = 'jsonb')
  and position('change_approval' in pg_get_constraintdef((
    select oid from pg_constraint where conname = 'workshop_customer_notices_kind'))) > 0
  and position('change_notice' in pg_get_constraintdef((
    select oid from pg_constraint where conname = 'workshop_customer_notices_kind'))) > 0
  and exists (select 1 from pg_constraint where conname = 'workshop_customer_notices_details')
then 1 else 0 end) as el_aviso_guarda_el_cambio;

select 1/(case when has_function_privilege('authenticated',
    'public.request_mechanic_job_change_v1(uuid,text,text,text)'::regprocedure, 'EXECUTE')
  and not has_function_privilege('anon',
    'public.request_mechanic_job_change_v1(uuid,text,text,text)'::regprocedure, 'EXECUTE')
  and has_function_privilege('authenticated',
    'public.mechanic_job_change_context_v1(uuid)'::regprocedure, 'EXECUTE')
  and not has_function_privilege('anon',
    'public.mechanic_job_change_context_v1(uuid)'::regprocedure, 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.job_change_request_refusal_internal(text,text)'::regprocedure, 'EXECUTE')
  and not has_function_privilege('anon',
    'public.job_change_request_refusal_internal(text,text)'::regprocedure, 'EXECUTE')
then 1 else 0 end) as pide_quien_atiende_y_nadie_sin_sesion;

select 1/(case when position('approve_change' in pg_get_functiondef(
    'public.apply_whatsapp_job_action(uuid,text,text,jsonb,text,bigint)'::regprocedure)) > 0
  and position('decline_mechanic_job_line_internal' in pg_get_functiondef(
    'public.apply_whatsapp_job_action(uuid,text,text,jsonb,text,bigint)'::regprocedure)) > 0
then 1 else 0 end) as el_toque_del_cambio_se_aplica;

select 1/(case when position('taller_cambio_aprobacion_v1' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamp with time zone,boolean)'::regprocedure)) > 0
  and position('taller_cambio_aviso_v1' in pg_get_functiondef(
    'public.workshop_notice_template_v2_internal(uuid,text,text,boolean)'::regprocedure)) > 0
  and position('change_declined' in pg_get_functiondef(
    'public.whatsapp_card_reply_internal(uuid,uuid,uuid,text,uuid,text,text)'::regprocedure)) > 0
  and position('pedido de aprobación de un cambio' in pg_get_functiondef(
    'public.chat_review_job_card_internal(public.mechanic_jobs)'::regprocedure)) > 0
then 1 else 0 end) as despacho_respuestas_y_revision_conocen_el_cambio;

-- Lo de antes sigue igual: el presupuesto conserva sus plantillas y su toque.
select 1/(case when position('taller_presupuesto_pdf_v4' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamp with time zone,boolean)'::regprocedure)) > 0
  and position('approve_quote' in pg_get_functiondef(
    'public.apply_whatsapp_job_action(uuid,text,text,jsonb,text,bigint)'::regprocedure)) > 0
then 1 else 0 end) as el_presupuesto_sigue_igual;
