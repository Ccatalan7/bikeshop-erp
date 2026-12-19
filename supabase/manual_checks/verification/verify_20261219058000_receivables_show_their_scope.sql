-- Verifica 20261219058000_receivables_show_their_scope.sql en solo lectura.
-- Cada comparación devuelve 1 o falla por división por cero.
select 1 / (has_function_privilege('authenticated', p.oid, 'execute')
        and not has_function_privilege('anon', p.oid, 'execute')
        and not has_function_privilege('service_role', p.oid, 'execute')
        and p.prosecdef and p.provolatile = 's'
        and 'search_path=pg_catalog, public, pg_temp' = any(p.proconfig)
        and 'statement_timeout=4500ms' = any(p.proconfig))::integer as permisos_y_limites
  from pg_proc p where p.oid = 'public.assistant_analyze_cash_and_receivables_v4(text,integer)'::regprocedure;

select 1 / (v3.prosrc like '%assistant_require_capability_internal_v1(''ai.read.accounting'')%'
        and v4.prosrc like '%public.assistant_analyze_cash_and_receivables_v3(p_horizon, p_limit)%'
        and v4.prosrc like '%i.tenant_id = v_tenant_id%'
        and v4.prosrc like '%sentInvoiceCount%sentBalance%invoiceListCount%invoiceListBalance%')::integer
        as resumen_del_mismo_taller
  from pg_proc v3, pg_proc v4
 where v3.oid = 'public.assistant_analyze_cash_and_receivables_v3(text,integer)'::regprocedure
   and v4.oid = 'public.assistant_analyze_cash_and_receivables_v4(text,integer)'::regprocedure;

select 1 / (obj_description('public.sales_invoices'::regclass, 'pg_class') is distinct from
  'Las ventas: del taller, del mesón, de la caja y de la web (source). Cuentan en confirmed, sent o paid; draft no es una venta y cancelled está anulada. Lo que falta cobrar es total - paid_amount.')::integer
  as descripcion_antigua_corregida;
