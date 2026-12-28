-- Una caja no es una unidad.
--
-- Lo que se gasta de a uno y se mira a ojo (piolas, terminales, parches, fundas) se
-- compra casi siempre por caja, set o rollo. La lista proponía tres meses de uso en
-- unidades y las cobraba al precio de la caja: treinta y ocho cajas de cien
-- terminales, dieciséis sets de veinticuatro parches, ocho rollos de cincuenta metros
-- de funda. El 2026-12-28 hubo que bajarlos a mano, uno por uno.
--
-- Cuántas trae lo dice el nombre del producto, y su precio dice si es la caja: veinte
-- pesos es el precio de un terminal, no el de los quinientos. Lo pedido queda en lo
-- que se compra, que es como lo entiende el proveedor y como entra al stock, y
-- `buy.contents` dice cuántas trae cada uno.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '30s';

-- «100pcs», «12 Unidades», «24U», «50 MTS». Un largo con decimales («2.10 MTS») es la
-- medida de una piola. Si cada una saldría a menos de cinco pesos, el precio ya es de
-- a una y el nombre sólo cuenta cómo la vende el proveedor.
create function public.stock_need_contents_internal(p_name text, p_cost numeric)
returns integer language sql immutable
set search_path = pg_catalog as $$
  select case when said.units > 1 and p_cost / said.units >= 5 then said.units else 1 end
    from (select coalesce((regexp_match(' ' || coalesce(p_name, ''),
            '[^0-9.,x]([0-9]{1,4})\s*(?:pcs?|pzas?|piezas?|unidades|unid|uds?|u|mts?|metros)\M', 'i'))[1]::integer, 1) as units) said
$$;
revoke all on function public.stock_need_contents_internal(text, numeric) from public, anon, authenticated, service_role;

do $patch$
declare
  v_edit record;
  v_source text;
begin
  for v_edit in
    select * from (values
      (1, 'public.stock_need_position_internal(uuid)',
       'left join buying on buying.need_key = need.need_key',
       'left join buying on buying.need_key = need.need_key
      left join lateral (select public.stock_need_contents_internal(buying.buy->>''name'', (buying.buy->>''cost'')::numeric) as contents
                          where need.by_eye) box on true'),
      (2, 'public.stock_need_position_internal(uuid)',
       'looked.created_at as seen_at, buying.buy, mode.enabled,',
       'looked.created_at as seen_at,
           case when box.contents > 1 then buying.buy || jsonb_build_object(''contents'', box.contents) else buying.buy end as buy, mode.enabled,'),
      -- Lo que se pide son cajas, sets o rollos, no lo que traen.
      (3, 'public.stock_needs_now_internal(uuid)',
       'then greatest(ceil(f.per_month * 3), 1, case when f.enabled then f.min_units end) else 0 end',
       'then greatest(ceil(greatest(f.per_month * 3, case when f.enabled then f.min_units end)
                                 / coalesce((f.buy->>''contents'')::numeric, 1)), 1) else 0 end')) as t(turn, fn, old, new)
     order by turn
  loop
    v_source := pg_get_functiondef(v_edit.fn::regprocedure);
    if cardinality(string_to_array(v_source, v_edit.old)) <> 2 then
      raise exception 'Revisar %: %', v_edit.fn, left(v_edit.old, 60);
    end if;
    execute replace(v_source, v_edit.old, v_edit.new);
  end loop;
end
$patch$;

-- Lo que alguien ya bajó en un carro abierto pensando en unidades se escribe en cajas:
-- treinta terminales son una de cien.
update public.stock_cart_lines line
   set quantity = ceil(line.quantity / box.contents::numeric)::integer, revision = line.revision + 1
  from public.stock_needs need, public.products product, public.stock_need_products member,
       lateral (select public.stock_need_contents_internal(product.name, coalesce(member.bought_cost, product.cost)) as contents) box
 where line.kind = 'need' and not line.superseded and line.ordered_on is null and line.ask_id is null
   and need.tenant_id = line.tenant_id and need.need_key = line.need_key and need.by_eye
   and product.id = line.product_id and product.tenant_id = line.tenant_id
   and member.tenant_id = line.tenant_id and member.product_id = product.id
   and box.contents > 1 and line.quantity > ceil(line.quantity / box.contents::numeric);

commit;
