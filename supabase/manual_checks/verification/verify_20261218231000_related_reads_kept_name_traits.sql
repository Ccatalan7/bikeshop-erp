-- Verifica 20261218231000_related_reads_kept_name_traits.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

select 1 / (position('document.related_size_label' in (
              select prosrc from pg_proc
               where oid = 'public.get_public_related_v2(uuid,uuid,integer)'::regprocedure)) > 0
            and position('catalog_search_documents_pending' in (
              select prosrc from pg_proc
               where oid = 'public.get_public_related_v2(uuid,uuid,integer)'::regprocedure)) > 0)::integer
       as lee_lo_guardado_si_esta_al_dia;
