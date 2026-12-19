-- Verifica 20261219045000_public_listings_keep_their_plans.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

select 1 / (count(*) = 8 and bool_and(l.lanname = 'plpgsql'))::integer as todas_guardan_su_plan
  from (values
    ('public.catalog_on_order_product_ids_internal_v1(uuid)'),
    ('public.spec_public_facet_matches_internal_v1(uuid,jsonb,text)'),
    ('public.get_public_spec_option_labels_v1(uuid)'),
    ('public.get_public_featured_products(uuid,integer)'),
    ('public.get_public_showcase_products_v1(uuid,text,uuid[],integer)'),
    ('public.get_public_product_facets_v2(uuid,uuid[],text,text,boolean,uuid[],numeric,numeric,jsonb,boolean,boolean)'),
    ('public.get_public_products_faceted_v2(uuid,uuid[],text,text,boolean,uuid[],numeric,numeric,jsonb,text,integer,integer,boolean,boolean)'),
    ('public.get_public_search_facet_counts_v1(uuid,text,boolean,boolean)')
  ) expected(fn)
  join pg_proc p on p.oid = expected.fn::regprocedure
  join pg_language l on l.oid = p.prolang;

select 1 / (bool_and(has_function_privilege(r, f, 'execute')))::integer as la_tienda_sigue_pudiendo_pedirlas
  from unnest(array['anon', 'authenticated']) r
  cross join unnest(array[
    'public.get_public_spec_option_labels_v1(uuid)',
    'public.get_public_featured_products(uuid,integer)',
    'public.get_public_showcase_products_v1(uuid,text,uuid[],integer)',
    'public.get_public_product_facets_v2(uuid,uuid[],text,text,boolean,uuid[],numeric,numeric,jsonb,boolean,boolean)',
    'public.get_public_products_faceted_v2(uuid,uuid[],text,text,boolean,uuid[],numeric,numeric,jsonb,text,integer,integer,boolean,boolean)',
    'public.get_public_search_facet_counts_v1(uuid,text,boolean,boolean)']) f;

-- El listado y sus filtros le niegan el permiso a service_role desde que nacieron
-- (20260916210000), y los dos ayudantes no se llaman desde afuera.
select 1 / (not bool_or(has_function_privilege(r, f, 'execute')))::integer as lo_cerrado_sigue_cerrado
  from (values
    ('service_role', 'public.get_public_product_facets_v2(uuid,uuid[],text,text,boolean,uuid[],numeric,numeric,jsonb,boolean,boolean)'),
    ('service_role', 'public.get_public_products_faceted_v2(uuid,uuid[],text,text,boolean,uuid[],numeric,numeric,jsonb,text,integer,integer,boolean,boolean)'),
    ('anon', 'public.catalog_on_order_product_ids_internal_v1(uuid)'),
    ('authenticated', 'public.catalog_on_order_product_ids_internal_v1(uuid)'),
    ('anon', 'public.spec_public_facet_matches_internal_v1(uuid,jsonb,text)'),
    ('authenticated', 'public.spec_public_facet_matches_internal_v1(uuid,jsonb,text)')
  ) closed(r, f);
