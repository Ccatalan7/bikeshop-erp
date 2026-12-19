-- Verifica 20261219044000_search_documents_never_keep_an_old_sheet.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

select 1 / (bool_and(position('catalog_search_documents_note_missing_internal_v1' in prosrc) > 0))::integer as un_cambio_sin_documento_se_anota
  from pg_proc where oid in ('public.catalog_search_documents_forget_fact_internal_v1()'::regprocedure, 'public.catalog_search_documents_forget_fact_value_internal_v1()'::regprocedure);

select 1 / (bool_and(position('catalog_search_documents_build' in prosrc) > 0))::integer as un_constructor_a_la_vez
  from pg_proc where oid in ('public.catalog_search_documents_refresh_v1(integer)'::regprocedure, 'public.catalog_search_documents_reconcile_v1(integer,interval)'::regprocedure);

select 1 / (not has_function_privilege('anon', 'public.catalog_search_documents_note_missing_internal_v1(uuid,uuid)', 'execute')
            and not has_function_privilege('authenticated', 'public.catalog_search_documents_note_missing_internal_v1(uuid,uuid)', 'execute'))::integer as nadie_de_afuera_la_llama;
