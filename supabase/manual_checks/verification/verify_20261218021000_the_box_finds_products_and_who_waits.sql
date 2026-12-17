-- La caja encuentra el producto y dice quién lo esperaba (20261218021000).
select 1/(case when (
    select count(*) = 2 and bool_and(p.prosecdef and has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute'))
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname in ('supplier_box_products_v1', 'supplier_box_jobs_v1')) then 1 else 0 end) as las_usa_el_taller;
