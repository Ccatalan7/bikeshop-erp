-- Read-back of 20261204120000.
-- * The first statement fails before the migration and passes after: the pass
--   sets the clock of a worker without counting the wakeups of the defense as
--   an earlier one, and is still nobody's to call.
-- * The second says what the migration must not have changed: the one job a
--   minute and the defense every five are the ones scheduled.

select 1 / (case when
  (select p.prosecdef
          and position($f$and wakeup.source <> 'heartbeat'$f$ in p.prosrc) > 0
          and position($f$and wakeup.due_at <= greatest(v_after, clock_timestamp())$f$ in p.prosrc)
              > position($f$and wakeup.source <> 'heartbeat'$f$ in p.prosrc)
          and not has_function_privilege('anon', p.oid, 'execute')
          and not has_function_privilege('authenticated', p.oid, 'execute')
          and not has_function_privilege('service_role', p.oid, 'execute')
     from pg_proc p
    where p.oid = to_regprocedure('public.run_due_work_v1()'))
then 1 else 0 end) as el_reloj_no_cuenta_la_defensa;

select 1 / (case when
  (select count(*) = 2
          and bool_and(j.active)
          and bool_or(j.jobname = 'vinabike_due_work' and j.schedule = '* * * * *'
                      and j.command ~ 'run_due_work_v1')
          and bool_or(j.jobname = 'vinabike_due_work_heartbeat' and j.schedule = '3-59/5 * * * *'
                      and j.command ~ 'work_heartbeat_v1')
     from cron.job j
    where j.jobname in ('vinabike_due_work', 'vinabike_due_work_heartbeat'))
then 1 else 0 end) as la_pasada_y_su_defensa_siguen_programadas;
