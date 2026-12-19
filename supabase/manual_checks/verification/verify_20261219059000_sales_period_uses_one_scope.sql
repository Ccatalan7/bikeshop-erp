-- Verifica 20261219059000_sales_period_uses_one_scope.sql en solo lectura.
select 1 / (has_function_privilege('authenticated', p.oid, 'execute')
        and not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('service_role', p.oid, 'execute')
        and p.prosecdef and p.provolatile = 's'
        and p.prosrc like '%assistant_require_capability_internal_v1(''ai.read.sales'')%')::integer
        as permiso_de_ventas
  from pg_proc p
 where p.oid = 'public.assistant_analyze_sales_period_v2(text,text,text,text,text,text)'::regprocedure;

select 1 / (v2.prosrc like '%sales_invoice_state_internal(invoice.status, invoice.voided_at) <> ''draft''%'
        and v2.prosrc like '%sales_invoice_state_internal(invoice.status, invoice.voided_at) = ''cancelled''%'
        and v3.prosrc like '%public.assistant_analyze_sales_period_v2(%'
        and v3.prosrc like '%sales_invoice_state_internal(i.status, i.voided_at) <> ''draft''%')::integer
        as resumen_y_grafico_comparten_el_estado
  from pg_proc v2, pg_proc v3
 where v2.oid = 'public.assistant_analyze_sales_period_v2(text,text,text,text,text,text)'::regprocedure
   and v3.oid = 'public.assistant_analyze_sales_period_v3(text,text,text,text,text,text)'::regprocedure;
