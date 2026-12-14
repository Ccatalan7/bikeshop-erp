-- Relectura de 20261214223000_supplier_stock_says_the_file_hour en producción.
select 1 / (case when body like '%coalesce(feed.source_written_at, feed.last_ok_at)%'
                 then 1 else 0 end) as el_asistente_recibe_la_hora_del_archivo
  from (select pg_get_functiondef(
    'private.supplier_feed_stock_v1(uuid, text[], uuid[], integer)'::regprocedure) as body) stock;

select 1 / (case when count(*) = 0 then 1 else 0 end) as la_funcion_sigue_sin_salir_por_la_api
  from unnest(array['anon', 'authenticated']) as grantee(name)
 where has_function_privilege(grantee.name,
   'private.supplier_feed_stock_v1(uuid, text[], uuid[], integer)', 'EXECUTE');
