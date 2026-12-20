-- 20261220092417: un respaldo se guarda por partes. No crea ninguno.
select 1 / (case when
  to_regclass('public.database_backup_parts') is not null
  and (select c.relrowsecurity from pg_class c where c.oid = to_regclass('public.database_backup_parts'))
  and has_table_privilege('authenticated', to_regclass('public.database_backup_parts'), 'SELECT')
  and not has_table_privilege('authenticated', to_regclass('public.database_backup_parts'), 'INSERT, UPDATE, DELETE, TRUNCATE')
  and not has_table_privilege('anon', to_regclass('public.database_backup_parts'), 'SELECT, INSERT, UPDATE, DELETE')
then 1 else 0 end) as la_tabla;

-- Nadie arma el taller entero, y la app no llama a las piezas internas.
select 1 / (case when
  to_regprocedure('public.capture_workshop_backup_internal(uuid)') is null
  and to_regprocedure('public.workshop_restore_run_internal(jsonb,uuid)') is null
  and (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
        and p.oid in (to_regprocedure('public.workshop_backup_rows_internal(uuid,text)'), to_regprocedure('public.database_backup_tables_internal(uuid)'),
                      to_regprocedure('public.database_backup_rows_internal(uuid,text)'), to_regprocedure('public.workshop_restore_run_internal(uuid,uuid)'),
                      to_regprocedure('public.create_backup_internal(uuid,text,text,text)'))
        and not has_function_privilege('authenticated', p.oid, 'EXECUTE') and not has_function_privilege('anon', p.oid, 'EXECUTE')
        and not has_function_privilege('service_role', p.oid, 'EXECUTE')) = 5
  and position('database_backup_parts' in pg_get_functiondef('public.create_backup_internal(uuid,text,text,text)'::regprocedure)) > 0
  and has_function_privilege('authenticated', 'public.restore_backup_merge(uuid,uuid)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.restore_backup_merge_preflight(uuid,uuid)', 'EXECUTE')
then 1 else 0 end) as las_piezas;

-- Cada tabla sigue con su decisión, y la nueva queda fuera del respaldo.
select 1 / (case when not exists (select from public.workshop_backup_policy_issues_internal())
  and (select p.disposition from public.workshop_backup_policy_internal() p where p.table_name = 'database_backup_parts') = 'exclude'
then 1 else 0 end) as la_decision;

-- Los respaldos de antes siguen abriendo.
select 1 / (case when not exists (
  select from public.database_backups b
   where b.status in ('completed', 'restored') and not exists (select from public.database_backup_tables_internal(b.id)))
then 1 else 0 end) as los_de_antes;
