-- Verifica 20261218190000_what_was_asked_shows_up.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Los vacíos guardados traen los dos: la hoja y lo pedido.
select 1 / (position('job_sheet_gaps_saved_internal' in pg_get_functiondef('public.job_gaps_internal(uuid,uuid[],boolean)'::regprocedure)) > 0
            and position('job_request_gaps_saved_internal' in pg_get_functiondef('public.job_gaps_internal(uuid,uuid[],boolean)'::regprocedure)) > 0)::integer
       as los_dos_guardados;

-- El formulario también, con su interruptor.
select 1 / (position('job_request_gaps_internal' in pg_get_functiondef('public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)'::regprocedure)) > 0
            and position('job_request_gaps_on_internal' in pg_get_functiondef('public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)'::regprocedure)) > 0)::integer
       as los_dos_en_el_formulario;

-- «No hace falta» acepta lo pedido.
select 1 / (position('job_request_asks_internal' in pg_get_functiondef('public.dismiss_job_diagnosis_gap_v1(uuid,text,text,text,boolean)'::regprocedure)) > 0)::integer
       as no_hace_falta_para_lo_pedido;

-- Lo guardado responde en un taller de verdad, sin error, para los trabajos abiertos del último mes.
select 1 / (count(*) >= 0)::integer as responde
  from (select public.job_gaps_internal(tenant.id, array(
                 select job.id from public.mechanic_jobs job
                  where job.tenant_id = tenant.id and job.deleted_at is null and job.created_at > now() - interval '30 days'))
          from public.tenants tenant where tenant.is_active) probe;

-- Interno lo interno; con sesión, sólo el formulario y «No hace falta».
select 1 / (not exists (
              select 1
                from unnest(array['job_request_gaps_on_internal(uuid)', 'job_sheet_gaps_saved_internal(uuid,uuid[],boolean)',
                                  'job_gaps_internal(uuid,uuid[],boolean)']) f
                cross join unnest(array['anon', 'authenticated', 'service_role']) r
               where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute'))
            and has_function_privilege('authenticated', 'public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)', 'execute')
            and not has_function_privilege('anon', 'public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid)', 'execute'))::integer
       as permisos;
