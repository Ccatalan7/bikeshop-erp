-- Vuelta atrás de 20261231193000_what_it_costs_today.sql.
--
-- Antes de esto, apagar basta casi siempre: `company_settings.stock_cost_today` y `stock_late_boxes` = off. Así la lista, el
-- carro y los pedidos deciden con lo de siempre, sin tocar ninguna función.
--
-- Deja cada función como estaba y saca lo nuevo. Los precios guardados en `stock_need_products` se rehacen solos si la regla
-- vuelve; con la tabla se va lo que anotó la sombra.
begin;

set local lock_timeout = '3s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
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

select pg_temp.patch_function('public.refresh_stock_needs_all_internal()', jsonb_build_array(
  jsonb_build_array($now$      perform public.refresh_stock_needs_internal(v_tenant);
      v_done := v_done + 1;
    else
      -- Lo que cobra un proveedor cambia aunque en el taller no haya cambiado nada.
      perform public.refresh_stock_prices_internal(v_tenant);
    end if;
    perform public.note_stock_facts_internal(v_tenant);$now$,
  $before$      perform public.refresh_stock_needs_internal(v_tenant);
      v_done := v_done + 1;
    end if;$before$)));

select pg_temp.patch_function('public.refresh_stock_needs_internal(uuid)', jsonb_build_array(
  jsonb_build_array($now$  perform public.stock_lines_follow_product_internal(p_tenant_id);
  perform public.refresh_stock_prices_internal(p_tenant_id);$now$,
  $before$  perform public.stock_lines_follow_product_internal(p_tenant_id);$before$)));

select pg_temp.patch_function('public.assistant_list_stock_needs_v1(text, text, integer)', jsonb_build_array(
  jsonb_build_array($now$             case when r.units > 0 then case r.buy ->> 'cost_from'
               when 'file' then 'El costo es el de hoy en el archivo de ' || (r.buy ->> 'supplier')
               when 'store' then 'El costo es el que mostró la tienda de ' || (r.buy ->> 'supplier') || ' el ' || to_char((r.buy ->> 'cost_on')::date, 'DD-MM')
               when 'quote' then 'El costo es el que cotizó ' || (r.buy ->> 'supplier') || ' el ' || to_char((r.buy ->> 'cost_on')::date, 'DD-MM') end
               || coalesce(' (la última compra salió a ' || (r.buy ->> 'paid') || ')', '') end,
             -- El precio de hoy ya está en el costo: aquí, de dónde sale y cuándo llegaría.$now$,
  $before$             -- El precio de hoy ya está en el costo: aquí, de dónde sale y cuándo llegaría.$before$),
  jsonb_build_array($now$             (select string_agg(owed.units::integer || case when owed.units = 1 then ' atrasada' else ' atrasadas' end || coalesce(' de ' || owed.supplier, '')
                       || ', pedidas el ' || to_char(owed.asked_on, 'DD-MM') || ' y esperadas a más tardar el ' || to_char(owed.due_on, 'DD-MM'), '; ' order by owed.due_on)
                       || ': ya no se cuentan como que vienen'
                from (select line.order_id, supplier.name as supplier, line.asked_on, line.due_on, sum(line.units) as units
                        from public.stock_need_incoming_internal(v_tenant) line
                        left join public.suppliers supplier on supplier.id = line.supplier_id and supplier.tenant_id = v_tenant
                       where line.late and line.need_key = r.need_key group by 1, 2, 3, 4) owed),
             case when r.units > 0 then case when r.buy ? 'gone' then (r.buy ->> 'supplier') || ' hoy no lo tiene: no va en su pedido hasta que vuelva a tener'
               when r.buy ? 'late' then 'A ' || (r.buy ->> 'supplier') || ' no se le pide solo de nuevo: ya lo debe' end end,
             case when r.waits then 'Vale la pena,$now$,
  $before$             case when r.waits then 'Vale la pena,$before$),
  jsonb_build_array($now$           sum(public.stock_need_order_cost_internal(buy, suggest)) filter (where (buy ?| array['gone', 'late']) is not true) over () as must_net,
           count(*) filter (where suggest > 0 and (buy ?| array['gone', 'late']) is not true) over () as must_count$now$,
  $before$           sum(public.stock_need_order_cost_internal(buy, suggest)) over () as must_net,
           count(*) filter (where suggest > 0) over () as must_count$before$)));

select pg_temp.patch_function('public.job_parts_display_internal(uuid, uuid[], timestamptz, boolean)', jsonb_build_array(
  jsonb_build_array($now$            left join lateral (
              select costs.cost
                from public.stock_costs_internal(p_tenant_id, jsonb_build_array(jsonb_build_object('product_id', parts.product_id, 'supplier_id', last.supplier_id))) costs
               where public.stock_fact_mode_internal(p_tenant_id, 'stock_cost_today') = 'on' and costs.source <> 'card') today on true
            left join lateral public.supplier_days_internal(p_tenant_id, last.supplier_id) waited on true) bought$now$,
  $before$            left join lateral public.supplier_days_internal(p_tenant_id, last.supplier_id) waited on true) bought$before$),
  jsonb_build_array($now$'supplier', seller.name, 'cost', coalesce(today.cost, last.cost), 'on', last.bought_on,$now$,
  $before$'supplier', seller.name, 'cost', last.cost, 'on', last.bought_on,$before$)));

