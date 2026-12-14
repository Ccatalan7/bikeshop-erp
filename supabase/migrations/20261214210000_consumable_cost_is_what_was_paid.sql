-- El costo de un insumo es lo que se pagó la última vez (2026-12-14, R-90).
--
-- Un insumo no lleva stock y por eso no tiene tarjeta de costo: su costo es el
-- que se escribió al crear la ficha. Casi siempre se copió de la línea de una
-- compra, con el precio de antes del descuento, y nada lo volvía a mirar: una
-- ficha decía el triple de lo pagado, y otra seguía en el precio de junio con
-- una compra de noviembre.
--
-- Cada noche, el costo que salió de una compra sigue a la última: con el
-- descuento del documento y sin el impuesto que se recupera, la misma cuenta
-- que usa la tarjeta de los demás productos. Sólo si el costo de la ficha es el
-- de alguna de sus compras, porque eso prueba que las dos hablan de la misma
-- unidad. Una gruesa de rayos se compra entera y la ficha guarda el rayo; y lo
-- que una persona escribió a mano no calza con ninguna compra. A esos no se les
-- toca nada.

begin;

set local lock_timeout = '5s';

create function private.consumable_cost_follows_purchase_v1(p_tenant_id uuid default null)
returns integer
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_changed integer := 0;
begin
  with bought as materialized (
    select line.tenant_id, line.product_id, invoice.date, invoice.created_at,
           sum(line.net_amount) / sum(line.quantity)
             * private.purchase_invoice_cost_factor_v1(line.tenant_id, invoice.id) as paid,
           array_agg(line.unit_cost) as listed
      from public.purchase_invoice_lines line
      join public.purchase_invoices invoice
        on invoice.tenant_id = line.tenant_id
       and invoice.id = line.purchase_invoice_id
      join public.products product
        on product.tenant_id = line.tenant_id
       and product.id = line.product_id
     where (p_tenant_id is null or line.tenant_id = p_tenant_id)
       and invoice.status in ('confirmed', 'received', 'paid')
       and line.line_kind = 'item'
       and line.quantity > 0
       and line.net_amount > 0
       and product.is_active
       and not coalesce(product.track_stock, true)
       and not coalesce(product.is_service, false)
       and coalesce(product.product_type, 'product') <> 'service'
       and not coalesce(product.is_set, false)
       -- El costo de lo que se vende a pedido sigue al precio del proveedor.
       and not exists (
         select 1
           from public.product_on_order_terms terms
          where terms.tenant_id = product.tenant_id
            and terms.product_id = product.id
            and terms.is_active
       )
     group by line.tenant_id, line.product_id, invoice.id, invoice.date, invoice.created_at
  ), latest as (
    select distinct on (bought.tenant_id, bought.product_id)
           bought.tenant_id, bought.product_id, round(bought.paid, 2) as paid
      from bought
     order by bought.tenant_id, bought.product_id, bought.date desc, bought.created_at desc
  )
  update public.products product
     set cost = latest.paid
    from latest
   where product.tenant_id = latest.tenant_id
     and product.id = latest.product_id
     and latest.paid > 0
     and product.cost is distinct from latest.paid
     and exists (
       select 1
         from bought
        cross join lateral unnest(bought.listed || bought.paid) as price(value)
        where bought.tenant_id = product.tenant_id
          and bought.product_id = product.id
          and abs(price.value - product.cost) <= 1
     );
  get diagnostics v_changed = row_count;
  return v_changed;
end;
$function$;

revoke all on function private.consumable_cost_follows_purchase_v1(uuid)
  from public, anon, authenticated, service_role;

comment on function private.consumable_cost_follows_purchase_v1(uuid) is
  'El costo de un insumo que salió de una compra sigue a la última compra, con su descuento. Lo escrito a mano y lo que se compra por paquete no se toca.';

-- Los que ya estaban.
select private.consumable_cost_follows_purchase_v1();

do $$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is null then
    raise notice 'pg_cron no está: el costo de los insumos no quedó programado';
    return;
  end if;
  perform cron.schedule(
    'vinabike_consumable_cost_follows_purchase', '33 7 * * *',
    'select private.consumable_cost_follows_purchase_v1();'
  );
end
$$;

commit;
