-- Contar antes de comprar (2026-12-20).
--
-- Dos compras de AliExpress decían «4 pares» y entraron como un par cada paquete. Una ya
-- se vendió más veces de las que había entrado y quedó bajo cero, así que el comprador
-- pedía más de algo que probablemente está en el estante. Sólo un conteo lo prueba:
--   · lo que se compró por paquete y entró como una unidad es dudoso hasta que se cuente;
--   · el asistente avisa si una ficha está bajo cero antes de proponer pedir.
-- Nada se ajusta solo.
begin;

set local lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.stock_count_groups_internal(p_tenant_id uuid, p_now timestamp with time zone)
 RETURNS TABLE(place integer, group_key text, label text, products integer, doubtful integer, last_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
  with items as materialized (
    select i.*, i.stock < 0 or (i.stock > 0 and i.off_web and coalesce(i.counted_at, '-infinity') < p_now - interval '180 days')
           -- El paquete decía «4 pares» y entró uno: nadie lo ha contado desde esa compra.
           or exists (select from public.purchase_invoice_lines line
                        join public.purchase_invoices invoice on invoice.id = line.purchase_invoice_id and invoice.tenant_id = line.tenant_id
                       where line.tenant_id = p_tenant_id and line.product_id = i.product_id and invoice.status in ('received', 'paid')
                         and (line.source_item->>'raw_pack_count')::numeric > (line.source_item->>'catalog_units_per_purchase')::numeric
                         and line.created_at > coalesce(i.counted_at, '-infinity')) as doubtful
      from public.stock_count_items_internal(p_tenant_id) i where not i.idle
  ), grouped as (
    select i.group_key, min(i.label) as label, count(*)::integer as products, (count(*) filter (where i.doubtful))::integer as doubtful,
           bool_or(i.always) as always, max(i.per_month) as per_month,
           sum(i.cost * abs(i.stock)) filter (where i.doubtful) as at_stake, sum(i.cost * greatest(i.stock, 0)) as value,
           min(coalesce(i.counted_at, '-infinity')) as last_at
      from items i group by i.group_key
  ), due as (
    select g.*, case when g.doubtful > 0 and g.always then 1
                     when g.doubtful > 0 then 2
                     when g.always and g.last_at < p_now - interval '60 days' then 3
                     when g.value >= 10000 and g.last_at < p_now - interval '365 days' then 4 end as turn
      from grouped g
  )
  select (row_number() over (order by d.turn, case when d.turn in (1, 3) then d.per_month else 0 end desc,
                                      coalesce(d.at_stake, d.value) desc, d.label))::integer,
         d.group_key, d.label, d.products, d.doubtful, nullif(d.last_at, '-infinity')
    from due d where d.turn is not null
$function$;

CREATE OR REPLACE FUNCTION public.assistant_list_stock_needs_v1(p_query text, p_scope text, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
 SET statement_timeout TO '4500ms'
AS $function$
declare
  v_tenant uuid;
  v_words text[];
  v_items jsonb;
  v_total integer;
  v_calendar jsonb;
  v_day date;
  v_forecast boolean;
  v_headers jsonb := nullif(current_setting('request.headers', true), '')::jsonb;
begin
  select authority.tenant_id into strict v_tenant
    from public.assistant_require_capability_internal_v1('ai.read.operational') authority;
  if p_scope is null or p_scope not in ('to_order', 'running_out', 'shelf', 'surplus', 'all')
     or p_limit is null or p_limit not between 1 and 20
     or (p_query is not null and (btrim(p_query) = '' or octet_length(p_query) > 240)) then
    raise exception 'Invalid AI tool arguments' using errcode = '22023';
  end if;
  -- «cámaras 27,5» encuentra «Cámara 27.5, válvula auto».
  select coalesce(array_agg(distinct public.search_word_pattern_internal(w)), '{}')
    into v_words
    from regexp_split_to_table(public.stock_need_fold_internal(p_query), '[^a-z0-9.]+') w
   where length(w) > 1 and w not in ('de', 'del', 'la', 'las', 'el', 'los', 'para', 'con', 'que', 'hay', 'nos', 'me', 'falta', 'faltan', 'queda', 'quedan');
  v_day := public.tenant_business_date(v_tenant, statement_timestamp());
  v_forecast := public.stock_forecast_enabled_internal(v_tenant);
  with needs as materialized (
    select n.*, case
             when n.suggest > 0 then 1
             when n.topup > 0 then 2
             when n.by_eye and n.state = 'unseen' then 3
             when n.state in ('none', 'low') then 4
             when n.state = 'over' then 5 else 6 end as place,
           greatest(n.suggest, n.topup) as units
      from public.stock_needs_now_internal(v_tenant) n
     where case p_scope
             when 'to_order' then n.suggest > 0 or n.topup > 0
             when 'running_out' then not n.by_eye and n.rhythm = 'always' and n.state in ('none', 'low')
             when 'shelf' then n.by_eye
             when 'surplus' then n.state = 'over'
             else true end
       and not exists (
             select 1 from unnest(v_words) w
              where public.stock_need_fold_internal(concat_ws(' ', n.label, n.family, n.buy->>'supplier',
                      (select string_agg(p.name, ' ') from public.stock_need_products m
                         join public.products p on p.id = m.product_id and p.tenant_id = m.tenant_id
                        where m.tenant_id = v_tenant and m.need_key = n.need_key))) !~ w)
  ), cycles as materialized (
    -- Cada cuánto se le pide a ese proveedor y cuánto demora: con eso salió la cantidad.
    select p.need_key, p.every_days, p.lead_days
      from public.stock_need_position_internal(v_tenant) p where v_forecast
  ), ranked as (
    select needs.*, row_number() over (order by place,
             case when place in (1, 2) then worth end desc nulls last,
             (state = 'none') desc,
             case when p_scope = 'surplus' then -months end, per_month desc, label, need_key) as ordinal,
           sum(suggest * coalesce((buy->>'cost')::numeric, 0)) over () as must_net,
           count(*) filter (where suggest > 0) over () as must_count
      from needs
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'need', r.label,
           'group', (array['falta pedir', 'justo, para sumar de paso', 'por mirar en el estante', 'se acaba', 'sobra', 'bien'])[r.place],
           'detail', concat_ws('. ', concat_ws(', ',
             case when r.by_eye then case r.seen when 'plenty' then 'visto: harto' when 'low' then 'visto: poco' when 'none' then 'visto: nada'
                                                 else 'nadie lo ha mirado este mes' end
                  when r.have <= 0 then 'no queda' when r.have = 1 then 'queda 1' else 'quedan ' || r.have || coalesce((
                    select ' entre ' || count(*) || ' modelos' from public.stock_need_products m
                      join public.products p on p.id = m.product_id and p.tenant_id = m.tenant_id
                     where m.tenant_id = v_tenant and m.need_key = r.need_key
                       and coalesce(p.stock_quantity, p.inventory_qty, 0) > 0 having count(*) > 1), '') end,
             case when r.coming > 0 then 'vienen ' || r.coming::integer end,
             case when r.on_site > 0 then r.on_site::integer || ' en una caja sin ingresar' end,
             (select case
                       when r.per_month > 0 then 'se van ' || replace(trim_scale(round(r.per_month, 2))::text, '.', ',') || ' al mes'
                         || case when e.names is not null and s.raw_weekly_mean > s.weekly_mean * 1.2
                                 then ' (' || replace(trim_scale(round(s.raw_weekly_mean * 4.345, 2))::text, '.', ',') || ' contando ' || e.names || ')' else '' end
                       when e.names is not null then 'sólo se vende en ' || e.names end
                  from public.stock_needs s
                  cross join lateral (
                    select string_agg(distinct w->>'event', ', ') as names from jsonb_array_elements(s.week_history) w
                     where v_forecast and w ? 'event' and (w->>'units')::numeric > 0) e
                 where s.tenant_id = v_tenant and s.need_key = r.need_key),
             case when r.months >= 24 then 'alcanza para ' || round(r.months / 12) || ' años'
                  when r.months >= 2 then 'alcanza para ' || round(r.months) || ' meses'
                  when r.months * 4.3 >= 1.5 then 'alcanza para ' || round(r.months * 4.3) || ' semanas'
                  when r.months > 0 then 'alcanza para una semana' end,
             case r.rhythm when 'sometimes' then 'se usa a veces' when 'order' then 'sólo a pedido' end,
             case when r.min_units > 0 then 'el equipo puso un mínimo de ' || r.min_units end),
             -- Puede haber más de lo que dice: se vendió algo que no figuraba.
             case when r.negatives > 0 then case when r.negatives = 1 then 'Una ficha está' else r.negatives || ' fichas están' end
                    || ' bajo cero en el ERP: conviene contar el estante antes de pedir' end,
             case when r.units > 0 and not r.by_eye then (
               select 'Pedir ' || r.units || ' ya cuenta ' || c.every_days || ' días hasta la compra siguiente y '
                      || c.lead_days || ' de demora' from cycles c where c.need_key = r.need_key) end,
             -- Lo que decide si calza. Sin esto buscaba la medida en internet o la suponía.
             public.stock_need_fit_text_internal(public.stock_need_fit_internal(v_tenant, r.need_key)),
             -- Las fichas del grupo, con lo que queda de cada una: dos códigos distintos son
             -- la misma pieza salvo en lo que no coinciden.
             case when p_query is not null then (
               select 'Fichas del grupo: ' || string_agg(m.name || ' (' || m.units || ')', '; ' order by m.n)
                      || case when max(m.total) > 8 then ' y ' || (max(m.total) - 8) || ' más' else '' end
                 from (select regexp_replace(btrim(p.name), '\s+', ' ', 'g') as name,
                              coalesce(p.stock_quantity, p.inventory_qty, 0) as units, count(*) over () as total,
                              row_number() over (order by coalesce(p.stock_quantity, p.inventory_qty, 0) desc, p.name, p.id) as n
                         from public.stock_need_products s
                         join public.products p on p.id = s.product_id and p.tenant_id = s.tenant_id
                        where s.tenant_id = v_tenant and s.need_key = r.need_key
                          and p.is_active and p.merged_into_product_id is null) m
                where m.n <= 8 having max(m.total) > 1) end),
           'worth', r.worth,
           'orderUnits', r.units,
           'orderNet', round(r.units * coalesce((r.buy->>'cost')::numeric, 0)),
           'product', r.buy->>'name',
           'supplierName', r.buy->>'supplier',
           'mustOrderCount', case when r.ordinal = 1 then r.must_count end,
           'mustOrderNet', case when r.ordinal = 1 then round(r.must_net) end) order by r.ordinal)
           filter (where r.ordinal <= p_limit), '[]'::jsonb), count(*)
    into v_items, v_total
    from ranked r;
  -- La base se publica antes del gateway. El anterior exige el sobre
  -- exacto y sus nueve campos. Esta cabecera sólo negocia la proyección.
  if v_headers is not null and v_headers ->> 'x-vinabike-stock-calendar' is distinct from '1' then
    select coalesce(jsonb_agg(i - 'worth' order by ord), '[]'::jsonb) into v_items
      from jsonb_array_elements(v_items) with ordinality t(i,ord);
    return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total);
  end if;
  -- El calendario cubre todo el taller, incluso si lo buscado no necesita
  -- reposición. Los totales y el límite de las filas siguen contando necesidades.
  with upcoming as (
    select c.*, row_number() over (order by c.day, c.name, c.id) as ord
      from public.stock_event_calendar_internal(v_tenant, v_day, v_day + 365) c
  ), orders as (
    select o.*, n.label,
           row_number() over (order by o.order_by, o.day, o.name, o.need_key) as ord
      from public.stock_event_orders_internal(v_tenant) o
      join public.stock_needs n on n.tenant_id = v_tenant and n.need_key = o.need_key
     where v_forecast and o.units > 0
  ), anomalies as (
    select a.*, row_number() over (order by a.week_start desc, a.probability, a.need_key) as ord
      from public.stock_event_candidates_internal(v_tenant) a where v_forecast
  )
  select jsonb_build_object(
    'priority', case when v_forecast then 'worth_desc' else 'legacy' end,
    'upcomingCount', (select count(*) from upcoming),
    'upcoming', coalesce((select jsonb_agg(jsonb_build_object(
        'event', e.name, 'day', e.day, 'startsOn', e.starts_on, 'endsOn', e.ends_on, 'annual', e.annual)
        order by e.ord) from upcoming e where e.ord <= 10), '[]'::jsonb),
    'orderCount', (select count(*) from orders),
    'orders', coalesce((select jsonb_agg(jsonb_build_object(
        'event', o.name, 'day', o.day, 'need', left(o.label, 120), 'orderBy', o.order_by,
        'units', o.units, 'due', o.due) order by o.ord) from orders o where o.ord <= 10), '[]'::jsonb),
    'unexplainedCount', (select count(*) from anomalies),
    'unexplained', coalesce((select jsonb_agg(jsonb_build_object(
        'need', left(a.label, 120), 'startsOn', a.week_start, 'units', a.units, 'receipts', a.receipts)
        order by a.ord) from anomalies a where a.ord <= 10), '[]'::jsonb)
  ) into v_calendar;
  return public.assistant_tool_envelope_internal_v1(v_tenant, v_items, v_total > p_limit, v_total)
    || jsonb_build_object('stockCalendar', v_calendar);
end;
$function$;

commit;
