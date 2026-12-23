-- El ERP dice cinco y en el estante no hay ninguna: la ficha del pedido sólo
-- dejaba contar cuando el ERP ya sabía que faltaba. Ahora trae cada producto
-- con lo que el ERP cree tener, y se corrige ahí mismo antes de confirmar.
begin;
set local lock_timeout = '5s';

create function public.online_transfer_shelf_internal(o public.online_orders) returns jsonb
language sql stable security definer set search_path = pg_catalog, public as $$
  -- La misma cuenta de lo que falta: con una sobra que nadie cumple, trae
  -- todos los productos, y de un set sus partes.
  select coalesce(jsonb_agg(jsonb_build_object('product_id', item->'product_id', 'name', item->'name', 'stock', item->'stock')
                            order by item->>'name'), '[]'::jsonb)
    from jsonb_array_elements(public.online_transfer_short_internal(o, 1000000)) item
   where item->>'product_id' is not null and item->>'stock' is not null
$$;
revoke all on function public.online_transfer_shelf_internal(public.online_orders) from public, anon, authenticated, service_role;

do $patch$
declare src text := pg_get_functiondef('public.online_transfer_state_internal(public.online_orders)'::regprocedure);
  anchor constant text := $a$'bank', public.online_transfer_bank_internal(o));$a$;
begin
  if (length(src) - length(replace(src, anchor, ''))) / length(anchor) <> 1 then
    raise exception 'Revisar online_transfer_state_internal';
  end if;
  execute replace(src, anchor, $n$'bank', public.online_transfer_bank_internal(o),
    'shelf', case when s.confirmed_at is null then public.online_transfer_shelf_internal(o) else '[]'::jsonb end);$n$);
end
$patch$;

-- Lo que hay en el estante, escrito desde el pedido. Las unidades que este
-- mismo pedido tiene apartadas impedían bajar el stock a lo que de verdad hay
-- (`guard_product_reserved_inventory_balance`): se sueltan, se corrige y, si
-- alcanza, se vuelven a apartar. Lo apartado para otros no se toca.
create function public.count_online_order_shelf_v1(p_order_id uuid, p_product_id uuid, p_seen integer, p_count integer)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
  t uuid := public.user_tenant_id();
  o public.online_orders;
  state jsonb;
  counted jsonb;
  released integer := 0;
begin
  if auth.uid() is null or t is null or public.messaging_is_staff_in_tenant(t) is not true then
    raise insufficient_privilege;
  end if;
  if p_seen is null or p_count is null or p_count < 0 then
    raise exception 'catalog_count_invalid' using errcode = '22023';
  end if;
  select * into strict o from public.online_orders where tenant_id = t and id = p_order_id for update;
  state := public.online_transfer_state_internal(o);
  if state->>'active' <> 'true' or state->>'confirmed_at' is not null
     or not exists (select from jsonb_array_elements(state->'shelf') item where (item->>'product_id')::uuid = p_product_id) then
    return state;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('online_inventory_reservation:' || t, 0));
  begin
    if p_count < p_seen then
      released := public.release_online_order_inventory_reservations(o.id, 'shelf_count', 'transfer_stock', 'shelf-count:' || gen_random_uuid());
    end if;
    counted := public.catalog_correct_stock_v1(t, jsonb_build_array(
      jsonb_build_object('product_id', p_product_id, 'seen', p_seen, 'count', p_count)));
    if released > 0 and public.online_transfer_missing_internal(o) = '[]'::jsonb then
      perform public.ensure_online_order_inventory_reservations(o.id, 'transfer_stock');
    end if;
  exception when check_violation then
    return state || '{"error":"held_elsewhere"}'::jsonb;
  end;
  return public.online_transfer_state_internal(o)
    || case when jsonb_array_length(counted->'moved') > 0 then '{"error":"stock_moved"}'::jsonb else '{}'::jsonb end;
end
$$;
revoke all on function public.count_online_order_shelf_v1(uuid, uuid, integer, integer) from public, anon;
grant execute on function public.count_online_order_shelf_v1(uuid, uuid, integer, integer) to authenticated;

commit;
