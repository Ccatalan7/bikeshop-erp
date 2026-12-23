-- El estante manda. El reloj confirma un pedido porque el ERP cree tener cinco,
-- la persona va a buscarlo y no hay ninguno: la ficha ya confirmada no dejaba
-- contar ni avisarle al cliente, que tenía la cuenta para transferir. Y un conteo
-- bajo lo apartado se rechazaba entero, con todas las demás filas (R-187).
begin;
set local lock_timeout = '5s';

-- Lo contado no alcanza para lo apartado: suelta lo de los pedidos web, el
-- último primero, hasta que alcance. El que estaba confirmado vuelve a esperar a
-- una persona, primero en «Hoy». Lo que un trabajo apartó queda como está.
create function public.count_frees_reserved_internal(p_tenant_id uuid, p_product_id uuid, p_count integer) returns void
language plpgsql security definer set search_path = pg_catalog, public as $$
declare
  r public.online_order_inventory_reservations;
  committed integer;
begin
  select coalesce(sum(c.quantity), 0) into committed from public.active_inventory_commitments_v1 c
   where c.tenant_id = p_tenant_id and c.product_id = p_product_id;
  for r in
    select * from public.online_order_inventory_reservations own
     where own.tenant_id = p_tenant_id and own.product_id = p_product_id
       and own.state = 'active' and own.expires_at > clock_timestamp()
     order by own.reserved_at desc, own.id
     for update
  loop
    exit when committed <= p_count;
    update public.online_order_inventory_reservations own
       set state = 'released', released_at = clock_timestamp(), release_reason = 'counted',
           version = own.version + 1, updated_at = clock_timestamp()
     where own.id = r.id and own.tenant_id = p_tenant_id returning own.* into r;
    perform public.append_online_inventory_reservation_event(
      r, 'released', 'active', 'released', 'stock_count', 'counted:' || r.id || ':' || r.version,
      jsonb_build_object('reason', 'counted', 'count', p_count));
    perform public.online_transfer_unconfirm_internal(p_tenant_id, r.order_id);
    committed := committed - r.quantity;
  end loop;
end
$$;

-- El cliente ya tiene la cuenta: queda por avisarle, y otra confirmación le
-- vuelve a escribir.
create function public.online_transfer_unconfirm_internal(p_tenant_id uuid, p_order_id uuid) returns void
language sql security definer set search_path = pg_catalog, public as $$
  update public.online_transfer_stock s
     set confirmed_at = null, notified_at = null, confirmed_by_clock = false
    from public.online_orders o
   where s.tenant_id = p_tenant_id and s.order_id = p_order_id and s.confirmed_at is not null
     and o.tenant_id = s.tenant_id and o.id = s.order_id and o.payment_status = 'pending'
$$;
revoke all on function public.count_frees_reserved_internal(uuid, uuid, integer),
  public.online_transfer_unconfirm_internal(uuid, uuid) from public, anon, authenticated, service_role;

do $patch$
declare
  src text;
  spec record;
  fn text;