select pg_temp.patch_function('public.purchases_on_order_internal(uuid)', jsonb_build_array(
  jsonb_build_array($now$      from pending ask
      left join public.stock_costs_internal(p_tenant_id, (
        select coalesce(jsonb_agg(jsonb_build_object('product_id', pending.product_id, 'supplier_id', pending.supplier_id)), '[]'::jsonb)
          from pending where pending.product_id is not null and pending.supplier_id is not null)) costs
        on costs.product_id = ask.product_id and costs.supplier_id = ask.supplier_id$now$,
  $before$      from public.stock_need_asks_open_internal(p_tenant_id) ask
      left join public.products product on product.id = ask.product_id and product.tenant_id = p_tenant_id
      left join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = ask.product_id$before$),
  jsonb_build_array($now$  ), pending as materialized (
    select ask.supplier_id, ask.product_id, ask.quantity, ask.asked_at from public.stock_need_asks_open_internal(p_tenant_id) ask
  ), asked as (
    -- Lo pedido sin respuesta todavía, a lo que cuesta hoy.
    select ask.quantity * coalesce(costs.cost, 0)$now$,
  $before$  ), asked as (
    -- Lo pedido sin respuesta todavía, a lo que costó la última vez.
    select ask.quantity * coalesce(member.bought_cost, product.cost, 0)$before$)));

select pg_temp.patch_function('public.stock_orders_internal(uuid, jsonb)', jsonb_build_array(
  jsonb_build_array($now$           case when choice.kind is not null then choice.quantity
                -- Su proveedor hoy no lo tiene, o ya lo debe: pedírselo igual lo decide una persona.
                when n.buy ?| array['gone', 'late'] then 0
                else$now$,
  $before$           case when choice.kind is not null then choice.quantity
                else$before$)));

