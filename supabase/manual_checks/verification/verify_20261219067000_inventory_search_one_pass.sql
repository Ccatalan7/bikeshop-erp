-- Verificar la firma, el cuerpo y los permisos de las once funciones de 067000.
-- Los auxiliares sólo se alcanzan a través de la RPC con autoridad del taller.
with expected(signature,digest) as (values
    ('assistant_runtime.inventory_catalog_v10(uuid,text)','795c80457060a2da136bdf270487127e'),
    ('assistant_runtime.inventory_infer_v10(uuid,text[],jsonb)','c0e3412160604e98b26c9f66c96d673b'),
    ('assistant_runtime.inventory_part_v10(uuid,text,text,text)','db4fe4253392a8918acca6b3d45ca599'),
    ('assistant_runtime.inventory_number_v10(numeric,text,jsonb)','a2a43dd7fb5eb3f7138ea09704b60f08'),
    ('assistant_runtime.inventory_definitions_v10(uuid)','e154971962a540939fcf40acbf2e2a43'),
    ('assistant_runtime.inventory_source_v10(uuid,uuid,uuid,text,jsonb,text,text,text)','647a2ac8e9c4a5d7c31c8f73bc72b01f'),
    ('assistant_runtime.inventory_dimensions_v10(uuid,uuid[],jsonb,jsonb,jsonb)','2d476dbd0c6f5b24b35be7988b0b4201'),
    ('assistant_runtime.inventory_text_v10(text,text,text,text,text,text)','2b4e18223b3c1c82a61d70c9d54f995e'),
    ('assistant_runtime.inventory_validate_v10(uuid,jsonb,jsonb)','e83928c8aaf5d41f7efde21b0fb61484'),
    ('assistant_runtime.inventory_plan_v10(uuid,text,text,text,assistant_runtime.inventory_product_v10[],jsonb,boolean,text[],integer,jsonb)','e5647e1a4cb2182b8e3ab89f02431548'),
    ('public.assistant_search_inventory_v10(text,text,text,jsonb,jsonb,text,text,integer,text,text)','a23c1ae3e496a6eeb0a640f9969e806e')
)
select 1/coalesce(bool_and(
  p.oid is not null and md5(p.prosrc)=e.digest
  and p.prolang=(select oid from pg_language where lanname='plpgsql')
  and not has_function_privilege('anon',p.oid,'execute')
  and not has_function_privilege('service_role',p.oid,'execute')
  and case when p.pronamespace='public'::regnamespace then
    p.prosecdef and p.provolatile='s' and p.prorettype='jsonb'::regtype
    and 'search_path=pg_catalog, public, pg_temp'=any(p.proconfig)
    and 'statement_timeout=4500ms'=any(p.proconfig)
    and has_function_privilege('authenticated',p.oid,'execute')
    and strpos(p.prosrc,'assistant_require_capability_internal_v1')>0
  else
    not p.prosecdef and p.provolatile in ('s','i')
    and not has_function_privilege('authenticated',p.oid,'execute')
  end
),false)::int as inventory_search_one_pass
from expected e left join pg_proc p on p.oid=to_regprocedure(e.signature);

-- El código no vuelve a entrar al catálogo ni a las búsquedas anteriores.
with bodies as (
  select string_agg(p.prosrc,E'\n') src
    from pg_proc p
   where (p.pronamespace='assistant_runtime'::regnamespace and p.proname ~ '^inventory_.*_v10$')
      or p.oid='public.assistant_search_inventory_v10(text,text,text,jsonb,jsonb,text,text,integer,text,text)'::regprocedure
)
select 1/(regexp_count(src,'public[.]products\M')=1
  and src !~ 'assistant_search_inventory_v[789]\M|inventory_name_hits_internal_v1|pg_get_functiondef'
  and regexp_count(src,'inventory_infer_v10\(')=1
  and not has_type_privilege('authenticated','assistant_runtime.inventory_product_v10','usage')
  and not has_type_privilege('anon','assistant_runtime.inventory_product_v10','usage')
)::int as one_catalog_and_one_inference from bodies;
