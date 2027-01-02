-- Lo que se compra desde el ERP vuelve con sus productos y sale del carro (R-406).
--
-- El carro abre la confirmación de AliExpress con todo adentro. Lo pagado entra solo desde el 2026-12-28, con dos huecos: lo que nunca
-- se había comprado ahí había que volver a reconocerlo, aunque el carro ya sabía qué era; y lo que alguien había fijado en el carro
-- seguía puesto, así que se podía pedir dos veces.
--
--   1. `note_aliexpress_checkout_v1`: al abrir la confirmación, qué producto es cada opción y cuántas trae. Queda «Por confirmar», como
--      todo lo que no ha revisado una persona, y no cambia lo que ya se conoce.
--   2. `stock_cart_bought_internal`: al entrar la compra, lo que cubre sale del carro. Lo que se decidió después de pagar se queda.
--
-- Contrato: docs/architecture/aliexpress-connection-contract.md «Comprar desde el ERP».
-- Prueba: supabase/tests/what_the_erp_buys_comes_back_whole.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20270101250000_what_the_erp_buys_comes_back_whole.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '60s';

create function public.note_aliexpress_checkout_v1(p_items jsonb)
returns integer
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  t uuid := public.stock_team_tenant_internal();
  v_noted integer;
begin
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 100 then
    raise exception 'aliexpress_checkout_invalid' using errcode = '22023';
  end if;
  insert into public.aliexpress_item_names as known (tenant_id, item_id, sku_id, name, units, parts, sure, tries, model, read_at)
  select t, said.item_id, said.sku_id, left(coalesce(nullif(btrim(product.website_name), ''), product.name), 120), said.units,
         jsonb_build_array(jsonb_build_object('product', product.id, 'units', said.units)), true, 0, 'carro del ERP', clock_timestamp()
    from (
      select public.stock_cart_item_internal(x.item_id) as item_id, x.sku_id, min(x.product_id::text)::uuid as product_id, min(x.units) as units
        from jsonb_to_recordset(p_items) as x(item_id text, sku_id text, product_id uuid, units integer)
       where x.item_id ~ '^[0-9]{5,24}$' and x.sku_id ~ '^[0-9]{5,24}$' and x.units between 1 and 1000
       group by 1, 2
      -- La misma opción para dos productos no dice cuál llega.
      having count(distinct x.product_id) = 1 and count(distinct x.units) = 1) said
    join public.products product on product.id = said.product_id and product.tenant_id = t and product.is_active and product.merged_into_product_id is null
     and coalesce(product.product_type, 'product') <> 'service' and not coalesce(product.is_service, false)
   where public.aliexpress_line_parts_internal(t, said.item_id, said.sku_id) is null
  on conflict (tenant_id, item_id, sku_id) do update
     set name = excluded.name, units = excluded.units, parts = excluded.parts, sure = true, model = excluded.model, read_at = excluded.read_at;
  get diagnostics v_noted = row_count;
  return v_noted;
end;
$$;
comment on function public.note_aliexpress_checkout_v1(jsonb) is 'Qué producto es cada opción que el carro manda a la confirmación de AliExpress: así la compra vuelve reconocida.';

create function public.stock_cart_bought_internal(p_tenant_id uuid, p_order_id uuid)
returns integer
language sql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with bought as materialized (
    select so.supplier_id, so.ordered_at, coalesce(product.merged_into_product_id, product.id) as product_id, member.need_key,
           public.stock_cart_item_internal(line.source ->> 'item_id') as item_id, line.source ->> 'sku_id' as sku_id
      from public.supplier_orders so
      join public.supplier_order_lines line on line.order_id = so.id and line.tenant_id = so.tenant_id
      left join public.products product on product.id = line.product_id and product.tenant_id = so.tenant_id
      left join public.stock_need_products member on member.tenant_id = so.tenant_id and member.product_id = coalesce(product.merged_into_product_id, product.id)
     where so.id = p_order_id and so.tenant_id = p_tenant_id
  ), waiting as materialized (
    select cart.id, cart.kind, cart.need_key, cart.product_id, cart.supplier_id, cart.updated_at, chosen.item_id, chosen.sku_id
      from public.stock_cart_open_internal(p_tenant_id) cart
      left join public.stock_cart_listings_internal(p_tenant_id) chosen on chosen.line_id = cart.id
     where cart.quantity > 0 and cart.kind in ('need', 'product', 'listing')
  ), closed as (
    update public.stock_cart_lines line
       set superseded = true, revision = line.revision + 1, updated_at = clock_timestamp()
      from waiting
     where line.id = waiting.id and line.tenant_id = p_tenant_id
       -- Lo que se pone en el carro después de pagar es del pedido siguiente.
       and exists (select 1 from bought
                    where bought.supplier_id = waiting.supplier_id and waiting.updated_at <= bought.ordered_at
                      and case waiting.kind when 'need' then bought.need_key = waiting.need_key
                                            when 'product' then bought.product_id = waiting.product_id
                                            else bought.item_id = waiting.item_id and bought.sku_id = waiting.sku_id end)
    returning 1)
  select count(*)::integer from closed
$$;

do $patch$
declare
  v_source text := pg_get_functiondef('public.aliexpress_purchases_settle_internal(uuid)'::regprocedure);
  v_old constant text := '    perform public.aliexpress_purchase_total_internal(v_order.id);
    if v_bill.id is not null then';
  v_new constant text := '    perform public.aliexpress_purchase_total_internal(v_order.id);
    perform public.stock_cart_bought_internal(p_tenant_id, v_order.id);
    if v_bill.id is not null then';
begin
  if cardinality(string_to_array(v_source, v_old)) <> 2 then
    raise exception 'Revisar aliexpress_purchases_settle_internal';
  end if;
  execute replace(v_source, v_old, v_new);
end
$patch$;

revoke all on function public.note_aliexpress_checkout_v1(jsonb), public.stock_cart_bought_internal(uuid, uuid) from public, anon, authenticated, service_role;
grant execute on function public.note_aliexpress_checkout_v1(jsonb) to authenticated;

commit;
