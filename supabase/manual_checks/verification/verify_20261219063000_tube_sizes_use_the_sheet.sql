-- Sin datos del taller. Contrato, permisos y equivalencia de notaciones.
select 1 / coalesce((
  p.prosecdef and p.provolatile='s'
  and strpos(p.prosrc,'public.assistant_require_capability_internal_v1')>0
  and strpos(p.prosrc,'public.inventory_available_quantity_v1')>0
  and strpos(p.prosrc,'public.assistant_tube_match_internal_v1')>0
  and strpos(p.prosrc,'technical_match <> ''unverified''')>0
  and has_function_privilege('authenticated',p.oid,'execute')
  and not has_function_privilege('anon',p.oid,'execute')
  and not has_function_privilege('authenticated','public.assistant_tube_measure_internal_v1(text)','execute')
  and not has_function_privilege('authenticated','public.assistant_tube_match_internal_v1(jsonb,text,jsonb)','execute')
  and public.assistant_tube_match_internal_v1(
      public.assistant_tube_measure_internal_v1('28-622'), 'Cámara 700 × 25/38C', '{}'
    )->>'source' = 'identity_fallback'
),false)::integer as tube_sizes_use_the_sheet
from pg_proc p
where p.oid = 'public.assistant_search_inventory_v8(text,text,text,jsonb,jsonb,text,text,integer,text,text)'::regprocedure;
