-- Read-back de 20261204230000_retire_gemini_product_embeddings.
select 1 / (case when not exists (
  select 1 from information_schema.columns
  where table_schema = 'public' and table_name = 'products' and column_name = 'embedding'
) then 1 else 0 end) as la_columna_de_huellas_ya_no_existe;

select 1 / (case when not exists (
  select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname = 'match_products_semantic'
) then 1 else 0 end) as la_busqueda_por_parecido_ya_no_existe;

select 1 / (case when exists (
  select 1 from pg_class c
  where c.oid = 'public.products_with_sets'::regclass
    and 'security_invoker=true' = any(c.reloptions)
) and has_table_privilege('authenticated', 'public.products_with_sets', 'select')
  and has_table_privilege('service_role', 'public.products_with_sets', 'select')
then 1 else 0 end) as la_vista_sigue_igual_sin_la_huella;

select 1 / (case when (select count(*) from private.products_embedding_archive_20261204) > 0
then 1 else 0 end) as las_huellas_quedaron_guardadas_aparte;
