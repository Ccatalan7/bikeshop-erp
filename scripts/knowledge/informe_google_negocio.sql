-- Cifras de negocio del informe «Viñabike en Google» (parte «negocio» y la
-- historia de los pedidos web): reseñas de la ficha de Google, pedidos de
-- reseña por WhatsApp, los pedidos web recientes (pagados o no) y lo que cuesta
-- despachar una compra chica. Sólo lectura; sin nombres, correos ni teléfonos.
--
--   scripts/db/query.sh production --format json --file scripts/knowledge/informe_google_negocio.sql
--
-- La reseña la guarda google-public-data-refresh en website_settings; los
-- pedidos de reseña, whatsapp-review-requests. Procedimiento:
-- docs/wiki/sitio-web/fuentes/consolas-google.md, «El informe cada dos días».
with t as (select id from public.tenants where subdomain = 'vinabike'),
resenas as (
  select max(s.value) filter (where s.key = 'google_reviews_total') as total,
         max(s.value) filter (where s.key = 'google_reviews_rating') as nota,
         max(s.value) filter (where s.key = 'google_reviews_last_synced_at') as leido_el
    from public.website_settings s join t on s.tenant_id = t.id
   where s.key in ('google_reviews_total', 'google_reviews_rating', 'google_reviews_last_synced_at')),
pedidos_resena as (
  select count(*) filter (where r.status = 'sent') as enviados,
         count(*) filter (where r.status <> 'sent') as sin_enviar,
         count(*) filter (where r.status = 'sent' and r.created_at >= now() - interval '7 days') as enviados_7_dias,
         count(*) filter (where r.status = 'sent' and r.created_at >= now() - interval '28 days') as enviados_28_dias,
         min(r.created_at)::date::text as primero, max(r.created_at)::date::text as ultimo
    from public.whatsapp_review_requests r join t on r.tenant_id = t.id),
pedidos_web as (
  select o.order_number as pedido,
         (o.created_at at time zone 'America/Santiago')::date::text as fecha,
         o.status as estado, o.payment_status as pago, o.total::numeric as total,
         o.shipping_cost::numeric as despacho, o.delivery_type as entrega, o.shipping_state as region,
         (select string_agg(i.product_name || ' ×' || i.quantity, '; ' order by i.product_name)
            from public.online_order_items i
           where i.order_id = o.id and i.tenant_id = o.tenant_id) as productos
    from public.online_orders o join t on o.tenant_id = t.id
   where coalesce(o.is_test, false) = false and o.created_at >= now() - interval '60 days'
   order by o.created_at desc
   limit 20),
despacho as (
  select z.name as zona, r.max_order_gross::int as compra_hasta, r.shipping_gross::int as despacho
    from public.online_shipping_rate_tiers r
    join t on r.tenant_id = t.id
    left join public.online_shipping_zones z on z.id = r.zone_id and z.tenant_id = r.tenant_id
   where r.is_active and r.min_order_gross = 0)
select json_build_object(
  'resenas', (select row_to_json(x) from resenas x),
  'pedidos_resena', (select row_to_json(x) from pedidos_resena x),
  'pedidos_web', (select json_agg(row_to_json(x)) from pedidos_web x),
  'despacho', (select json_agg(row_to_json(x) order by x.despacho) from despacho x)
)::text as doc;
