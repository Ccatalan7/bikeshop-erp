-- 20261231390000_a_bank_notice_notes_the_payment.sql
select 1 / (case when (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in (
    'bank_notice_work_internal', 'bank_notice_look_internal', 'bank_notice_note_internal', 'bank_notice_missing_internal', 'bank_notice_account_internal', 'bank_notice_mode_internal',
    'bank_notice_queue_internal', 'bank_notice_already_noted_internal', 'mail_sender_proven_internal', 'sales_payment_note_internal')
  and not has_function_privilege('anon', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('service_role', p.oid, 'execute')) = 10
  then 1 else 0 end) as lo_de_adentro_no_se_llama_de_afuera;
select 1 / (case when has_function_privilege('service_role', 'public.mail_notices_without_proof_v1(integer)', 'execute') and has_function_privilege('service_role', 'public.mail_sender_proof_v1(uuid,jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.mail_sender_proof_v1(uuid,jsonb)', 'execute') and has_function_privilege('service_role', 'public.finish_mail_sync_run_v1(uuid,jsonb,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.finish_mail_sync_run_v1(uuid,jsonb,text)', 'execute') then 1 else 0 end) as la_sincronizacion_tiene_lo_suyo;
-- El cobro de la persona: la puerta pide sesión y el cuerpo es el de antes, con dos cambios: quién es llega dicho, y lo que ya anotó el banco se dice.
select 1 / (case when (select prosrc ~ 'sales_payment_note_internal\(v_tenant, v_actor' and prosrc ~ 'Authenticated payment operator is required' and prosecdef
    from pg_proc where oid = 'public.register_sales_payment_with_invoice_tax(uuid,uuid,text,numeric,timestamptz,text,text,text)'::regprocedure)
  and has_function_privilege('authenticated', 'public.register_sales_payment_with_invoice_tax(uuid,uuid,text,numeric,timestamptz,text,text,text)', 'execute')
  and not has_function_privilege('anon', 'public.register_sales_payment_with_invoice_tax(uuid,uuid,text,numeric,timestamptz,text,text,text)', 'execute')
  and (select prosrc ~ 'assert_sales_payment_access\(v_tenant\)' and prosrc !~ 'auth\.' and prosrc ~ 'bank_notice_already_noted_internal' and not prosecdef
    from pg_proc where oid = 'public.sales_payment_note_internal(uuid,uuid,uuid,uuid,text,numeric,timestamptz,text,text,text)'::regprocedure) then 1 else 0 end) as la_persona_cobra_igual;
select 1 / (case when (select relrowsecurity from pg_class where oid = 'public.bank_notice_payments'::regclass) and not has_table_privilege('authenticated', 'public.bank_notice_payments', 'select')
  and not exists (select 1 from public.workshop_backup_policy_issues_internal())
  and exists (select 1 from pg_trigger where tgrelid = 'public.mail_messages'::regclass and tgname = 'bank_notice_queue' and tgenabled = 'O')
  and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'mail_messages' and column_name = 'sender_proof') then 1 else 0 end) as la_lista_y_su_llegada;
-- Parte sin tocar plata.
select 1 / (case when not exists (select 1 from public.tenants tenant where public.bank_notice_mode_internal(tenant.id) = 'on') and not exists (select 1 from public.bank_notice_payments where state = 'noted')
  then 1 else 0 end) as parte_en_shadow;
