-- Read-back for 20261130210000_workshop_compatibility_checks_off.sql.
-- Each denominator is catalog-derived: an absent change fails SQL.
select 1 / count(*)::integer as switch_is_off_and_internal
from pg_proc
where oid = 'public.workshop_compatibility_checks_enabled()'::regprocedure
  and not public.workshop_compatibility_checks_enabled()
  and not has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute');

select 1 / count(*)::integer as closing_does_not_wait_on_the_sheet
from pg_proc
where oid = 'public.transition_mechanic_job_status(uuid,uuid,text)'::regprocedure
  and prosecdef
  and has_function_privilege('authenticated', oid, 'execute')
  and pg_get_functiondef(oid) like '%if not public.workshop_compatibility_checks_enabled() then%v_not_applied := coalesce(v_installed->''problems'', ''[]''::jsonb);%'
  and pg_get_functiondef(oid) like '%jsonb_build_object(''bike_facts_not_applied'', v_not_applied)%'
  and pg_get_functiondef(oid) like '%hint = ''job_completion_blocked''%';

select 1 / count(*)::integer as sync_does_not_report_the_sheet
from pg_proc
where oid = 'public.sync_job_installed_bike_facts_v1(uuid)'::regprocedure
  and prosecdef
  and has_function_privilege('authenticated', oid, 'execute')
  and pg_get_functiondef(oid) like '%if not public.workshop_compatibility_checks_enabled() then%''bike_facts_not_applied'', coalesce(v_installed->''problems'', ''[]''::jsonb)%';

select 1 / count(*)::integer as finished_job_line_gate_is_off
from pg_proc
where oid = 'public.job_line_gate_check_internal(public.mechanic_job_items,boolean,jsonb)'::regprocedure
  and not has_function_privilege('authenticated', oid, 'execute')
  and pg_get_functiondef(oid) like '%if not public.workshop_compatibility_checks_enabled() then
    return%'
  and strpos(pg_get_functiondef(oid), 'workshop_compatibility_checks_enabled()')
      < strpos(pg_get_functiondef(oid), 'if not p_evidence_only then');

select 1 / count(*)::integer as configurar_never_stops_the_lines
from pg_proc
where oid = 'public.save_mechanic_job_lines_v1(text,uuid,jsonb,jsonb,jsonb,jsonb,jsonb,boolean)'::regprocedure
  and prosecdef
  and has_function_privilege('authenticated', oid, 'execute')
  and pg_get_functiondef(oid) like '%if not public.workshop_compatibility_checks_enabled() then
          v_fact_skipped := true;%'
  and pg_get_functiondef(oid) like '%continue when v_fact_skipped;%'
  and pg_get_functiondef(oid) like '%jsonb_build_object(''bike_facts_skipped'', v_facts_skipped)%'
  and pg_get_functiondef(oid) like '%hint = ''bike_facts:'' || v_bike_id::text;%';
