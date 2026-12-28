-- La página de AliExpress y su vía oficial nombran la misma opción de dos maneras.
--
-- La franja del navegador lee la opción elegida de los botones de la página, y casi
-- siempre lo que hay es el código de cada propiedad («props:14:29»); la vía oficial usa el
-- número de la variante («sku:12000…»). Con eso 20261229130000 no reconocía lo que ya
-- estaba cotizado. La cotización trae los dos: su `sku_attr` es «14:29#MS01B;…».
--
-- Una opción que nadie ha cotizado viaja con su código y la función la encuentra al leer
-- la publicación. Una publicación sin opciones es «default» en la página y no trae código
-- en la cotización.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '30s';

-- «14:29#MS01B;234928316:201980864#4 pairs» → «props:14:29|234928316:201980864», en el
-- orden en que lo escribe assets/browser/aliexpress_listing.js.
create function public.aliexpress_props_key_internal(p_sku_attr text)
returns text language sql immutable
set search_path = pg_catalog, public, pg_temp as $$
  select 'props:' || string_agg(split_part(part, '#', 1), '|' order by split_part(part, '#', 1) collate "C")
    from unnest(string_to_array(p_sku_attr, ';')) part
   where split_part(part, '#', 1) ~ '^\d+:\d+$'
$$;

create function public.aliexpress_sku_internal(p_tenant_id uuid, p_item_id text, p_variant_key text)
returns text language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  select coalesce(substring(lower(p_variant_key) from '^sku:(\d+)$'), (
    select q.sku_id from public.aliexpress_quotes q
     where q.tenant_id = p_tenant_id and q.item_id = p_item_id and q.price is not null
       and coalesce(public.aliexpress_props_key_internal(q.sku_attr), 'default') = lower(p_variant_key)
     order by q.read_at desc limit 1))
$$;

drop function public.stock_cart_listings_internal(uuid);
create function public.stock_cart_listings_internal(p_tenant_id uuid)
returns table(line_id uuid, item_id text, sku_id text, props text, units integer, quantity integer)
language sql stable security definer
set search_path = pg_catalog, public, pg_temp as $$
  select line.id, known.item_id, public.aliexpress_sku_internal(p_tenant_id, known.item_id, line.listing ->> 'variant_key'),
         coalesce(substring(lower(line.listing ->> 'variant_key') from '^props:(\d.*)$'), ''),
         greatest(coalesce((line.listing ->> 'pack_size')::integer, 1), 1), line.quantity
    from public.stock_cart_open_internal(p_tenant_id) line
   cross join lateral (select public.stock_cart_item_internal(line.listing ->> 'item_id') as item_id) known
   where line.kind = 'listing' and line.quantity > 0 and lower(line.listing ->> 'variant_key') ~ '^(sku:\d|props:\d|default$)' and known.item_id ~ '^\d+$'
$$;

do $patch$
declare
  v_edit record;
  v_source text;
begin
  for v_edit in
    select * from (values
      (1, 'public.stock_cart_identify_v1(text,text,text,text)',
       'sku_open text := substring(lower(p_variant_key) from ''^sku:(\d+)$'');',
       'sku_open text := public.aliexpress_sku_internal(t,public.stock_cart_item_internal(lower(p_item_id)),p_variant_key);'),
      (2, 'public.stock_cart_identify_v1(text,text,text,text)',
       '''pack_size'',pack_open,',
       '''pack_size'',pack_open,''sku_id'',sku_open,'),
      (3, 'public.aliexpress_reading_list_internal(uuid,boolean)',
       '              cross join lateral public.stock_cart_listings_internal(p_tenant_id) chosen
',
       '              cross join lateral public.stock_cart_listings_internal(p_tenant_id) chosen
             where chosen.sku_id is not null
'),
      (4, 'public.aliexpress_reading_list_internal(uuid,boolean)',
       '    ''orders'', coalesce((select jsonb_agg(pending.order_id order by pending.order_id desc) from pending), ''[]''::jsonb),
',
       '    -- Lo recién elegido, por el código de sus propiedades: al leerlo se sabe su número.
    ''chosen'', coalesce((select jsonb_agg(jsonb_build_object(''item_id'', chosen.item_id, ''props'', chosen.props,
                                                          ''packs'', greatest(ceil(chosen.quantity / chosen.units::numeric), 1)::integer) order by chosen.item_id, chosen.props)
                           from (select 1 where not coalesce(p_orders_only, false)) whole
                           cross join lateral public.stock_cart_listings_internal(p_tenant_id) chosen where chosen.sku_id is null), ''[]''::jsonb),
    ''orders'', coalesce((select jsonb_agg(pending.order_id order by pending.order_id desc) from pending), ''[]''::jsonb),
')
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

revoke all on function public.aliexpress_props_key_internal(text), public.aliexpress_sku_internal(uuid, text, text), public.stock_cart_listings_internal(uuid)
  from public, anon, authenticated, service_role;

commit;
