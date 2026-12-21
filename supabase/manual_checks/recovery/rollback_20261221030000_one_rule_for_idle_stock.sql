-- Vuelta atrás de 20261221030000: el resultado y la memoria del negocio vuelven a decidir cada uno
-- su stock parado. No cambia ningún dato.
begin;
set local lock_timeout = '5s';

do $patch$
declare
  v_body text := pg_get_functiondef('public.business_result_internal(uuid, integer, timestamptz)'::regprocedure);
  v_now constant text := $now$  v_books := v_books || (
    select jsonb_build_object('idleStockProducts', count(*), 'idleStockCost', round(coalesce(sum(idle.cost_value), 0)))
      from public.idle_stock_internal(p_tenant_id, p_now) idle);
$now$;
  v_before constant text := $before$  v_books := v_books || (
    with last_sale as (
      select coalesce(item.merged_into_product_id, item.id) as product_id, max(coalesce(movement.date, movement.created_at)) as at
        from public.stock_movements movement
        join public.products item on item.id = movement.product_id and item.tenant_id = movement.tenant_id
       where movement.tenant_id = p_tenant_id and movement.movement_type in ('sale', 'sales_invoice')
       group by 1
    )
    select jsonb_build_object('idleStockProducts', count(*), 'idleStockCost', round(coalesce(sum(item.inventory_qty * coalesce(item.cost, 0)), 0)))
      from public.products item
      left join last_sale on last_sale.product_id = item.id
     where item.tenant_id = p_tenant_id and item.is_active and not coalesce(item.is_service, false) and coalesce(item.track_stock, true)
       and item.inventory_qty > 0 and item.created_at < p_now - interval '1 year'
       and coalesce(last_sale.at, '-infinity') < p_now - interval '1 year');
$before$;
begin
  if position(v_now in v_body) = 0 then
    raise exception 'business_result_internal no lee idle_stock_internal';
  end if;
  execute replace(v_body, v_now, v_before);
end
$patch$;

do $patch$
declare
  v_body text := pg_get_functiondef('public.shop_manual_facts_internal(uuid, timestamptz)'::regprocedure);
  v_now constant text := $now$  ), still as (
    select coalesce(category.name, 'Sin categoría') as name, count(*) as n, sum(idle.cost_value) as money
      from public.idle_stock_internal(p_tenant_id, p_now) idle
      left join public.product_categories category on category.id = idle.category_id and category.tenant_id = p_tenant_id
     group by 1
$now$;
  v_before constant text := $before$  ), moved as (
    select move.product_id, max(move.date) filter (where move.quantity < 0) as sold
      from public.stock_movements move where move.tenant_id = p_tenant_id group by 1
  ), still as (
    select coalesce(category.name, 'Sin categoría') as name, count(*) as n,
           sum(coalesce(product.stock_quantity, product.inventory_qty, 0) * coalesce(product.cost, 0)) as money
      from public.products product
      left join public.product_categories category on category.id = product.category_id and category.tenant_id = p_tenant_id
      left join moved on moved.product_id = product.id
     where product.tenant_id = p_tenant_id and product.is_active and coalesce(product.stock_quantity, product.inventory_qty, 0) > 0
       and product.created_at < p_now - interval '365 days' and coalesce(moved.sold, '-infinity') < p_now - interval '365 days'
     group by 1
$before$;
begin
  if position(v_now in v_body) = 0 then
    raise exception 'shop_manual_facts_internal no lee idle_stock_internal';
  end if;
  execute replace(v_body, v_now, v_before);
end
$patch$;

drop function public.idle_stock_internal(uuid, timestamptz);

commit;
