-- El asistente lee qué medida manda, qué códigos son la misma pieza y qué cuenta la cantidad
-- (2026-12-20).
--
-- Dueño: «el asistente de compras, ya sea de AliExpress o de cualquier proveedor, tiene que
-- ser un experto en tech specs». Le preguntaron qué pastillas comprar y cómo reconocerlas.
-- La base sabía la forma, los frenos y los códigos equivalentes, y la pantalla los muestra,
-- pero la lista que lee él sólo traía el nombre: confundió la pieza con la de otro freno,
-- no supo si dos códigos eran iguales, subió la cantidad «porque demora» cuando ya estaba
-- contado, y dio nueve vueltas con una búsqueda en internet.
--
-- La función va entera: las dos anteriores la cambiaban por partes.
begin;

set local lock_timeout = '5s';

-- Lo que comparten las fichas y lo que decide cuál sirve.
CREATE OR REPLACE FUNCTION public.stock_need_fit_internal(p_tenant_id uuid, p_need_key text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with members as materialized (
    select p.id, p.name, public.spec_template_resolution_internal_v1(
             p.tenant_id, p.category_id, p.spec_template_id) template_id
      from public.stock_need_products m
      join public.products p on p.tenant_id = m.tenant_id and p.id = m.product_id
     where m.tenant_id = p_tenant_id and m.need_key = p_need_key
       and p.is_active and p.merged_into_product_id is null
       and not coalesce(p.is_service, false) and not coalesce(p.is_set, false)
  ), fields as (
    -- El alcance nulo es la pieza entera. Un campo de un miembro del kit
    -- pertenece a ese miembro. El índice de la ficha garantiza un solo voto.
    select m.id product_id, d.id definition_id, f.id fact_id,
           f.value_number, f.value_boolean, f.value_text, f.value_json,
           d.validation_rules->'rows_schema' row_schema,
           coalesce(t.form_contract->'semantic_roles'->>d.key = 'compatibility',
                    d.is_compatibility_relevant) decisive
      from members m
      join public.spec_facts f on f.subject_id = m.id and f.tenant_id = p_tenant_id
       and f.subject_type = 'product' and f.subject_scope is null
      join public.spec_definitions d on d.id = f.spec_definition_id and d.is_mechanic_visible
       and (d.tenant_id is null or d.tenant_id = p_tenant_id)
      left join public.spec_templates t on t.id = m.template_id
     where coalesce(t.form_contract->'roles'->>d.key, '') <> 'legacy'
       and coalesce(t.form_contract->'semantic_roles'->>d.key, '') not in ('legacy', 'evidence')
       and (m.template_id is null or exists (
         select 1 from public.spec_template_fields tf
          where tf.template_id = m.template_id and tf.spec_definition_id = d.id
            and (tf.tenant_id is null or tf.tenant_id = p_tenant_id)))
  ), readings as (
    select f.product_id, f.definition_id, f.decisive,
           coalesce(o.codes, r.configurations, to_jsonb(f.value_number), to_jsonb(f.value_boolean),
                    to_jsonb(btrim(f.value_text))) reading,
           coalesce(o.labels, case when r.configurations is not null then
                      public.spec_rows_display_internal_v1(f.row_schema, r.configurations) end,
                    replace(trim_scale(f.value_number)::text, '.', ','),
                    case f.value_boolean when true then 'Sí' when false then 'No' end,
                    btrim(f.value_text)) display_value
      from fields f
      left join lateral (
        select jsonb_agg(v.code order by v.code) codes,
               string_agg(coalesce(nullif(btrim(v.display_label), ''), v.label), ' o '
                          order by v.sort_order, v.code) labels
          from public.spec_fact_values fv
          left join public.spec_definition_values v on v.id = fv.value_id and v.is_active
           and v.spec_definition_id = f.definition_id and (v.tenant_id is null or v.tenant_id = p_tenant_id)
         where fv.fact_id = f.fact_id
        having count(*) = count(v.id) and bool_and(public.spec_rule_known_internal_v1(to_jsonb(v.label)))
      ) o on true
      left join lateral (
        select jsonb_build_object('rows', jsonb_agg(jsonb_build_object('values', e->'values')
                                              order by e->'values')) configurations
          from jsonb_array_elements(case when jsonb_typeof(f.value_json->'rows') = 'array'
                                     then f.value_json->'rows' else '[]'::jsonb end) rows_of_fact(e)
         where jsonb_typeof(f.row_schema->'columns') = 'array'
        having count(*) > 0 and bool_and(case when jsonb_typeof(e->'values') = 'object' then
          e->'values' <> '{}'::jsonb and not exists (
            select from jsonb_each(e->'values') cell
             where not public.spec_rule_known_internal_v1(cell.value))
          else false end)
      ) r on true
  ), known as materialized (
    select * from readings where public.spec_rule_known_internal_v1(to_jsonb(display_value))
  ), votes as (
    select definition_id, reading, min(display_value) display_value, bool_and(decisive) decisive,
           count(*) matches, sum(count(*)) over (partition by definition_id) written
      from known group by definition_id, reading
  ), split as (
    -- Decide si calza y no hay acuerdo: un neumático de 2,1 y uno de 2,25 cubren la misma
    -- necesidad, pero quien compra elige cuál. Con mayoría clara ya salió entre los datos.
    select definition_id,
           jsonb_agg(jsonb_build_object('value', display_value, 'matches', matches) order by place)
             filter (where place <= 5) readings
      from (select v.*, row_number() over (partition by definition_id order by matches desc, display_value) place
              from votes v where decisive) ranked
     group by definition_id having count(*) > 1 and max(matches) * 4 < max(written) * 3
  ), total as (
    select count(*) products from members
  )
  select jsonb_build_object('products', total.products,
    'facts', coalesce((
      select jsonb_agg(jsonb_build_object(
        'key', d.key, 'label', d.label, 'value', v.display_value,
        'unit', case when d.data_type <> 'json' then nullif(btrim(d.unit), '') end,
        'matches', v.matches, 'written', v.written, 'decisive', v.decisive)
        order by v.decisive desc, v.matches desc, v.written desc, d.sort_order, d.label, d.key, d.id)
        from votes v join public.spec_definitions d on d.id = v.definition_id
       where v.written * 2 >= total.products and v.matches * 4 >= v.written * 3
    ), '[]'::jsonb),
    'differs', coalesce((
      select jsonb_agg(jsonb_build_object('key', d.key, 'label', d.label,
               'unit', nullif(btrim(d.unit), ''), 'readings', s.readings) order by d.sort_order, d.label, d.key, d.id)
        from split s join public.spec_definitions d on d.id = s.definition_id
       where d.data_type <> 'json'
    ), '[]'::jsonb),
    'missing', coalesce((
      select jsonb_agg(jsonb_build_object('product_id', m.id, 'name', m.name) order by m.name, m.id)
        from members m where not exists (select from known k where k.product_id = m.id)
    ), '[]'::jsonb))
    from total
$function$;

-- La misma ficha, en frases para el asistente. Una configuración larga con su fuente se
-- lee en la pantalla, aquí sólo estorba.
create or replace function public.stock_need_fit_text_internal(p_fit jsonb)
 returns text
 language sql
 immutable parallel safe
 set search_path to 'pg_catalog', 'public'
as $function$
  with facts as (
    select t.n, (t.v->>'decisive')::boolean as decisive,
           lower(left(t.v->>'label', 1)) || substr(t.v->>'label', 2) || ' ' || (t.v->>'value')
             || coalesce(' ' || (t.v->>'unit'), '') as said
      from jsonb_array_elements(p_fit->'facts') with ordinality t(v, n)
     where length(t.v->>'value') <= 160 order by t.n limit 5
  ), differs as (
    select t.n, lower(left(t.v->>'label', 1)) || substr(t.v->>'label', 2) || ': ' || (
             select string_agg((o.v->>'value') || coalesce(' ' || (t.v->>'unit'), '') || ' (' || (o.v->>'matches') || ')',
                               ', ' order by o.n)
               from jsonb_array_elements(t.v->'readings') with ordinality o(v, n)) as said
      from jsonb_array_elements(p_fit->'differs') with ordinality t(v, n) where t.n <= 3
  )
  select nullif(concat_ws('. ',
    (select 'Medida que manda: ' || string_agg(said, '; ' order by n) from facts where decisive),
    (select 'También: ' || string_agg(said, '; ' order by n) from facts where not decisive),
    (select 'No coinciden en ' || string_agg(said, '; ' order by n) from differs)), '')
$function$;
comment on function public.stock_need_fit_text_internal(jsonb) is
  'La ficha de una necesidad (stock_need_fit_internal) en frases: qué medida manda, qué más comparten y en qué no coinciden sus fichas.';
revoke all on function public.stock_need_fit_text_internal(jsonb) from public, anon, authenticated, service_role;

-- Lo que lee el asistente.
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
