-- Una sola regla para el stock parado (2026-12-21, inspección de Inventario y catálogo).
--
-- «Lo que no se ha vendido en un año» se decidía en dos lugares. El resultado del negocio miraba
-- la última venta (`sale`, `sales_invoice`) y le contaba a la ficha que quedó lo vendido de las
-- que se unieron a ella. La memoria del negocio daba por vendido cualquier movimiento con cantidad
-- negativa: la devolución de una compra, el ajuste del 12 de diciembre contra el libro, el
-- traspaso al unir dos fichas o al armar un juego. Medido esa noche: 256 fichas paradas en una
-- y 249 en la otra; las 7 que faltaban eran el 5,4 % de la plata parada.
--
-- Queda `idle_stock_internal`, con la regla del resultado, y las dos la leen. No cambia ningún dato.
--
-- Prueba: supabase/tests/one_rule_for_idle_stock.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261221030000_one_rule_for_idle_stock.sql

begin;
set local lock_timeout = '5s';

create or replace function public.idle_stock_internal(p_tenant_id uuid, p_now timestamptz default now())
returns table (product_id uuid, category_id uuid, quantity integer, cost_value numeric)
language sql
stable security definer
set search_path to 'pg_catalog', 'public'
as $function$
  -- Lo vendido de una ficha unida cuenta para la que quedó.
  with last_sale as (
    select coalesce(item.merged_into_product_id, item.id) as product_id, max(coalesce(movement.date, movement.created_at)) as at
      from public.stock_movements movement
      join public.products item on item.id = movement.product_id and item.tenant_id = movement.tenant_id
     where movement.tenant_id = p_tenant_id and movement.movement_type in ('sale', 'sales_invoice')
     group by 1
  )
  select item.id, item.category_id, item.inventory_qty, item.inventory_qty * coalesce(item.cost, 0)
    from public.products item
    left join last_sale on last_sale.product_id = item.id
   where item.tenant_id = p_tenant_id and item.is_active and not coalesce(item.is_service, false) and coalesce(item.track_stock, true)
     and item.inventory_qty > 0 and item.created_at < p_now - interval '1 year'
     and coalesce(last_sale.at, '-infinity') < p_now - interval '1 year'
$function$;

revoke all on function public.idle_stock_internal(uuid, timestamptz) from public, anon, authenticated, service_role;
comment on function public.idle_stock_internal(uuid, timestamptz) is
  'El stock parado: fichas activas con stock, creadas hace más de un año, cuya última venta (movimientos sale y sales_invoice, contando las de las fichas unidas a ella) tiene más de un año o no existe. cost_value es el stock a costo. La leen el resultado del negocio y la memoria del negocio.';

-- El resultado del negocio ---------------------------------------------------------------------

do $patch$
declare
  v_body text := pg_get_functiondef('public.business_result_internal(uuid, integer, timestamptz)'::regprocedure);
  v_old constant text := $old$  v_books := v_books || (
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
$old$;
  v_new constant text := $new$  v_books := v_books || (
    select jsonb_build_object('idleStockProducts', count(*), 'idleStockCost', round(coalesce(sum(idle.cost_value), 0)))
      from public.idle_stock_internal(p_tenant_id, p_now) idle);
$new$;
  v_count integer := (length(v_body) - length(replace(v_body, v_old, ''))) / length(v_old);
begin
  if v_count <> 1 then
    raise exception 'business_result_internal no es la que se revisó (% coincidencias)', v_count;
  end if;
  execute replace(v_body, v_old, v_new);
end
$patch$;

-- La memoria del negocio -----------------------------------------------------------------------

do $patch$
declare
  v_body text := pg_get_functiondef('public.shop_manual_facts_internal(uuid, timestamptz)'::regprocedure);
  v_old constant text := $old$  ), moved as (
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
$old$;
  v_new constant text := $new$  ), still as (
    select coalesce(category.name, 'Sin categoría') as name, count(*) as n, sum(idle.cost_value) as money
      from public.idle_stock_internal(p_tenant_id, p_now) idle
      left join public.product_categories category on category.id = idle.category_id and category.tenant_id = p_tenant_id
     group by 1
$new$;
  v_count integer := (length(v_body) - length(replace(v_body, v_old, ''))) / length(v_old);
begin
  if v_count <> 1 then
    raise exception 'shop_manual_facts_internal no es la que se revisó (% coincidencias)', v_count;
  end if;
  execute replace(v_body, v_old, v_new);
end
$patch$;

commit;