begin
  foreach fn in array array[
    'public.guard_product_reserved_inventory_balance()',
    'private.apply_inventory_stock_adjustment_v1(uuid,uuid,integer,text,text,text,timestamptz,text)',
    'public.online_transfer_state_internal(public.online_orders)',
    'public.online_transfer_confirm_internal(uuid,uuid,boolean,uuid)',
    'public.claim_transactional_email_outbox_for_tenant(uuid,text,text,integer,integer)']
  loop
    src := pg_get_functiondef(fn::regprocedure);
    for spec in select * from (values
      ('public.guard_product_reserved_inventory_balance()',
       $a$  if v_committed > 0 and v_new_stock < v_committed then$a$,
       $n$  if v_committed > 0 and v_new_stock < v_committed
     -- Vender lo de otro es una decisión; lo que falta en el estante, un hecho.
     -- Lo marca el ajuste, por producto y mientras escribe.
     and current_setting('app.counted_product', true) is distinct from old.id::text then$n$),

      ('private.apply_inventory_stock_adjustment_v1(uuid,uuid,integer,text,text,text,timestamptz,text)',
       $a$  perform set_config('app.skip_stock_adjustment_trigger', 'true', true);

  update public.products$a$,
       $n$  perform set_config('app.skip_stock_adjustment_trigger', 'true', true);
  if p_type = 'OUT' and p_reason_type in ('count', 'loss', 'damage', 'theft') then
    perform public.count_frees_reserved_internal(v_product.tenant_id, v_product.id, v_stock_after);
    perform set_config('app.counted_product', v_product.id::text, true);
  end if;

  update public.products$n$),
      ('private.apply_inventory_stock_adjustment_v1(uuid,uuid,integer,text,text,text,timestamptz,text)',
       $a$  insert into public.stock_adjustments ($a$,
       $n$  perform set_config('app.counted_product', '', true);

  insert into public.stock_adjustments ($n$),

      -- Lo que el ERP cree tener va siempre: también confirmado se puede contar.
      ('public.online_transfer_state_internal(public.online_orders)',
       $a$'shelf', case when s.confirmed_at is null then public.online_transfer_shelf_internal(o) else '[]'::jsonb end);$a$,
       $n$'shelf', public.online_transfer_shelf_internal(o));$n$),

      ('public.online_transfer_confirm_internal(uuid,uuid,boolean,uuid)',
       $a$p_actor, kind || ':' || o.id,$a$,
       $n$p_actor, kind || ':' || o.id || (
        select case when count(*) > 0 then ':' || count(*) else '' end from public.online_order_events before
         where before.tenant_id = t and before.order_id = o.id and before.event_type = kind),$n$),

      -- El correo con la cuenta no sale si alguien contó y no estaba.
      ('public.claim_transactional_email_outbox_for_tenant(uuid,text,text,integer,integer)',
       $a$       or (b.message_kind<>'transfer_stock_confirmed' and exists ($a$,
       $n$       or (b.message_kind='transfer_stock_confirmed' and exists (
           select from public.online_transfer_stock s
            where s.tenant_id=p_tenant_id and s.order_id=o.id and s.confirmed_at is null))
       or (b.message_kind<>'transfer_stock_confirmed' and exists ($n$)
    ) as x(target, anchor, replacement) where target = fn
    loop
      if (length(src) - length(replace(src, spec.anchor, ''))) / length(spec.anchor) <> 1 then
        raise exception 'Revisar %', fn;
      end if;
      src := replace(src, spec.anchor, spec.replacement);
    end loop;
    execute src;
  end loop;
end
$patch$;

-- Contar desde el pedido, entero. Ya no se deshace cuando lo que hay está
-- apartado para otro que pidió antes: se escribe, y el pedido lo dice.
create or replace function public.count_online_order_shelf_v1(p_order_id uuid, p_product_id uuid, p_seen integer, p_count integer)
returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
  t uuid := public.user_tenant_id();
  o public.online_orders;
  state jsonb;
  counted jsonb;
begin
  if auth.uid() is null or t is null or public.messaging_is_staff_in_tenant(t) is not true then
    raise insufficient_privilege;
  end if;
  if p_seen is null or p_count is null or p_count < 0 then
    raise exception 'catalog_count_invalid' using errcode = '22023';
  end if;
  select * into strict o from public.online_orders where tenant_id = t and id = p_order_id for update;
  state := public.online_transfer_state_internal(o);
  if state->>'active' <> 'true'
     or not exists (select from jsonb_array_elements(state->'shelf') item where (item->>'product_id')::uuid = p_product_id) then
    return state;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('online_inventory_reservation:' || t, 0));
  -- Lo suyo se suelta primero y, si lo contado alcanza, vuelve a quedar apartado.
  if p_count < p_seen then
    perform public.release_online_order_inventory_reservations(o.id, 'shelf_count', 'transfer_stock', 'shelf-count:' || gen_random_uuid());
  end if;
  counted := public.catalog_correct_stock_v1(t, jsonb_build_array(
    jsonb_build_object('product_id', p_product_id, 'seen', p_seen, 'count', p_count)));
  if public.online_transfer_missing_internal(o) = '[]'::jsonb then
    perform public.ensure_online_order_inventory_reservations(o.id, 'transfer_stock');
  elsif jsonb_array_length(counted->'moved') = 0 then
    perform public.online_transfer_unconfirm_internal(t, o.id);
  end if;
  return public.online_transfer_state_internal(o) || case
    when jsonb_array_length(counted->'moved') > 0 then '{"error":"stock_moved"}'::jsonb
    when p_count > 0
     and exists (select from jsonb_array_elements(public.online_transfer_missing_internal(o)) item
                  where (item->>'product_id')::uuid = p_product_id)
     and exists (select from public.active_inventory_commitments_v1 held
                  where held.tenant_id = t and held.product_id = p_product_id
                    and not (held.source_kind = 'online_order' and held.source_id = o.id))
      then '{"error":"held_elsewhere"}'::jsonb
    else '{}'::jsonb end;
end
$$;

commit;
