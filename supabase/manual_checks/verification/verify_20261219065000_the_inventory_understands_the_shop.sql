-- Sólo catálogo de funciones y comprobación del ámbito de ejecución.
select 1/coalesce((prosecdef and provolatile='s'
    and 'statement_timeout=4500ms'=any(proconfig)
    and has_function_privilege('authenticated',oid,'execute')
    and not has_function_privilege('anon',oid,'execute')
    and strpos(prosrc,'public.assistant_require_capability_internal_v1')>0
    and strpos(prosrc,'public.inventory_available_quantity_v1')>0
    and strpos(prosrc,'inventory_dimensions_internal_v1')>0
    and strpos(prosrc,'inventory_tube_coverage_internal_v1')>0
    and strpos(prosrc,'omittedInStock')>0
    and strpos(prosrc,'inventoryCoverage')>0),false)::int as assistant_inventory_coverage
from pg_proc where oid=
  'public.assistant_search_inventory_v9(text,text,text,jsonb,jsonb,text,text,integer,text,text)'::regprocedure;

select 1/(count(*)=3 and bool_and(not prosecdef and not has_function_privilege('authenticated',oid,'execute')
  and not has_function_privilege('anon',oid,'execute')))::int as inventory_helpers
from pg_proc where oid in (
 'assistant_runtime.inventory_part_internal_v1(uuid,text,text,text)'::regprocedure,
 'assistant_runtime.inventory_dimensions_internal_v1(uuid,uuid[],jsonb,jsonb)'::regprocedure,
 'assistant_runtime.inventory_tube_coverage_internal_v1(jsonb)'::regprocedure
);
