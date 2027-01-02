-- La corrida conserva sólo lo que pudo ver. El recibo puede cambiar después del pago.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

alter table public.aliexpress_reads add column plan_memory jsonb not null default '{}'::jsonb;
comment on column public.aliexpress_reads.plan_memory is
  'Última versión vista por línea, avisos al equipo y pruebas del boleto en curso.';

-- Las frases automáticas anteriores ya vienen en la cuenta. Se conserva el original.
update public.purchase_lessons l
   set retired_at = clock_timestamp(),
       basis = l.basis || '{"retirement":{"by":"20270102140000","reason":"La cuenta ya entrega este dato"}}'
  from public.aliexpress_plans p
 where p.tenant_id = l.tenant_id and p.id::text = l.basis ->> 'plan'
   and l.source = 'claude' and l.rule = 'says' and l.retired_at is null and l.basis ? 'plan'
   and not l.basis ? 'retirement' and not l.basis ? 'proof'
   and l.says ~ '( · [0-9]+ ventas al año, nota [0-9.]+ en el taller$| · [0-9]+ pedidos recibidos sin problemas$|% de descuento en [0-9]+ líneas pagadas$| · Cupón de .* con IVA$)';

-- Se respeta el desfase del pago. Si falta, se supone la hora de China.
create or replace function public.purchase_time_internal(p_text text)
returns timestamptz
language plpgsql
stable strict security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v text := split_part(btrim(p_text), '[', 1);
begin
  if v !~ '^\d{4}-\d\d-\d\d[T ]\d\d:\d\d(:\d\d(\.\d+)?)?(Z|[+-]\d\d(:?\d\d)?)?$' then
    return null;
  end if;
  if v ~ '(Z|[+-]\d\d(:?\d\d)?)$' then
    return v::timestamptz;
  end if;
  return v::timestamp at time zone 'Asia/Shanghai';
exception when data_exception then
  return null;
end;
$function$;

-- Una rebaja sola no dice cuánto fue cupón. Dos compras en el mismo minuto siguen siendo dos.
create or replace function public.purchase_paid_lines_internal(p_tenant_id uuid)
returns table(order_id text, line_no bigint, paid_at timestamptz, store_id text, store text, item_id text, sku_id text,
              title text, variant text, packs integer, currency text, created_text text, charged numeric, gross numeric,
              off numeric, coupon numeric, packages jsonb, single_line boolean)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with orders as materialized (
    select o.order_id, public.purchase_time_internal(o.paid_text) as paid_at, o.store_id, o.store, o.currency, o.created_text,
           o.lines, case when jsonb_typeof(o.packages) = 'array' then o.packages else '[]'::jsonb end as packages
      from public.aliexpress_orders o
     where o.tenant_id = p_tenant_id and nullif(btrim(o.paid_text), '') is not null
       and o.status is distinct from 'PLACE_ORDER_SUCCESS' and not public.aliexpress_order_void_internal(o)
       and jsonb_typeof(o.lines) = 'array'
  ), lines as (
    select o.order_id, l.n, o.paid_at, o.store_id, o.store, l.v ->> 'item_id' as item_id, l.v ->> 'sku_id' as sku_id,
           left(coalesce(l.v ->> 'title', l.v ->> 'name'), 160) as title, left(l.v ->> 'variant', 160) as variant,
           case when l.v ->> 'packs' ~ '^[1-9]\d{0,8}$' then (l.v ->> 'packs')::integer end as packs,
           o.currency, o.created_text, o.packages, jsonb_array_length(o.lines) = 1 as single_line,
           case when l.v ->> 'paid' ~ '^\d+(\.\d+)?$' then (l.v ->> 'paid')::numeric end as charged,
           case when l.v ->> 'shipping' ~ '^\d+(\.\d+)?$' then (l.v ->> 'shipping')::numeric end as shipping,
           case when l.v ->> 'price' ~ '^\d+(\.\d+)?$' then (l.v ->> 'price')::numeric end as price,
           case when l.v ->> 'discount' ~ '^\d+(\.\d+)?$' then (l.v ->> 'discount')::numeric end as discount
      from orders o cross join lateral jsonb_array_elements(o.lines) with ordinality l(v,n)
     where o.paid_at is not null and jsonb_typeof(l.v) = 'object'
  ), rates as materialized (
    select l.*, l.discount / nullif(l.price * l.packs, 0) as off from lines l
  ), ranked as (
    select r.created_text, r.currency, r.off, min(r.off) over w as low, count(*) over w as pieces
      from rates r
     where r.off >= 0 and r.off < 1 and r.created_text ~ '^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d'
    window w as (partition by r.created_text, r.currency)
  ), shared as (
    select r.created_text, r.currency, min(r.off) as coupon from ranked r
     where r.pieces >= 3 and r.off <= r.low + 0.002
     group by r.created_text, r.currency having count(*) >= 2
  )
  select r.order_id, r.n, r.paid_at, r.store_id, r.store, r.item_id, r.sku_id, r.title, r.variant, r.packs, r.currency, r.created_text,
         r.charged, case when r.charged >= r.shipping then r.charged - r.shipping end, r.off,
         case when r.off >= 0 and r.off < 1 then s.coupon end, r.packages, r.single_line
    from rates r left join shared s using (created_text, currency)
$function$;

create or replace function public.aliexpress_paid_internal(p_tenant_id uuid)
returns table(bought_at timestamp, store_id text, item_id text, sku_id text, packs integer, coupon numeric, own numeric)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select public.purchase_time_internal(l.created_text) at time zone 'Asia/Shanghai', l.store_id, l.item_id, l.sku_id, l.packs,
         round(l.coupon, 4), round(greatest(1 - (1 - l.off) / (1 - l.coupon), 0), 4)
    from public.purchase_paid_lines_internal(p_tenant_id) l
   where l.currency = 'CLP' and l.coupon is not null
$function$;

-- La lectura de AliExpress ya extrae los pedidos de la factura. Ni la fecha ni el folio identifican una compra.
create or replace function public.purchase_receipts_internal(p_tenant_id uuid)
returns table(order_id text, invoice_id uuid, product_id uuid, only_line boolean, complete boolean,
              shortage numeric, damaged numeric, rejected numeric, whole boolean)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with bills as materialized (
    -- La factura no siempre anota todos los números; el pedido que se leyó por la API sabe a qué compra pertenece.
    select i.id, i.items, array(
             select distinct x.n from (
               select n from public.aliexpress_invoice_numbers_internal(i.items) n
               union all
               select a.order_id from public.supplier_orders o
                 join public.aliexpress_orders a on a.tenant_id = p_tenant_id and a.supplier_order_id = o.id
                where o.tenant_id = p_tenant_id and o.supplier_id = i.supplier_id
                  and (o.purchase_invoice_id = i.id or (o.purchase_invoice_id is null and o.order_ref = i.invoice_number))
             ) x(n)) as orders
      from public.purchase_invoices i
      join public.suppliers s on s.tenant_id = p_tenant_id and s.id = i.supplier_id and public.stock_cart_ali_internal(s.website, s.name)
     where i.tenant_id = p_tenant_id and i.status <> 'cancelled'
       and exists (select 1 from public.purchase_receipts r where r.purchase_invoice_id = i.id and r.voided_at is null and r.received_at is not null
                    and r.tenant_id = p_tenant_id and r.status = 'posted')
  ), goods as (
    -- En una segunda recepción se repite el total esperado.
    select b.id, l.product_id, max(l.expected_quantity)::numeric as expected, sum(l.accepted_quantity)::numeric as accepted,
           sum(l.shortage_quantity)::numeric as shortage, sum(l.damaged_quantity)::numeric as damaged,
           sum(l.rejected_quantity)::numeric as rejected, count(*) over (partition by b.id) as products
      from bills b
      join public.purchase_receipts r on r.purchase_invoice_id = b.id and r.voided_at is null and r.received_at is not null
       and r.tenant_id = p_tenant_id and r.status = 'posted'
      join public.purchase_receipt_lines l on l.receipt_id = r.id
       and l.tenant_id = p_tenant_id
     where cardinality(b.orders) > 0
     group by b.id, l.product_id
  ), judged as (
    select g.*, case when g.shortage > 0 or g.damaged > 0 or g.rejected > 0 then false
                     when g.expected > 0 and g.accepted = g.expected then true end as complete
      from goods g
  ), whole as (
    -- Si llegó todo lo de la factura, llegaron todos sus pedidos, aunque no se sepa qué pieza vino en cuál.
    select b.id, not exists (select 1 from judged j where j.id = b.id and j.complete is not true)
             and not exists (
               select 1 from (
                 select e ->> 'product_id' as product, sum(case when e ->> 'quantity' ~ '^\d+(\.\d+)?$' then (e ->> 'quantity')::numeric end) as bought
                   from jsonb_array_elements(b.items) e where e ->> 'product_id' is not null group by 1) f
                 left join judged j on j.id = b.id and j.product_id::text = f.product
                where j.accepted is distinct from f.bought) as arrived
      from bills b
  )
  select n, j.id, j.product_id, cardinality(b.orders) = 1 and j.products = 1, j.complete, j.shortage, j.damaged, j.rejected, w.arrived
    from bills b join judged j on j.id = b.id join whole w on w.id = b.id cross join lateral unnest(b.orders) n
$function$;

