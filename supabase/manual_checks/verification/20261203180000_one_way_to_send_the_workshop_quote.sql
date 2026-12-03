-- Read-back of 20261203180000. Fails before the migration and passes after:
-- * `send_job_quote_v1` exists, only for the team, and sends through the
--   notice dispatcher (one template, PDF and buttons for both ways);
-- * a notice a person asked for skips the status and the opening hours, and
--   a resend carries its own idempotency key;
-- * the quote PDF, the delivery receipt and the summary name the wheel or
--   the side of a line, with the same helper;
-- * the PDF is told the button of the message it travels with;
-- * the internal pieces stay closed.

select 1 / (case when
  has_function_privilege('authenticated', 'public.send_job_quote_v1(uuid,uuid)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.send_job_quote_v1(uuid,uuid)', 'EXECUTE')
  and not has_function_privilege('service_role', 'public.send_job_quote_v1(uuid,uuid)', 'EXECUTE')
  and position('public.workshop_notice_dispatch_whatsapp_internal(v_notice.id, v_now, true)' in pg_get_functiondef(
    'public.send_job_quote_v1(uuid,uuid)'::regprocedure)) > 0
  and position('interval ''2 minutes''' in pg_get_functiondef(
    'public.send_job_quote_v1(uuid,uuid)'::regprocedure)) > 0
  and position('job.tenant_id = v_tenant' in pg_get_functiondef(
    'public.send_job_quote_v1(uuid,uuid)'::regprocedure)) > 0
then 1 else 0 end) as una_sola_orden_para_enviar;

select 1 / (case when
  (select count(*) from information_schema.columns
    where table_schema = 'public' and table_name = 'workshop_customer_notices'
      and column_name in ('requested_by', 'requested_at')) = 2
  and position('v_notice.requested_at is not null' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
  and position('(not p_in_hours and v_notice.requested_at is null) or v_template is null' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
  and position('when v_notice.attempt_count > 0' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
  -- Lo de ayer sigue ahí: la v4 que dice dónde está el PDF.
  and position('taller_presupuesto_pdf_v4' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
then 1 else 0 end) as lo_pedido_por_una_persona_sale_al_tiro;

select 1 / (case when
  public.job_line_customer_detail_internal('service', 'rear',
    '{"which_wheel":"rear","wheel_size":"v_26","hole_count":"32"}'::jsonb)
    = 'Rueda trasera · 26" · 32H'
  -- El lado del chip de un servicio sale sólo si la línea se repite.
  and public.job_line_customer_detail_internal('service', 'front', null) is null
  and public.job_line_customer_detail_internal('service', 'front', null, true) = 'Delantero'
  and public.job_line_customer_detail_internal('product', 'rear', null) = 'Trasero'
  and public.job_line_customer_detail_internal('product', 'none', null) is null
  and position('job_line_customer_detail_internal' in pg_get_functiondef(
    'public.job_quote_document_projection_internal(uuid,uuid)'::regprocedure)) > 0
  and position('job_line_customer_detail_internal' in pg_get_functiondef(
    'public.job_delivery_document_snapshot_internal(uuid,uuid)'::regprocedure)) > 0
  and position('job_line_side_internal' in pg_get_functiondef(
    'public.workshop_quote_review_summary_internal(public.mechanic_jobs,text)'::regprocedure)) > 0
then 1 else 0 end) as cada_linea_dice_su_rueda;

select 1 / (case when
  position('''approve_button''' in pg_get_functiondef(
    'public.workshop_notice_document_v1(text)'::regprocedure)) > 0
  and position('Revisar y aprobar' in pg_get_functiondef(
    'public.workshop_notice_document_v1(text)'::regprocedure)) > 0
then 1 else 0 end) as el_pdf_nombra_su_boton;

select 1 / (case when
  not has_function_privilege('authenticated', 'public.job_line_side_internal(text,text,jsonb,boolean)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.job_line_customer_detail_internal(text,text,jsonb,boolean)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.job_quote_send_refusal_internal(text,text)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)', 'EXECUTE')
  and not has_function_privilege('service_role', 'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.job_quote_document_projection_internal(uuid,uuid)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.job_delivery_document_snapshot_internal(uuid,uuid)', 'EXECUTE')
  -- La tienda sigue pudiendo leer el PDF con su código.
  and has_function_privilege('anon', 'public.workshop_notice_document_v1(text)', 'EXECUTE')
then 1 else 0 end) as permisos_cerrados;
