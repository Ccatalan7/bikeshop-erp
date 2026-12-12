-- Read-back for 20261212183000_billable_conversion_after_approval_change.sql.
-- Each denominator is catalog-derived: an absent change fails SQL.
select 1 / count(*)::integer as conversion_records_the_change_instead_of_refusing
from pg_proc
where oid = 'public.enrich_mechanic_job_mode_event_snapshot()'::regprocedure
  and prosecdef
  and not has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute')
  and pg_get_functiondef(oid) like '%''changed_after_approval'',%v_snapshot is distinct from v_approval_event.metadata->''quotation_snapshot''%'
  and pg_get_functiondef(oid) not like '%cambió después de aprobarse%'
  and pg_get_functiondef(oid) like '%La aprobación no contiene una ficha inmutable%';

select 1 / count(*)::integer as trigger_still_enriches_mode_events
from pg_trigger
where tgrelid = 'public.mechanic_job_mode_events'::regclass
  and tgfoid = 'public.enrich_mechanic_job_mode_event_snapshot()'::regprocedure
  and not tgisinternal
  and tgenabled <> 'D';
