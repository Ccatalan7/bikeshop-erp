-- 20261224020000: la recepción que el cliente acepta quedó en la base, cerrada y apagada.
select 1 / (case when
  to_regclass('public.mechanic_job_reception_documents') is not null
  and to_regclass('public.mechanic_job_reception_acceptances') is not null
  and to_regclass('public.mechanic_job_reception_files') is not null
  and to_regclass('public.mechanic_job_arrivals') is not null
  and (select bool_and(relrowsecurity) from pg_class
        where relname in ('mechanic_job_reception_documents', 'mechanic_job_reception_acceptances', 'mechanic_job_reception_files', 'mechanic_job_arrivals')
          and relnamespace = 'public'::regnamespace)
  and (select count(*) from pg_trigger where tgname like 'mechanic\_job\_reception\_%\_kept' and not tgisinternal) = 3
  then 1 else 0 end) as tables_are_kept;

select 1 / (case when
  (select bool_and(has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute'))
     from unnest(array['public.job_reception_v1(uuid)', 'public.open_job_reception_v1(uuid)', 'public.note_job_arrival_v1(uuid,uuid,text[],text[])',
       'public.sign_job_reception_v1(uuid,text,jsonb)', 'public.send_job_reception_v1(uuid)', 'public.job_storage_v1(uuid)',
       'public.list_my_job_reception_documents_v1(uuid)']) f)
  and has_function_privilege('service_role', 'public.job_reception_file_kept_v1(uuid,uuid,boolean,text,text,integer)', 'execute')
  and not has_function_privilege('authenticated', 'public.job_reception_file_kept_v1(uuid,uuid,boolean,text,text,integer)', 'execute')
  and not has_any_column_privilege('authenticated', 'public.mechanic_job_reception_acceptances', 'insert, update')
  and not has_column_privilege('authenticated', 'public.mechanic_job_reception_acceptances', 'signature', 'select')
  and not has_any_column_privilege('anon', 'public.mechanic_job_reception_acceptances', 'select')
  then 1 else 0 end) as only_the_shop_reads_it;

-- 45 días y 6 meses donde nadie puso otros; 15 días, $1.000 y $30.000.
select 1 / (case when
  (select bool_and(terms->>'free_days' = '15' and terms->>'daily_amount' = '1000' and terms->>'cap_amount' = '30000')
     from (select public.workshop_reception_terms_internal(t.id) as terms from public.tenants t
            where not exists (select 1 from public.company_settings s where s.tenant_id = t.id
                               and s.key in ('workshop_pickup_free_days', 'workshop_storage_daily_amount', 'workshop_storage_cap_amount'))) x)
  and (select bool_and(p.service_days = 45 and p.parts_months = 6)
         from public.tenants t cross join lateral public.workshop_warranty_policy_v1(t.id) p
        where not exists (select 1 from public.company_settings s where s.tenant_id = t.id
                           and s.key in ('workshop_service_warranty_days', 'workshop_parts_warranty_months')))
  then 1 else 0 end) as the_terms;

-- El despacho, el botón, el presupuesto y los hechos del trabajo la conocen.
select 1 / (case when
  pg_get_functiondef('public.workshop_notice_dispatch_whatsapp_internal(uuid,timestamptz,boolean)'::regprocedure) like '%taller_recepcion_pdf_v1%'
  and pg_get_functiondef('public.apply_whatsapp_job_action(uuid,text,text,jsonb,text,bigint)'::regprocedure) like '%accept_reception%'
  and pg_get_functiondef('public.workshop_notice_document_v1(text)'::regprocedure) like '%job_reception_json_internal%'
  and pg_get_functiondef('public.mechanic_job_phase_facts_internal(uuid,uuid[])'::regprocedure) like '%mechanic_job_reception_documents%'
  and pg_get_functiondef('public.phone_handoff_json_internal(public.phone_handoffs)'::regprocedure) like '%canSign%'
  and exists (select 1 from storage.buckets where id = 'customer-papers' and not public)
  and not exists (select 1 from public.workshop_backup_policy_issues_internal())
  then 1 else 0 end) as everyone_knows_it;
