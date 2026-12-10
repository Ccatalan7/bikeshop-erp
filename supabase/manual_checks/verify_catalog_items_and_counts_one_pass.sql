-- Read-back for 20261209214300_catalog_items_and_counts_one_pass.sql (R-39).
-- Each check divides by its comparison: an absent change fails at SQL level.

-- La pasada única existe, con privilegios, y sólo la llama el ERP.
select 1 / (count(*) = 1)::integer as one_pass_reader_for_the_erp
from pg_proc
where oid = to_regprocedure('public.catalog_web_items_with_counts_v1(uuid)')
  and prosecdef
  and provolatile = 's'
  and prorettype = 'json'::regtype
  and has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('anon', oid, 'execute');

-- El conteo por categoría tiene un dueño interno: nadie lo llama de afuera.
select 1 / (count(*) = 1)::integer as category_rollup_is_internal
from pg_proc
where oid = to_regprocedure('public.catalog_category_counts_internal_v1(uuid,uuid[],text[])')
  and not has_function_privilege('anon', oid, 'execute')
  and not has_function_privilege('authenticated', oid, 'execute')
  and not has_function_privilege('service_role', oid, 'execute');

-- Las dos lecturas de categorías cuentan con ese dueño.
select 1 / (count(*) = 2)::integer as readers_count_with_the_rollup
from pg_proc
where oid in (
    'public.catalog_category_counts_v1(uuid)'::regprocedure,
    to_regprocedure('public.catalog_web_items_with_counts_v1(uuid)')
  )
  and pg_get_functiondef(oid) like '%catalog_category_counts_internal_v1(%';

-- La pasada única calcula la lista una sola vez.
select 1 / (count(*) = 1)::integer as one_pass_computes_the_list_once
from pg_proc
where oid = to_regprocedure('public.catalog_web_items_with_counts_v1(uuid)')
  and (length(pg_get_functiondef(oid))
       - length(replace(pg_get_functiondef(oid), 'catalog_web_items_v1(', '')))
      / length('catalog_web_items_v1(') = 1;

-- La regla de la marca normaliza el nombre una vez por llamada.
select 1 / (count(*) = 1)::integer as brand_rule_reads_the_name_once
from pg_proc
where oid = 'public.catalog_brand_from_words_v1(text,uuid[],text[])'::regprocedure
  and pg_get_functiondef(oid) like '%text_words as materialized%';

-- La lista corre esa regla una vez por producto y lee la política una vez.
select 1 / (count(*) = 1)::integer as list_suggests_once_and_reads_policy_once
from pg_proc
where oid = 'public.catalog_web_items_v1(uuid)'::regprocedure
  and pg_get_functiondef(oid) like '%suggested as materialized%'
  and pg_get_functiondef(oid) like '%catalog_product_web_block_v1(p, v_policy)%';

-- Se lee como alguien del taller, igual que la pantalla: una persona con una
-- sola ficha activa, que la guardia lee como de Viñabike.
select set_config('request.jwt.claims',
         json_build_object('sub', profile.user_id, 'role', 'authenticated')::text,
         true) is not null as session_claims,
       set_config('request.jwt.claim.sub', profile.user_id::text, true) is not null
         as session_sub
  from public.user_profiles profile
  join public.tenants tenant
    on tenant.id = profile.tenant_id
 where tenant.subdomain = 'vinabike'
   and profile.is_active is true
   and (select count(*)
          from public.user_profiles other
          join public.tenants other_tenant
            on other_tenant.id = other.tenant_id
           and other_tenant.is_active is true
         where other.user_id = profile.user_id
           and other.is_active is true) = 1
 order by profile.user_id
 limit 1;

-- La pasada única responde todos los productos del taller y todas sus
-- categorías activas.
select 1 / (
         json_array_length(pass.v -> 'items') = (
           select count(*) from public.products product
            where product.tenant_id = pass.tenant_id)
     and json_array_length(pass.v -> 'categories') = (
           select count(*) from public.product_categories category
            where category.tenant_id = pass.tenant_id
              and category.is_active = true)
       )::integer as one_pass_answers_every_product_and_category
  from (select tenant.id as tenant_id,
               public.catalog_web_items_with_counts_v1(tenant.id) as v
          from public.tenants tenant
         where tenant.subdomain = 'vinabike') pass;

-- Y responde lo mismo que la lista y las categorías por separado, en el
-- mismo orden.
select 1 / (
         (pass.v -> 'items')::text = (
           select json_agg(item order by coalesce(nullif(btrim(item.website_name), ''), item.name),
                           item.id)::text
             from public.catalog_web_items_v1(pass.tenant_id) item)
     and (pass.v -> 'categories')::text = (
           select json_agg(category order by category.full_path nulls last, category.name,
                           category.category_id)::text
             from public.catalog_category_counts_v1(pass.tenant_id) category)
       )::integer as one_pass_answers_like_the_two_readers
  from (select tenant.id as tenant_id,
               public.catalog_web_items_with_counts_v1(tenant.id) as v
          from public.tenants tenant
         where tenant.subdomain = 'vinabike') pass;
