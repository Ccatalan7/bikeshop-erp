-- Los papeles que recibe el cliente (20261217230000).
select 1 / case when not exists (select 1 from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
          where p.pronamespace = 'public'::regnamespace
            and p.proname in ('job_line_paper_name_internal', 'job_paper_lines_internal', 'job_paper_names_internal',
                              'job_paper_later_internal', 'job_delivery_lines_internal', 'job_quote_compare_internal')
            and has_function_privilege(r, p.oid, 'execute'))
    and has_function_privilege('authenticated', 'public.list_my_workshop_jobs_v1(uuid)', 'execute')
    and has_function_privilege('authenticated', 'public.list_my_bikes_v1(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.list_my_workshop_jobs_v1(uuid)', 'execute')
    and not has_function_privilege('anon', 'public.list_my_bikes_v1(uuid)', 'execute')
  then 1 else 0 end as piezas;

-- El presupuesto trae cada línea del trabajo con su precio, y ninguna nota del taller.
select 1 / case when not exists (
    select 1
      from (select job.id, job.tenant_id from public.mechanic_jobs job where job.deleted_at is null and job.workflow_kind = 'quotation' order by job.created_at desc limit 80) job
     cross join lateral (select public.job_quote_document_projection_internal(job.id, job.tenant_id) as paper) read
     cross join lateral (
       select count(*) as lines, coalesce(sum(item.total_price), 0) as total
         from public.mechanic_job_items item
        where item.job_id = job.id and item.tenant_id = job.tenant_id and nullif(btrim(item.product_name), '') is not null) own
     where jsonb_array_length(read.paper->'lines') <> own.lines
        or (select coalesce(sum((line->>'total')::numeric), 0) from jsonb_array_elements(read.paper->'lines') line) <> own.total
        or exists (select 1 from jsonb_array_elements(read.paper->'lines') line where nullif(btrim(line->>'name'), '') is null)
        or read.paper ?| array['client_request', 'diagnosis'])
  then 1 else 0 end as presupuestos;

-- Todo comprobante entregado sale con las mismas líneas que guarda, y sin las notas ni el texto
-- de la ficha.
select 1 / case when not exists (
    select 1
      from public.mechanic_job_delivery_documents document
     cross join lateral (select public.job_delivery_document_projection_internal(document.id)->'snapshot' as paper) read
     where jsonb_array_length(read.paper->'lines') <> jsonb_array_length(document.snapshot->'lines')
        or jsonb_array_length(read.paper->'bikes') <> jsonb_array_length(document.snapshot->'bikes')
        or read.paper ?| array['client_request', 'diagnosis', 'work_performed']
        or exists (select 1 from jsonb_array_elements(read.paper->'bikes') bike where bike ?| array['work_requested', 'work_performed'])
        or exists (select 1 from jsonb_array_elements(read.paper->'lines') line where line ?| array['catalog_name', 'before'] or nullif(btrim(line->>'name'), '') is null))
  then 1 else 0 end as comprobantes;

-- Cada versión enviada se sigue reconociendo: su huella sale igual de lo que guardó. Y la
-- comparación liviana da la misma que el papel entero.
select 1 / case when not exists (
    select 1 from public.mechanic_job_quote_versions version
     where version.document is not null
       and version.content_hash is distinct from public.mechanic_job_quote_content_hash_internal(version.document))
    and not exists (
    select 1
      from (select job.id, job.tenant_id from public.mechanic_jobs job where job.deleted_at is null and job.workflow_kind = 'quotation' order by job.created_at desc limit 80) job
     where public.mechanic_job_quote_content_hash_internal(public.job_quote_compare_internal(job.tenant_id, job.id))
           is distinct from public.mechanic_job_quote_content_hash_internal(public.job_quote_document_projection_internal(job.id, job.tenant_id)))
  then 1 else 0 end as versiones;

-- Ningún correo lleva el pedido ni el trabajo como se anotaron. Se mira la función y no su
-- salida: al armarla crea el código de la cuenta, y esto corre sin poder escribir.
select 1 / case when position('client_request' in pg_get_functiondef('public.workshop_notice_email_payload_internal(uuid)'::regprocedure)) = 0
    and position('job_paper_names_internal' in pg_get_functiondef('public.workshop_notice_email_payload_internal(uuid)'::regprocedure)) > 0
  then 1 else 0 end as correos;
