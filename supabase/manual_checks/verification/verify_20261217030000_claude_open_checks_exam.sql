-- El examen de lo pendiente (20261217030000).
select 1 / case when (select c.relrowsecurity from pg_class c where c.oid = 'public.agent_open_cases'::regclass)
    and not exists (select 1 from unnest(array['anon', 'authenticated']) r, unnest(array['select', 'insert', 'update', 'delete']) a where has_table_privilege(r, 'public.agent_open_cases', a))
    and not exists (select 1 from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
          where p.pronamespace = 'public'::regnamespace and p.proname in ('agent_open_facts_for_internal', 'agent_open_facts_internal', 'replay_agent_open_cases', 'agent_open_exam_internal')
            and has_function_privilege(r, p.oid, 'execute'))
    and position('v_check.case_id is not null' in pg_get_functiondef('public.redeem_agent_open_check(uuid,text)'::regprocedure)) > 0
    and position('v_check.case_id is not null' in pg_get_functiondef('public.finish_agent_open_check(uuid,jsonb,jsonb,text,numeric,text)'::regprocedure)) > 0
    and position('done.case_id is null' in pg_get_functiondef('public.agent_open_due_internal(uuid,text[],boolean)'::regprocedure)) > 0
    and position('agent_open_cases' in pg_get_functiondef('public.agent_open_reopen_v1(uuid)'::regprocedure)) > 0
    -- El trabajo que nombra un pendiente siempre está entre los hechos.
    and not exists (
      select 1 from (select distinct s.tenant_id from public.company_settings s where s.key = 'chat_review_mode') t
       cross join lateral public.agent_open_items_internal(t.tenant_id) item
       join public.mechanic_jobs job on job.id = item.job_id and job.deleted_at is null
       where not exists (select 1 from jsonb_array_elements(public.agent_open_facts_internal(t.tenant_id, item.subject)->'trabajos') card where card->>'numero' = job.job_number))
  then 1 else 0 end as claude_open_checks_exam;
