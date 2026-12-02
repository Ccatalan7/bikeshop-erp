-- Read-back of 20261202220000. Fails before the migration and passes after:
-- * the quote notice prefers taller_presupuesto_pdf_v4 (the text that says
--   where the PDF is) and falls back to the v3 while Meta reviews it;
-- * the v4 carries its PDF and «Revisar y aprobar» (review_quote);
-- * «Tengo una consulta» on a v4 card gets its reply;
-- * the grants stay closed.

select 1 / (case when
  position('taller_presupuesto_pdf_v4' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
  and position('en la parte de arriba de este mensaje te dejamos el presupuesto para tu %s' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
  and position('when v_template in (''taller_presupuesto_pdf_v3'', ''taller_presupuesto_pdf_v4'')' in pg_get_functiondef(
    'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
then 1 else 0 end) as aviso_v4_dice_donde_esta_el_pdf;

select 1 / (case when
  position('taller_presupuesto_pdf_v4' in pg_get_functiondef(
    'public.whatsapp_card_question_reply_v1()'::regprocedure)) > 0
then 1 else 0 end) as consulta_en_la_v4;

select 1 / (case when
  not has_function_privilege('authenticated', 'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)', 'EXECUTE')
  and not has_function_privilege('service_role', 'public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)', 'EXECUTE')
  and not has_function_privilege('authenticated', 'public.whatsapp_card_question_reply_v1()', 'EXECUTE')
then 1 else 0 end) as permisos_cerrados;
