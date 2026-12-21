-- Sólo lectura. El stock parado se decide en un solo lugar, cerrado para las sesiones, y lo leen
-- el resultado del negocio y la memoria del negocio.
select 1 / (
    p.prosecdef and p.provolatile = 's' and p.proretset
    and p.proconfig = array['search_path=pg_catalog, public']
    and not has_function_privilege('anon', p.oid, 'execute')
    and not has_function_privilege('authenticated', p.oid, 'execute')
    and not has_function_privilege('service_role', p.oid, 'execute')
  )::integer as idle_stock_is_internal
from pg_proc p
where p.oid = to_regprocedure('public.idle_stock_internal(uuid, timestamptz)');

select 1 / (
    prosrc like '%from public.idle_stock_internal(p_tenant_id, p_now) idle%'
    and prosrc not like '%last_sale%'
    and not has_function_privilege('anon', oid, 'execute')
    and not has_function_privilege('authenticated', oid, 'execute')
  )::integer as the_result_reads_the_rule
from pg_proc
where oid = to_regprocedure('public.business_result_internal(uuid, integer, timestamptz)');

select 1 / (
    prosrc like '%from public.idle_stock_internal(p_tenant_id, p_now) idle%'
    and prosrc not like '%move.quantity < 0%'
    and not has_function_privilege('anon', oid, 'execute')
    and not has_function_privilege('authenticated', oid, 'execute')
  )::integer as the_manual_reads_the_rule
from pg_proc
where oid = to_regprocedure('public.shop_manual_facts_internal(uuid, timestamptz)');
