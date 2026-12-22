-- 20261223020000: falla si la lista para citar vuelve a poner el número exacto de
-- una sola clase, o si cambió quién la puede usar.
select 1 / (count(*) = 1)::integer as afirma_exacto_en_todas_las_clases
  from pg_proc
 where oid = 'public.assistant_reference_search_v1(text,jsonb,integer)'::regprocedure
   and prosecdef
   and position('order by document.place, document.number desc limit 12' in prosrc) > 0
   and exists (select 1 from unnest(proconfig) setting where setting like 'search_path=%');

select 1 / (
  has_function_privilege('authenticated',
    'public.assistant_reference_search_v1(text,jsonb,integer)', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.assistant_reference_search_v1(text,jsonb,integer)', 'EXECUTE')
)::integer as afirma_quien_la_usa;