select pg_temp.patch_function('public.stock_order_offers_internal(uuid, timestamptz)', jsonb_build_array(
  jsonb_build_array($now$           'price', b.price, 'cost', b.cost, 'bought_on', b.bought_on, 'supplier_id', b.supplier_id, 'supplier', b.supplier)) || b.said,$now$,
  $before$           'price', b.price, 'cost', b.cost, 'bought_on', b.cost_on, 'supplier_id', b.supplier_id, 'supplier', b.supplier)),$before$),
  jsonb_build_array($now$      left join goes always on always.supplier_id = w.usual_id
     -- El de siempre no lo tiene o ya lo debe: no va en su pedido, y no se sabe cuándo llegaría. Se cuenta un mes.
     cross join lateral (select case when w.held then 30 else always.leaves_on + always.lead_days - shop.today - pair.lead_days end as days) gap$now$,
  $before$      join goes always on always.supplier_id = w.usual_id
     cross join lateral (select always.leaves_on + always.lead_days - shop.today - pair.lead_days as days) gap$before$),
  jsonb_build_array($now$    select pair.need_key, pair.supplier_id, coalesce(always.supplier, w.usual_name) as usual_supplier, gap.days as sooner,$now$,
  $before$    select pair.need_key, pair.supplier_id, always.supplier as usual_supplier, gap.days as sooner,$before$),
  jsonb_build_array($now$      -- El proveedor que manda su archivo dice si hoy lo tiene.
      join costs on costs.product_id = product.id
     where coalesce(costs.theirs, 1) > 0$now$,
  $before$      -- El proveedor que manda su archivo dice si hoy lo tiene.
      left join lateral (
        select item.stock
          from public.supplier_catalog_feeds feed
          join public.supplier_catalog_feed_items item on item.tenant_id = feed.tenant_id and item.feed_id = feed.id
         where feed.tenant_id = p_tenant_id and feed.supplier_id = goes.supplier_id and feed.enabled and item.is_listed
           and (item.supplier_sku = nullif(btrim(product.supplier_code), '')
                or (item.barcode not in ('', '0') and item.barcode in (btrim(product.barcode), btrim(product.supplier_code), btrim(product.sku))))
         order by item.supplier_sku = nullif(btrim(product.supplier_code), '') desc nulls last limit 1) theirs on true
     where coalesce(theirs.stock, 1) > 0$before$),
  jsonb_build_array($now$           costs.cost, case when costs.source = 'card' then member.bought_on else costs.priced_on end as cost_on, member.bought_on, costs.said,$now$,
  $before$           coalesce(member.bought_cost, product.cost) as cost, member.bought_on as cost_on,$before$),
  jsonb_build_array($now$  ), costs as materialized (
    select today.* from public.stock_costs_internal(p_tenant_id) today
  ), sellers as ($now$,
  $before$  ), sellers as ($before$),
  jsonb_build_array($now$(n.buy ->> 'product_id')::uuid as usual_product,
           n.buy ->> 'supplier' as usual_name, n.buy ?| array['gone', 'late'] as held,$now$,
  $before$(n.buy ->> 'product_id')::uuid as usual_product,$before$)));

select pg_temp.patch_function('public.stock_needs_v1()', jsonb_build_array(
  jsonb_build_array($now$        from needs n
        left join listed on listed.need_key = n.need_key
        left join late on late.need_key = n.need_key
       where n.chosen$now$,
  $before$        from public.stock_needs_now_internal(v_tenant) n
       where n.chosen$before$),
  jsonb_build_array($now$               'products', listed.products))
$now$,
  $before$               'products', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', product.id, 'name', product.name, 'sku', product.sku,
                          'image_url',coalesce(nullif(product.image_url_optimized,''),product.image_url),
                          'stock', coalesce(product.stock_quantity, product.inventory_qty, 0), 'sold', nullif(member.sold_year, 0),
                          'price', product.price, 'ali', offers.offer, 'cost', coalesce(offers.unit_cost, member.bought_cost, product.cost), 'bought_on', member.bought_on,
                          'contents', case when n.by_eye then nullif(public.stock_need_contents_internal(product.name, coalesce(member.bought_cost, product.cost)), 1) end,
                          'supplier', supplier.name, 'supplier_id', supplier.id,
                          'brand', brand.name, 'brand_id', brand.id, 'brand_logo', nullif(btrim(brand.logo_url), ''),
                          'grade', coalesce(public.part_grade_json_internal(own), public.part_grade_json_internal(shared))))
                        order by member.sold_year desc, coalesce(product.stock_quantity, product.inventory_qty, 0) desc, product.name)
                   from public.stock_need_products member
                   join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
                   left join public.suppliers supplier on supplier.id = coalesce(member.supplier_id, product.supplier_id) and supplier.tenant_id = member.tenant_id
                     and (member.supplier_id is not null or supplier.is_active)
                   left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = v_tenant or brand.tenant_id is null)
                   left join public.part_grades own on own.tenant_id = v_tenant and own.product_id = product.id
                   left join public.part_grades shared on shared.tenant_id = v_tenant and shared.brand_id = product.brand_id
                     and shared.kind = split_part(n.need_key, ':', 1)
                   left join offers on offers.need_key = member.need_key and offers.product_id = member.product_id
                     and public.stock_cart_ali_internal(supplier.website, supplier.name)
                  where member.tenant_id = v_tenant and member.need_key = n.need_key
                    and (coalesce(product.stock_quantity, product.inventory_qty, 0) <> 0 or member.sold_year > 0
                         or member.bought_on > current_date - 540 or (member.product_id = (n.buy->>'product_id')::uuid and n.suggest + n.topup > 0)))))
