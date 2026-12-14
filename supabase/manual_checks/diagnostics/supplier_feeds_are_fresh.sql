-- ¿Cada archivo de proveedor está al día? (sólo lectura). La corre la
-- inspección nocturna (docs/development/INSPECCION_DEL_ERP.md, «Todas las
-- noches»).
--
-- Un archivo viejo saca de la venta todo lo que se vende a pedido de ese
-- proveedor, sin que nada lo diga: ni una lectura falla ni una pantalla avisa.
-- `horas_del_archivo` se cuenta desde que el proveedor lo escribió; si el
-- formato no dice su hora, desde nuestra lectura. `vende` es `false` cuando la
-- regla de venta ya lo da por vencido.
select supplier.name as proveedor,
       round(extract(epoch from clock_timestamp() - feed.last_ok_at) / 3600, 1) as horas_de_la_lectura,
       round(extract(epoch from clock_timestamp()
         - coalesce(feed.source_written_at, feed.last_ok_at)) / 3600, 1) as horas_del_archivo,
       feed.max_source_age_hours as tope_en_horas,
       coalesce(
         feed.last_ok_at > clock_timestamp() - interval '3 hours'
         and (
           feed.max_source_age_hours is null
           or feed.source_written_at
                > clock_timestamp() - make_interval(hours => feed.max_source_age_hours)
         ), false) as vende,
       feed.last_status as ultima_lectura,
       feed.consecutive_failures as fallas_seguidas,
       feed.listed_count as listados,
       feed.in_stock_count as con_stock,
       (select count(*) from public.product_on_order_terms terms
         where terms.tenant_id = feed.tenant_id
           and terms.supplier_id = feed.supplier_id
           and terms.is_active) as a_pedido_en_la_tienda
  from public.supplier_catalog_feeds feed
  join public.suppliers supplier
    on supplier.id = feed.supplier_id and supplier.tenant_id = feed.tenant_id
 where feed.enabled
 order by vende, horas_del_archivo desc;
