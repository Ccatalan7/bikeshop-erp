-- Read-back for 20261204234000_public_search_brand_counts.sql.
-- Each denominator is catalog- or data-derived: an absent change fails SQL.
select 1 / count(*)::integer as facet_counts_open_to_the_store
from pg_proc
where oid = 'public.get_public_search_facet_counts_v1(uuid,text,boolean,boolean)'::regprocedure
  and prosecdef
  and has_function_privilege('anon', oid, 'execute')
  and has_function_privilege('service_role', oid, 'execute');

select 1 / count(*)::integer as category_counts_read_the_one_owner
from pg_proc
where oid = 'public.get_public_search_category_counts_v1(uuid,text,boolean,boolean)'::regprocedure
  and prosrc like '%get_public_search_facet_counts_v1%'
  and has_function_privilege('anon', oid, 'execute');

-- The owner's search: «weinmann» names its brand, with its logo.
select 1 / count(*)::integer as weinmann_has_its_brand
from public.get_public_search_facet_counts_v1(
  '5443b130-cc28-45af-a420-cd500b288890'::uuid, 'weinmann', false, true) f
where f.facet_key = 'brand'
  and f.value_label = 'Weinmann'
  and f.value_image is not null
  and f.item_count > 0;

-- The categories are the ones the store read before.
select 1 / count(*)::integer as weinmann_still_in_llantas
from public.get_public_search_category_counts_v1(
  '5443b130-cc28-45af-a420-cd500b288890'::uuid, 'weinmann', false, true) c
join public.product_categories category on category.id = c.category_id
where category.name = 'Llantas'
  and c.item_count > 0;
