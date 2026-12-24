-- 20261224080000: el cliente puede firmar con el enlace de su mensaje, y nadie más lo lee.
select 1 / (case when
  to_regclass('public.mechanic_job_reception_links') is not null
  and (select relrowsecurity from pg_class where oid = 'public.mechanic_job_reception_links'::regclass)
  and not has_table_privilege('anon', 'public.mechanic_job_reception_links', 'select')
  and not has_table_privilege('authenticated', 'public.mechanic_job_reception_links', 'select')
  then 1 else 0 end) as the_link_is_closed;

select 1 / (case when
  has_function_privilege('anon', 'public.job_reception_by_link_v1(text)', 'execute')
  and has_function_privilege('anon', 'public.sign_job_reception_by_link_v1(text,text,jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.job_reception_link_internal(public.mechanic_job_reception_documents,public.workshop_customer_notices)', 'execute')
  and not has_function_privilege('anon', 'public.job_reception_link_open_internal(text)', 'execute')
  and not has_function_privilege('anon', 'public.job_reception_link_state_internal(public.mechanic_job_reception_links)', 'execute')
  and not has_function_privilege('authenticated', 'public.job_reception_link_open_internal(text)', 'execute')
  then 1 else 0 end) as only_the_store_asks;

select 1 / (case when
  (select pg_get_constraintdef(oid) like '%signature_link%' from pg_constraint where conname = 'mechanic_job_reception_acceptances_method_check')
  and (select pg_get_constraintdef(oid) like '%signature_link%' from pg_constraint where conname = 'mechanic_job_reception_acceptances_proof')
  and position('taller_recepcion_pdf_v2' in pg_get_functiondef('public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure)) > 0
  and position('Firmar con el dedo' in pg_get_functiondef('public.workshop_notice_document_v1(text)'::regprocedure)) > 0
  and not exists (select 1 from public.workshop_backup_policy_issues_internal())
  then 1 else 0 end) as everyone_knows_it;

-- El manual que lee el asistente sigue al mensaje.
select 1 / (case when exists (
  select 1 from pg_trigger
   where tgrelid = 'public.whatsapp_template_reviews'::regclass and tgname = 'shop_manual_follows_reception_message' and tgenabled = 'O')
  and position('Firmar con el dedo' in pg_get_functiondef('public.shop_manual_terms_internal(uuid)'::regprocedure)) > 0
  then 1 else 0 end) as the_manual_follows;
