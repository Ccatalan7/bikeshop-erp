-- R-129. Sólo catálogo y políticas, sin filas del taller.
select table_name, issue from public.workshop_backup_policy_issues_internal() order by 1, 2;
select disposition, count(*) as tables from public.workshop_backup_policy_internal() group by 1 order by 1;
select 1 / (case when
  not exists (select from public.workshop_backup_policy_issues_internal())
  and not exists (
    select from public.workshop_backup_policy_internal() p
      left join public.workshop_backup_scope_internal() b using (table_name)
      left join public.workshop_restore_tables_internal() t using (table_name)
     where (b.table_name is not null) <> (p.disposition in ('restore', 'preserve'))
        or coalesce(t.policy in ('standalone','root','member'), false) <> (p.disposition = 'restore')
        or coalesce(t.policy = 'preserve', false) <> (p.disposition = 'preserve'))
  and not exists (select * from public.restore_backup_covered_scope()
                  except select * from public.workshop_backup_scope_internal())
  and exists (select from public.workshop_restore_tables_internal()
               where table_name = 'job_part_tells' and policy = 'member'
                 and root_table = 'mechanic_jobs' and root_column = 'mechanic_job_id')
  and (select count(*) from public.workshop_restore_tables_internal()
        where table_name in ('wheel_builds', 'loyalty') and policy = 'standalone') = 2
  and not exists (
    select from public.workshop_restore_tables_internal() t
     where t.policy in ('root','member','standalone') and
       public.workshop_restore_effects_review_internal(to_regclass(format('public.%I', t.table_name))) is not null)
  and not exists (
    select from pg_proc p cross join unnest(array['anon','authenticated','service_role']) role_name
     where p.pronamespace = 'public'::regnamespace and p.proname in
       ('workshop_backup_policy_internal','workshop_backup_policy_issues_internal',
        'workshop_backup_scope_internal','workshop_restore_tables_internal')
       and has_function_privilege(role_name,p.oid,'execute'))
  then 1 else 0 end) as cada_tabla_del_taller_tiene_una_decision;
