-- Verifica 20261218230000_name_traits_kept_with_search_documents.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Cada documento tiene sus rasgos, y son los que da su nombre hoy.
select 1 / (not exists (
              select 1
                from public.catalog_search_documents document
                join public.products product
                  on product.tenant_id = document.tenant_id
                 and product.id = document.product_id
               where document.related_is_kids is distinct from public.catalog_related_is_kids_internal_v1(
                       coalesce(nullif(document.name_n, ''), lower(product.name)))
                  or document.related_size_label is distinct from public.catalog_related_size_label_internal_v1(product.name)
                  or document.related_chain_width is distinct from public.catalog_related_chain_width_internal_v1(product.name)))::integer
       as rasgos_guardados_y_al_dia;

-- El constructor los escribe.
select 1 / (position('related_is_kids = excluded.related_is_kids' in (
              select prosrc from pg_proc
               where oid = 'public.catalog_search_documents_build_internal_v1(uuid,uuid[])'::regprocedure)) > 0)::integer
       as el_constructor_los_escribe;
