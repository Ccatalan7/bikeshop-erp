-- El contrato público sigue intacto y el detalle sólo lo leen sus dos consumidores.
with expected(fn, body, is_definer, volatility) as (values
  ('public.mechanic_job_is_test_fixture_internal(text,text,text,text,text,text,text,text,integer,text)','5376d68c6ec8f2f50436b190245c7771',false,'i'),
  ('public.job_parts_display_internal(uuid,uuid[],timestamptz,boolean)','7212fb00c1bc8ff7a1e960f17d9d3d4e',false,'s'),
  ('public.job_parts_read_internal(uuid,uuid[],timestamptz)','c17f471b7a9b53fb5fe200e65d20d89d',true,'s'),
  ('public.home_queues_internal(uuid,timestamptz)','fc67df8c7099b0c96b9d5813cd79f610',true,'s')
)
select 1 / coalesce(bool_and(
   p.oid is not null and md5(p.prosrc)=e.body and language.lanname='plpgsql'
   and p.prosecdef=e.is_definer and p.provolatile::text=e.volatility
   and not has_function_privilege('authenticated',p.oid,'execute')
   and not has_function_privilege('anon',p.oid,'execute')
   and p.proconfig is not distinct from
       case when e.volatility='s' then array['search_path=pg_catalog, public'] end
),false)::int as home_classifies_jobs_once
from expected e
left join pg_proc p on p.oid=to_regprocedure(e.fn)
left join pg_language language on language.oid=p.prolang;

select 1 / (has_function_privilege('authenticated','public.home_queues_v1()','execute')
  and not has_function_privilege('anon','public.home_queues_v1()','execute')
  and not has_function_privilege('service_role','public.job_parts_display_internal(uuid,uuid[],timestamptz,boolean)','execute')
  and (select proparallel='s' from pg_proc where oid=
    'public.mechanic_job_is_test_fixture_internal(text,text,text,text,text,text,text,text,integer,text)'::regprocedure)
)::int as home_queues_contract;
