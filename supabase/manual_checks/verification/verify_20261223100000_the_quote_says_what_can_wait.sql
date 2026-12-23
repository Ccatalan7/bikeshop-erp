-- Sólo lectura, después de 20261223100000. Con `quote_kinds` apagado el papel es el de antes.
with inner_ones(name) as (values ('quote_waiting_paper_internal'), ('job_paper_all_later_internal'))
select 1 / (case when
    (select count(*) from pg_proc p join inner_ones on inner_ones.name = p.proname where p.pronamespace = 'public'::regnamespace) = 2
    and not exists (select from pg_proc p join inner_ones on inner_ones.name = p.proname cross join (values ('anon'), ('authenticated'), ('service_role')) who(role)
                     where p.pronamespace = 'public'::regnamespace and has_function_privilege(who.role, p.oid, 'execute'))
    and strpos(pg_get_functiondef('public.job_quote_document_projection_internal(uuid,uuid)'::regprocedure), 'job_paper_all_later_internal(job.tenant_id, job.id, false)') > 0
    and strpos(pg_get_functiondef('public.job_delivery_document_snapshot_internal(uuid,uuid)'::regprocedure), 'job_paper_all_later_internal(job.tenant_id, job.id, true)') > 0
    -- Los últimos presupuestos enviados salen iguales: lo nuevo sólo aparece al elegir uno de los tres.
    and not exists (
      select from (select v.job_id, v.tenant_id from public.mechanic_job_quote_versions v
                    where v.tenant_id = '5443b130-cc28-45af-a420-cd500b288890' order by v.last_sent_at desc limit 12) sent
       where public.job_paper_all_later_internal(sent.tenant_id, sent.job_id, false) is distinct from public.job_paper_later_internal(sent.tenant_id, sent.job_id))
  then 1 else 0 end) as lo_que_puede_esperar;
