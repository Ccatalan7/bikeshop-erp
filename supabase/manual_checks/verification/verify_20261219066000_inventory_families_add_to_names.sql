-- Sólo funciones. El contrato público y el rol que lo llama son los mismos.
select 1/(prosecdef and provolatile='s'
  and md5(prosrc)='24fb10b39d6dc05eb85d67f10b4ae34d'
  and 'statement_timeout=4500ms'=any(proconfig)
  and has_function_privilege('authenticated',oid,'execute')
  and not has_function_privilege('anon',oid,'execute')
  and strpos(prosrc,'public.assistant_require_capability_internal_v1')>0
  and strpos(prosrc,'public.inventory_available_quantity_v1')>0
  and strpos(prosrc,'inventory_tube_coverage_internal_v1')>0
  and strpos(prosrc,'candidate.by_name')>0
  and strpos(prosrc,'inventory_name_hits_internal_v1')>0
  and strpos(prosrc,'omittedInStock')>0)::int as inventory_families_add_to_names
from pg_proc where oid =
  'public.assistant_search_inventory_v9(text,text,text,jsonb,jsonb,text,text,integer,text,text)'::regprocedure;
select 1/(not prosecdef and provolatile='s'
  and md5(prosrc)='fbe9bed1b46ff1b74bc5250a23a48d48'
  and not has_function_privilege('authenticated',oid,'execute')
  and not has_function_privilege('anon',oid,'execute')
  and strpos(prosrc,'public.assistant_require_capability_internal_v1')>0
  and strpos(prosrc,'jsonb_object_agg(entity_id')>0)::int as unpaged_name_search
from pg_proc where oid =
  'assistant_runtime.inventory_name_hits_internal_v1(text,text,text,jsonb,jsonb,text,text,integer,text)'::regprocedure;
select 1/(md5(prosrc)='6b891b4dc68480f8fca604a1fa8dc512' and strpos(prosrc,'when d.store_highlight')=0)::int as no_measure_from_display
from pg_proc where oid =
  'assistant_runtime.inventory_dimensions_internal_v1(uuid,uuid[],jsonb,jsonb)'::regprocedure;
