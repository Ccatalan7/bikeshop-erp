-- Read-back for 20261211192000_problem_reports_wake_the_cloud.sql.

-- The two private tables exist, with RLS on and no grant to any API role.
select 1 / (case when
    to_regclass('private.problem_report_cloud_targets') is not null
    and to_regclass('private.problem_report_cloud_fires') is not null
    and (select bool_and(c.relrowsecurity) from pg_class c
          where c.oid in ('private.problem_report_cloud_targets'::regclass,
                          'private.problem_report_cloud_fires'::regclass))
    and not exists (
      select 1 from information_schema.role_table_grants g
       where g.table_schema = 'private'
         and g.table_name in ('problem_report_cloud_targets', 'problem_report_cloud_fires')
         and g.grantee in ('anon', 'authenticated', 'service_role', 'PUBLIC'))
  then 1 else 0 end) as cloud_tables_are_private;

-- The worker is one more of the one-minute pass, with its branch and clock.
select 1 / (case when
    'problem_reports_cloud' = any (public.work_workers_internal())
    and pg_get_functiondef('public.work_run_internal(text)'::regprocedure)
        like '%problem_reports_cloud_run_v1%'
    and pg_get_functiondef('public.work_next_due_internal(text, timestamptz)'::regprocedure)
        like '%problem_reports_cloud_next_due_internal%'
  then 1 else 0 end) as cloud_worker_joins_the_pass;

-- Nobody outside the database calls the worker.
select 1 / (case when
    not has_function_privilege('anon', 'public.problem_reports_cloud_run_v1()', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.problem_reports_cloud_run_v1()', 'EXECUTE')
    and not has_function_privilege('service_role', 'public.problem_reports_cloud_run_v1()', 'EXECUTE')
    and not has_function_privilege('authenticated',
      'public.problem_reports_cloud_next_due_internal(timestamptz)', 'EXECUTE')
    and not has_function_privilege('authenticated',
      'private.problem_report_cloud_pending(timestamptz)', 'EXECUTE')
  then 1 else 0 end) as cloud_worker_is_internal;

-- A report that becomes agreed, and a workshop that turns its task on, wake it.
select 1 / (case when (
    select count(*) from pg_trigger t
     where not t.tgisinternal
       and ((t.tgrelid = 'public.problem_reports'::regclass
             and t.tgname in ('work_wake_insert', 'work_wake_update'))
         or (t.tgrelid = 'private.problem_report_cloud_targets'::regclass
             and t.tgname = 'work_wake_change'))
  ) = 3 then 1 else 0 end) as agreed_reports_wake_the_worker;

-- The clock reads without writing (a read-only transaction runs it).
select 1 / (case when
    public.problem_reports_cloud_next_due_internal(clock_timestamp()) is null
    or public.problem_reports_cloud_next_due_internal(clock_timestamp()) > '2026-01-01'::timestamptz
  then 1 else 0 end) as cloud_clock_reads;
