-- Verifica 20261219041000_related_reads_only_what_can_relate.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

select 1 / (position('wanted as materialized' in prosrc) > 0
            and position('join products on products.id = wanted.id' in prosrc) > 0)::integer
       as lee_solo_lo_que_puede_relacionarse
  from pg_proc where oid = 'public.get_public_related_v2(uuid,uuid,integer)'::regprocedure;
