-- Sólo lectura, después de 20261231216000.
select
  1 / (case when has_function_privilege('authenticated', 'public.today_since_v1(timestamptz)', 'execute')
    and not has_function_privilege('anon', 'public.today_since_v1(timestamptz)', 'execute')
    and not has_function_privilege('authenticated', 'public.today_since_internal(uuid, uuid, timestamptz, timestamptz)', 'execute') then 1 else 0 end) as para_quien,
  1 / (case when (select c.relrowsecurity from pg_class c where c.oid = 'public.today_looks'::regclass)
    and not has_table_privilege('authenticated', 'public.today_looks', 'select')
    and not has_table_privilege('anon', 'public.today_looks', 'select') then 1 else 0 end) as nadie_la_lee_directo,
  1 / (case when position('today_looks' in pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure)) > 0 then 1 else 0 end) as respaldo;
