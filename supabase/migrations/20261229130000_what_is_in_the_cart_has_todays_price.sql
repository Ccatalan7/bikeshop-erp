-- Lo que está en el carro de AliExpress tiene su precio de hoy, venga de donde venga.
--
-- Una publicación agregada desde el navegador quedaba con lo que decía la página ese
-- día: en dólares si la sesión estaba en otro país, sin el envío si no se alcanzó a leer y
-- sin el descuento que AliExpress hace al pagar. Al lado de la de siempre, que sí se
-- cotiza por la vía oficial, la más barata podía verse más cara. Ahora:
--
-- - lo elegido se cotiza todas las madrugadas, aunque nunca se haya comprado, y apenas
--   se agrega si todavía no tiene precio;
-- - la línea del carro trae esa cotización (`official`), con la misma cuenta de siempre:
--   IVA, envío a Chile y el descuento habitual;
-- - al abrir una publicación, el ERP dice si esa opción es la misma pieza que ya compró
--   o que revisó en otra tienda, cuántas trae y cuánto sale.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '30s';

-- Una variante cotizada, con la forma de `aliexpress_offers_internal`.
create function public.aliexpress_quote_offer_internal(p_tenant_id uuid, p_item_id text, p_sku_id text, p_units integer)
returns jsonb language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  select jsonb_strip_nulls(jsonb_build_object(
           'state', case when q.state = 'ok' and (q.price is null or q.shipping is null) then 'unread' else q.state end,
           'item_id', q.item_id, 'sku_id', q.sku_id, 'units', greatest(coalesce(p_units, 1), 1),
           'pack_cost', cost.today, 'list_cost', nullif(cost.list, cost.today),
           'shipping_cost', case when q.free_over is not null then 0
                                 else round(q.shipping * case when q.shipping_has_tax is false then 1.19 else 1 end) end,
           'free_over', q.free_over, 'stock', q.stock, 'variant', q.variant, 'photo_url', q.photo_url, 'store', q.store, 'rating', q.rating,
           'read_at', q.read_at, 'arrives_from', day.read_on + q.days_min, 'arrives_to', day.read_on + q.days_max))
    from public.aliexpress_quotes q
   cross join lateral (select q.price * case when q.price_has_tax is false then 1.19 else 1 end as list) paid
   cross join lateral (select round(paid.list) as list, round(paid.list * (1 - public.aliexpress_discount_internal(p_tenant_id))) as today) cost
   cross join lateral (select (q.read_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as read_on) day
   where q.tenant_id = p_tenant_id and q.item_id = p_item_id and q.sku_id = p_sku_id and q.state is not null
     -- Un precio de hace más de una semana ya no es el de hoy, y en otra moneda no se suma.
     and q.read_at > clock_timestamp() - interval '7 days' and coalesce(q.currency, 'CLP') = 'CLP'
$$;

-- Las publicaciones elegidas en un carro abierto, por su variante exacta.
create function public.stock_cart_listings_internal(p_tenant_id uuid)
returns table(line_id uuid, item_id text, sku_id text, units integer, quantity integer)
language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  select line.id, public.stock_cart_item_internal(line.listing ->> 'item_id'), substring(line.listing ->> 'variant_key' from '^sku:(\d+)$'),
         greatest(coalesce((line.listing ->> 'pack_size')::integer, 1), 1), line.quantity
    from public.stock_cart_open_internal(p_tenant_id) line
   where line.kind = 'listing' and line.quantity > 0 and line.listing ->> 'variant_key' ~ '^sku:\d+$'
     and public.stock_cart_item_internal(line.listing ->> 'item_id') ~ '^\d+$'
$$;

do $patch$
declare
  v_edit record;
  v_source text;
begin
  for v_edit in
    select * from (values
      (1, 'public.stock_cart_rows_internal(uuid)',
       '    ''listing'',c.listing,
',
       '    ''listing'',c.listing,
    ''official'',case when c.kind=''listing'' and public.aliexpress_prices_on_internal(p_tenant) then (
      select public.aliexpress_quote_offer_internal(p_tenant,chosen.item_id,chosen.sku_id,chosen.units)
        from public.stock_cart_listings_internal(p_tenant) chosen where chosen.line_id=c.id) end,
'),
      (2, 'public.aliexpress_reading_list_internal(uuid,boolean)',
       '            union all
            -- De lo mismo en otras tiendas, las cuatro que salen menos.
',
       '            union all
            -- Lo que alguien eligió de una publicación, aunque nunca se haya comprado.
            select chosen.item_id, chosen.sku_id, chosen.units, chosen.quantity, 0
              from (select 1 where not coalesce(p_orders_only, false)) whole
              cross join lateral public.stock_cart_listings_internal(p_tenant_id) chosen
            union all
            -- De lo mismo en otras tiendas, las cuatro que salen menos.
'),
      (3, 'public.stock_cart_identify_v1(text,text,text,text)',
       '  offers jsonb := public.stock_cart_suppliers_internal(t);
',
       '  offers jsonb := public.stock_cart_suppliers_internal(t);
  item_open text := public.stock_cart_item_internal(lower(p_item_id));
  sku_open text := substring(lower(p_variant_key) from ''^sku:(\d+)$'');
  pack_open integer;
'),
      (4, 'public.stock_cart_identify_v1(text,text,text,text)',
       '  if product is not null then matched := ''purchase''; end if;
',
       '  if product is not null then
    matched := ''purchase'';
    select v.units into pack_open from public.aliexpress_variants_internal(t) v
     where v.item_id=item_open and v.sku_id=sku_open and v.product_id=product limit 1;
  elsif sku_open is not null then
    -- La misma pieza en otra tienda, ya revisada (20261229100000).
    select f.product_id,m.need_key,f.units into product,n,pack_open
      from public.aliexpress_finds f
      join public.products p on p.id=f.product_id and p.tenant_id=t and p.is_active and p.merged_into_product_id is null
      join public.stock_need_products m on m.tenant_id=t and m.product_id=f.product_id
     where f.tenant_id=t and f.item_id=item_open and f.sku_id=sku_open and f.verdict=''same''
     order by f.judged_at desc, f.product_id limit 1;
    if product is not null then matched := ''find''; end if;
  end if;
'),
      (5, 'public.stock_cart_identify_v1(text,text,text,text)',
       '           ''need_key'',n,''match'',matched,''suppliers'',offers,''group'',reading));',
       '           ''need_key'',n,''match'',matched,''suppliers'',offers,''group'',reading,''pack_size'',pack_open,
           ''official'',case when sku_open is not null and public.aliexpress_prices_on_internal(t)
                           then public.aliexpress_quote_offer_internal(t,item_open,sku_open,pack_open) end));'),
      (6, 'public.stock_cart_save_v1(jsonb,integer)',
       '  select r.data into strict current_line from public.stock_cart_rows_internal(t) r where r.id=saved;
  return jsonb_build_object(''ok'',true,''line'',current_line);',
       '  select r.data into strict current_line from public.stock_cart_rows_internal(t) r where r.id=saved;
  if kind_in=''listing'' and qty>0 and not current_line ? ''official'' then
    -- Recién elegida: su precio puesto en Chile llega en un rato, no mañana.
    begin
      perform public.ask_aliexpress_reading_internal(t);
    exception when others then
      raise warning ''aliexpress_reading tenant=% error=%'', t, sqlerrm;
    end;
  end if;
  return jsonb_build_object(''ok'',true,''line'',current_line);')
    ) as edits(turn, fn, old, new)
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

revoke all on function public.aliexpress_quote_offer_internal(uuid, text, text, integer), public.stock_cart_listings_internal(uuid)
  from public, anon, authenticated, service_role;

commit;
