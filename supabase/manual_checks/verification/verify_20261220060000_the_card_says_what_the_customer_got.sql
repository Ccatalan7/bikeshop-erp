-- 20261220060000: la ficha que lee Claude dice qué presupuestos recibió el cliente.
select 1 / (case when
  -- Las dos piezas nuevas existen y no se llaman desde afuera.
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('quote_version_sends_internal', 'quote_document_works_internal')) = 2
  and not exists (
    select 1 from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
     where p.pronamespace = 'public'::regnamespace
       and p.proname in ('quote_version_sends_internal', 'quote_document_works_internal')
       and has_function_privilege(r, p.oid, 'execute'))
  -- La ficha, la huella y el cierre usan la misma respuesta a «¿le llegó?».
  and position('''enviados''' in pg_get_functiondef('public.chat_review_job_card_internal(public.mechanic_jobs)'::regprocedure)) > 0
  and position('version.content_hash' in pg_get_functiondef('public.agent_open_evidence_internal(uuid,text)'::regprocedure)) > 0
  and (select bool_and(position('quote_version_sends_internal' in pg_get_functiondef(p.oid)) > 0) from pg_proc p
        where p.pronamespace = 'public'::regnamespace
          and p.proname in ('chat_review_job_card_internal', 'agent_open_evidence_internal', 'chat_review_other_task_done_internal'))
  -- Todo presupuesto que sigue en pie en un trabajo y salió aparece en su ficha.
  and not exists (
    select 1 from public.mechanic_jobs job
      join public.mechanic_job_quote_versions version on version.job_id = job.id and version.tenant_id = job.tenant_id
     where job.deleted_at is null and job.status = 'ESPERANDO_APROBACION'
       and cardinality(public.quote_version_sends_internal(version.*)) > 0
       and public.chat_review_job_card_internal(job)->'presupuesto'->'enviados' is null)
  and pg_get_constraintdef((select c.oid from pg_constraint c where c.conname = 'agent_open_cases_source_check')) like '%variant%'
then 1 else 0 end) as ok;
