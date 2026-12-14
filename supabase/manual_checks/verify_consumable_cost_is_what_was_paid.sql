-- Lectura después de 20261214210000: el costo de un insumo es lo que se pagó.
with bought as materialized (
  select line.tenant_id, line.product_id, invoice.date, invoice.created_at,
         sum(line.net_amount) / sum(line.quantity)
           * private.purchase_invoice_cost_factor_v1(line.tenant_id, invoice.id) as paid,
         array_agg(line.unit_cost) as listed
    from public.purchase_invoice_lines line
    join public.purchase_invoices invoice
      on invoice.tenant_id = line.tenant_id and invoice.id = line.purchase_invoice_id
    join public.products product
      on product.tenant_id = line.tenant_id and product.id = line.product_id
   where invoice.status in ('confirmed', 'received', 'paid')
     and line.line_kind = 'item' and line.quantity > 0 and line.net_amount > 0
     and product.is_active and not coalesce(product.track_stock, true)
     and not coalesce(product.is_service, false)
     and coalesce(product.product_type, 'product') <> 'service'
     and not coalesce(product.is_set, false)
     and not exists (
       select 1 from public.product_on_order_terms terms
        where terms.tenant_id = product.tenant_id and terms.product_id = product.id and terms.is_active)
   group by line.tenant_id, line.product_id, invoice.id, invoice.date, invoice.created_at
), latest as (
  select distinct on (tenant_id, product_id) tenant_id, product_id, round(paid, 2) as paid
    from bought order by tenant_id, product_id, date desc, created_at desc
)
select 'ningún insumo cuyo costo salió de una compra quedó en otro precio' as check_name,
       not exists (
         select 1 from latest
           join public.products product
             on product.tenant_id = latest.tenant_id and product.id = latest.product_id
          where product.cost is distinct from latest.paid
            and exists (
              select 1 from bought
               cross join lateral unnest(bought.listed || bought.paid) as price(value)
               where bought.tenant_id = product.tenant_id and bought.product_id = product.id
                 and abs(price.value - product.cost) <= 1)
       ) as ok
union all
select 'se revisa cada noche',
       exists (select 1 from cron.job where jobname = 'vinabike_consumable_cost_follows_purchase' and active)
union all
select 'nadie la llama desde la app',
       not has_function_privilege('authenticated', to_regprocedure('private.consumable_cost_follows_purchase_v1(uuid)'), 'execute')
       and not has_function_privilege('anon', to_regprocedure('private.consumable_cost_follows_purchase_v1(uuid)'), 'execute');
