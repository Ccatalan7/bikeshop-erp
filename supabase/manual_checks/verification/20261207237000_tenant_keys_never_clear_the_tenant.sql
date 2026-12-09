-- Read-back of 20261207237000_tenant_keys_never_clear_the_tenant.sql (R-35).
-- Plain selects: deploy_migration.sh runs read-backs through the remote
-- read-only path, which refuses DO blocks. Each 1/(case …) divides by zero,
-- and so fails, when what the migration promises is absent.

-- 1. A category's key clears only its account.
select 1/(case
  when exists (
    select 1
      from pg_constraint c
     where c.conrelid = 'public.expense_categories'::regclass
       and c.conname = 'expense_categories_default_account_id_fkey'
       and c.confdeltype = 'n'
       and c.confdelsetcols = array[(
         select a.attnum from pg_attribute a
          where a.attrelid = c.conrelid and a.attname = 'default_account_id'
       )]::smallint[]
  )
  then 1 else 0 end) as la_categoria_suelta_solo_su_cuenta;

-- 2. A category cannot be written without a tenant.
select 1/(case
  when exists (
    select 1 from pg_constraint
     where conrelid = 'public.expense_categories'::regclass
       and conname = 'expense_categories_tenant_required'
       and contype = 'c'
  )
  then 1 else 0 end) as la_categoria_pide_taller;

-- 3. A status with jobs is refused by its own key.
select 1/(case
  when exists (
    select 1 from pg_constraint
     where conrelid = 'public.mechanic_jobs'::regclass
       and conname = 'mechanic_jobs_status_id_fkey'
       and confdeltype = 'a'
  )
  then 1 else 0 end) as el_estado_con_trabajos_no_se_borra;

-- 4. No composite key with the tenant clears it on delete (the list says which, if any).
select c.conrelid::regclass as tabla, c.conname as llave_que_borra_el_taller
  from pg_constraint c
 where c.contype = 'f'
   and c.connamespace = 'public'::regnamespace
   and c.confdeltype in ('n', 'd')
   and array_length(c.conkey, 1) > 1
   and exists (
     select 1
       from pg_attribute a
      where a.attrelid = c.conrelid
        and a.attnum = any (c.conkey)
        and a.attname = 'tenant_id'
        and (c.confdelsetcols is null or a.attnum = any (c.confdelsetcols))
   );

select 1/(case
  when not exists (
    select 1
      from pg_constraint c
     where c.contype = 'f'
       and c.connamespace = 'public'::regnamespace
       and c.confdeltype in ('n', 'd')
       and array_length(c.conkey, 1) > 1
       and exists (
         select 1
           from pg_attribute a
          where a.attrelid = c.conrelid
            and a.attnum = any (c.conkey)
            and a.attname = 'tenant_id'
            and (c.confdelsetcols is null or a.attnum = any (c.confdelsetcols))
       )
  )
  then 1 else 0 end) as ninguna_llave_borra_el_taller;

select 'R-35 verified: tenant keys never clear the tenant' as result;
