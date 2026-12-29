-- 20261231014000 · La lista de facturas dice qué se vendió. Sólo lectura: divide por cero si algo falta.
select 1 / (case when p.prosrc like '%coalesce((p_query->>''detail'')::boolean,false)%'
                  and p.prosrc like '%coalesce((p_query->>''owing'')::boolean,false)%'
                  and p.prosrc like '%''receivable_count'',s.receivable_count%'
                  and p.prosrc like '%jsonb_agg(used.name order by used.since,used.name)%' then 1 else 0 end) as puesta,
       1 / (case when not p.prosecdef and p.provolatile = 's' then 1 else 0 end) as con_permisos_de_quien_pregunta,
       1 / (case when has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute') then 1 else 0 end) as permisos
  from pg_proc p
 where p.oid = 'public.sales_invoice_page_v1(jsonb)'::regprocedure;