$before$),
  jsonb_build_array($now$               'late', late.orders, 'worth', n.worth, 'suggest', nullif(n.suggest, 0),$now$,
  $before$               'worth', n.worth, 'suggest', nullif(n.suggest, 0),$before$),
  jsonb_build_array($now$           needs as materialized (select n.* from public.stock_needs_now_internal(v_tenant) n),
           costs as materialized (select today.* from public.stock_costs_internal(v_tenant) today),
           listed as materialized (
             select n.need_key, jsonb_agg(jsonb_strip_nulls(costs.said || jsonb_build_object('id', product.id, 'name', product.name, 'sku', product.sku,
                      'image_url',coalesce(nullif(product.image_url_optimized,''),product.image_url),
                      'stock', coalesce(product.stock_quantity, product.inventory_qty, 0), 'sold', nullif(member.sold_year, 0),
                      'price', product.price, 'ali', costs.ali, 'cost', costs.cost, 'bought_on', member.bought_on,
                      'contents', case when n.by_eye then nullif(public.stock_need_contents_internal(product.name, coalesce(member.bought_cost, product.cost)), 1) end,
                      'supplier', supplier.name, 'supplier_id', supplier.id,
                      'brand', brand.name, 'brand_id', brand.id, 'brand_logo', nullif(btrim(brand.logo_url), ''),
                      'grade', coalesce(public.part_grade_json_internal(own), public.part_grade_json_internal(shared))))
                    order by member.sold_year desc, coalesce(product.stock_quantity, product.inventory_qty, 0) desc, product.name) as products
               from needs n
               join public.stock_need_products member on member.tenant_id = v_tenant and member.need_key = n.need_key
               join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id
               left join public.suppliers supplier on supplier.id = coalesce(member.supplier_id, product.supplier_id) and supplier.tenant_id = member.tenant_id
                 and (member.supplier_id is not null or supplier.is_active)
               left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = v_tenant or brand.tenant_id is null)
               left join public.part_grades own on own.tenant_id = v_tenant and own.product_id = product.id
               left join public.part_grades shared on shared.tenant_id = v_tenant and shared.brand_id = product.brand_id
                 and shared.kind = split_part(n.need_key, ':', 1)
               join costs on costs.product_id = member.product_id
              where (coalesce(product.stock_quantity, product.inventory_qty, 0) <> 0 or member.sold_year > 0
                     or member.bought_on > current_date - 540 or (member.product_id = (n.buy->>'product_id')::uuid and n.suggest + n.topup > 0))
              group by n.need_key),
           late as materialized (
             select owed.need_key, jsonb_agg(jsonb_build_object('order_id', owed.order_id, 'units', owed.units, 'supplier', supplier.name,
                      'asked_on', owed.asked_on, 'due_on', owed.due_on) order by owed.due_on, owed.order_id) as orders
               from (select line.need_key, line.order_id, line.supplier_id, line.asked_on, line.due_on, sum(line.units) as units
                       from (select 1 where public.stock_fact_mode_internal(v_tenant, 'stock_late_boxes') = 'on') shown
                      cross join lateral public.stock_need_incoming_internal(v_tenant) line where line.late group by 1, 2, 3, 4, 5) owed
               left join public.suppliers supplier on supplier.id = owed.supplier_id and supplier.tenant_id = v_tenant
              group by owed.need_key)$now$,
  $before$           offers as materialized (select offer.* from (select 1 where public.aliexpress_prices_on_internal(v_tenant)) shown
                                    cross join lateral public.aliexpress_offers_internal(v_tenant) offer)$before$)));

