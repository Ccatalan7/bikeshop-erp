-- Relectura de 20261214220000_supplier_feed_tells_its_age en producción.
select 1 / (case when body like '%feed.reserve_units%' and body like '%max_source_age_hours%'
                 then 1 else 0 end) as la_oferta_lee_la_reserva_y_la_edad
  from (select pg_get_functiondef(
    'public.product_on_order_offer_internal_v1(uuid, uuid[])'::regprocedure) as body) offer;

select 1 / (case when body like '%written_at_local%' then 1 else 0 end) as la_lectura_guarda_la_hora_del_archivo
  from (select pg_get_functiondef(
    'public.finish_supplier_catalog_feed_run_v1(uuid, text[], jsonb)'::regprocedure) as body) finish;

select 1 / (case when body like '%attributes = incoming.attributes%' then 1 else 0 end) as el_contenido_guarda_los_atributos
  from (select pg_get_functiondef(
    'public.apply_supplier_catalog_feed_content_v1(uuid, jsonb)'::regprocedure) as body) content;

select 1 / (case when count(*) = 0 then 1 else 0 end) as el_feed_anterior_conserva_sus_reglas
  from public.supplier_catalog_feeds
 where format = 'mkr_csv_v1'
   and (reserve_units is not null or max_source_age_hours is not null);

select 1 / (case when count(*) = 0 then 1 else 0 end) as las_tablas_del_feed_no_salen_por_la_api
  from unnest(array['anon', 'authenticated']) as grantee(name)
 cross join unnest(array['public.supplier_catalog_feeds', 'public.supplier_catalog_feed_items']) as relation(name)
 where has_table_privilege(grantee.name, relation.name, 'SELECT');

select 1 / (case when count(*) > 0 then 1 else 0 end) as lo_que_se_vende_a_pedido_sigue_a_la_venta
  from public.tenants tenant
 cross join lateral public.product_on_order_offer_internal_v1(tenant.id) offer;
