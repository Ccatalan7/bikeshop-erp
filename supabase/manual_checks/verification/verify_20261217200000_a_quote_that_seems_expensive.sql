-- Cuando el presupuesto le parece caro al cliente (20261217200000).
select 1 / case when not exists (select 1 from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
          where p.pronamespace = 'public'::regnamespace and p.proname in ('job_quote_open_internal', 'chat_review_adjust_done_internal', 'chat_review_leaves_internal')
            and has_function_privilege(r, p.oid, 'execute'))
    and has_function_privilege('authenticated', 'public.job_quote_adjust_v1(uuid,uuid,jsonb)', 'execute')
    and has_function_privilege('authenticated', 'public.adjust_job_quote_v1(uuid,jsonb,text,text,text,uuid,text)', 'execute')
    and not has_function_privilege('anon', 'public.adjust_job_quote_v1(uuid,jsonb,text,text,text,uuid,text)', 'execute')
    and has_function_privilege('service_role', 'public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)', 'execute')
    and not has_function_privilege('authenticated', 'public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)', 'execute')
    and position('adjust_quote' in pg_get_functiondef('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure)) > 0
    -- El examen sigue en su lugar.
    and position('finish_chat_review_case_internal' in pg_get_functiondef('public.finish_chat_review(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure)) > 0
  then 1 else 0 end as piezas;

-- La ficha dice «por decidir» sólo en los que la hoja puede ajustar, y sus líneas son las mismas.
select 1 / case when not exists (
    select 1
      from (select job.* from public.mechanic_jobs job where job.deleted_at is null and job.workflow_kind = 'quotation' order by job.created_at desc limit 60) picked
      join public.mechanic_jobs job on job.id = picked.id
     cross join lateral (select public.chat_review_job_card_internal(job) as card) read
     where (read.card #>> '{presupuesto,por_decidir}' = 'true') is distinct from case when public.job_quote_open_internal(job) then true end
        or coalesce(jsonb_array_length(read.card->'lineas'), 0)
             <> (select count(*) from public.mechanic_job_items item where item.job_id = job.id and item.tenant_id = job.tenant_id))
  then 1 else 0 end as fichas;

-- «Hoy» se lee en cada taller, y un trabajo sigue teniendo una sola fila.
select 1 / case when not exists (
    select 1
      from (select distinct setting.tenant_id from public.company_settings setting where setting.key = 'chat_review_mode') shop
     cross join lateral public.agent_today_work_internal(shop.tenant_id, null, clock_timestamp()) item
     where item.kind <> 'ask' and item.data #>> '{job,id}' is not null
     group by shop.tenant_id, item.data #>> '{job,id}'
    having count(*) > 1)
  then 1 else 0 end as hoy;
