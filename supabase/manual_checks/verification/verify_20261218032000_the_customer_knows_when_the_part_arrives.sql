-- El cliente sabe para cuándo llega su repuesto (20261218032000): puesto y apagado.
select 1/(case when not exists (select 1 from public.company_settings where key = 'job_parts_tell' and btrim(coalesce(value, '')) <> '')
    and not exists (select 1 from public.workshop_customer_notices where kind in ('part_ordered', 'part_late')) then 1 else 0 end) as nace_apagado;

select 1/(case when (select bool_and(public.job_parts_tell_internal(tenant.id, clock_timestamp()) = 0) from public.tenants tenant) then 1 else 0 end) as la_pasada_no_arma_nada;

select 1/(case when (select bool_and(not public.notice_on_internal(tenant.id, 'job_parts_tell', '56900000000')
                                     and not public.maintenance_reminder_on_internal(tenant.id, '56900000000')) from public.tenants tenant) then 1 else 0 end) as para_nadie;

select 1/(case when pg_get_constraintdef((select oid from pg_constraint where conname = 'workshop_customer_notices_kind')) like '%part_late%'
    and position('taller_repuesto_pedido_v1' in pg_get_functiondef('public.workshop_notice_template_v2_internal(uuid,text,text,boolean)'::regprocedure)) > 0
    and position('job_parts_tell_due_internal' in pg_get_functiondef('public.workshop_notice_stale_reason_internal(text,public.mechanic_jobs)'::regprocedure)) > 0
    and position('taller_repuesto_atraso_v1' in pg_get_functiondef('public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
    and position('se_le_dijo_a_mas_tardar' in pg_get_functiondef('public.chat_review_job_card_internal(public.mechanic_jobs)'::regprocedure)) > 0
    and position('job_parts_tell_internal' in pg_get_functiondef('public.supplier_orders_settle_all_v1()'::regprocedure)) > 0 then 1 else 0 end) as sale_como_los_demas;

-- El comprobante de entrega y lo de siempre no cambian.
select 1/(case when position('taller_entregada_pdf_v3' in pg_get_functiondef('public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
    and position('taller_mantencion_v1' in pg_get_functiondef('public.workshop_notice_template_v2_internal(uuid,text,text,boolean)'::regprocedure)) > 0 then 1 else 0 end) as lo_de_antes_sigue;

select 1/(case when not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and has_function_privilege('authenticated', p.oid, 'execute')
       and p.proname in ('notice_on_internal', 'customer_day_internal', 'job_parts_tell_due_internal', 'job_parts_tell_internal')) then 1 else 0 end) as lo_de_adentro_no_se_llama;