select pg_temp.patch_function('public.stock_cart_rows_internal(uuid)', jsonb_build_array(
  jsonb_build_array($now$    left join public.stock_costs_internal(p_tenant,(
      select coalesce(jsonb_agg(jsonb_build_object('product_id',x.product_id,'supplier_id',x.supplier_id)),'[]'::jsonb)
        from public.stock_cart_open_internal(p_tenant) x where x.product_id is not null and x.supplier_id is not null)) o
      on o.product_id=c.product_id and o.supplier_id=c.supplier_id$now$,
  $before$    left join lateral (select x.* from public.aliexpress_offers_internal(p_tenant) x
                        where x.need_key=m.need_key and x.product_id=p.id) o
      on public.aliexpress_prices_on_internal(p_tenant) and public.stock_cart_ali_internal(s.website,s.name)$before$),
  jsonb_build_array($now$      'supplier_id',c.supplier_id,'supplier',s.name)||coalesce(o.said,'{}'::jsonb) end))$now$,
  $before$      'supplier_id',c.supplier_id,'supplier',s.name) end))$before$),
  jsonb_build_array($now$      'ali',o.ali,'cost',coalesce(o.cost,p.cost),$now$,
  $before$      'ali',o.offer,'cost',coalesce(o.unit_cost,case when m.supplier_id=c.supplier_id then m.bought_cost end,p.cost),$before$)));