-- FINISH no prueba que la caja llegara completa. Una misma pieza en dos pedidos de la factura queda sin atribuir.
create or replace function public.purchase_lines_internal(p_tenant_id uuid)
returns table(order_id text, line_no bigint, paid_at timestamptz, store_id text, store text, option_id text, title text,
              variant text, packs integer, currency text, charged numeric, gross numeric, coupon numeric, choice boolean,
              days integer, delivery_id text, complete boolean, shortage numeric, damaged numeric, rejected numeric)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with paid as materialized (
    select l.* from public.purchase_paid_lines_internal(p_tenant_id) l
  ), products as (
    select p.order_id, p.line_no, p.single_line and k.item_id is null as alone,
           case when k.item_id is null then o.product_id
                when jsonb_array_length(case when jsonb_typeof(k.parts) = 'array' then k.parts end) = 1 then k.parts #>> '{0,product}' end as product
      from paid p
      left join public.aliexpress_item_names k on k.tenant_id = p_tenant_id and k.item_id = p.item_id and k.sku_id = p.sku_id and k.sure
      left join lateral (
        select min(a.product_id::text) as product_id from public.purchase_options a
         where a.tenant_id = p_tenant_id and a.item_id = p.item_id and a.sku_id = p.sku_id and a.fits <> 'no'
        having count(distinct a.product_id) = 1
      ) o on k.item_id is null
  ), receipts as materialized (
    select r.* from public.purchase_receipts_internal(p_tenant_id) r
  ), whole as (
    select r.order_id from receipts r group by r.order_id having bool_and(r.whole)
  ), candidates as (
    -- Si falta leer otro pedido de la factura, esa pieza también podría ser suya.
    select p.order_id, p.line_no, r.complete, r.shortage, r.damaged, r.rejected,
           p.product is not null or (p.alone and r.only_line) as identified,
           count(*) over (partition by r.invoice_id, r.product_id) as possibilities
      from receipts r left join products p on p.order_id = r.order_id
     where p.product is null or r.product_id::text = p.product
  ), matches as (
    select c.*, count(*) over (partition by c.order_id, c.line_no) as receipts
      from candidates c where c.identified
  )
  select p.order_id, p.line_no, p.paid_at, p.store_id, p.store, p.item_id || ':' || p.sku_id, p.title, p.variant, p.packs,
         p.currency, p.charged, p.gross, case when p.off = 0 then 0 else p.coupon end,
         d.choice, round(extract(epoch from d.arrival - p.paid_at) / 86400)::integer, d.delivery_id,
         w.order_id is not null or r.complete, case when w.order_id is null then r.shortage else 0 end,
         case when w.order_id is null then r.damaged else 0 end, case when w.order_id is null then r.rejected else 0 end
    from paid p
    left join whole w on w.order_id = p.order_id
    left join matches r on r.order_id = p.order_id and r.line_no = p.line_no and r.possibilities = 1 and r.receipts = 1
    left join lateral (
      -- Cuenta la última entrega de la línea, sin multiplicar una encomienda por sus piezas.
      select case when bool_and(t.choice is not null) and bool_and(t.choice) = bool_or(t.choice) then bool_and(t.choice) end as choice,
             max(t.arrival) as arrival, (array_agg(t.tracking order by t.arrival desc, t.tracking))[1] as delivery_id
        from (
          select nullif(btrim(q.v ->> 'carrier'), '') ilike '%Selection Standard%' as choice,
                 coalesce(nullif(btrim(q.v ->> 'number'), ''), 'pedido:' || p.order_id) as tracking,
                 case when q.v #>> '{last,text}' ~* '^(delivered|entregado)([ .]|$)'
                      then public.purchase_time_internal(q.v #>> '{last,at}') end as arrival
            from jsonb_array_elements(p.packages) q(v)
           where (p.single_line and coalesce(q.v -> 'items', '[]'::jsonb) = '[]'::jsonb)
              or exists (
                select 1 from jsonb_array_elements(case when jsonb_typeof(q.v -> 'items') = 'array' then q.v -> 'items' end) i
                 where i ->> 'item_id' = p.item_id and (i ->> 'sku_id' is null or i ->> 'sku_id' = p.sku_id)
                   and (p.single_line or i ->> 'sku_id' = p.sku_id or i ->> 'variant' = p.variant))
        ) t
      having bool_and(t.arrival is not null and t.arrival >= p.paid_at)
    ) d on true
$function$;

-- El plan conserva lo visto ese día. Una cotización nueva no corrige la antigua.
create or replace function public.purchase_results_internal(p_tenant_id uuid)
returns table(id text, order_id text, line_no bigint, paid_at timestamptz, store_id text, store text, option_id text,
              title text, variant text, packs integer, plan_id uuid, need_key text, proposed text, proposed_packs integer, proposed_quoted numeric, brand text, brand_key text,
              decision text, currency text, quoted numeric, paid numeric, coupon numeric, usual numeric, charged numeric,
              gross numeric, choice boolean, days integer, delivery_id text, complete boolean, shortage numeric, damaged numeric, rejected numeric)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with lines as materialized (
    select l.* from public.purchase_lines_internal(p_tenant_id) l
  ), plans as materialized (
    select t.paid_at, p.id, p.made_at, p.plan from (select distinct paid_at from lines) t
     cross join lateral (
       select a.id, a.made_at, a.plan from public.aliexpress_plans a
        where a.tenant_id = p_tenant_id and a.made_at < t.paid_at
        order by a.made_at desc, a.id desc limit 1
     ) p
  ), results as (
    select l.order_id, l.line_no, l.paid_at, l.store_id, l.store, l.option_id, l.title, l.variant, l.packs, p.id as plan_id,
           coalesce(k.need, q.need) as need_key, k.option as proposed, k.packs as proposed_packs,
           case when k.option = l.option_id then q.quoted
                when k.option is not null then (
                  select min(a.quoted) from jsonb_to_recordset(case when jsonb_typeof(p.plan -> 'quotes') = 'array' then p.plan -> 'quotes' end)
                    a(need text, option text, packs integer, quoted numeric)
                   where a.need = k.need and a.option = k.option and a.packs = k.packs having count(*) = 1)
           end as proposed_quoted,
           q.brand, public.purchase_brand_key_internal(q.brand) as brand_key,
           case when p.id is null or l.option_id is null or l.packs is null then null
                when k.option = l.option_id and k.packs = l.packs then 'proposed'
                when k.option = l.option_id then 'quantity'
                when q.candidates > 0 then 'other'
                when jsonb_typeof(p.plan -> 'quotes') = 'array' then 'outside' end as decision, l.currency,
           case when l.currency = 'CLP' and q.packs = l.packs then q.quoted end as quoted,
           case when l.coupon >= 0 and l.coupon < 1 then round(l.gross / (1 - l.coupon), case when l.currency = 'CLP' then 0 else 2 end) end as paid,
           l.coupon, case when l.currency = 'CLP' and q.packs = l.packs then q.usual end as usual, l.charged, l.gross,
           l.choice, l.days, l.delivery_id, l.complete, l.shortage, l.damaged, l.rejected
      from lines l left join plans p on p.paid_at = l.paid_at
      left join lateral (
        select count(*) as candidates, case when count(*) = 1 then min(a.need) end as need,
               case when count(*) = 1 then min(a.brand) end as brand,
               case when count(*) = 1 then min(a.quoted) end as quoted,
               case when count(*) = 1 then min(a.usual) end as usual,
               case when count(*) = 1 then min(a.packs) end as packs
          from (
            select v.need, v.quoted, v.usual, v.packs, v.brand
              from jsonb_to_recordset(case when jsonb_typeof(p.plan -> 'quotes') = 'array' then p.plan -> 'quotes' end)
                v(need text, option text, packs integer, quoted numeric, usual numeric, brand text)
             where v.option = l.option_id and v.need <> 'fijo'
            union all
            -- También cuenta la opción de entonces que no cupo en el encargo. El precio de hoy no sirve.
            select o.need_key, null, null, null, o.brand
              from public.purchase_options o
             where not coalesce(p.plan -> 'quotes' @> jsonb_build_array(jsonb_build_object('option',l.option_id)), false) and o.tenant_id = p_tenant_id and o.judged_at <= coalesce(p.made_at, l.paid_at)
               and o.item_id = split_part(l.option_id, ':', 1) and o.sku_id = split_part(l.option_id, ':', 2)
               and o.sku_id <> '' and o.fits in ('yes', 'doubt')
          ) a
      ) q on true
      left join lateral (
        select a.need, a.option, a.packs, count(*) over () as candidates
          from jsonb_to_recordset(p.plan -> 'picks') a(need text, option text, packs integer)
         where a.need <> 'fijo' and (a.option = l.option_id or a.need = q.need)
      ) k on k.candidates = 1
  )
  -- Una recepción posterior cambia la prueba, aunque el pago sea antiguo.
  select md5((to_jsonb(r) - 'plan_id' - 'delivery_id'
              || jsonb_build_object('tenant_id', p_tenant_id, 'paid_at', extract(epoch from r.paid_at)))::text), r.*
    from results r
$function$;

-- Mes del pago en el taller. Un error a favor no borra uno en contra. El ahorro sí puede ser negativo.
create or replace function public.purchase_monthly_internal(p_tenant_id uuid)
returns table(month date, lines bigint, compared bigint, mae numeric, wape numeric, proposed_share numeric, saved numeric,
              received bigint, shortage numeric, damaged numeric, rejected numeric, unusable numeric)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with costs as (
    select date_trunc('month', r.paid_at at time zone (select public.workshop_time_zone_internal(p_tenant_id)))::date as month,
           r.*, abs(r.quoted - r.paid) as error
      from public.purchase_results_internal(p_tenant_id) r
  )
  select c.month, count(*), count(c.error), round(avg(c.error), 2),
         round(sum(c.error) / nullif(sum(c.paid) filter (where c.error is not null), 0), 4),
         round(avg((c.decision = 'proposed')::integer), 4), sum(c.usual - c.paid),
         count(c.complete), sum(c.shortage), sum(c.damaged), sum(c.rejected), sum(coalesce(c.shortage,0) + coalesce(c.damaged,0) + coalesce(c.rejected,0)) filter (where c.complete is not null)
    from costs c group by c.month order by c.month
$function$;

-- El calendario es común a Chile. Una fecha confirmada y su pronóstico cuentan una sola vez.
create or replace function public.purchase_campaign_weight_internal(p_today date)
returns numeric
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select (1 + count(*) filter (where past.happened))::numeric / (2 + count(*))
    from (select s.starts_on, bool_or(s.state = 'seen') as happened
            from public.aliexpress_sales s
           where s.country = 'CL' and s.starts_on < p_today and s.state in ('expected', 'seen')
           group by s.starts_on having max(s.ends_on) < p_today) past
$function$;

-- Una caja compartida no son tres entregas. Un pedido sin revisar tampoco es un éxito.
create or replace function public.purchase_track_internal(p_tenant_id uuid, p_with_results boolean)
returns jsonb
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with lines as materialized (
    -- Una sola lectura de las cajas por encargo. La ficha sola no necesita comparar planes.
    select l.order_id, l.store_id, l.choice, l.days, l.delivery_id, l.complete, l.paid_at, l.line_no, null::jsonb as result
      from public.purchase_lines_internal(p_tenant_id) l where not p_with_results
    union all
    select r.order_id, r.store_id, r.choice, r.days, r.delivery_id, r.complete, r.paid_at, r.line_no,
           case when a.plan_memory -> 'seen' ->> (r.order_id || ':' || r.line_no) is distinct from r.id
                then jsonb_strip_nulls((to_jsonb(r) - array['need_key','plan_id','delivery_id']) || jsonb_build_object('need',r.need_key)) end
      from public.purchase_results_internal(p_tenant_id) r
      left join public.aliexpress_reads a on a.tenant_id = p_tenant_id
     where p_with_results
  ), pending as (
    select result from lines where result is not null order by paid_at desc, order_id, line_no limit 40
  ), orders as (
    select store_id, order_id, bool_and(complete is true) as good, bool_or(complete is false) as bad
      from lines where nullif(store_id, '') is not null group by 1, 2
  ), stores as (
    select store_id, jsonb_build_object('arrived', count(*) filter (where good), 'incomplete', count(*) filter (where bad)) as data
      from orders group by 1
  ), deliveries as (
    select choice, delivery_id, max(days) as days from lines
     where choice is not null and days is not null and delivery_id is not null group by 1, 2
  ), transit as (
    select choice, jsonb_build_array(min(days), max(days)) as days from deliveries group by choice having count(*) >= 3
  )
  select jsonb_build_object('results', coalesce((select jsonb_agg(result) from pending), '[]'::jsonb),
                            'stores', (select jsonb_object_agg(store_id, data) from stores),
                            'days', (select jsonb_object_agg(choice::text, days) from transit))
$function$;

-- Cada pedido incompleto añade su parte de riesgo, con diez pedidos neutros al partir.
create or replace function public.purchase_worry_internal(p_rating numeric, p_reviews integer, p_described numeric,
  p_arrived bigint, p_grade numeric, p_usual_grade numeric, p_incomplete bigint)
returns numeric
language sql immutable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select public.purchase_worry_internal(p_rating, p_reviews, p_described, p_arrived, p_grade, p_usual_grade)
       + round(coalesce(p_incomplete, 0)::numeric / (10 + coalesce(p_arrived, 0) + coalesce(p_incomplete, 0)), 4)
$function$;

-- Sólo los atributos vistos pueden respaldar medidas o códigos.
create or replace function public.purchase_evidence_internal(p_need text, p_option jsonb)
returns jsonb
language sql immutable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select jsonb_strip_nulls(jsonb_build_object('need', p_need, 'id', p_option -> 'id',
    'title', left(p_option ->> 'title',110), 'variant', p_option -> 'variant',
    'brand', p_option -> 'brand', 'material', p_option -> 'material', 'units', p_option -> 'units'))
$function$;

-- Se guarda el contenido citado junto al id. Una publicación puede cambiar mañana.
create or replace function public.purchase_proof_internal(p_run jsonb, p_need text, p_proof jsonb, p_text text)
returns jsonb
language plpgsql immutable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_kind text;
  v_ref jsonb;
  v_row jsonb;
  v_cited jsonb := '[]';
  v_content text := '';
begin
  foreach v_kind in array array['results','options','searches'] loop
    if jsonb_typeof(p_proof -> v_kind) is distinct from 'array' then return null; end if;
    for v_ref in select value from jsonb_array_elements(p_proof -> v_kind) loop
      if jsonb_typeof(v_ref) <> 'string' or length(btrim(v_ref #>> '{}')) not between 1 and 120
         or jsonb_array_length(v_cited) >= 6 then return null; end if;
      select e into v_row from jsonb_array_elements(p_run -> v_kind) e
       where (p_need is null or e ->> 'need' = p_need)
         and e -> (case when v_kind = 'searches' then 'words' else 'id' end) = v_ref
       limit 1;
      if not found then return null; end if;
      v_cited := v_cited || jsonb_build_array(v_row);
      v_content := concat_ws(' ', v_content, v_row ->> 'title', v_row ->> 'variant', v_row ->> 'brand',
                              v_row ->> 'material', v_row ->> 'units', v_row ->> 'packs', v_row ->> 'words',
                              v_row ->> 'shortage', v_row ->> 'damaged', v_row ->> 'rejected');
    end loop;
  end loop;
  if v_cited = '[]'::jsonb or exists (
    select replace(n[1], ',', '.') from regexp_matches(p_text, '[0-9]+(?:[.,][0-9]+)*', 'g') n
    except
    select replace(n[1], ',', '.') from regexp_matches(v_content, '[0-9]+(?:[.,][0-9]+)*', 'g') n
  ) then return null; end if;
  return v_cited;
end;
$function$;

create or replace function public.purchase_words_internal(p_text text)
returns text
language sql immutable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select regexp_replace(translate(lower(p_text), 'áéíóúüñ', 'aeiouun'), '[^a-z0-9]', '', 'g')
$function$;

create or replace function public.keep_aliexpress_quotes_internal(p_tenant_id uuid, p_quotes jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  insert into public.aliexpress_quotes as quote (
    tenant_id, item_id, sku_id, packs, state, title, variant, photo_url, store, store_id, rating, sold, currency, price, list_price,
    price_has_tax, stock, max_per_order, sku_attr, shipping, shipping_has_tax, shipping_code, shipping_name, free_over,
    days_min, days_max, properties, others, failed_at, error, reviews, choice, described, ships)
  select p_tenant_id, q.item_id, q.sku_id, q.packs, q.state, left(q.title, 500), left(q.variant, 300), left(q.photo_url, 1000),
         left(q.store, 200), left(q.store_id, 40), q.rating, left(q.sold, 40), q.currency, q.price, q.list_price,
         q.price_has_tax, q.stock, q.max_per_order, left(q.sku_attr, 500), q.shipping, q.shipping_has_tax, left(q.shipping_code, 120),
         left(q.shipping_name, 200), q.free_over, q.days_min, q.days_max, coalesce(q.properties, '{}'::jsonb), coalesce(q.others, '[]'::jsonb),
         case when q.error is not null then clock_timestamp() end, left(q.error, 120), q.reviews, q.choice, q.described, q.ships
    from jsonb_to_recordset(coalesce(p_quotes, '[]'::jsonb)) as q(
      item_id text, sku_id text, packs integer, state text, title text, variant text, photo_url text, store text, store_id text,
      rating numeric, sold text, currency text, price numeric, list_price numeric, price_has_tax boolean, stock integer,
      max_per_order integer, sku_attr text, shipping numeric, shipping_has_tax boolean, shipping_code text, shipping_name text,
      free_over numeric, days_min integer, days_max integer, properties jsonb, others jsonb, error text, reviews integer, choice boolean, described numeric,
      ships numeric)
   where q.state is not null
  on conflict (tenant_id, item_id, sku_id) do update
     set packs = excluded.packs, state = excluded.state, read_at = clock_timestamp(), title = coalesce(excluded.title, quote.title),
         variant = coalesce(excluded.variant, quote.variant), photo_url = coalesce(excluded.photo_url, quote.photo_url),
         store = coalesce(excluded.store, quote.store), store_id = coalesce(excluded.store_id, quote.store_id),
         rating = excluded.rating, sold = excluded.sold, currency = excluded.currency, price = excluded.price,
         list_price = excluded.list_price, price_has_tax = excluded.price_has_tax, stock = excluded.stock,
         max_per_order = excluded.max_per_order, sku_attr = excluded.sku_attr,
         (shipping, shipping_has_tax, shipping_code, shipping_name, free_over, days_min, days_max) = (
           select case when keep then quote.shipping else excluded.shipping end,
                  case when keep then quote.shipping_has_tax else excluded.shipping_has_tax end,
                  case when keep then quote.shipping_code else excluded.shipping_code end,
                  case when keep then quote.shipping_name else excluded.shipping_name end,
                  case when keep then quote.free_over else excluded.free_over end,
                  case when keep then quote.days_min else excluded.days_min end,
                  case when keep then quote.days_max else excluded.days_max end
             from (select excluded.shipping is null and (excluded.error is not null or excluded.state = 'ok') and quote.currency is not distinct from excluded.currency
                         and (quote.packs = excluded.packs or quote.free_over is not null) as keep) same),
         properties = excluded.properties, others = excluded.others, failed_at = excluded.failed_at, error = excluded.error,
         reviews = coalesce(excluded.reviews, quote.reviews), choice = coalesce(excluded.choice, quote.choice),
         described = coalesce(excluded.described, quote.described), ships = coalesce(excluded.ships, quote.ships)
   -- Sin un flete para la otra cantidad se conserva la lectura entera, incluida su fecha.
   where (quote.state = 'ok' and quote.price > 0 and quote.shipping is not null
              and quote.read_at >= clock_timestamp() - interval '20 hours'
              and quote.packs is distinct from excluded.packs and excluded.shipping is null
              and (excluded.state = 'ok' or excluded.error is not null)) is not true;
  update public.aliexpress_quotes quote
     set failed_at = clock_timestamp(), error = left(q.error, 120)
    from jsonb_to_recordset(coalesce(p_quotes, '[]'::jsonb)) as q(item_id text, sku_id text, state text, error text)
   where quote.tenant_id = p_tenant_id and quote.item_id = q.item_id and quote.sku_id = q.sku_id and q.state is null;
end;
$function$;

create or replace function public.purchase_brands_sold_internal(p_tenant_id uuid, p_need_key text default null)
returns table(need_key text, brand_key text, grade numeric, sold numeric)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select member.need_key, public.purchase_brand_key_internal(coalesce(brand.name, product.brand)), coalesce(max(shared.grade), min(own.grade)), sum(member.sold_year)
    from public.stock_need_products member
    join public.products product on product.id = member.product_id and product.tenant_id = member.tenant_id and product.is_active
    left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = p_tenant_id or brand.tenant_id is null)
    left join public.part_grades own on own.tenant_id = p_tenant_id and own.product_id = product.id
    left join public.part_grades shared on shared.tenant_id = p_tenant_id and shared.brand_id = product.brand_id and shared.kind = split_part(member.need_key, ':', 1)
   where member.tenant_id = p_tenant_id and (p_need_key is null or member.need_key = p_need_key)
     and (public.purchase_brand_key_internal(coalesce(brand.name, product.brand)) is not null
          or member.sold_year > 0 or member.bought_on between current_date - 540 and current_date)
   group by 1, 2
$function$;

-- Una aprobación antigua sin huella se conserva, pero no decide otra vez.
create or replace function public.purchase_live_lessons_internal(p_tenant_id uuid)
returns setof public.purchase_lessons
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select l.* from public.purchase_lessons l
   where l.tenant_id = p_tenant_id and l.retired_at is null
     and (l.rule <> 'listing_yes' or exists (
       select 1 from public.aliexpress_quotes q
        where q.tenant_id = p_tenant_id and q.item_id = split_part(l.target, ':', 1) and q.sku_id = split_part(l.target, ':', 2)
          and l.basis ->> 'shape' = public.purchase_shape_internal(q.variant, q.properties)))
$function$;

CREATE OR REPLACE FUNCTION public.purchase_ranked_internal(p_tenant_id uuid, p_need_key text, p_track jsonb)
 RETURNS TABLE(need_key text, item_id text, sku_id text, units integer, product_id uuid, trusted boolean, unit_cost numeric, worry numeric, weighed numeric, place integer, said jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with usual as materialized (
    select public.aliexpress_discount_internal(p_tenant_id) as discount, public.workshop_time_zone_internal(p_tenant_id) as zone
  ), rules as materialized (
    select lesson.need_key, lesson.rule, lesson.target, lesson.value, lesson.basis ->> 'shape' as shape
      from public.purchase_lessons lesson where lesson.tenant_id = p_tenant_id and lesson.retired_at is null and lesson.rule <> 'says'
  ), track as materialized (
    select p_track as data
  ), ours as materialized (
    select sold.* from public.purchase_brands_sold_internal(p_tenant_id, p_need_key) sold
  ), standard as (
    select distinct on (ours.need_key) ours.need_key, ours.grade from ours where ours.grade is not null order by ours.need_key, ours.sold desc nulls last, ours.grade desc
  ), candidates as (
    select o.need_key, o.item_id, o.sku_id, o.units, o.product_id, o.brand, o.grade_why, o.material, o.proof,
           o.shape, o.fits, o.why, o.reviews, o.sold, o.grade, false as same_product
      from public.purchase_options o
     where o.tenant_id = p_tenant_id and (p_need_key is null or o.need_key = p_need_key)
       and o.fits in ('yes','doubt') and o.sku_id <> ''
    union all
    -- La foto reconoce el producto, aunque el taller nunca haya registrado su marca.
    (select distinct on (m.need_key,f.item_id,f.sku_id)
            m.need_key, f.item_id, f.sku_id, f.units, f.product_id, coalesce(brand.name,p.brand),
            null::text, null::text, null::text, null::text, 'yes'::text, null::text, f.reviews, f.sold, g.grade, true
       from public.aliexpress_finds f
       join public.stock_need_products m on m.tenant_id = p_tenant_id and m.product_id = f.product_id
       join public.products p on p.tenant_id = p_tenant_id and p.id = f.product_id and p.is_active
       left join public.product_brands brand on brand.id = p.brand_id and (brand.tenant_id = p_tenant_id or brand.tenant_id is null)
       left join public.part_grades g on g.tenant_id = p_tenant_id and g.brand_id = p.brand_id and g.kind = split_part(m.need_key,':',1)
      where f.tenant_id = p_tenant_id and (p_need_key is null or m.need_key = p_need_key)
        and f.stands and f.confirmed is distinct from false and f.verdict = 'same'
        and f.reviews >= 20 and f.sold >= 50 and f.sku_id <> '' and f.units > 0
        and not exists (select 1 from public.purchase_options o
                         where o.tenant_id = p_tenant_id and o.need_key = m.need_key and o.item_id = f.item_id and o.sku_id = f.sku_id)
      order by m.need_key,f.item_id,f.sku_id,f.confirmed desc nulls last,f.judged_at desc,f.product_id)
  ), read as (
    select o.need_key, o.item_id, o.sku_id, o.units, o.product_id, o.brand, o.grade_why, o.material, o.proof, q.stock,
           shape.actual as current_shape, case when changed.doubt then 'doubt' else o.fits end as fits,
           case when changed.doubt then 'cambió la publicación' else o.why end as why, q.title, q.variant,
           max((q.packs - 1) * o.units + 1) over (partition by o.need_key) as wanted,
           q.photo_url, q.store, q.store_id, q.rating, q.choice, q.described, coalesce(q.reviews, o.reviews) as reviews, o.sold, q.free_over, q.read_at,
           (q.read_at at time zone usual.zone)::date as read_on, q.days_min, q.days_max, coalesce(exact.grade, case when o.same_product then o.grade end, known.grade, o.grade, 3) as grade, standard.grade as usual_grade,
           o.same_product or known.need_key is not null as sells, coalesce((track.data #>> array['stores',q.store_id,'arrived'])::bigint, 0) as arrived,
           coalesce((track.data #>> array['stores',q.store_id,'incomplete'])::bigint, 0) as incomplete,
           track.data -> 'days' -> coalesce(q.choice, false)::text as actual,
           public.purchase_brand_key_internal(o.brand) as brand_key,
           round(q.price * tax.times) as list_cost, round(q.price * tax.times * (1 - usual.discount)) as pack_cost,
           case when q.free_over is not null then 0 else round(q.shipping * case when q.shipping_has_tax is false then 1.19 else 1 end) end as shipping_cost,
           ceil(coalesce(need.weekly_mean * 4.345, need.used_year / 12, 0) * 4) as season
      from usual
     cross join candidates o
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = o.item_id and q.sku_id = o.sku_id
     cross join lateral (select case when q.price_has_tax is false then 1.19 else 1 end as times) tax
      join public.stock_needs need on need.tenant_id = p_tenant_id and need.need_key = o.need_key
      left join standard on standard.need_key = o.need_key
      left join ours known on known.need_key = o.need_key and known.brand_key is not distinct from public.purchase_brand_key_internal(o.brand)
      left join public.part_grades exact on exact.tenant_id = p_tenant_id and exact.product_id = o.product_id
     cross join track
     cross join lateral (select public.purchase_shape_internal(q.variant,q.properties) as actual) shape
     cross join lateral (
       select not o.same_product and (o.shape <> shape.actual or (o.shape is null and exists (
         select 1 from rules where rules.need_key = o.need_key and rules.rule = 'listing_yes'
          and rules.target = o.item_id || ':' || o.sku_id and rules.shape is distinct from shape.actual))) as doubt
     ) changed
     where q.state = 'ok' and q.price > 0 and q.shipping is not null and q.read_at > clock_timestamp() - interval '7 days'
       and coalesce(q.currency, 'CLP') = 'CLP' and q.rating >= 4.5
  ), sized as (
    -- De un paquete grande cuenta lo que se alcanza a vender en cuatro meses, y lo que falta hoy.
    select read.*, pack.packs, least(pack.packs * read.units, greatest(read.season, read.wanted)) as useful
      from read cross join lateral (select ceil(read.wanted / read.units::numeric)::integer as packs) pack where coalesce(read.stock, pack.packs) >= pack.packs
  ), ruled as (
    select read.*, (read.pack_cost * read.packs + read.shipping_cost) / read.useful as useful_cost,
           round((read.pack_cost * read.packs + read.shipping_cost) / (read.packs * read.units), 2) as cost,
           public.purchase_worry_internal(read.rating, read.reviews, read.described, read.arrived, read.grade, read.usual_grade, read.incomplete) as worry,
           exists (select 1 from rules where (rules.need_key is null or rules.need_key = read.need_key)
                      and (rules.rule = 'brand_no' and rules.target = coalesce(read.brand_key, 'sin marca') or rules.rule = 'listing_no' and rules.target = read.item_id
                           or rules.rule = 'store_no' and rules.target = read.store_id)) as refused,
           exists (select 1 from rules where rules.need_key = read.need_key and rules.rule = 'listing_yes'
                      and rules.target = read.item_id || ':' || read.sku_id and rules.shape = read.current_shape) as chosen,
           exists (select 1 from rules where (rules.need_key is null or rules.need_key = read.need_key)
                      and rules.rule = 'brand_yes' and rules.target = coalesce(read.brand_key, 'sin marca')) as accepted,
           coalesce((select max(rules.value) from rules where rules.rule = 'grade_min' and (rules.need_key is null or rules.need_key = read.need_key)),
                    read.usual_grade - 0.5, 2.5) as least_grade
      from sized read
  ), weighed as (
    select ruled.*, not ruled.refused and (ruled.chosen or ruled.fits = 'yes' and (ruled.sells or ruled.accepted) and ruled.grade >= ruled.least_grade) as trusted,
           round(ruled.useful_cost * (1 + ruled.worry), 2) as weighed
      from ruled
  )
  select w.need_key, w.item_id, w.sku_id, w.units, w.product_id, w.trusted, w.cost, w.worry, w.weighed,
         (row_number() over (partition by w.need_key order by w.trusted desc, w.chosen desc, w.refused, w.fits desc, w.weighed, w.sold desc nulls last, w.item_id, w.sku_id))::integer,
         jsonb_strip_nulls(jsonb_build_object(
           'item_id', w.item_id, 'sku_id', w.sku_id, 'units', w.units, 'packs', w.packs, 'title', w.title, 'variant', w.variant, 'photo_url', w.photo_url,
           'store', w.store, 'rating', w.rating, 'reviews', w.reviews, 'sold', w.sold, 'stock', w.stock, 'pack_cost', w.pack_cost,
           'list_cost', nullif(w.list_cost, w.pack_cost), 'shipping_cost', w.shipping_cost, 'free_over', w.free_over, 'read_at', w.read_at,
           'arrives_from', w.read_on + coalesce((w.actual ->> 0)::integer, w.days_min),
           'arrives_to', w.read_on + coalesce((w.actual ->> 1)::integer, w.days_max),
           'actual', w.actual, 'incomplete', nullif(w.incomplete, 0), 'unit_cost', w.cost,
           'brand', w.brand, 'grade', w.grade, 'grade_why', w.grade_why, 'material', w.material, 'proof', w.proof, 'product_id', w.product_id,
           'choice', nullif(w.choice, false), 'useful', w.useful, 'useful_cost', round(w.useful_cost, 2), 'arrived', nullif(w.arrived, 0), 'worry', w.worry, 'doubt', case when w.fits = 'doubt' and not (w.chosen and w.trusted) then coalesce(w.why, 'duda') end,
           'trusted', nullif(w.trusted, false), 'refused', nullif(w.refused, false), 'chosen', nullif(w.chosen and w.trusted, false)))
    from weighed w
$function$;

CREATE OR REPLACE FUNCTION public.purchase_options_internal(p_tenant_id uuid, p_need_key text DEFAULT NULL::text)
 RETURNS TABLE(need_key text, item_id text, sku_id text, units integer, product_id uuid, trusted boolean, unit_cost numeric, worry numeric, weighed numeric, place integer, said jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  select * from public.purchase_ranked_internal(p_tenant_id, p_need_key, public.purchase_track_internal(p_tenant_id, false))
$function$;

create or replace function public.purchase_option_json_internal(q public.aliexpress_quotes, p_units integer, p_said jsonb, p_worry numeric, p_trusted boolean, p_likely jsonb)
returns jsonb
language sql
immutable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select jsonb_build_object(
    'id', q.item_id || ':' || q.sku_id, 'units', p_units, 'price', round(q.price * case when q.price_has_tax is false then 1.19 else 1 end),
    'shipping', round(q.shipping * case when q.shipping_has_tax is false then 1.19 else 1 end), 'free_over', q.free_over, 'choice', coalesce(q.choice, false),
    'store', q.store, 'store_id', q.store_id, 'stock', q.stock, 'brand', p_said -> 'brand', 'material', p_said -> 'material', 'title', left(q.title, 160), 'variant', q.variant,
    'rating', coalesce((p_said ->> 'rating')::numeric, q.rating, 4.6), 'reviews', coalesce((p_said ->> 'reviews')::integer, q.reviews, 0), 'sold', p_said -> 'sold',
    'described', q.described, 'arrived', coalesce((p_said ->> 'arrived')::integer, 0), 'grade', coalesce((p_said ->> 'grade')::numeric, 3),
    'grade_why', p_said -> 'grade_why', 'doubt', p_said -> 'doubt', 'worry', p_worry, 'trusted', p_trusted,
    'incomplete', coalesce((p_said ->> 'incomplete')::integer, 0),
    'days', coalesce(p_said -> 'actual', case when q.days_min is not null and q.days_max is not null then jsonb_build_array(q.days_min, q.days_max) end), 'likely', p_likely)
$function$;

create or replace function public.purchase_quoted_internal(p_tenant_id uuid, p_need_key text, p_track jsonb, p_paid jsonb)
returns table(need_key text, item_id text, sku_id text, place integer, trusted boolean, chosen boolean, data jsonb)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select o.need_key, o.item_id, o.sku_id, o.place, o.trusted, o.said ? 'chosen',
         public.purchase_option_json_internal(q, o.units, o.said, o.worry, o.trusted, public.aliexpress_likely_internal(p_paid, q.item_id, q.store_id))
    from public.purchase_ranked_internal(p_tenant_id, p_need_key, p_track) o
    join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = o.item_id and q.sku_id = o.sku_id
   where not o.said ? 'refused'
$function$;

create or replace function public.purchase_buyable_internal(p_tenant_id uuid, p_need_key text default null)
returns table(need_key text, item_id text, sku_id text, place integer, trusted boolean, chosen boolean, data jsonb)
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select * from public.purchase_quoted_internal(p_tenant_id, p_need_key, public.purchase_track_internal(p_tenant_id, false),
    (select jsonb_agg(to_jsonb(p)) from public.aliexpress_paid_internal(p_tenant_id) p))
$function$;

CREATE OR REPLACE FUNCTION public.purchase_option_say_v1(p_key text, p_item_id text, p_sku_id text, p_rule text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  t uuid := public.stock_team_tenant_internal();
  v_brand text;
  v_units integer;
  v_store text;
  v_store_id text;
  v_target text;
  v_shape text;
  v_says text;
begin
  if p_rule not in ('brand_yes', 'brand_no', 'listing_yes', 'listing_no', 'store_no') then
    raise exception 'purchase_lesson_invalid' using errcode = '22023';
  end if;
  select o.brand, o.units into v_brand, v_units from public.purchase_options o
   where o.tenant_id = t and o.need_key = p_key and o.item_id = p_item_id and o.sku_id = p_sku_id;
  if not found then
    -- La ficha también ofrece coincidencias por foto que no tienen fila propia.
    select o.said ->> 'brand', o.units into v_brand, v_units
      from public.purchase_ranked_internal(t, p_key, '{}'::jsonb) o
     where o.item_id = p_item_id and o.sku_id = p_sku_id;
    if not found then raise exception 'purchase_option_unknown' using errcode = '22023'; end if;
  end if;
  select q.store, q.store_id, public.purchase_shape_internal(q.variant,q.properties) into v_store, v_store_id, v_shape from public.aliexpress_quotes q
   where q.tenant_id = t and q.item_id = p_item_id and q.sku_id = p_sku_id;
  v_target := case p_rule when 'listing_yes' then p_item_id || ':' || p_sku_id when 'listing_no' then p_item_id when 'store_no' then v_store_id
                else coalesce(public.purchase_brand_key_internal(v_brand), 'sin marca') end;
  if v_target is null or (p_rule = 'listing_yes' and v_shape is null) then raise exception 'purchase_option_unknown' using errcode = '22023'; end if;
  v_says := case p_rule when 'brand_yes' then 'Sirve ' || coalesce(v_brand, 'sin marca') when 'brand_no' then 'No comprar ' || coalesce(v_brand, 'sin marca')
              when 'store_no' then 'No comprarle a ' || coalesce(v_store, 'esa tienda')
              when 'listing_yes' then 'Se usa ' || coalesce(v_brand, 'sin marca') || case when v_units > 1 then ', de a ' || v_units else '' end
              else 'No calza ' || coalesce(v_brand, 'esa publicación') end;
  update public.purchase_lessons lesson set retired_at = clock_timestamp(), retired_by = auth.uid()
   where lesson.tenant_id = t and lesson.retired_at is null and lesson.need_key = p_key and lesson.target = v_target
     and lesson.rule = case p_rule when 'brand_yes' then 'brand_no' when 'brand_no' then 'brand_yes' end;
  -- Una sola elegida por concepto, y nunca una rechazada.
  update public.purchase_lessons lesson set retired_at = clock_timestamp(), retired_by = auth.uid()
   where lesson.tenant_id = t and lesson.retired_at is null and lesson.need_key = p_key
     and (p_rule = 'listing_yes' and (lesson.rule = 'listing_yes' and (lesson.target <> v_target or lesson.basis ->> 'shape' is distinct from v_shape) or lesson.rule = 'listing_no' and lesson.target = p_item_id)
          or p_rule = 'listing_no' and lesson.rule = 'listing_yes' and split_part(lesson.target, ':', 1) = p_item_id);
  insert into public.purchase_lessons (tenant_id, need_key, rule, target, says, actor, basis)
  values (t, p_key, p_rule, v_target, left(v_says, 300), auth.uid(), jsonb_strip_nulls(jsonb_build_object('item_id', p_item_id, 'sku_id', p_sku_id,
          'shape', case when p_rule = 'listing_yes' then v_shape end)))
  on conflict do nothing;
  return public.purchase_card_v1(p_key);
end
$function$;

CREATE OR REPLACE FUNCTION public.aliexpress_reading_list_internal(p_tenant_id uuid, p_orders_only boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with wanted as (
    select every.need_key, max(every.units) as units, max(every.proposed) as proposed
      from (select 1 where not coalesce(p_orders_only, false)) whole
      cross join lateral (
        select n.need_key, greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) as units,
               (n.buy #>> '{ali,item_id}') || ' ' || (n.buy #>> '{ali,sku_id}') as proposed
          from public.stock_needs_now_internal(p_tenant_id) n
        union all
        select line.need_key, line.quantity, null
          from public.stock_cart_open_internal(p_tenant_id) line
          join public.suppliers s on s.id = line.supplier_id and s.tenant_id = p_tenant_id and public.stock_cart_ali_internal(s.website, s.name)
         where line.kind = 'need' and line.quantity > 0) every
     group by every.need_key
    having max(every.units) > 0
  ), variants as (
    select v.item_id, v.sku_id, max(least(greatest(ceil(v.wanted / v.units::numeric), 1), 1000))::integer as packs, min(v.turn) as turn
      from (select known.item_id, known.sku_id, known.units, known.wanted, known.turn
              from (select v.item_id, v.sku_id, v.units, w.units as wanted,
                           (row_number() over (partition by v.need_key
                                               order by coalesce(q.state = 'item_gone', false), (v.item_id || ' ' || v.sku_id) is distinct from w.proposed, v.turn))::integer as turn
                      from wanted w
                      join public.aliexpress_variants_internal(p_tenant_id) v on v.need_key = w.need_key
                      left join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = v.item_id and q.sku_id = v.sku_id) known
             where known.turn <= 3
            union all
            -- Lo que alguien eligió de una publicación, aunque nunca se haya comprado.
            select chosen.item_id, chosen.sku_id, chosen.units, chosen.quantity, 0
              from (select 1 where not coalesce(p_orders_only, false)) whole
              cross join lateral public.stock_cart_listings_internal(p_tenant_id) chosen
             where chosen.sku_id is not null
            union all
            -- De lo mismo en otras tiendas, las cuatro que salen menos. De lo dudoso, lo que alguien puede mirar.
            select found.item_id, found.sku_id, found.units, found.wanted, case when found.alone and found.place = 1 then 1 else 4 end
              from (select f.item_id, f.sku_id, f.units, w.units as wanted,
                           not exists (select 1 from public.aliexpress_variants_internal(p_tenant_id) v where v.product_id = f.product_id) as alone,
                           row_number() over (partition by f.product_id
                                              order by f.stands desc, q.price * ceil(w.units / f.units::numeric) nulls last, f.judged_at desc, f.item_id, f.sku_id) as place
                      from wanted w
                      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.need_key = w.need_key
                      join public.aliexpress_finds f on f.tenant_id = p_tenant_id and f.product_id = member.product_id and f.confirmed is null
                       and f.verdict in ('same', 'unsure')
                      left join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = f.item_id and q.sku_id = f.sku_id
                     where public.aliexpress_finds_mode_internal(p_tenant_id) <> 'off' and coalesce(q.state, 'ok') <> 'item_gone'
                       and (f.stands or q.item_id is not null and not exists (
                              select 1 from public.aliexpress_finds sure where sure.tenant_id = p_tenant_id and sure.product_id = f.product_id and sure.stands))) found
             where found.place <= 4
            union all
            -- De las que calzan en cada concepto, seis: primero las que pueden entrar solas, y de ésas las que salen menos.
            select fit.item_id, fit.sku_id, fit.units, fit.wanted, 3
              from (select o.item_id, o.sku_id, o.units, w.units as wanted,
                           row_number() over (partition by o.need_key order by exists (
                                     select 1 from public.purchase_lessons lesson where lesson.tenant_id = p_tenant_id and lesson.need_key = o.need_key
                                        and lesson.retired_at is null and lesson.rule = 'listing_yes' and lesson.target = o.item_id || ':' || o.sku_id
                                        and q.item_id is not null and lesson.basis ->> 'shape' = public.purchase_shape_internal(q.variant, q.properties)) desc,
                                   sold.need_key is not null or exists (
                                     select 1 from public.purchase_lessons lesson where lesson.tenant_id = p_tenant_id and (lesson.need_key is null or lesson.need_key = o.need_key)
                                        and lesson.retired_at is null and lesson.rule = 'brand_yes' and lesson.target = coalesce(public.purchase_brand_key_internal(o.brand), 'sin marca')) desc,
                                   o.fits desc, q.price * ceil(w.units / o.units::numeric)
                                              / (ceil(w.units / o.units::numeric) * o.units) nulls last, o.item_id, o.sku_id) as place
                      from wanted w
                      join public.purchase_options o on o.tenant_id = p_tenant_id and o.need_key = w.need_key and o.fits in ('yes', 'doubt') and o.sku_id <> ''
                      left join public.purchase_brands_sold_internal(p_tenant_id) sold on sold.need_key = o.need_key and sold.brand_key is not distinct from public.purchase_brand_key_internal(o.brand)
                      left join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = o.item_id and q.sku_id = o.sku_id
                     where public.purchase_concepts_mode_internal(p_tenant_id) <> 'off' and coalesce(q.state, 'ok') not in ('item_gone', 'not_shipped')) fit
             where fit.place <= 6
            union all
            -- Lo que un cliente pidió cotizar en la web: lo ya comprado y lo mismo en otras tiendas.
            select own.item_id, own.sku_id, own.units, asked.units, 1
              from (select 1 where not coalesce(p_orders_only, false)) whole
              cross join lateral public.aliexpress_asked_on_web_internal(p_tenant_id) asked
              cross join lateral public.aliexpress_same_thing_internal(p_tenant_id, asked.product_id) own) v
     group by v.item_id, v.sku_id
  ), numbers as (
    select number as order_id
      from public.purchase_invoices invoice
      cross join lateral public.aliexpress_invoice_numbers_internal(invoice.items) number
     where invoice.tenant_id = p_tenant_id and invoice.status <> 'cancelled' and invoice.date > now() - interval '200 days'
    union
    select line.paid_order_ref from public.stock_cart_lines line
     where line.tenant_id = p_tenant_id and line.paid_order_ref is not null and line.ordered_on > current_date - 200
    union
    -- El que nunca se pudo leer se deja a los dos días.
    select known.order_id from public.aliexpress_orders known
     where known.tenant_id = p_tenant_id and known.noted_at > now() - interval '200 days'
       and (known.read_at is not null or known.noted_at > now() - interval '2 days')
  ), pending as (
    select numbers.order_id, known.read_at, known.created_text, known.family_at, known.lines
      from numbers
      left join public.aliexpress_orders known on known.tenant_id = p_tenant_id and known.order_id = numbers.order_id
     where numbers.order_id ~ '^\d{10,24}$'
       and (coalesce(known.status, '') not in ('FINISH', 'IN_CANCEL') or known.family_at is null)
     order by numbers.order_id desc
     limit 60
  )
  select jsonb_build_object(
    'variants', coalesce((select jsonb_agg(jsonb_build_object('item_id', v.item_id, 'sku_id', v.sku_id, 'packs', v.packs)
                                           order by v.turn, v.item_id, v.sku_id)
                            from (select * from variants order by turn, item_id, sku_id limit 80) v), '[]'::jsonb),
    -- Lo recién elegido, por el código de sus propiedades: al leerlo se sabe su número.
    'chosen', coalesce((select jsonb_agg(jsonb_build_object('item_id', chosen.item_id, 'props', chosen.props,
                                                          'packs', greatest(ceil(chosen.quantity / chosen.units::numeric), 1)::integer) order by chosen.item_id, chosen.props)
                           from (select 1 where not coalesce(p_orders_only, false)) whole
                           cross join lateral public.stock_cart_listings_internal(p_tenant_id) chosen where chosen.sku_id is null), '[]'::jsonb),
    'orders', coalesce((select jsonb_agg(pending.order_id order by pending.order_id desc) from pending), '[]'::jsonb),
    'fresh', coalesce((select jsonb_agg(pending.order_id order by pending.order_id desc) from pending
                        where pending.read_at is null or not coalesce(pending.lines -> 0 ? 'title', false)), '[]'::jsonb),
    'around', coalesce((select jsonb_agg(seed.order_id order by seed.order_id desc)
                          from (select distinct on (coalesce(pending.created_text, pending.order_id)) pending.order_id
                                  from pending
                                 where pending.family_at is null
                                 order by coalesce(pending.created_text, pending.order_id), pending.order_id) seed), '[]'::jsonb));
$function$;

CREATE OR REPLACE FUNCTION public.note_aliexpress_checkout_v1(p_items jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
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
    left join lateral (
      select o.product_id, public.purchase_brand_key_internal(o.brand) as brand_key
        from public.purchase_options o
        left join public.aliexpress_quotes q on q.tenant_id = t and q.item_id = o.item_id and q.sku_id = o.sku_id
       where public.purchase_concepts_mode_internal(t) = 'on' and o.tenant_id = t and o.item_id = said.item_id and o.sku_id = said.sku_id
         and ((o.fits = 'yes' and (o.shape is null or q.item_id is not null and o.shape = public.purchase_shape_internal(q.variant,q.properties)))
              or exists (select 1 from public.purchase_lessons lesson where lesson.tenant_id = t and lesson.need_key = o.need_key
                                          and lesson.retired_at is null and lesson.rule = 'listing_yes' and lesson.target = o.item_id || ':' || o.sku_id
                                          and q.item_id is not null and lesson.basis ->> 'shape' = public.purchase_shape_internal(q.variant,q.properties)))
         and exists (select 1 from public.stock_need_products member where member.tenant_id = t and member.need_key = o.need_key and member.product_id = said.product_id)
       order by o.product_id is null, o.judged_at desc limit 1) fit on true
    left join lateral (
      select public.purchase_brand_key_internal(coalesce(brand.name, own.brand)) as brand_key
        from public.products own left join public.product_brands brand on brand.id = own.brand_id and (brand.tenant_id = t or brand.tenant_id is null)
       where own.id = said.product_id and own.tenant_id = t) usual on true
    -- Si se compra otra marca que calza, entra esa y no la de siempre. Sin ficha propia, se reconoce cuando llega.
    join public.products product on product.tenant_id = t and product.is_active and product.merged_into_product_id is null
     and product.id = case when fit.brand_key is not null and fit.brand_key is distinct from usual.brand_key then fit.product_id else said.product_id end
     and coalesce(product.product_type, 'product') <> 'service' and not coalesce(product.is_service, false)
   where public.aliexpress_line_parts_internal(t, said.item_id, said.sku_id) is null
  on conflict (tenant_id, item_id, sku_id) do update
     set name = excluded.name, units = excluded.units, parts = excluded.parts, sure = true, model = excluded.model, read_at = excluded.read_at;
  get diagnostics v_noted = row_count;
  return v_noted;
end;
$function$;

CREATE OR REPLACE FUNCTION public.aliexpress_offers_internal(p_tenant_id uuid)
 RETURNS TABLE(need_key text, product_id uuid, unit_cost numeric, offer jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with usual as materialized (
    select public.aliexpress_discount_internal(p_tenant_id) as discount,
           public.purchase_concepts_mode_internal(p_tenant_id) = 'on' as enabled
  ), read as (
    select v.*, q.packs, q.stock, q.read_at, q.variant, q.photo_url, q.store, q.rating, q.sold, q.days_min, q.days_max, q.free_over,
           case when usual.enabled and exists (select 1 from public.purchase_lessons lesson
                              where lesson.tenant_id = p_tenant_id and lesson.retired_at is null and (lesson.need_key is null or lesson.need_key = v.need_key)
                                and (lesson.rule = 'listing_no' and lesson.target = v.item_id or lesson.rule = 'store_no' and lesson.target = q.store_id
                                     or lesson.rule = 'brand_no' and lesson.target = (
                                          select coalesce(public.purchase_brand_key_internal(coalesce(brand.name, product.brand)), 'sin marca')
                                            from public.products product left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = p_tenant_id or brand.tenant_id is null)
                                           where product.id = v.product_id and product.tenant_id = p_tenant_id))) then 'refused'
                when q.state = 'ok' and (q.price is null or q.shipping is null) then 'unread' else q.state end as state,
           -- Con el IVA, si la vía oficial dice que no viene en el precio.
           q.price * case when q.price_has_tax is false then 1.19 else 1 end as list_cost,
           q.price * case when q.price_has_tax is false then 1.19 else 1 end * (1 - usual.discount) as pack_cost,
           -- Gratis desde un monto por compra completa: con el resto del pedido se pasa.
           case when q.free_over is not null then 0
                else round(q.shipping * case when q.shipping_has_tax is false then 1.19 else 1 end) end as shipping_cost,
           (q.read_at at time zone public.workshop_time_zone_internal(p_tenant_id))::date as read_on
      from usual
     cross join public.aliexpress_variants_internal(p_tenant_id) v
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = v.item_id and q.sku_id = v.sku_id
     -- Un precio de hace más de una semana ya no es el de hoy, y en otra moneda no se suma.
     where q.read_at > clock_timestamp() - interval '7 days' and coalesce(q.currency, 'CLP') = 'CLP'
  ), costed as (
    select read.*, case when read.state = 'ok'
                        then round((round(read.pack_cost) * read.packs + read.shipping_cost) * read.share / (read.packs * read.units), 2) end as cost
      from read
  ), chosen as (
    select distinct on (c.need_key, c.product_id) c.need_key, c.product_id, c.cost, c.state, c.packs, c.units,
           jsonb_strip_nulls(jsonb_build_object(
           'state', c.state, 'item_id', c.item_id, 'sku_id', c.sku_id, 'units', c.units, 'pack_in_doubt', nullif(c.pack_in_doubt, false),
           'share', nullif(trim_scale(c.share), 1), 'pack_cost', round(c.pack_cost), 'shipping_cost', c.shipping_cost, 'stock', c.stock,
           -- Lo que se pagaría sin el descuento habitual, y desde cuánto el envío es gratis.
           'list_cost', nullif(round(c.list_cost), round(c.pack_cost)), 'free_over', c.free_over,
           'variant', c.variant, 'photo_url', c.photo_url, 'store', c.store, 'rating', c.rating, 'sold', c.sold,
           'unit_cost', c.cost, 'paid', c.paid_unit, 'bought_on', c.bought_on, 'read_at', c.read_at,
           'arrives_from', c.read_on + c.days_min, 'arrives_to', c.read_on + c.days_max)) as offer
      from costed c
     order by c.need_key, c.product_id, c.cost,
              array_position(array['unread', 'out_of_stock', 'not_shipped', 'sku_gone', 'item_gone', 'refused'], c.state), c.turn
  ), options as materialized (
    select f.* from usual cross join lateral public.purchase_options_internal(p_tenant_id) f where usual.enabled
  ), current_plan as materialized (
    select p.plan from usual cross join lateral public.purchase_plan_now_internal(p_tenant_id) p where usual.enabled
  ), planned as materialized (
    -- El precio guardado es de un paquete con IVA. Sin él tampoco se impone una decisión antigua.
    select pick.need as need_key, pick.option, pick.why
      from current_plan p cross join lateral jsonb_to_recordset(p.plan -> 'picks') pick(need text, option text, price numeric, why text)
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = split_part(pick.option,':',1) and q.sku_id = split_part(pick.option,':',2)
     where pick.price > 0 and q.state = 'ok' and q.price > 0 and q.shipping is not null
       and coalesce(q.currency,'CLP') = 'CLP' and q.read_at > clock_timestamp() - interval '7 days'
       and round(q.price * case when q.price_has_tax is false then 1.19 else 1 end) <= pick.price * 1.05
  ), skipped as materialized (
    -- Esperar sólo informa. Llevar igual devuelve la línea al cálculo normal.
    select l.need as need_key, l.why
      from current_plan p cross join lateral jsonb_to_recordset(p.plan -> 'left') l(need text, kind text, why text)
     where l.kind in ('local','not_worth','no_option')
       and not exists (select 1 from public.stock_cart_open_internal(p_tenant_id) c
                        where c.tenant_id = p_tenant_id and c.kind = 'need' and c.quantity > 0 and c.need_key = l.need)
  ), firsts as materialized (
    -- Lo que eligió una persona, lo que decidió la compra completa, y si no, la que menos pesa.
    select distinct on (o.need_key) o.*, planned.option is not null or o.said ? 'chosen' as decided, planned.why
      from options o
      left join planned on planned.need_key = o.need_key and planned.option = o.item_id || ':' || o.sku_id
     where o.trusted
     order by o.need_key, (o.said ? 'chosen') desc, planned.option is null, o.place
  ), taken as materialized (
    -- Entre todas las marcas que calzan, la mejor de una que el taller vende o aceptó. Cambia la de siempre si así se decidió,
    -- si ésa hoy no se puede comprar, o si pesa 5 % menos y se ahorran $1.000.
    select chosen.need_key, chosen.product_id, chosen.packs, chosen.units, best.item_id is not null as swapped,
           case when best.item_id is null then chosen.state else 'ok' end as state,
           case when best.item_id is null then chosen.cost else best.unit_cost end as cost,
           case when best.item_id is null then chosen.offer
                else (best.said - array['packs', 'trusted', 'refused', 'useful', 'useful_cost']) || jsonb_strip_nulls(jsonb_build_object(
                       'state', 'ok', 'why', best.why, 'paid', chosen.offer -> 'paid', 'bought_on', chosen.offer -> 'bought_on',
                       'usual', jsonb_build_object('brand', (select coalesce(brand.name, product.brand) from public.products product
                                                               left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = p_tenant_id or brand.tenant_id is null)
                                                              where product.id = chosen.product_id and product.tenant_id = p_tenant_id), 'state', chosen.state, 'item_id', chosen.offer -> 'item_id', 'sku_id', chosen.offer -> 'sku_id',
                                                   'units', chosen.units, 'store', chosen.offer -> 'store', 'unit_cost', chosen.cost))) end as offer
      from chosen
      left join options mine on mine.need_key = chosen.need_key and mine.item_id = chosen.offer ->> 'item_id' and mine.sku_id = chosen.offer ->> 'sku_id'
      left join planned on planned.need_key = chosen.need_key
      left join firsts best on best.need_key = chosen.need_key
       and (best.item_id <> chosen.offer ->> 'item_id' or best.sku_id <> chosen.offer ->> 'sku_id')
       -- De la que no se alcanzó a leer no se sabe nada, y un juego no se parte.
       and chosen.state <> 'unread' and not chosen.offer ? 'share'
       and (chosen.state <> 'ok' or best.decided
            -- Si la compra completa se quedó con la de siempre, no se vuelve a discutir de a una.
            or planned.option is distinct from (chosen.offer ->> 'item_id') || ':' || (chosen.offer ->> 'sku_id')
               and best.weighed <= coalesce(mine.weighed, chosen.cost * 1.05) * 0.95
               and (coalesce((mine.said ->> 'useful_cost')::numeric, chosen.cost) - (best.said ->> 'useful_cost')::numeric) * (best.said ->> 'useful')::numeric >= 1000)
  ), better as materialized (
    select b.* from (select 1 where public.aliexpress_finds_mode_internal(p_tenant_id) = 'on') shown
     cross join lateral public.aliexpress_better_internal(p_tenant_id) b
  ), shows as materialized (
    select public.aliexpress_finds_count_internal(p_tenant_id) as counts
  ), beaten as (
    select chosen.need_key, chosen.product_id, better.other || jsonb_strip_nulls(jsonb_build_object('saves', paid.usual - paid.other)) as other
      from shows cross join taken chosen
      join better on better.product_id = chosen.product_id and not chosen.swapped
       and not exists (select 1 from firsts f where f.need_key = chosen.need_key)
       and not exists (select 1 from skipped sk where sk.need_key = chosen.need_key)
     -- Las dos por las mismas unidades: pudieron cotizarse para cantidades distintas.
     cross join lateral (select least(chosen.packs * chosen.units, (better.other ->> 'packs')::integer * (better.other ->> 'units')::integer)::numeric as units) same
     cross join lateral (select ceil(same.units / chosen.units) as usual, ceil(same.units / (better.other ->> 'units')::integer) as other) packs
     cross join lateral (
       select case when chosen.state = 'ok' then packs.usual * (chosen.offer ->> 'pack_cost')::numeric + (chosen.offer ->> 'shipping_cost')::numeric end as usual,
              packs.other * (better.other ->> 'pack_cost')::numeric + (better.other ->> 'shipping_cost')::numeric as other,
              packs.usual * coalesce(chosen.offer ->> 'list_cost', chosen.offer ->> 'pack_cost')::numeric + (chosen.offer ->> 'shipping_cost')::numeric as usual_list,
              packs.other * coalesce(better.other ->> 'list_cost', better.other ->> 'pack_cost')::numeric + (better.other ->> 'shipping_cost')::numeric as other_list) paid
     where chosen.state not in ('ok', 'unread') and (shows.counts or not better.other ? 'doubt')
        or (not better.other ? 'doubt' and paid.usual - paid.other >= greatest(1500, paid.usual * 0.05) and paid.other_list < paid.usual_list)
  )
  select chosen.need_key, chosen.product_id, case when sk.need_key is null then chosen.cost end,
         case when sk.need_key is not null then (chosen.offer - array['other','maybe']) || jsonb_build_object('state','skipped','why',sk.why)
              when beaten.other is null then chosen.offer
              else chosen.offer || jsonb_build_object(case when beaten.other ? 'doubt' then 'maybe' else 'other' end, beaten.other) end
    from taken chosen left join beaten using (need_key, product_id)
    left join skipped sk on sk.need_key = chosen.need_key
  union all
  -- Sin publicación habitual la opción elegida llega como alternativa ya comprobada.
  select member.need_key, member.product_id, null::numeric,
         -- Aparte, con su motivo y su publicación, para quien la quiera llevar igual.
         case when sk.need_key is not null then coalesce(best.said - array['trusted','refused','useful','useful_cost'], '{}'::jsonb) || jsonb_build_object('state','skipped','why',sk.why)
              when best.item_id is not null then jsonb_build_object('other',
                (best.said - array['trusted','refused','useful','useful_cost']) ||
                jsonb_build_object('counts',true,'fits',true,'brand',best.said -> 'brand','why',best.why))
              when better.other ? 'doubt' then jsonb_build_object('maybe', better.other)
              else jsonb_build_object('other', better.other || case when shows.counts then '{"counts": true}'::jsonb else '{}'::jsonb end) end
    from shows
    join public.stock_need_products member on member.tenant_id = p_tenant_id
    left join skipped sk on sk.need_key = member.need_key
    left join firsts best on best.need_key = member.need_key
    left join better on best.item_id is null and better.product_id = member.product_id and (shows.counts or not better.other ? 'doubt')
   where (sk.need_key is not null or best.item_id is not null or better.product_id is not null)
     and not exists (select 1 from chosen where chosen.need_key = member.need_key and chosen.product_id = member.product_id)
$function$;

create or replace function public.stock_orders_internal(p_tenant_id uuid, p_needs jsonb DEFAULT NULL::jsonb, p_now timestamp with time zone DEFAULT clock_timestamp())
 RETURNS TABLE(supplier_id uuid, supplier text, things integer, units integer, net numeric, payable numeric, counted numeric, gone integer, jobs integer, loses numeric, needs jsonb, listed numeric, coupon jsonb, apart jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  -- La misma cuenta de `StockNeedsController.orders`: lo que decidió el equipo manda sobre
  -- lo que se propone, una publicación o una ficha elegida cubre su necesidad, y lo que
  -- espera un trabajo va en el mismo pedido. Quien ya leyó las necesidades las pasa.
  with needs as materialized (
    select n.need_key, n.label, n.state, n.suggest, n.buy, n.worth, n.loses, n.per_month,
           n.rhythm = 'always' and n.state = 'none' and n.coming + n.on_site = 0 as gone
      from (select x.need_key, x.label, x.state, x.rhythm, x.suggest, x.coming, x.on_site, x.buy, x.worth, x.loses, x.per_month
              from public.stock_needs_now_internal(p_tenant_id) x where p_needs is null
            union all
            select x.need_key, x.label, x.state, x.rhythm, x.suggest, x.coming, x.on_site, x.buy, x.worth, x.loses, x.per_month
              from jsonb_to_recordset(p_needs) as x(need_key text, label text, state text, rhythm text, suggest integer, coming numeric,
                                                    on_site numeric, buy jsonb, worth numeric, loses numeric, per_month numeric)) n
  ), cart as materialized (
    select c.*
      from public.stock_cart_rows_internal(p_tenant_id) r
     cross join lateral jsonb_to_record(r.data) as c(kind text, supplier_id uuid, need_key text, product_id text, job_part_id text,
                                                     quantity integer, listing jsonb, official jsonb, buy jsonb)
  ), decided as (
    select n.need_key, n.label, n.state, n.gone, n.worth, n.loses, n.per_month,
           case when choice.buy is not null then choice.buy
                when choice.supplier_id is not null then jsonb_build_object('supplier_id', choice.supplier_id)
                else n.buy end as buy,
           case when choice.kind is not null then choice.quantity
                -- Su proveedor hoy no lo tiene, o ya lo debe: pedírselo igual lo decide una persona.
                when n.buy ?| array['gone', 'late'] then 0
                else greatest(n.suggest - coalesce(covered.units, 0), 0) end as quantity
      from needs n
      left join cart choice on choice.kind = 'need' and choice.need_key = n.need_key
      left join lateral (
        select sum(other.quantity) as units
          from cart other
         where (other.kind = 'product'
                or (other.kind = 'listing' and other.listing ->> 'verdict' = 'match' and coalesce((other.listing ->> 'pack_size')::numeric, 0) >= 1
                    -- La elegida que ya no se puede comprar no cubre nada. De la que no se alcanzó a leer no se sabe.
                    and (coalesce(other.official ->> 'state', 'unread') = 'unread' or public.aliexpress_sells_internal(other.official, other.quantity))))
           and (other.need_key = n.need_key or other.product_id = n.buy ->> 'product_id')) covered on n.suggest > 0
  ), waiting as (
    -- Los repuestos que espera un trabajo y nadie ha pedido.
    select part.value as part, ceil((part.value ->> 'quantity')::numeric)::integer as quantity
      from (select 1 where public.job_parts_wait_mode(p_tenant_id) <> 'off') shown
     cross join lateral jsonb_array_elements(public.job_parts_display_internal(p_tenant_id, null, clock_timestamp(), false)) job
     cross join lateral jsonb_array_elements(job.value -> 'parts') part
     where part.value ->> 'step' = 'missing' and part.value #>> '{product,id}' is not null and part.value #>> '{buy,supplier_id}' is not null
       and not exists (select 1 from cart c where c.kind = 'job' and c.job_part_id = part.value ->> 'id' and c.quantity = 0)
       and (part.value -> 'heard' is null
            or exists (select 1 from cart c where c.kind = 'job' and c.job_part_id = part.value ->> 'id' and c.quantity > 0))
  ), lines as (
    select 'job' as kind, (w.part #>> '{buy,supplier_id}')::uuid as supplier_id, 'job:' || (w.part ->> 'id') as key, w.part ->> 'name' as label,
           w.quantity, public.stock_need_order_cost_internal(w.part -> 'buy', w.quantity) as net, public.stock_need_order_list_internal(w.part -> 'buy', w.quantity) as listed,
           null::text as state, false as gone, null::numeric as worth, null::numeric as loses, null::numeric as per_month,
           public.aliexpress_buyable_internal(w.part -> 'buy', w.quantity) as goes, false as skipped, null::text as why
      from waiting w
    union all
    select 'need', (d.buy ->> 'supplier_id')::uuid, d.need_key, d.label, d.quantity,
           public.stock_need_order_cost_internal(d.buy, d.quantity), public.stock_need_order_list_internal(d.buy, d.quantity), d.state, d.gone, d.worth, d.loses, d.per_month,
           public.aliexpress_buyable_internal(d.buy, d.quantity),
           coalesce(d.buy #>> '{ali,state}' = 'skipped',false), d.buy #>> '{ali,why}'
      from decided d
     where d.quantity > 0 and d.buy ->> 'supplier_id' is not null
    union all
    select c.kind, c.supplier_id, coalesce(n.need_key, c.kind || ':' || coalesce(c.product_id, c.listing ->> 'item_id')),
           coalesce(n.label, c.buy ->> 'name', c.listing ->> 'title'), c.quantity,
           case when c.kind <> 'listing' then public.stock_need_order_cost_internal(c.buy, c.quantity)
                -- La cotización de hoy; si no hay, lo que decía la página, en pesos.
                else coalesce(nullif(public.stock_need_order_cost_internal(jsonb_build_object('ali', c.official), c.quantity), 0), page.total) end,
           case when c.kind <> 'listing' then public.stock_need_order_list_internal(c.buy, c.quantity)
                else coalesce(nullif(public.stock_need_order_list_internal(jsonb_build_object('ali', c.official), c.quantity), 0), page.total) end,
           n.state, coalesce(n.gone, false), n.worth, n.loses, n.per_month,
           case when c.kind <> 'listing' then public.aliexpress_buyable_internal(c.buy, c.quantity)
                -- Recién elegida vale lo que decía la página, si se sabe cuál opción es.
                when c.official is null then page.total > 0 and c.listing ->> 'variant_key' ~ '^sku:\d{5,24}$'
                else public.aliexpress_sells_internal(c.official, c.quantity) end, false, null::text
      from cart c
      left join needs n on n.need_key = c.need_key
     cross join lateral (
       select case when upper(c.listing ->> 'currency') = 'CLP' and said.pack >= 1 and c.quantity % said.pack = 0 and said.price > 0 and said.shipping >= 0
                   then said.price * (c.quantity / said.pack) + said.shipping end as total
         from (select (c.listing ->> 'pack_size')::numeric::integer as pack,
                      case when jsonb_typeof(c.listing -> 'price') = 'number' then (c.listing ->> 'price')::numeric end as price,
                      case when jsonb_typeof(c.listing -> 'shipping') = 'number' then (c.listing ->> 'shipping')::numeric end as shipping) said) page
     where c.quantity > 0 and c.supplier_id is not null and c.kind <> 'job'
       and not (c.kind = 'need' and n.need_key is not null)
  ), campaign as materialized (
    -- Abierta y con sus códigos a la vista, cada cosa va a su precio y el cupón aparte, como en la página de AliExpress.
    select sale.coupons
      from (select (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date as day) shop
     cross join lateral public.aliexpress_sale_internal(shop.day) sale
     where sale.starts_on <= shop.day and sale.coupons <> '[]'::jsonb and public.aliexpress_prices_on_internal(p_tenant_id)
  ), parted as (
    -- Aunque se deje todo aparte, lo descartado por el plan no se suma.
    select l.*, s.name, s.website, s.is_active,
           not public.stock_cart_ali_internal(s.website, s.name) or (not l.skipped and (l.goes or not bool_or(l.goes) over (partition by l.supplier_id))) as inside
      from lines l
      join public.suppliers s on s.id = l.supplier_id and s.tenant_id = p_tenant_id
  ), sums as (
    select l.supplier_id as id, l.name, l.website, (count(*) filter (where l.inside))::integer as things, coalesce(sum(l.quantity) filter (where l.inside), 0)::integer as units,
           sum(l.net) filter (where l.inside) as net,
           bool_and(coalesce(l.net, 0) > 0) filter (where l.inside) as whole, coalesce(sum(l.net * paid.times) filter (where l.inside), 0) as averaged,
           coalesce(sum(l.listed * paid.times) filter (where l.inside), 0) as listed,
           (count(*) filter (where l.inside and l.gone))::integer as gone, (count(*) filter (where l.inside and l.kind = 'job'))::integer as jobs,
           -- La ganancia que se arriesga en las dos semanas siguientes si no se pide.
           round(coalesce(sum(l.loses * l.net / l.quantity) filter (where l.inside), 0)) as loses,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', l.key, 'label', l.label, 'suggest', l.quantity, 'state', l.state, 'supplier', l.name))
                     order by (l.kind = 'job') desc, l.worth desc nulls last, l.gone desc, l.per_month desc nulls last, l.label, l.key) filter (where l.inside) as needs,
           jsonb_agg(jsonb_build_object('key', l.key, 'label', l.label, 'suggest', l.quantity) ||
                     case when l.skipped then jsonb_build_object('state','skipped','why',l.why) else '{}'::jsonb end
                     order by (l.kind = 'job') desc, l.worth desc nulls last, l.label, l.key) filter (where not l.inside) as apart
      from parted l
     cross join lateral (select l.is_active and public.supplier_no_tax_internal(p_tenant_id, l.supplier_id) as no_tax) taxed
     -- El precio de una publicación ya es el final.
     cross join lateral (select case when taxed.no_tax or l.kind = 'listing' then 1 else 1.19 end as times) paid
     group by l.supplier_id, l.name, l.website
  )
  select sums.id, sums.name, sums.things, sums.units, sums.net,
         -- Sin el costo de algo no se dice un total a medias.
         case when sums.things = 0 then 0 when sums.whole then round(pay.total) end, round(pay.total), sums.gone, sums.jobs, sums.loses,
         coalesce(sums.needs,'[]'::jsonb), round(sums.listed), best.coupon, sums.apart
    from sums
    left join campaign on public.stock_cart_ali_internal(sums.website, sums.name)
    -- El mínimo de un código se mira sin IVA, y así también se resta.
    left join lateral public.aliexpress_coupon_for_internal(campaign.coupons, sums.listed / 1.19) as best(coupon) on true
   cross join lateral (
     select case when campaign.coupons is null then sums.averaged
                 else sums.listed - coalesce((best.coupon ->> 'off')::numeric, 0) * 1.19 end as total) pay
$function$;

CREATE OR REPLACE FUNCTION public.purchase_concept_list_internal(p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with ali as materialized (
    select s.id from public.suppliers s where s.tenant_id = p_tenant_id and s.is_active and public.stock_cart_ali_internal(s.website, s.name)
  ), wanted as materialized (
    select every.need_key, max(every.units)::integer as units, max(every.buy::text)::jsonb as buy
      from (select 1 where public.purchase_concepts_mode_internal(p_tenant_id) <> 'off') shown
     cross join lateral (
       select n.need_key, greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) as units, n.buy
         from public.stock_needs_now_internal(p_tenant_id) n
        where greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) > 0 and (n.buy ->> 'supplier_id')::uuid in (select id from ali)
       union all
       select line.need_key, line.quantity, null::jsonb
         from public.stock_cart_open_internal(p_tenant_id) line
        where line.kind in ('need', 'listing') and line.quantity > 0 and line.need_key is not null and line.supplier_id in (select id from ali)) every
     group by every.need_key
  )
  select coalesce(jsonb_agg(concept.data order by concept.place), '[]'::jsonb)
    from (
      select row_number() over (order by card.looked_at is not null, coalesce((wanted.buy ->> 'cost')::numeric, 0) * wanted.units desc, need.need_key) as place,
             jsonb_strip_nulls(jsonb_build_object(
               'need', need.need_key, 'label', need.label, 'family', need.family, 'units', wanted.units, 'per_year', round(need.used_year, 1),
               'count', case when need.need_key ~ '^(pastillas|patines|missinglink):' then 'par'
                             when need.need_key ~ '^(patines|punos|pedales)' then 'par'
                             when coalesce((wanted.buy #>> '{ali,share}')::numeric, 1) < 1 then 'juego'
                             when need.by_eye and coalesce((wanted.buy ->> 'contents')::integer, 1) > 1 then 'caja de ' || (wanted.buy ->> 'contents')
                             else 'unidad' end,
               'facts', fit.data -> 'facts', 'differs', fit.data -> 'differs',
               'sells', (select jsonb_agg(row.data) from (
                           select jsonb_strip_nulls(jsonb_build_object('product_id', product.id, 'name', product.name, 'brand', coalesce(brand.name, product.brand),
                                    'price', product.price, 'cost', nullif(round(coalesce(member.price_net, member.bought_cost, product.cost)), 0),
                                    'sold_year', member.sold_year, 'grade', coalesce(own.grade, shared.grade))) as data
                             from public.stock_need_products member
                             join public.products product on product.id = member.product_id and product.tenant_id = p_tenant_id and product.is_active
                             left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = p_tenant_id or brand.tenant_id is null)
                             left join public.part_grades own on own.tenant_id = p_tenant_id and own.product_id = product.id
                             left join public.part_grades shared on shared.tenant_id = p_tenant_id and shared.brand_id = product.brand_id
                               and shared.kind = split_part(need.need_key, ':', 1)
                            where member.tenant_id = p_tenant_id and member.need_key = need.need_key
                            order by member.sold_year desc nulls last, member.bought_on desc nulls last, product.name limit 10) row),
               'usual', (select jsonb_build_object('item_id', q.item_id, 'title', q.title, 'variant', q.variant)
                           from public.aliexpress_quotes q
                          where q.tenant_id = p_tenant_id and q.item_id = wanted.buy #>> '{ali,item_id}' and q.sku_id = wanted.buy #>> '{ali,sku_id}'),
               'known', (select jsonb_agg(distinct jsonb_build_object('item_id', v.item_id, 'sku_id', v.sku_id, 'units', v.units))
                           from public.aliexpress_variants_internal(p_tenant_id) v where v.need_key = need.need_key and not v.pack_in_doubt),
               'photo', coalesce(wanted.buy #>> '{ali,photo_url}', wanted.buy ->> 'image_url'),
               'card', case when cardinality(card.words) > 0 then jsonb_build_object('words', card.words, 'must', card.must, 'proof', card.proof, 'avoid', card.avoid) end,
               'lessons', (select jsonb_agg(lesson.says order by lesson.created_at)
                             from public.purchase_live_lessons_internal(p_tenant_id) lesson
                            where lesson.tenant_id = p_tenant_id and lesson.source <> 'claude' and lesson.retired_at is null and (lesson.need_key is null or lesson.need_key = need.need_key)),
               'judged', (select jsonb_agg(distinct jsonb_build_object('item_id', o.item_id, 'seen', o.seen))
                            from public.purchase_options o where o.tenant_id = p_tenant_id and o.need_key = need.need_key))) as data
        from wanted
        join public.stock_needs need on need.tenant_id = p_tenant_id and need.need_key = wanted.need_key
        left join public.purchase_cards card on card.tenant_id = p_tenant_id and card.need_key = need.need_key
       cross join lateral (select public.stock_need_fit_internal(p_tenant_id, need.need_key) as data) fit
       where card.looked_at is null
          or card.looked_at < clock_timestamp() - interval '7 days'
          or card.looked_at < clock_timestamp() - interval '20 hours'
             and (card.error is not null
                  or exists (select 1 from public.purchase_lessons lesson
                              where lesson.tenant_id = p_tenant_id and lesson.source <> 'claude' and lesson.need_key = need.need_key
                                and greatest(lesson.created_at, lesson.retired_at) > card.looked_at))
       order by place limit 3) concept
   where concept.place <= (select public.purchase_concept_room_internal(p_tenant_id))
$function$;

create or replace function public.purchase_brief_internal(p_tenant_id uuid, p_now timestamptz default clock_timestamp())
returns jsonb
language sql
stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with shop as materialized (
    select (p_now at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today
  ), ali as materialized (
    select s.id from public.suppliers s where s.tenant_id = p_tenant_id and s.is_active and public.stock_cart_ali_internal(s.website, s.name)
  ), needs as materialized (
    select n.* from public.stock_needs_now_internal(p_tenant_id) n
  ), orders as materialized (
    select o.needs, o.apart, o.listed
      from public.stock_orders_internal(p_tenant_id, (select jsonb_agg(to_jsonb(needs)) from needs), p_now) o where o.supplier_id in (select ali.id from ali)
  ), picked as materialized (
    -- Lo que una persona puso a mano va tal cual: no se cambia, pero cuenta para el cupón.
    select distinct line.need_key from public.stock_cart_open_internal(p_tenant_id) line where line.kind in ('listing', 'product') and line.quantity > 0 and line.need_key is not null
  ), goes as materialized (
    select n.need_key, n.label, n.by_eye, n.per_month / each.contents as per_month, each.contents, n.used_year, n.have, n.coming + n.on_site as coming, n.loses, n.buy, line.units,
           coalesce(public.stock_need_order_list_internal(n.buy, line.units), 0) * 1.19 as listed,
           coalesce(n.buy #> '{ali,usual}', n.buy -> 'ali') as usual
      from (select said.value ->> 'key' as key, max((said.value ->> 'suggest')::integer) as units
              from orders cross join lateral jsonb_array_elements(coalesce(orders.needs, '[]'::jsonb) || coalesce(orders.apart, '[]'::jsonb)) said group by 1) line
      join needs n on n.need_key = line.key
     -- Lo que se cuenta a ojo se compra por cajas: lo que sale al mes, también en cajas.
     cross join lateral (select case when n.by_eye then greatest(coalesce((n.buy ->> 'contents')::numeric, 1), 1) else 1 end as contents) each
     where line.units > 0 and n.need_key not in (select picked.need_key from picked)
  ), paid as materialized (
    select p.* from public.aliexpress_paid_internal(p_tenant_id) p
  ), track as materialized (
    select public.purchase_track_internal(p_tenant_id, true) as data
  ), pending as materialized (
    select r as data from track cross join lateral jsonb_array_elements(track.data -> 'results') r
  ), quoted as materialized (
    select o.* from track
     cross join lateral public.purchase_quoted_internal(p_tenant_id, null, track.data,
       (select jsonb_agg(to_jsonb(paid)) from paid)) o
  ), extra as materialized (
    -- Sin ficha juzgada, la tienda y el transporte igual tienen historia.
    select goes.need_key, q as quote, (goes.usual ->> 'units')::integer as units
      from goes
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = goes.usual ->> 'item_id' and q.sku_id = goes.usual ->> 'sku_id'
     where goes.usual ->> 'state' in ('ok','skipped') and goes.usual ? 'units' and not goes.usual ? 'share' and q.price > 0 and q.shipping is not null
       and q.state = 'ok' and q.read_at > clock_timestamp() - interval '7 days' and coalesce(q.currency,'CLP') = 'CLP'
       and not exists (select 1 from quoted o where o.need_key = goes.need_key and o.item_id = q.item_id and o.sku_id = q.sku_id)
       and not exists (select 1 from public.purchase_lessons l where l.tenant_id = p_tenant_id and l.retired_at is null
                        and (l.need_key is null or l.need_key = goes.need_key)
                        and (l.rule = 'store_no' and l.target = q.store_id or l.rule = 'listing_no' and l.target = q.item_id
                             or l.rule = 'brand_no' and l.target = coalesce(public.purchase_brand_key_internal(goes.usual ->> 'brand'), 'sin marca')))
       and not exists (select 1 from public.purchase_options o where o.tenant_id = p_tenant_id and o.need_key = goes.need_key and o.item_id = q.item_id and o.sku_id = q.sku_id)
  ), options as materialized (
    select o.* from quoted o
    union all
    select e.need_key, (e.quote).item_id, (e.quote).sku_id, 0, true, false,
           public.purchase_option_json_internal(e.quote, e.units,
             s.store || jsonb_strip_nulls(jsonb_build_object('actual', track.data -> 'days' -> coalesce((e.quote).choice, false)::text)),
             public.purchase_worry_internal((e.quote).rating, (e.quote).reviews, (e.quote).described,
               (s.store ->> 'arrived')::bigint, null, null, (s.store ->> 'incomplete')::bigint), true,
             public.aliexpress_likely_internal((select jsonb_agg(to_jsonb(paid)) from paid), (e.quote).item_id, (e.quote).store_id))
      from extra e cross join track
     cross join lateral (select coalesce(track.data -> 'stores' -> (e.quote).store_id, '{}'::jsonb) as store) s
  ), sales as materialized (
    select s.* from public.aliexpress_sales s, shop where s.country = 'CL' and s.ends_on >= shop.today
  ), coupons as materialized (
    -- De una fecha que viene se suponen los últimos códigos que se vieron.
    select s.coupons from public.aliexpress_sales s, shop where s.country = 'CL' and s.coupons <> '[]'::jsonb and s.starts_on <= shop.today order by s.starts_on desc, s.name limit 1
  ), dates as (
    select sales.starts_on <= shop.today as open, sales.starts_on,
           jsonb_build_object('name', sales.name, 'starts_on', sales.starts_on, 'ends_on', sales.ends_on, 'expected', sales.state = 'expected',
                              'weight', case when sales.state = 'expected' then public.purchase_campaign_weight_internal(shop.today) else 1 end,
                              'coupons', coalesce(nullif(sales.coupons, '[]'::jsonb), case when sales.starts_on > shop.today then (select coupons.coupons from coupons) end, '[]'::jsonb)) as said
      from sales cross join shop
  )
  select jsonb_build_object(
    'today', (select shop.today from shop), 'tax', 1.19, 'budget', public.purchase_month_internal(p_tenant_id, p_now) -> 'left',
    'campaign', (select dates.said from dates where dates.open order by dates.starts_on limit 1),
    'next', (select dates.said from dates where not dates.open order by dates.starts_on limit 1),
    'lessons', coalesce((select jsonb_agg(lesson.says order by lesson.created_at) from public.purchase_live_lessons_internal(p_tenant_id) lesson
                          where lesson.tenant_id = p_tenant_id and lesson.source <> 'claude' and lesson.retired_at is null and lesson.need_key is null), '[]'::jsonb),
    'results', coalesce((select jsonb_agg(p.data) from pending p), '[]'::jsonb),
    'memory', coalesce((
      select jsonb_agg(jsonb_build_object('id', l.id, 'need', l.need_key, 'source', l.source, 'rule', l.rule,
                                          'target', l.target, 'says', l.says, 'on', l.created_at) order by l.created_at, l.id)
        from public.purchase_live_lessons_internal(p_tenant_id) l
       where l.tenant_id = p_tenant_id and l.retired_at is null
         and (l.need_key is null or l.need_key in (select g.need_key from goes g)
              or l.need_key in (select p.data ->> 'need' from pending p))), '[]'::jsonb),
    'paid', coalesce((select jsonb_agg(jsonb_build_object('way', way.name, 'lines', way.lines, 'off', way.off) order by way.turn, way.name)
                        from (select 1 as turn, case least(paid.packs, 3) when 1 then 'de a 1' when 2 then 'de a 2' else 'de a 3 o más' end as name, count(*) as lines, round(avg(paid.own), 3) as off
                                from paid group by least(paid.packs, 3)
                              union all
                              select 2, 'tienda ' || store.name, count(*), round(avg(paid.own), 3)
                                from paid join lateral (select max(o.store) as name from public.aliexpress_orders o where o.tenant_id = p_tenant_id and o.store_id = paid.store_id) store on true
                               group by store.name having count(*) >= 2) way), '[]'::jsonb),
    'needs', coalesce((
      select jsonb_agg(jsonb_build_object(
               'need', goes.need_key, 'label', goes.label,
               'count', case when goes.contents > 1 then 'caja de ' || goes.contents::integer
                             when goes.need_key ~ '^(pastillas|patines|missinglink|punos|pedales)' then 'par' else 'unidad' end,
               'wanted', goes.units, 'monthly', round(coalesce(goes.per_month, 0), 3), 'have', goes.have, 'coming', goes.coming, 'must', false, 'fixed', coalesce(able.fixed, false),
               'loses', round(coalesce(goes.loses, 0) * coalesce(nullif(goes.listed / 1.19 / goes.units, 0), cheap.price / 1.19, 0)),
               'sells', coalesce((select jsonb_agg(row.data) from (
                          select jsonb_build_object('name', product.name, 'brand', coalesce(brand.name, product.brand), 'price', product.price,
                                                    'sold_year', member.sold_year, 'grade', coalesce(own.grade, shared.grade)) as data
                            from public.stock_need_products member
                            join public.products product on product.id = member.product_id and product.tenant_id = p_tenant_id and product.is_active
                            left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = p_tenant_id or brand.tenant_id is null)
                            left join public.part_grades own on own.tenant_id = p_tenant_id and own.product_id = product.id
                            left join public.part_grades shared on shared.tenant_id = p_tenant_id and shared.brand_id = product.brand_id and shared.kind = split_part(goes.need_key, ':', 1)
                           where member.tenant_id = p_tenant_id and member.need_key = goes.need_key
                           order by member.sold_year desc nulls last, product.name limit 6) row), '[]'::jsonb),
               'local', (select jsonb_build_object('supplier', supplier.name, 'cost', round(coalesce(member.price_net, member.bought_cost)
                                  * case when public.supplier_no_tax_internal(p_tenant_id, supplier.id) then 1 else 1.19 end), 'on', coalesce(member.price_on, member.bought_on))
                           from public.stock_need_products member
                           join public.suppliers supplier on supplier.id = member.supplier_id and supplier.tenant_id = p_tenant_id and supplier.is_active
                          where member.tenant_id = p_tenant_id and member.need_key = goes.need_key and member.supplier_id not in (select ali.id from ali)
                            and coalesce(member.price_net, member.bought_cost) > 0 and coalesce(member.price_on, member.bought_on) > current_date - 540
                          order by coalesce(member.price_net, member.bought_cost) limit 1),
               'card', (select jsonb_build_object('must', card.must, 'avoid', card.avoid, 'words', card.words, 'proof', card.proof) from public.purchase_cards card
                         where card.tenant_id = p_tenant_id and card.need_key = goes.need_key and cardinality(card.words) > 0),
               'lessons', coalesce((select jsonb_agg(lesson.says order by lesson.created_at) from public.purchase_live_lessons_internal(p_tenant_id) lesson
                                     where lesson.tenant_id = p_tenant_id and lesson.source <> 'claude' and lesson.retired_at is null and lesson.need_key = goes.need_key), '[]'::jsonb),
               'options', coalesce(able.list, '[]'::jsonb))
             order by goes.listed desc, goes.need_key)
        from goes
       left join lateral (select min((o.data ->> 'price')::numeric / (o.data ->> 'units')::integer) as price from options o where o.need_key = goes.need_key and o.trusted) cheap on true
       left join lateral (
         select jsonb_agg(o.data || jsonb_build_object('usual', o.item_id = goes.usual ->> 'item_id' and o.sku_id = goes.usual ->> 'sku_id')
                          order by o.trusted desc, o.place) as list, bool_or(o.chosen) as fixed
           from (select every.* from options every where every.need_key = goes.need_key
                  -- Una elegida por una persona es la única que puede entrar sola.
                  and not (every.trusted and not every.chosen and exists (select 1 from options c where c.need_key = goes.need_key and c.chosen))
                  order by every.trusted desc, every.place limit 12) o) able on true), '[]'::jsonb)
      || coalesce((
      select jsonb_build_array(jsonb_build_object(
               'need', 'fijo', 'label', 'Lo demás del carro, que no se cambia', 'count', 'unidad', 'wanted', 1, 'monthly', 0, 'have', 0, 'coming', 0, 'must', true, 'fixed', true, 'loses', 0,
               'sells', '[]'::jsonb, 'local', null, 'card', null, 'lessons', '[]'::jsonb,
               'options', jsonb_build_array(jsonb_build_object('id', 'fijo:0', 'units', 1, 'price', rest.amount, 'shipping', 0, 'free_over', null, 'choice', false, 'store', null,
                 'store_id', null, 'stock', 1, 'brand', null, 'material', null, 'title', 'Lo que se eligió a mano y lo de los trabajos', 'variant', null, 'rating', 5, 'reviews', 0,
                 'sold', null, 'described', null, 'arrived', 0, 'grade', 3, 'grade_why', null, 'worry', 0, 'trusted', true, 'usual', true, 'days', null, 'likely', '[0, 0, 0]'::jsonb))))
        from (select round(coalesce((select sum(orders.listed) from orders), 0)
                           - coalesce((select sum(goes.listed) from goes where public.aliexpress_buyable_internal(goes.buy, goes.units)), 0)) as amount) rest
       where rest.amount > 50), '[]'::jsonb))
$function$;

-- Los pesos sueltos no justifican otra revisión. El tramo cambia cada 5 %.
create or replace function public.purchase_basis_internal(p_tenant_id uuid, p_today date, p_track jsonb)
returns text
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with wanted as materialized (
    select n.need_key, n.suggest
      from public.stock_needs_now_internal(p_tenant_id) n
      join public.suppliers s on s.id = (n.buy ->> 'supplier_id')::uuid and s.tenant_id = p_tenant_id
       and public.stock_cart_ali_internal(s.website,s.name)
     where n.suggest > 0
  ), candidates as (
    select o.need_key,o.place,o.item_id,o.sku_id,
           coalesce(o.said ->> 'list_cost', o.said ->> 'pack_cost')::numeric as price
      from public.purchase_ranked_internal(p_tenant_id, null, p_track) o
     where o.trusted and o.place <= 3
  ), dates as (
    select s.name,s.starts_on,s.ends_on,s.state,s.coupons
      from public.aliexpress_sales s
     where s.country = 'CL' and s.ends_on >= p_today and s.starts_on <= p_today + 21
  )
  select md5(jsonb_build_array(
    (select jsonb_agg(jsonb_build_array(n.need_key,n.suggest,o.item_id,o.sku_id,round(log(1.05, greatest(o.price,1))))
                       order by n.need_key, o.place)
       from wanted n left join candidates o on o.need_key = n.need_key),
    (select jsonb_agg(to_jsonb(d) order by d.starts_on,d.name) from dates d),
    (select s.coupons from public.aliexpress_sales s where s.country = 'CL' and s.coupons <> '[]'::jsonb and s.starts_on <= p_today
       and exists (select 1 from dates d where d.starts_on > p_today and d.coupons = '[]'::jsonb)
       order by s.starts_on desc, s.name limit 1),
    public.purchase_campaign_weight_internal(p_today),
    (select max(greatest(l.created_at,l.retired_at)) from public.purchase_lessons l
      where l.tenant_id = p_tenant_id and l.source = 'team')
  )::text)
$function$;

-- La elegida puede quedar cuarta. Al guardar cuenta su precio original, al renovar el de hoy.
create or replace function public.purchase_picks_basis_internal(p_tenant_id uuid, p_base text, p_plan jsonb, p_budget numeric, p_current boolean)
returns text
language sql stable security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with picks as (
    select p.need,p.option,
           case when not p_current then p.price
                when q.state = 'ok' and q.price > 0 and q.shipping is not null and coalesce(q.currency,'CLP') = 'CLP'
                     and q.read_at > clock_timestamp() - interval '7 days'
                then round(q.price * case when q.price_has_tax is false then 1.19 else 1 end) end as price
      from jsonb_to_recordset(p_plan -> 'picks') p(need text, option text, price numeric)
      left join public.aliexpress_quotes q on p_current and q.tenant_id = p_tenant_id
       and q.item_id = split_part(p.option,':',1) and q.sku_id = split_part(p.option,':',2)
     where p.need <> 'fijo'
  )
  select md5(jsonb_build_array(p_base,
           p_budget is null or p_budget >= coalesce((p_plan #>> '{totals,pay}')::numeric,0),
           jsonb_agg(jsonb_build_array(p.need,p.option,case when p.price > 0 then round(log(1.05,p.price)) end) order by p.need)
         )::text) from picks p
$function$;

create or replace function public.ask_purchase_plan_internal(p_tenant_id uuid)
returns boolean
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_ticket text := encode(extensions.gen_random_bytes(32), 'hex');
  v_basis text;
  v_track jsonb;
  v_today date := (clock_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id))::date;
begin
  if public.purchase_concepts_mode_internal(p_tenant_id) = 'off'
     or not exists (select 1 from public.aliexpress_connections connection
                     where connection.tenant_id = p_tenant_id and connection.access_until > clock_timestamp())
     or (select count(*) from public.aliexpress_plans plan where plan.tenant_id = p_tenant_id and plan.made_at > clock_timestamp() - interval '20 hours') >= 2
     or (select least((month.facts #>> '{workspaceCap,remainingMicrousd}')::bigint, (month.facts ->> 'remainingMicrousd')::bigint)
           from (select private.ai_credit_standing(p_tenant_id) as facts) month) < 5000000 then
    return false;
  end if;
  v_track := public.purchase_track_internal(p_tenant_id, true);
  v_basis := public.purchase_basis_internal(p_tenant_id, v_today, v_track);
  if v_track -> 'results' = '[]'::jsonb then
    -- Si el saldo alcanza y antes no alcanzaba, conviene decidir otra vez.
    update public.aliexpress_plans plan set checked_at = clock_timestamp()
     where plan.tenant_id = p_tenant_id
       and plan.id = (select last.id from public.aliexpress_plans last
                       where last.tenant_id = p_tenant_id order by last.made_at desc, last.id desc limit 1)
       and (plan.plan ->> 'reviewed')::boolean and plan.made_at > clock_timestamp() - interval '6 days'
       and plan.basis = public.purchase_picks_basis_internal(p_tenant_id, v_basis, plan.plan,
                            (public.purchase_month_internal(p_tenant_id) ->> 'left')::numeric, true);
    if found then return false; end if;
  end if;
  update public.aliexpress_reads reading
     set plan_basis = v_basis, plan_asked_at = clock_timestamp(), plan_ticket_hash = encode(extensions.digest(v_ticket, 'sha256'), 'hex'),
         plan_ticket_until = clock_timestamp() + interval '5 minutes', plan_run_id = null
   where reading.tenant_id = p_tenant_id
     and (coalesce(reading.plan_asked_at, '-infinity') < clock_timestamp() - interval '4 minutes' or reading.plan_finished_at >= reading.plan_asked_at);
  if not found then
    return false;
  end if;
  perform net.http_post(
    url := 'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/purchase-buyer',
    headers := '{"Content-Type":"application/json","x-region":"sa-east-1"}'::jsonb,
    body := jsonb_build_object('tenant_id', p_tenant_id, 'ticket', v_ticket),
    timeout_milliseconds := 150000);
  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.purchase_card_v1(p_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
  t uuid := public.stock_team_tenant_internal();
  card jsonb;
begin
  select jsonb_build_object(
    'key', need.need_key, 'label', need.label, 'mode', public.purchase_concepts_mode_internal(t),
    'words', to_jsonb(coalesce(written.words, '{}')), 'must', coalesce(written.must, '[]'::jsonb), 'proof', to_jsonb(coalesce(written.proof, '{}')),
    'avoid', coalesce(written.avoid, '[]'::jsonb), 'looked_at', written.looked_at, 'looked', coalesce(written.looked, 0),
    'options', coalesce((select jsonb_agg(o.said || jsonb_build_object('weighed', o.weighed, 'place', o.place) order by o.place)
                           from public.purchase_options_internal(t, p_key) o where o.place <= 12), '[]'::jsonb),
    'sold', (select jsonb_agg(jsonb_build_object('brand', b.name, 'units', b.units) order by b.units desc, b.name)
               from (select coalesce(brand.name, product.brand, 'Sin marca') as name, sum(member.sold_year) as units
                       from public.stock_need_products member
                       join public.products product on product.id = member.product_id and product.tenant_id = t
                       left join public.product_brands brand on brand.id = product.brand_id and (brand.tenant_id = t or brand.tenant_id is null)
                      where member.tenant_id = t and member.need_key = p_key and member.sold_year > 0 group by 1 order by 2 desc limit 3) b),
    'paid', (select jsonb_agg(jsonb_build_object('packs', p.packs, 'lines', p.lines, 'off', p.off) order by p.packs)
               from (select least(paid.packs, 3) as packs, count(*) as lines, round(avg(paid.own), 3) as off
                       from public.aliexpress_paid_internal(t) paid group by 1) p),
    'refused', (select count(distinct o.item_id) from public.purchase_options o where o.tenant_id = t and o.need_key = p_key and o.fits = 'no'),
    'alerts', coalesce((
      select jsonb_agg(a.value order by l.created_at desc)
        from public.aliexpress_reads r cross join lateral jsonb_each(r.plan_memory -> 'alerts') a
        join public.purchase_lessons l on l.id::text = a.key and l.tenant_id = t
       where r.tenant_id = t and l.source = 'team' and l.retired_at is null and (l.need_key is null or l.need_key = p_key)), '[]'::jsonb),
    'lessons', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', lesson.id, 'rule', lesson.rule, 'target', lesson.target, 'says', lesson.says,
                                            'source', lesson.source, 'on', lesson.created_at, 'everywhere', nullif(lesson.need_key is null, false),
                                            'by', nullif(btrim(person.first_name), ''))) order by lesson.created_at desc)
                           from public.purchase_live_lessons_internal(t) lesson
                           left join public.user_profiles profile on profile.user_id = lesson.actor and profile.tenant_id = t
                           left join public.employees person on person.id = profile.employee_id and person.tenant_id = t
                          where lesson.tenant_id = t and lesson.retired_at is null and (lesson.need_key = p_key or lesson.need_key is null)), '[]'::jsonb))
    into card
    from public.stock_needs need
    left join public.purchase_cards written on written.tenant_id = t and written.need_key = need.need_key
   where need.tenant_id = t and need.need_key = p_key;
  if card is null then raise exception 'stock_need_unknown' using errcode = '22023'; end if;
  return card;
end
$function$;

create or replace function public.redeem_purchase_plan(p_tenant_id uuid, p_ticket text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_run uuid := gen_random_uuid();
  v_brief jsonb;
  v_options jsonb;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  update public.aliexpress_reads reading
     set plan_ticket_hash = null, plan_ticket_until = null, plan_run_id = v_run
   where reading.tenant_id = p_tenant_id and reading.plan_ticket_until > clock_timestamp()
     and reading.plan_ticket_hash = encode(extensions.digest(coalesce(p_ticket, ''), 'sha256'), 'hex');
  if not found then
    return null;
  end if;
  -- La prueba queda ligada al boleto, aunque cambien los precios durante la conversación.
  v_brief := public.purchase_brief_internal(p_tenant_id);
  select coalesce(jsonb_agg(public.purchase_evidence_internal(n ->> 'need', o)), '[]'::jsonb)
    into v_options
    from jsonb_array_elements(v_brief -> 'needs') n
   cross join lateral jsonb_array_elements(n -> 'options') o
   where n ->> 'need' <> 'fijo';
  update public.aliexpress_reads a
     set plan_memory = a.plan_memory || jsonb_build_object('run', jsonb_build_object(
           'budget', v_brief -> 'budget', 'options', v_options, 'memory', v_brief -> 'memory', 'results', v_brief -> 'results', 'searches', '[]'::jsonb))
   where a.tenant_id = p_tenant_id and a.plan_run_id = v_run;
  return jsonb_build_object('run', v_run, 'country', 'CL', 'currency', 'CLP', 'language', 'es_ES', 'brief', v_brief);
end;
$function$;

create or replace function public.keep_purchase_options(p_tenant_id uuid, p_run uuid, p_need_key text, p_options jsonb, p_quotes jsonb, p_model text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_found jsonb := '[]';
  v_options jsonb := case when jsonb_typeof(p_options) = 'object' then p_options -> 'options' else p_options end;
  v_words text := nullif(btrim(p_options ->> 'words'), '');
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  perform 1 from public.aliexpress_reads reading where reading.tenant_id = p_tenant_id and reading.plan_run_id = p_run for update;
  if not found or not exists (select 1 from public.stock_needs need where need.tenant_id = p_tenant_id and need.need_key = p_need_key) then
    return null;
  end if;
  if jsonb_typeof(v_options) is distinct from 'array' then return null; end if;
  if v_options <> '[]'::jsonb then
    perform public.keep_purchase_options_internal(p_tenant_id, p_need_key, v_options, p_quotes, p_model);
    -- Buscar no puede desplazar la variante que eligió el equipo.
    with choices as materialized (select * from public.purchase_buyable_internal(p_tenant_id, p_need_key))
    select coalesce(jsonb_agg(o.data order by o.place), '[]'::jsonb) into v_found
      from choices o
     where exists (select 1 from jsonb_array_elements(v_options) f
                    where f ->> 'item_id' = o.item_id and f ->> 'sku_id' = o.sku_id and f ->> 'fits' in ('yes', 'doubt'))
       and (not o.trusted or o.chosen or not exists (select 1 from choices c where c.chosen));
  end if;
  if length(v_words) between 1 and 80 then
    update public.aliexpress_reads a
       set plan_memory = jsonb_set(jsonb_set(a.plan_memory, '{run,searches}',
              a.plan_memory #> '{run,searches}' || jsonb_build_array(jsonb_build_object('need',p_need_key,'words',v_words))),
              '{run,options}', a.plan_memory #> '{run,options}' ||
                coalesce((select jsonb_agg(public.purchase_evidence_internal(p_need_key, o)) from jsonb_array_elements(v_found) o), '[]'::jsonb))
     where a.tenant_id = p_tenant_id and a.plan_run_id = p_run
       and jsonb_array_length(a.plan_memory #> '{run,searches}') < 3;
  end if;
  return v_found;
end;
$function$;

create or replace function public.save_purchase_plan(p_tenant_id uuid, p_run uuid, p_plan jsonb, p_model text, p_error text)
returns boolean
language plpgsql security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_plan uuid := gen_random_uuid();
  v_basis text;
  v_memory jsonb;
  v_run jsonb;
  v_changes jsonb := '[]';
  v_alerts jsonb := '[]';
  v_seen jsonb := '{}';
  v_change jsonb;
  v_action text;
  v_need text;
  v_id text;
  v_says text;
  v_reason text;
  v_proof jsonb;
  v_cited jsonb;
  v_old public.purchase_lessons;
  v_record jsonb;
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  select reading.plan_basis, reading.plan_memory into v_basis, v_memory
    from public.aliexpress_reads reading
   where reading.tenant_id = p_tenant_id and reading.plan_run_id = p_run for update;
  if not found then return false; end if;

  v_run := v_memory -> 'run';
  if jsonb_typeof(p_plan -> 'picks') = 'array' then
    if p_error is null and p_plan -> 'reviewed' = 'true'::jsonb and v_run is not null then
      -- No consumir resultados que aparecieron mientras Claude pensaba.
      select coalesce(jsonb_object_agg(r ->> 'order_id' || ':' || (r ->> 'line_no'), r -> 'id'), '{}')
        into v_seen from jsonb_array_elements(v_run -> 'results') r
       where jsonb_typeof(p_plan -> 'seen') = 'array' and p_plan -> 'seen' ? (r ->> 'id');

      for v_change in
        (select value from jsonb_array_elements(
          case when jsonb_typeof(p_plan -> 'learned') = 'array' then p_plan -> 'learned' else '[]'::jsonb end)
         limit 12)
        union all
        select value from jsonb_array_elements(
          case when jsonb_typeof(p_plan -> 'alerts') = 'array' then p_plan -> 'alerts' else '[]'::jsonb end)
         where value ->> 'action' = 'alert'
      loop
        v_action := v_change ->> 'action';
        v_need := v_change ->> 'need';
        v_id := v_change ->> 'id';
        v_says := btrim(regexp_replace(v_change ->> 'says', '\s+', ' ', 'g'));
        v_reason := btrim(regexp_replace(v_change ->> 'reason', '\s+', ' ', 'g'));
        v_proof := v_change -> 'proof';
        if v_action is null or v_action not in ('add','replace','retire','alert')
           or not (v_change ? 'need') or v_id is null or v_says is null or v_reason is null
           or greatest(length(v_reason),length(v_says)) > 160
           or (v_need is not null and (v_need in ('','fijo') or not exists (
             select 1 from public.stock_needs s where s.tenant_id = p_tenant_id and s.need_key = v_need)))
        then continue; end if;
        if jsonb_typeof(v_change -> 'says') <> 'string' or jsonb_typeof(v_change -> 'reason') <> 'string'
           or jsonb_typeof(v_change -> 'id') <> 'string' or jsonb_typeof(v_change -> 'need') not in ('string','null')
        then continue; end if;
        v_cited := public.purchase_proof_internal(v_run, v_need, v_proof, v_says || ' ' || v_reason);
        if v_cited is null then continue; end if;

        v_proof := jsonb_build_object('options',v_proof -> 'options','results',v_proof -> 'results','searches',v_proof -> 'searches');
        if v_action <> 'add' then
          -- Debe seguir vigente, pertenecer a la ficha y haber estado en el encargo.
          select l.* into v_old from public.purchase_lessons l
           where l.tenant_id = p_tenant_id and l.need_key is not distinct from v_need and l.id::text = v_id and l.retired_at is null
             and exists (select 1 from jsonb_array_elements(v_run -> 'memory') m where m ->> 'id' = v_id);
          if not found then continue; end if;
          if v_old.source = 'team' then
            if jsonb_array_length(v_proof -> 'results') > 0
               and not v_alerts @> jsonb_build_array(jsonb_build_object('id',v_id)) then
              v_record := jsonb_build_object('action','alert','id',v_id,'need',v_need,'says','',
                'reason',coalesce(nullif(v_reason,''),nullif(v_says,''),'Revisar el resultado'),'proof',v_proof);
              v_alerts := v_alerts || jsonb_build_array(v_record);
              v_memory := v_memory || jsonb_build_object('alerts', coalesce(v_memory -> 'alerts','{}'::jsonb) ||
                jsonb_build_object(v_id, v_record || jsonb_build_object('plan',v_plan,'evidence',v_cited)));
            end if;
            continue;
          end if;
          if v_old.source <> 'claude' or v_old.rule <> 'says' or v_action = 'alert' or v_reason = '' then continue; end if;
        elsif v_id <> '' then continue;
        end if;
        if jsonb_array_length(v_changes) >= 3 then continue; end if;

        -- Una sustitución inválida tampoco puede retirar la anterior.
        if v_action = 'retire' then
          if v_says <> '' then continue; end if;
        else
          if public.purchase_words_internal(v_says) = ''
             or v_says ~* '[$%]|\m(clp|usd|ventas?|vendid[oa]s?|notas?|precios?|cup[oó]n|cupones|descuentos?|reseñas?|pedidos?|calificaci[oó]n|d[ií]as?|stock|hoy|pesos?|llegaron|recibidos?|calificaciones|estrellas?|puntaje|despachos?)\M'
             or exists (select 1 from public.purchase_lessons l where l.tenant_id = p_tenant_id
                         and (v_need is null or l.need_key is null or l.need_key = v_need)
                         and public.purchase_words_internal(l.says) = public.purchase_words_internal(v_says))
          then continue; end if;
          if v_action = 'add' and (select count(*) from public.purchase_lessons l
              where l.tenant_id = p_tenant_id and l.source = 'claude' and l.need_key is not distinct from v_need and l.retired_at is null)
              >= (case when v_need is null then 12 else 5 end)
          then continue; end if;
        end if;

        v_record := jsonb_build_object('plan',v_plan,'reason',v_reason,'proof',v_proof,'evidence',v_cited);
        if v_action <> 'add' then
          update public.purchase_lessons l set retired_at = clock_timestamp(), basis = l.basis || jsonb_build_object('retirement',v_record)
           where l.tenant_id = p_tenant_id and l.id = v_old.id and l.source = 'claude' and l.rule = 'says' and l.retired_at is null;
          if not found then continue; end if;
          v_record := v_record || jsonb_build_object('previous',v_old.id);
        end if;
        if v_action <> 'retire' then
          insert into public.purchase_lessons (tenant_id,need_key,rule,says,source,basis)
          values (p_tenant_id,v_need,'says',v_says,'claude',v_record);
        end if;
        v_changes := v_changes || jsonb_build_array(jsonb_build_object(
          'action',v_action,'id',v_id,'need',v_need,'says',v_says,'reason',v_reason,'proof',v_proof));
      end loop;
    end if;
    v_basis := public.purchase_picks_basis_internal(p_tenant_id, v_basis, p_plan, (v_run ->> 'budget')::numeric, false);
    insert into public.aliexpress_plans (id,tenant_id,plan,model,basis)
    values (v_plan,p_tenant_id,p_plan || jsonb_build_object('learned',v_changes,'alerts',v_alerts,
      'seen',coalesce((select jsonb_agg(value) from jsonb_each(v_seen)), '[]'::jsonb)),left(p_model,80),v_basis);
  end if;
  update public.aliexpress_reads a set plan_finished_at = clock_timestamp(), plan_run_id = null, plan_error = left(p_error,120),
         plan_memory = (v_memory - 'run') || jsonb_build_object('seen',coalesce(v_memory -> 'seen','{}'::jsonb) || v_seen)
   where a.tenant_id = p_tenant_id and a.plan_run_id = p_run;
  return true;
end;
$function$;

revoke all on function public.purchase_brands_sold_internal(uuid, text),
  public.aliexpress_offers_internal(uuid),
  public.keep_aliexpress_quotes_internal(uuid, jsonb),
  public.aliexpress_reading_list_internal(uuid, boolean),
  public.stock_orders_internal(uuid, jsonb, timestamptz),
  public.purchase_live_lessons_internal(uuid),
  public.purchase_basis_internal(uuid, date, jsonb),
  public.purchase_picks_basis_internal(uuid, text, jsonb, numeric, boolean),
  public.purchase_option_say_v1(text, text, text, text),
  public.note_aliexpress_checkout_v1(jsonb),
  public.purchase_time_internal(text),
  public.purchase_paid_lines_internal(uuid),
  public.purchase_receipts_internal(uuid),
  public.purchase_lines_internal(uuid),
  public.purchase_results_internal(uuid),
  public.purchase_monthly_internal(uuid),
  public.purchase_campaign_weight_internal(date),
  public.purchase_track_internal(uuid, boolean),
  public.purchase_worry_internal(numeric, integer, numeric, bigint, numeric, numeric, bigint),
  public.purchase_ranked_internal(uuid, text, jsonb),
  public.purchase_quoted_internal(uuid, text, jsonb, jsonb),
  public.purchase_evidence_internal(text, jsonb),
  public.purchase_proof_internal(jsonb, text, jsonb, text),
  public.purchase_words_internal(text),
  public.purchase_buyable_internal(uuid, text),
  public.aliexpress_paid_internal(uuid),
  public.purchase_options_internal(uuid, text),
  public.purchase_option_json_internal(public.aliexpress_quotes, integer, jsonb, numeric, boolean, jsonb),
  public.purchase_concept_list_internal(uuid),
  public.purchase_brief_internal(uuid, timestamptz),
  public.ask_purchase_plan_internal(uuid),
  public.save_purchase_plan(uuid, uuid, jsonb, text, text),
  public.keep_purchase_options(uuid, uuid, text, jsonb, jsonb, text),
  public.redeem_purchase_plan(uuid, text),
  public.purchase_card_v1(text)
  from public, anon, authenticated, service_role;
grant execute on function public.save_purchase_plan(uuid, uuid, jsonb, text, text),
  public.keep_purchase_options(uuid, uuid, text, jsonb, jsonb, text),
  public.redeem_purchase_plan(uuid, text) to service_role;
grant execute on function public.purchase_card_v1(text),
  public.purchase_option_say_v1(text, text, text, text),
  public.note_aliexpress_checkout_v1(jsonb) to authenticated;

commit;
