-- Read-back for 20261212210000_set_conversion_preview_similarity.sql.
-- Each check divides by a catalog-derived condition: an absent change fails.
select 1 / (count(*) = 1)::integer as preview_scores_by_name_also_when_searching
from pg_proc
where oid = 'private.product_set_conversion_preview_internal_v1(uuid, uuid, uuid, jsonb, text)'::regprocedure
  and pg_get_functiondef(oid) not like '%then 1.0%'
  and pg_get_functiondef(oid) like '%''same_name'', lower(public.unaccent(coalesce(v_selected->>''name''%'
  and not has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute');
