-- Lo que se vende a pedido con poco entre el precio y lo que el proveedor cobra
-- hoy (sólo lectura). La corre la inspección nocturna
-- (docs/development/INSPECCION_DEL_ERP.md, «Todas las noches»).
--
-- `margen_pct` es lo que queda del precio después del costo de hoy con IVA.
-- Negativo: está bajo el costo y la tienda ya no lo vende (`below_cost`).
-- `otros_del_modelo` son las tallas y colores que llevan el mismo precio.
with hoy as (
  select p.id, p.tenant_id, p.supplier_code, p.barcode,
         coalesce(nullif(btrim(p.website_name), ''), p.name) as producto,
         coalesce(p.website_price, p.price) as precio,
         round(p.cost * public.catalog_tax_factor_v1(p.tax_rate)) as costo_con_iva,
         public.catalog_product_web_block_v1(p, public.catalog_web_policy_v1(p.tenant_id)) as bloqueo
    from public.products p
    join public.product_on_order_terms terms
      on terms.product_id = p.id and terms.tenant_id = p.tenant_id and terms.is_active
   where p.is_active and p.is_published and p.show_on_website
     and coalesce(p.cost, 0) > 0
     and coalesce(p.stock_quantity, p.inventory_qty, 0) <= 0
)
select hoy.producto, hoy.supplier_code as codigo, hoy.barcode as codigo_de_barras,
       hoy.precio, hoy.costo_con_iva,
       round((hoy.precio - hoy.costo_con_iva) / nullif(hoy.precio, 0) * 100, 1) as margen_pct,
       hoy.bloqueo,
       (select greatest(count(*) - 1, 0)
          from public.product_model_members mine
          join public.product_model_members sibling
            on sibling.model_id = mine.model_id and sibling.tenant_id = mine.tenant_id
         where mine.product_id = hoy.id and mine.tenant_id = hoy.tenant_id) as otros_del_modelo
  from hoy
 where hoy.precio < hoy.costo_con_iva / 0.85
 order by margen_pct, hoy.producto;
