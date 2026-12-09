-- Read-back of 20261207233000_workshop_backup_keeps_approvals.sql (R-32).
-- Plain selects: deploy_migration.sh runs read-backs through the remote
-- read-only path, which refuses DO blocks. Each 1/(case …) divides by zero,
-- and so fails, when what the migration promises is absent.

-- The three tables: captured, brought back with their job, reviewed, labelled.
select wanted.table_name,
       exists (select 1 from public.workshop_backup_scope_internal() s
                where s.table_name = wanted.table_name
                  and s.predicate = 'tenant_id = p_tenant_id') as en_el_respaldo,
       exists (select 1 from public.workshop_restore_tables_internal() t
                where t.table_name = wanted.table_name and t.policy = 'member'
                  and t.root_table = 'mechanic_jobs' and t.root_column = 'job_id') as vuelve_con_su_trabajo,
       public.workshop_restore_effects_review_internal(to_regclass('public.' || wanted.table_name)) as sin_revisar,
       public.workshop_restore_table_label(wanted.table_name) as etiqueta
  from (values ('mechanic_job_approvals'), ('mechanic_job_declined_items'),
               ('mechanic_job_delivery_documents')) as wanted(table_name)
 order by 1;

select 1/(case
  when (
    select count(*)
      from (values ('mechanic_job_approvals'), ('mechanic_job_declined_items'),
                   ('mechanic_job_delivery_documents')) as wanted(table_name)
     where exists (select 1 from public.workshop_backup_scope_internal() s
                    where s.table_name = wanted.table_name
                      and s.predicate = 'tenant_id = p_tenant_id')
       and exists (select 1 from public.workshop_restore_tables_internal() t
                    where t.table_name = wanted.table_name and t.policy = 'member'
                      and t.root_table = 'mechanic_jobs' and t.root_column = 'job_id')
       and public.workshop_restore_effects_review_internal(to_regclass('public.' || wanted.table_name)) is null
       and public.workshop_restore_table_label(wanted.table_name) <> wanted.table_name
  ) = 3
  then 1 else 0 end) as las_tres_tablas_completas;

select 1/(case
  when (select count(*) from public.workshop_backup_scope_internal()) = 74
  then 1 else 0 end) as alcance_de_74_tablas;

select 'R-32 verified: the backup keeps approvals, declined lines and delivery receipts' as result;
