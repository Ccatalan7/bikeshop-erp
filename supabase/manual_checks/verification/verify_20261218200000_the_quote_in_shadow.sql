-- Verifica 20261218200000_the_quote_in_shadow.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Las cuatro tablas, con RLS y sin acceso desde la app.
select 1 / (count(*) = 4)::integer as tablas_cerradas
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public'
   and c.relname in ('job_diagnosis_snapshots', 'job_quote_proposals', 'job_quote_first_sends', 'job_quote_capture_failures')
   and c.relrowsecurity
   and not has_table_privilege('anon', c.oid, 'select')
   and not has_table_privilege('authenticated', c.oid, 'select');

-- Los tres disparadores, cada uno con la cláusula de la recuperación (R-31).
select 1 / (count(*) = 3)::integer as disparadores_con_clausula
  from pg_trigger t
 where not t.tgisinternal
   and t.tgname in ('trg_mechanic_job_bikes_quote_shadow', 'trg_mechanic_job_items_quote_shadow',
                    'trg_mechanic_job_quote_versions_quote_shadow')
   and pg_get_triggerdef(t.oid) like '%NOT workshop_restore_effect_suppressed(%' || t.tgname || '%';

-- Todo interno.
select 1 / (not exists (
              select 1
                from unnest(array['quote_shadow_on_internal(uuid)', 'job_quote_proposal_internal(uuid,uuid,text,jsonb)',
                                  'job_quote_shadow_score_internal(uuid,uuid,text,jsonb,jsonb,jsonb)',
                                  'quote_shadow_week_internal(uuid,timestamptz,timestamptz)']) f
                cross join unnest(array['anon', 'authenticated', 'service_role']) r
               where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')))::integer
       as permisos;

-- La propuesta responde con un pedido real del taller, sin error.
select 1 / (count(*) >= 0)::integer as propone
  from (select public.job_quote_proposal_internal(job.tenant_id, job.bike_id, job.client_request, '{}'::jsonb)
          from public.mechanic_jobs job
         where job.deleted_at is null and job.created_at > now() - interval '30 days'
         limit 20) probe;

-- La lectura semanal responde en cada taller activo, con sus tres momentos.
select 1 / (bool_and(rows = 3))::integer as lectura_semanal
  from (select (select count(*) from public.quote_shadow_week_internal(tenant.id, now() - interval '7 days', now())) as rows
          from public.tenants tenant where tenant.is_active) probe;
