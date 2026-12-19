-- Verifica 20261219044500_a_definition_change_holds_the_builders.sql. Corre en solo lectura.
-- La consulta divide por la comparación: si falla, «division by zero».

select 1 / (position('pg_advisory_xact_lock(hashtextextended(''catalog_search_documents_build'', 0))' in prosrc)
            between 1 and position('insert into public.catalog_search_documents_pending' in prosrc))::integer
       as el_cambio_retiene_a_los_constructores
  from pg_proc where oid = 'public.catalog_search_documents_forget_all_internal_v1()'::regprocedure;
