-- 20261231018000 · Una venta se busca por lo que se vendió. Sólo lectura: divide por cero si algo falta.
select 1 / (case when p.prosrc like '%searches := detailed and cardinality(patterns)>0;%'
                  and p.prosrc like '%customer_rut,sold) end) ~ all(patterns)%'
                  and p.prosrc like '%''found'',sold.found%' then 1 else 0 end) as puesta,
       1 / (case when not p.prosecdef and p.provolatile = 's' then 1 else 0 end) as con_permisos_de_quien_pregunta,
       1 / (case when has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute') then 1 else 0 end) as permisos
  from pg_proc p
 where p.oid = 'public.sales_invoice_page_v1(jsonb)'::regprocedure;