select pg_temp.patch_function('public.stock_need_position_internal(uuid)', jsonb_build_array(
  jsonb_build_array($now$           case when box.contents > 1 then buying.buy || jsonb_build_object('contents', box.contents) else buying.buy end
             -- Ya lo debe de un pedido atrasado.
             || case when buying.buy ->> 'supplier_id' = any (incoming.owing) then '{"late": true}'::jsonb else '{}'::jsonb end as buy, mode.enabled,$now$,
  $before$           case when box.contents > 1 then buying.buy || jsonb_build_object('contents', box.contents) else buying.buy end as buy, mode.enabled,$before$),
  jsonb_build_array($now$     order by member.need_key, ((member.bought_on > current_date - 540) is true and refused.day is null and not costs.gone) desc, (member.bought_on > current_date - 540) desc nulls last,
              supplier.id is not null desc, (refused.day is null and not costs.gone) desc, member.sold_year desc,$now$,
  $before$     order by member.need_key, (member.bought_on > current_date - 540 and refused.day is null) desc nulls last, (member.bought_on > current_date - 540) desc nulls last,
              supplier.id is not null desc, member.sold_year desc,$before$),
  jsonb_build_array($now$      join costs on costs.product_id = member.product_id
$now$,
  $before$      left join offers on offers.need_key = member.need_key and offers.product_id = member.product_id
        and public.stock_cart_ali_internal(supplier.website, supplier.name)
$before$),
  jsonb_build_array($now$'ali', costs.ali, 'out_on', refused.day)) || costs.said end as buy$now$,
  $before$'ali', offers.offer, 'out_on', refused.day)) end as buy$before$),
  jsonb_build_array($now$'cost', costs.cost, 'bought_on'$now$,
  $before$'cost', coalesce(offers.unit_cost, member.bought_cost, product.cost), 'bought_on'$before$),
  jsonb_build_array($now$           case when product.price > 0 and costs.cost > 0 then greatest(product.price / 1.19 / costs.cost - 1, 0) end as ratio,$now$,
  $before$           case when product.price > 0 and coalesce(offers.unit_cost, member.bought_cost, product.cost) > 0
                then greatest(product.price / 1.19 / coalesce(offers.unit_cost, member.bought_cost, product.cost) - 1, 0) end as ratio,$before$),
  jsonb_build_array($now$    -- año y medio; si nada, entre lo que tiene a quién pedirse. Lo que su proveedor no tiene va después.$now$,
  $before$    -- año y medio; si nada, entre lo que tiene a quién pedirse.$before$),
  jsonb_build_array($now$  ), costs as materialized (
    select today.* from public.stock_costs_internal(p_tenant_id) today
  ), buying as ($now$,
  $before$  ), offers as materialized (
    select offer.* from (select 1 where public.aliexpress_prices_on_internal(p_tenant_id)) shown
      cross join lateral public.aliexpress_offers_internal(p_tenant_id) offer
  ), buying as ($before$),
  jsonb_build_array($now$    select line.need_key,
           coalesce(sum(line.units) filter (where not line.here and not line.late), 0) as coming,
           coalesce(sum(line.units) filter (where line.here), 0) as on_site,
           array_agg(line.supplier_id::text) filter (where line.late) as owing
      from public.stock_need_incoming_internal(p_tenant_id) line
     group by 1$now$,
  $before$    select coalesce(ask.need_key, member.need_key, guess.need_key) as need_key,
           coalesce(sum(line.quantity) filter (where not line.delivered), 0) as coming,
           coalesce(sum(line.quantity) filter (where line.delivered), 0) as on_site
      from public.supplier_incoming_lines_internal(p_tenant_id) line
      left join public.stock_need_asks ask on ask.id=line.order_id and ask.tenant_id=p_tenant_id
        and (line.product_id is null or ask.paid_order_ref is not null)
      left join public.products product on product.id = line.product_id and product.tenant_id = p_tenant_id
      left join public.stock_need_products member
        on member.tenant_id = p_tenant_id and member.product_id = coalesce(product.merged_into_product_id, line.product_id)
      left join lateral public.stock_need_internal(
        public.stock_need_text_family_internal(line.description), line.description, public.stock_need_mode_internal(p_tenant_id)) guess on member.need_key is null
     group by 1$before$)));

select pg_temp.patch_function('private.on_order_cost_follows_feed_v1(uuid)', jsonb_build_array(
  jsonb_build_array($now$        select private.supplier_feed_cost_v1(item.price_net, item.price_before_net, item.price_offer_net, feed.account_discount_percent) as value$now$,
  $before$        select round(least(
          item.price_net
            * (1 - coalesce(feed.account_discount_percent, 0) / 100.0),
          case
            when item.price_offer_net > 0
             and item.price_offer_net
                 < coalesce(nullif(item.price_before_net, 0), item.price_net)
              then item.price_offer_net
          end
        )) as value$before$)));

do $policy$
declare
  v_source text := pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure);
  v_added text := $added$, 'stock_fact_notes'$added$;
begin
  if cardinality(string_to_array(v_source, v_added)) <> 2 then
    raise exception 'Revisar la política de recuperación del taller';
  end if;
  execute replace(v_source, v_added, '');
end
$policy$;

drop function public.note_stock_facts_internal(uuid);
drop function public.stock_facts_compared_internal(uuid);
drop table public.stock_fact_notes;
drop function public.stock_need_incoming_internal(uuid);
drop function public.stock_costs_internal(uuid, jsonb);
drop function public.refresh_stock_prices_internal(uuid);
drop function public.stock_prices_known_internal(uuid, jsonb);
drop function private.supplier_feed_cost_v1(numeric, numeric, numeric, numeric);
drop function public.stock_fact_mode_internal(uuid, text);
alter table public.stock_need_products
  drop column price_net, drop column price_from, drop column price_on, drop column paid_net, drop column theirs, drop column theirs_on;
delete from public.company_settings where key in ('stock_cost_today', 'stock_late_boxes');

commit;
