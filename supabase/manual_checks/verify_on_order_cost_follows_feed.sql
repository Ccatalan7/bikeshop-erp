-- 20261214100000: lo que se vende a pedido y nunca ha entrado a la bodega tiene
-- en products.cost lo que el proveedor cobra en su última lectura. Falla si la
-- lectura no actualiza el costo al cerrar, si el paso quedó al alcance de la
-- API, si algún costo sigue atrasado o si algo a la venta está bajo su costo.
-- SQL plano, sin control de transacción: corre por el envoltorio de lectura.
select 1 / case
  when pg_get_functiondef('public.finish_supplier_catalog_feed_run_v1(uuid,text[],jsonb)'::regprocedure)
         like '%perform private.on_order_cost_follows_feed_v1(v_feed_id);%exception when others then%'
   and not exists (
     select 1
       from pg_proc proc
       join pg_namespace namespace on namespace.oid = proc.pronamespace
       cross join unnest(array['anon', 'authenticated', 'service_role']) as grantee(name)
      where namespace.nspname = 'private'
        and proc.proname = 'on_order_cost_follows_feed_v1'
        and has_function_privilege(grantee.name, proc.oid, 'EXECUTE')
   )
   and to_regprocedure('private.on_order_cost_follows_feed_v1(uuid)') is not null
  then 1 else 0 end as la_lectura_actualiza_el_costo;

with hoy as (
  select p.id, p.cost,
         public.catalog_product_web_block_v1(p, public.catalog_web_policy_v1(p.tenant_id)) as bloqueo,
         coalesce(p.website_price, p.price) as precio,
         public.catalog_tax_factor_v1(p.tax_rate) as iva,
         round(least(
           item.price_net * (1 - coalesce(feed.account_discount_percent, 0) / 100.0),
           case
             when item.price_offer_net > 0
              and item.price_offer_net < coalesce(nullif(item.price_before_net, 0), item.price_net)
               then item.price_offer_net
           end
         )) as costo_hoy
    from public.supplier_catalog_feeds feed
    join public.product_on_order_terms terms
      on terms.tenant_id = feed.tenant_id and terms.supplier_id = feed.supplier_id and terms.is_active
    join public.products p on p.id = terms.product_id and p.tenant_id = terms.tenant_id
    cross join lateral (
      select i.price_net, i.price_before_net, i.price_offer_net
        from public.supplier_catalog_feed_items i
       where i.tenant_id = feed.tenant_id and i.feed_id = feed.id and i.is_listed
         and (
           i.supplier_sku = p.supplier_code
           or (i.barcode in (p.barcode, p.supplier_code, p.sku) and i.barcode not in ('', '0'))
         )
       order by (i.supplier_sku = p.supplier_code) desc nulls last, i.stock desc
       limit 1
    ) item
   where feed.enabled
     and feed.last_ok_at is not null
     and item.price_net > 0
     and coalesce(p.stock_quantity, p.inventory_qty, 0) <= 0
     and not exists (
       select 1 from public.product_cost_ledger ledger
        where ledger.tenant_id = p.tenant_id
          and ledger.root_product_id = coalesce(p.merged_into_product_id, p.id)
     )
)
select 1 / case
  when (select count(*) from hoy) > 100
   and not exists (select 1 from hoy where costo_hoy > 0 and cost is distinct from costo_hoy)
   and not exists (select 1 from hoy where bloqueo is null and precio < costo_hoy * iva)
  then 1 else 0 end as ningun_costo_atrasado;
