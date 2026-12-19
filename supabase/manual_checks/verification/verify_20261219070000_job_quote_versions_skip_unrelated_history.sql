-- 20261219070000. Sólo lectura. Verificar cuerpos, permisos y configuración de cada función.
select 1 / (count(*) = 4 and bool_and(
       l.lanname = e.language and md5(p.prosrc) = e.installed
       and p.prosecdef = e.definer and p.provolatile = 's' and p.proparallel = 'u'
       and p.proconfig is not distinct from array['search_path=public, pg_temp']
       and not has_function_privilege('anon', p.oid, 'execute')
       and has_function_privilege('authenticated', p.oid, 'execute') = e.exposed
       and has_function_privilege('service_role', p.oid, 'execute') = e.exposed
     ))::int as job_quote_versions_skip_unrelated_history
  from (values
    ('public.workshop_notice_quote_total_internal(public.mechanic_jobs)', 'a08f018f6ea12bb41baa07a0f1c25a0a', 'plpgsql', true, false),
    ('public.job_quote_paper_lines_json_internal(uuid,uuid)', 'ed0f9628e0c4b3eac46041683e8d4254', 'plpgsql', false, false),
    ('public.job_quote_document_projection_internal(uuid,uuid)', 'f5d2a5b7edc1000a4a53f746d80b001b', 'sql', true, false),
    ('public.mechanic_job_quote_versions_v1(uuid[])', '8754d7427f7f38b7892becdc4724c882', 'sql', true, true)
  ) e(fn, installed, language, definer, exposed)
  join pg_proc p on p.oid = e.fn::regprocedure
  join pg_language l on l.oid = p.prolang;
