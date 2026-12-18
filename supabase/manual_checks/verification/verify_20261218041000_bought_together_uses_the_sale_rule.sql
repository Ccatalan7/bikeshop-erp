-- «Comprados juntos» usa la regla única de venta (20261218041000).
select (routine.prosrc ~ 'sales_invoice_is_sale_internal') as usa_la_regla,
       (routine.prosrc ~ 'invoice\.status in') as compara_estados
  from pg_proc routine
 where routine.oid = 'public.catalog_related_signals_refresh_v1(uuid)'::regprocedure;
select 1 / case when routine.prosrc ~ 'sales_invoice_is_sale_internal'
    and routine.prosrc !~ 'invoice\.status in'
    and not has_function_privilege('authenticated', routine.oid, 'execute')
    and not has_function_privilege('anon', routine.oid, 'execute')
  then 1 else 0 end as bought_together_uses_the_sale_rule
  from pg_proc routine
 where routine.oid = 'public.catalog_related_signals_refresh_v1(uuid)'::regprocedure;
