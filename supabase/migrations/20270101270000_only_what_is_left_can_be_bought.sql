-- De una publicación no se compra más de lo que le queda (R-407).
--
-- «Se puede comprar» miraba si la publicación está viva y no cuántos paquetes le quedan: con cuatro, un pedido de cinco iba entero a la
-- confirmación, y AliExpress lo dejaba afuera. Y lo que alguien eligió en una publicación que después se agotó seguía cubriendo esa falta:
-- ni se compraba ni se volvía a proponer.
--
--   1. Si en la de siempre no quedan tantos, cuenta la otra; si tampoco, va aparte.
--   2. Una elegida que ya no se puede comprar deja de cubrir lo que falta.
--
-- La app hace la misma cuenta: `AliOffer.sells`, `StockNeedBuy.insteadFor` y `StockCartLine.fellThrough`.
-- Prueba: supabase/tests/what_has_nowhere_to_be_bought_goes_apart.sql.
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20270101270000_only_what_is_left_can_be_bought.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '60s';

create or replace function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

-- Si esa publicación, viva, tiene paquetes para esa cantidad. Sin `p_units`, o si no se sabe cuántos quedan, no se mira.
create function public.aliexpress_sells_internal(p_offer jsonb, p_units numeric default null)
returns boolean
language sql
immutable
set search_path to 'pg_catalog'
as $$
  select coalesce(p_offer ->> 'state' = 'ok', false)
     and coalesce(ceil(p_units / (p_offer ->> 'units')::numeric) <= (p_offer ->> 'stock')::numeric, true)
$$;

create or replace function public.aliexpress_instead_internal(p_ali jsonb, p_units numeric default null)
returns jsonb
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select case when jsonb_typeof(p_ali -> 'other') = 'object'
               and (p_ali #> '{other,counts}' = 'true'::jsonb or p_ali ->> 'state' not in ('ok', 'unread')
                    or (p_ali ->> 'state' = 'ok' and not public.aliexpress_sells_internal(p_ali, p_units)))
               and coalesce(ceil(p_units / (p_ali #>> '{other,units}')::numeric) <= (p_ali #>> '{other,stock}')::numeric, true)
              then p_ali -> 'other' end
$$;

create or replace function public.aliexpress_buyable_internal(p_buy jsonb, p_units numeric)
returns boolean
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select public.aliexpress_sells_internal(p_buy -> 'ali', p_units) or public.aliexpress_instead_internal(p_buy -> 'ali', p_units) is not null
$$;

create or replace function public.stock_need_order_cost_internal(p_buy jsonb, p_units numeric)
returns numeric
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select case
    when coalesce(p_units, 0) <= 0 then 0
    when instead.other is not null
      then ceil(p_units / (instead.other ->> 'units')::numeric) * (instead.other ->> 'pack_cost')::numeric + (instead.other ->> 'shipping_cost')::numeric
    when p_buy #>> '{ali,state}' = 'ok'
      then ceil(p_units / (p_buy #>> '{ali,units}')::numeric) * (p_buy #>> '{ali,pack_cost}')::numeric + (p_buy #>> '{ali,shipping_cost}')::numeric
    else p_units * coalesce((p_buy ->> 'cost')::numeric, 0) / coalesce((p_buy #>> '{ali,share}')::numeric, 1) end
    from (select public.aliexpress_instead_internal(p_buy -> 'ali', p_units) as other) instead
$$;

create or replace function public.stock_need_order_list_internal(p_buy jsonb, p_units numeric)
returns numeric
language sql
immutable
set search_path to 'pg_catalog', 'public'
as $$
  select public.stock_need_order_cost_internal(
    case when public.aliexpress_instead_internal(p_buy -> 'ali', p_units) -> 'list_cost' is not null
           then jsonb_set(p_buy, '{ali,other,pack_cost}', p_buy #> '{ali,other,list_cost}')
         when p_buy #>> '{ali,state}' = 'ok' and p_buy #> '{ali,list_cost}' is not null
           then jsonb_set(p_buy, '{ali,pack_cost}', p_buy #> '{ali,list_cost}')
         else p_buy end, p_units)
$$;

select pg_temp.patch_function('public.stock_orders_internal(uuid, jsonb, timestamptz)'::regprocedure, jsonb_build_array(
  jsonb_build_array(
    $old$                or (other.kind = 'listing' and other.listing ->> 'verdict' = 'match' and coalesce((other.listing ->> 'pack_size')::numeric, 0) >= 1))$old$,
    $new$                or (other.kind = 'listing' and other.listing ->> 'verdict' = 'match' and coalesce((other.listing ->> 'pack_size')::numeric, 0) >= 1
                    -- La elegida que ya no se puede comprar no cubre nada. De la que no se alcanzó a leer no se sabe.
                    and (coalesce(other.official ->> 'state', 'unread') = 'unread' or public.aliexpress_sells_internal(other.official, other.quantity))))$new$),
  jsonb_build_array(
    $old$else c.official ->> 'state' = 'ok' end$old$,
    $new$else public.aliexpress_sells_internal(c.official, c.quantity) end$new$)));

revoke all on function public.aliexpress_sells_internal(jsonb, numeric), public.aliexpress_instead_internal(jsonb, numeric), public.aliexpress_buyable_internal(jsonb, numeric),
  public.stock_need_order_list_internal(jsonb, numeric), public.stock_orders_internal(uuid, jsonb, timestamptz) from public, anon, authenticated, service_role;

commit;
