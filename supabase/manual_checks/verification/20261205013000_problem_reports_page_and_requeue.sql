-- Read-back de 20261205013000_problem_reports_page_and_requeue.
select 1 / (case when pg_get_functiondef('private.problem_report_notify(uuid,text)'::regprocedure)
  like '%''/reportes/'' || v_report.id::text%'
  and pg_get_functiondef('private.problem_report_notify(uuid,text)'::regprocedure) not like '%/asistente/reportes/%'
then 1 else 0 end) as el_aviso_abre_la_pagina_reportes;

select 1 / (case when has_function_privilege('authenticated', 'public.problem_report_requeue_v1(uuid,text)', 'execute')
  and not has_function_privilege('anon', 'public.problem_report_requeue_v1(uuid,text)', 'execute')
then 1 else 0 end) as el_dueno_puede_mandar_a_claude;

select 1 / (case when (
  select count(*) from public.bug_reports bug
   where bug.reported_by is not null and bug.status <> 'resolved'
     and not exists (select 1 from public.problem_reports imported
                      where imported.tenant_id = bug.tenant_id
                        and imported.context ->> 'legacyBugReportId' = bug.id::text)
) = 0 then 1 else 0 end) as los_reportes_del_formulario_debug_estan_en_reportes;

select 1 / (case when not exists (
  select 1 from public.problem_reports
   where context ? 'legacyBugReportId' and status <> 'needs_owner'
) then 1 else 0 end) as los_antiguos_esperan_al_dueno;
