-- Lo que se pide cotizar en la web llega con su costo de hoy y su plazo de verdad.
--
-- El 28-12-2026 entró la primera cotización de un cliente de la tienda, por una
-- maza que se trae de AliExpress. La cotización abrió una tarea con un mensaje
-- para un vendedor que no existe, y al confirmarla el ERP proponía «3 a 5 días
-- hábiles», el mismo plazo para todos los proveedores, a algo que demora once
-- días corridos. Desde aquí:
--
--   1. el plazo sale de lo que ese proveedor ha demorado (supplier_days_internal);
--   2. lo de AliExpress se busca por su foto en la vía oficial antes de 15 minutos, y
--      la línea queda con el costo puesto en el taller, el plazo y lo que deja;
--   3. una persona confirma y manda, como siempre. Nada sale solo al cliente.

begin;

set local lock_timeout = '3s';

do $guard$
declare
  v_old record;
begin
  for v_old in select * from (values
      ('customer_quote_prepare_offer_internal', '5cfedd3671d1c1252a23c215f2fd1f4e'),
      ('aliexpress_search_list_internal', '3d85883644dc5cc86c3d352300d73ccd'),
      ('aliexpress_reading_list_internal', '19e4ce9678188e4e17d0679814c5f65f'),
      ('save_aliexpress_search', '38857349a88d455550fb1cbf4149dd8a'),
      ('store_aliexpress_reading', '3005ed8d6fc31c218cbfd49597fa1185')) as known(name, body)
  loop
    if (select md5(prosrc) from pg_proc
         where pronamespace = 'public'::regnamespace and proname = v_old.name) is distinct from v_old.body then
      raise exception 'Revisar %: cambió desde que se escribió esta migración', v_old.name;
    end if;
  end loop;
end;
$guard$;

-- 1. El plazo que se puede prometer ------------------------------------------------

create or replace function public.supplier_promise_days_internal(
  p_tenant_id uuid, p_supplier_id uuid, p_days_max integer default null
) returns table(lead_min smallint, lead_max smallint)
 language sql
 stable security definer
 set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  with span as (
    -- Con menos de tres llegadas no hay costumbre que valga.
    select case when days.orders >= 3 then days.typical end as typical,
           greatest(case when days.orders >= 3 then days.slowest end, p_days_max) as slowest,
           -- La pide también un cliente de la tienda, que no es del taller.
           (clock_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id))::date as today
      from public.supplier_days_internal(p_tenant_id, p_supplier_id) days
     where p_supplier_id is not null
  ), counted as (
    -- De días corridos a hábiles, con sus feriados, y dos días de holgura para
    -- alcanzar a pedirlo.
    select (select count(*) from generate_series(1, least(coalesce(span.typical, span.slowest), 120)) step
             where public.chile_business_day_internal(span.today + step))::smallint as soon,
           (select count(*) from generate_series(1, least(span.slowest + 2, 120)) step
             where public.chile_business_day_internal(span.today + step))::smallint as late
      from span
     where span.slowest is not null
  )
  select greatest(counted.soon, 1)::smallint, greatest(counted.late, counted.soon, 1)::smallint from counted
$function$;
comment on function public.supplier_promise_days_internal(uuid, uuid, integer) is
  'Días hábiles que se le pueden prometer a un cliente por algo de este proveedor: lo que ha demorado (supplier_days_internal) o el plazo que da la publicación. Sin datos, nada.';

-- 2. Qué pidió un cliente que se compra en AliExpress ----------------------------------

create or replace function public.aliexpress_reads_alone_internal(p_tenant_id uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select public.aliexpress_finds_mode_internal(p_tenant_id) <> 'off'
     and exists (select 1 from public.aliexpress_connections connection
                  where connection.tenant_id = p_tenant_id and connection.access_until > clock_timestamp())
$function$;
comment on function public.aliexpress_reads_alone_internal(uuid) is
  'Si el taller lee AliExpress por la vía oficial: su cuenta está conectada y la búsqueda prendida.';

create or replace function public.aliexpress_asked_on_web_internal(p_tenant_id uuid)
 returns table(product_id uuid, units integer)
 language sql
 stable security definer
 set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  select line.product_id, max(greatest(line.quantity_requested, 1))::integer
    from public.customer_quotes quote
    join public.customer_quote_offers offer on offer.quote_id = quote.id and offer.status = 'draft'
    join public.customer_quote_offer_lines line on line.offer_id = offer.id and line.availability = 'pending'
    join public.suppliers supplier on supplier.id = line.supplier_id and supplier.tenant_id = p_tenant_id
                                  and public.stock_cart_ali_internal(supplier.website, supplier.name)
   where quote.tenant_id = p_tenant_id and quote.status = 'confirming' and line.product_id is not null
     and quote.requested_at > clock_timestamp() - interval '30 days'
     and public.aliexpress_reads_alone_internal(p_tenant_id)
   group by line.product_id
$function$;
comment on function public.aliexpress_asked_on_web_internal(uuid) is
  'Lo que un cliente pidió cotizar en la web, sigue por confirmar y se compra en AliExpress.';

create or replace function public.aliexpress_same_thing_internal(p_tenant_id uuid, p_product_id uuid)
 returns table(item_id text, sku_id text, units integer)
 language sql
 stable security definer
 set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
  -- La que ya se compró, si trae el producto entero; y la misma en otras tiendas.
  select variant.item_id, variant.sku_id, max(variant.units)::integer
    from public.aliexpress_variants_internal(p_tenant_id) variant
   where variant.product_id = p_product_id and coalesce(variant.share, 1) >= 1
   group by variant.item_id, variant.sku_id
  union
  select found.item_id, found.sku_id, found.units
    from public.aliexpress_finds found
   where found.tenant_id = p_tenant_id and found.product_id = p_product_id and found.verdict = 'same'
$function$;
comment on function public.aliexpress_same_thing_internal(uuid, uuid) is
  'Las opciones de AliExpress que son este producto, con cuántas trae cada paquete.';

-- 3. La línea, con lo que cuesta hoy -------------------------------------------------

alter table public.customer_quote_offer_lines add column if not exists supplier_offer jsonb;
comment on column public.customer_quote_offer_lines.supplier_offer is
  'La publicación de AliExpress con que se calculó el costo (aliexpress_quote_offer_internal). Es del taller: no va en lo que ve el cliente.';

create or replace function public.customer_quote_price_ali_lines_internal(p_tenant_id uuid)
 returns integer
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_today date := (clock_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id))::date;
  v_line record;
  v_best record;
  v_days record;
  v_note text;
  v_done integer := 0;
begin
  for v_line in
    select line.id, line.product_id, line.supplier_id, line.staff_note, greatest(line.quantity_requested, 1) as quantity,
           price.gross, round(price.gross / public.catalog_tax_factor_v1(product.tax_rate)) as net,
           (select done.searched_at from public.aliexpress_searches done
             where done.tenant_id = p_tenant_id and done.product_id = line.product_id and done.error is null) as searched_at
      from public.aliexpress_asked_on_web_internal(p_tenant_id) web
      join public.customer_quote_offer_lines line on line.product_id = web.product_id and line.tenant_id = p_tenant_id
                                                 and line.availability = 'pending'
      join public.customer_quote_offers offer on offer.id = line.offer_id and offer.status = 'draft'
      join public.customer_quotes quote on quote.id = offer.quote_id and quote.status = 'confirming'
      join public.products product on product.id = line.product_id and product.tenant_id = p_tenant_id
     cross join lateral (select public.customer_quote_public_price_internal(product) as gross) price
     order by line.id
  loop
    -- Las compras de AliExpress se registran por todo lo que se pagó: sin IVA aparte y con el envío.
    select offers.*, paid.each as unit_cost into v_best
      from (select same.units as pack, public.aliexpress_quote_offer_internal(p_tenant_id, same.item_id, same.sku_id, same.units) as data
              from public.aliexpress_same_thing_internal(p_tenant_id, v_line.product_id) same) offers
     cross join lateral (select ceil(v_line.quantity / offers.pack::numeric) as packs) need
     cross join lateral (select (offers.data ->> 'pack_cost')::numeric / offers.pack
                                + (offers.data ->> 'shipping_cost')::numeric / v_line.quantity as each) paid
     where offers.data ->> 'state' = 'ok' and coalesce((offers.data ->> 'stock')::integer, need.packs) >= need.packs
     order by paid.each, offers.data ->> 'item_id', offers.data ->> 'sku_id'
     limit 1;
    if found then
      select * into v_days from public.supplier_promise_days_internal(
        p_tenant_id, v_line.supplier_id, (v_best.data ->> 'arrives_to')::date - v_today);
      v_note := 'AliExpress ' || to_char(v_today, 'DD-MM') || ': $'
        || replace(to_char(round(v_best.unit_cost), 'FM999,999,999'), ',', '.') || ' con envío'
        || case when v_best.pack > 1 then ', trae ' || v_best.pack else '' end
        || coalesce(' · ' || nullif(btrim(v_best.data ->> 'variant'), ''), '')
        || coalesce(' · ' || nullif(btrim(v_best.data ->> 'store'), ''), '')
        || coalesce(' ' || replace(v_best.data ->> 'rating', '.', ','), '')
        || coalesce(' · quedan ' || (v_best.data ->> 'stock'), '')
        || case when v_line.net > 0 then ' · a $' || replace(to_char(v_line.gross, 'FM999,999,999'), ',', '.') || ' deja '
             || case when v_line.net < round(v_best.unit_cost) then '-' else '' end || '$'
             || replace(to_char(abs(v_line.net - round(v_best.unit_cost)), 'FM999,999,999'), ',', '.') else '' end;
      update public.customer_quote_offer_lines line
         set unit_cost_net = round(v_best.unit_cost), supplier_offer = v_best.data,
             lead_days_min = coalesce(v_days.lead_min, line.lead_days_min), lead_days_max = coalesce(v_days.lead_max, line.lead_days_max),
             staff_note = case when coalesce(line.staff_note, '') = '' or line.staff_note like 'AliExpress __-__: %' then left(v_note, 1000) else line.staff_note end
       where line.id = v_line.id
         and (line.unit_cost_net is distinct from round(v_best.unit_cost) or line.supplier_offer is distinct from v_best.data
              or line.lead_days_max is distinct from coalesce(v_days.lead_max, line.lead_days_max));
      v_done := v_done + 1;
    elsif v_line.searched_at is not null then
      update public.customer_quote_offer_lines line
         set staff_note = 'AliExpress ' || to_char(v_line.searched_at at time zone public.workshop_time_zone_internal(p_tenant_id), 'DD-MM') || ': la misma no aparece'
       where line.id = v_line.id and coalesce(line.staff_note, '') = '';
    end if;
  end loop;
  return v_done;
end;
$function$;
comment on function public.customer_quote_price_ali_lines_internal(uuid) is
  'Pone en cada línea por confirmar lo que cuesta hoy en AliExpress, el plazo y lo que deja. No confirma nada ni toca lo que escribió una persona.';

create or replace function public.read_web_quotes_on_ali_v1()
 returns integer
 language plpgsql
 security definer
 set search_path to 'pg_catalog', 'public', 'pg_temp'
as $function$
declare
  v_tenant uuid;
  v_asked integer := 0;
begin
  for v_tenant in
    select distinct quote.tenant_id from public.customer_quotes quote
     where quote.status = 'confirming' and quote.requested_at > clock_timestamp() - interval '30 days'
  loop
    begin
      if exists (select 1 from public.aliexpress_asked_on_web_internal(v_tenant)) then
        perform public.customer_quote_price_ali_lines_internal(v_tenant);
        if exists (select 1 from public.aliexpress_asked_on_web_internal(v_tenant) web
                    where not exists (select 1 from public.aliexpress_searches done
                                       where done.tenant_id = v_tenant and done.product_id = web.product_id
                                         and done.searched_at > clock_timestamp() - interval '7 days'))
           and public.ask_aliexpress_search_internal(v_tenant) then
          v_asked := v_asked + 1;
        end if;
      end if;
    exception when others then
      raise warning 'web_quotes_on_ali tenant=% error=%', v_tenant, sqlerrm;
    end;
  end loop;
  return v_asked;
end;
$function$;
comment on function public.read_web_quotes_on_ali_v1() is
  'La pasada de las cotizaciones de la web que esperan un precio de AliExpress. Va en el reloj y no en la solicitud: al cliente no se le hace esperar una lectura ajena.';

-- 4. La oferta -----------------------------------------------------------------------

create or replace function public.customer_quote_prepare_offer_internal(p_quote_id uuid, p_actor_kind text, p_actor_id uuid, p_base_offer_id uuid DEFAULT NULL::uuid, p_quantities jsonb DEFAULT NULL::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_quote public.customer_quotes%rowtype;
  v_settings public.customer_quote_settings;
  v_offer_id uuid;
  v_offer_no smallint;
  v_line record;
  v_product public.products%rowtype;
  v_terms public.product_on_order_terms%rowtype;
  v_check public.supplier_availability_checks%rowtype;
  v_qty integer;
  v_available integer;
  v_supplier uuid;
  v_task record;
  v_confirmed integer := 0;
  v_pending integer := 0;
  v_line_no smallint := 0;
  v_fresh timestamptz;
  v_days record;
begin
  select * into v_quote from public.customer_quotes where id = p_quote_id for update;
  if not found then
    raise exception 'Quote not found' using errcode = 'P0002';
  end if;
  v_settings := public.customer_quote_settings_internal(v_quote.tenant_id);
  v_fresh := clock_timestamp() - make_interval(hours => v_settings.supplier_check_fresh_hours);

  -- Un borrador abierto se descarta: la oferta nueva parte de cero.
  update public.customer_quote_supplier_tasks t
     set status = 'cancelled', completed_at = clock_timestamp()
   where t.quote_id = p_quote_id and t.status = 'open';
  update public.customer_quote_offers o
     set status = 'cancelled'
   where o.quote_id = p_quote_id and o.status = 'draft';

  select coalesce(max(o.offer_no), 0) + 1 into v_offer_no
    from public.customer_quote_offers o where o.quote_id = p_quote_id;

  insert into public.customer_quote_offers (tenant_id, quote_id, offer_no, status, created_by)
  values (v_quote.tenant_id, p_quote_id, v_offer_no, 'draft', p_actor_id)
  returning id into v_offer_id;

  for v_line in
    select ql.id as quote_line_id, ql.product_id, ql.product_sku, ql.product_name,
           ql.quantity, ql.line_no,
           null::text as base_availability, null::integer as base_offered,
           null::numeric as base_price, null::smallint as base_lead_min,
           null::smallint as base_lead_max, null::uuid as base_supplier,
           null::numeric as base_cost, null::uuid as base_check,
           null::timestamptz as base_confirmed_at, null::text as base_customer_note
      from public.customer_quote_lines ql
     where ql.quote_id = p_quote_id and p_base_offer_id is null
    union all
    select bl.quote_line_id, bl.product_id, bl.product_sku, bl.product_name,
           case
             when p_quantities ? bl.line_no::text
               then greatest(0, least(99, (p_quantities ->> bl.line_no::text)::integer))
             else bl.quantity_offered
           end,
           bl.line_no,
           bl.availability, bl.quantity_offered, bl.unit_price, bl.lead_days_min,
           bl.lead_days_max, bl.supplier_id, bl.unit_cost_net, bl.supplier_check_id,
           bl.confirmed_at, bl.customer_note
      from public.customer_quote_offer_lines bl
     where bl.offer_id = p_base_offer_id
    order by line_no
  loop
    v_qty := v_line.quantity;
    if v_qty is null or v_qty <= 0 then
      continue;
    end if;
    v_line_no := v_line_no + 1;

    v_product := null;
    v_terms := null;
    v_check := null;
    v_available := 0;
    if v_line.product_id is not null then
      select * into v_product from public.products p
       where p.id = v_line.product_id and p.tenant_id = v_quote.tenant_id;
      select * into v_terms from public.product_on_order_terms t
       where t.product_id = v_line.product_id and t.is_active;
      v_available := coalesce(public.customer_quote_available_stock_internal(v_quote.tenant_id, v_line.product_id), 0);
    end if;
    v_supplier := coalesce(v_line.base_supplier, v_terms.supplier_id, v_product.supplier_id);

    -- Lo ya confirmado en la oferta base, si no sube y sigue fresco.
    if v_line.base_availability in ('in_stock', 'on_order')
       and v_qty <= v_line.base_offered
       and v_line.base_confirmed_at > v_fresh
       and (v_line.base_availability = 'on_order' or v_available >= v_qty) then
      insert into public.customer_quote_offer_lines (
        tenant_id, offer_id, quote_line_id, line_no, product_id, product_sku, product_name,
        quantity_requested, availability, quantity_offered, unit_price, tax_rate,
        lead_days_min, lead_days_max, supplier_id, unit_cost_net, supplier_check_id,
        customer_note, confirmed_at, confirmed_by_system
      ) values (
        v_quote.tenant_id, v_offer_id, v_line.quote_line_id, v_line_no, v_line.product_id,
        v_line.product_sku, v_line.product_name, v_qty, v_line.base_availability, v_qty,
        v_line.base_price, v_product.tax_rate, v_line.base_lead_min, v_line.base_lead_max,
        v_supplier, v_line.base_cost, v_line.base_check, v_line.base_customer_note,
        v_line.base_confirmed_at, true
      );
      v_confirmed := v_confirmed + 1;
      continue;
    end if;

    -- Lo que está en stock se confirma con el precio publicado.
    if v_product.id is not null and v_available >= v_qty then
      insert into public.customer_quote_offer_lines (
        tenant_id, offer_id, quote_line_id, line_no, product_id, product_sku, product_name,
        quantity_requested, availability, quantity_offered, unit_price, tax_rate,
        confirmed_at, confirmed_by_system
      ) values (
        v_quote.tenant_id, v_offer_id, v_line.quote_line_id, v_line_no, v_line.product_id,
        v_line.product_sku, v_line.product_name, v_qty, 'in_stock', v_qty,
        public.customer_quote_public_price_internal(v_product), v_product.tax_rate,
        clock_timestamp(), true
      );
      v_confirmed := v_confirmed + 1;
      continue;
    end if;

    -- Una revisión reciente del portal del proveedor que dice «available».
    if v_product.id is not null and v_supplier is not null and v_terms.product_id is not null then
      select c.* into v_check
        from public.supplier_availability_checks c
       where c.tenant_id = v_quote.tenant_id
         and c.product_id = v_product.id
         and c.supplier_id = v_supplier
         and c.status = 'available'
         and c.checked_at > v_fresh
         and (c.stock_quantity is null or c.stock_quantity >= v_qty)
       order by c.checked_at desc
       limit 1;
    end if;

    if v_check.id is not null
       and public.customer_quote_public_price_internal(v_product) > 0 then
      insert into public.customer_quote_offer_lines (
        tenant_id, offer_id, quote_line_id, line_no, product_id, product_sku, product_name,
        quantity_requested, availability, quantity_offered, unit_price, tax_rate,
        lead_days_min, lead_days_max, supplier_id, unit_cost_net, supplier_check_id,
        confirmed_at, confirmed_by_system
      ) values (
        v_quote.tenant_id, v_offer_id, v_line.quote_line_id, v_line_no, v_line.product_id,
        v_line.product_sku, v_line.product_name, v_qty, 'on_order', v_qty,
        public.customer_quote_public_price_internal(v_product), v_product.tax_rate,
        v_terms.lead_days_min, v_terms.lead_days_max, v_supplier, v_check.price_net, v_check.id,
        clock_timestamp(), true
      );
      v_confirmed := v_confirmed + 1;
    else
      -- Sin plazo acordado, el que ese proveedor cumple de verdad (20261230040000).
      select * into v_days from public.supplier_promise_days_internal(v_quote.tenant_id, v_supplier);
      insert into public.customer_quote_offer_lines (
        tenant_id, offer_id, quote_line_id, line_no, product_id, product_sku, product_name,
        quantity_requested, tax_rate, lead_days_min, lead_days_max, supplier_id
      ) values (
        v_quote.tenant_id, v_offer_id, v_line.quote_line_id, v_line_no, v_line.product_id,
        v_line.product_sku, v_line.product_name, v_qty, v_product.tax_rate,
        case when v_terms.lead_days_min is not null then v_terms.lead_days_min else v_days.lead_min end,
        case when v_terms.lead_days_min is not null then v_terms.lead_days_max else v_days.lead_max end,
        v_supplier
      );
      v_pending := v_pending + 1;
    end if;
  end loop;

  -- Una tarea por proveedor con el mensaje para su vendedor.
  for v_task in
    select l.supplier_id,
           string_agg(
             '- ' || l.quantity_requested || ' × ' || l.product_name
               || coalesce(' (código ' || nullif(btrim(coalesce(p.supplier_code, p.supplier_reference, '')), '') || ')', ''),
             E'\n' order by l.line_no
           ) as lines
      from public.customer_quote_offer_lines l
      left join public.products p on p.id = l.product_id
     where l.offer_id = v_offer_id and l.availability = 'pending'
       -- A AliExpress no se le escribe: se lee.
       and not (public.aliexpress_reads_alone_internal(v_quote.tenant_id)
                and exists (select 1 from public.suppliers s
                             where s.id = l.supplier_id and public.stock_cart_ali_internal(s.website, s.name)))
     group by l.supplier_id
  loop
    insert into public.customer_quote_supplier_tasks (
      tenant_id, quote_id, offer_id, supplier_id, due_at, message_draft
    ) values (
      v_quote.tenant_id, p_quote_id, v_offer_id, v_task.supplier_id,
      clock_timestamp() + make_interval(hours => v_settings.supplier_task_due_hours),
      'Hola, necesito confirmar disponibilidad, precio y plazo de:' || E'\n'
        || v_task.lines || E'\n' || 'Gracias.'
    );
  end loop;

  update public.customer_quotes q
     set status = 'confirming',
         expires_at = null,
         updated_at = clock_timestamp(),
         version = q.version + 1
   where q.id = p_quote_id;

  perform public.customer_quote_log_internal(
    p_quote_id, 'offer_prepared', p_actor_kind, p_actor_id, 'system', v_offer_id, null,
    jsonb_build_object('offer_no', v_offer_no, 'confirmed', v_confirmed, 'pending', v_pending,
                       'base_offer_id', p_base_offer_id)
  );
  if v_pending > 0 then
    perform public.customer_quote_log_internal(
      p_quote_id, 'supplier_task_opened', 'system', null, 'system', v_offer_id, null,
      jsonb_build_object(
        'tasks', (select count(*) from public.customer_quote_supplier_tasks t
                   where t.offer_id = v_offer_id and t.status = 'open')
      )
    );
  end if;

  return v_offer_id;
end;
$function$;

-- 5. Qué se busca y qué precio se lee cada día ------------------------------------------

create or replace function public.aliexpress_search_list_internal(p_tenant_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
  with ali as materialized (
    select s.id from public.suppliers s
     where s.tenant_id = p_tenant_id and s.is_active and public.stock_cart_ali_internal(s.website, s.name)
  ), wanted as (
    select n.need_key, (n.buy ->> 'product_id')::uuid as product_id, greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) as units
      from public.stock_needs_now_internal(p_tenant_id) n
     where greatest(coalesce(n.suggest, 0), coalesce(n.topup, 0)) > 0 and (n.buy ->> 'supplier_id')::uuid in (select id from ali)
    union all
    select line.need_key, line.product_id, line.quantity
      from public.stock_cart_open_internal(p_tenant_id) line
     where line.kind = 'need' and line.quantity > 0 and line.product_id is not null and line.supplier_id in (select id from ali)
  ), asked as materialized (
    -- Lo que un cliente pidió cotizar en la web va primero, aunque el taller no lo tenga por reponer.
    select web.product_id, web.units from public.aliexpress_asked_on_web_internal(p_tenant_id) web
  ), things as (
    select every.product_id, min(every.need_key) as need_key, max(every.units)::integer as units, bool_or(every.asked) as asked
      from (select wanted.product_id, wanted.need_key, wanted.units, false as asked from wanted
            union all
            select asked.product_id, (select member.need_key from public.stock_need_products member
                                       where member.tenant_id = p_tenant_id and member.product_id = asked.product_id), asked.units, true
              from asked) every
     group by every.product_id
  ), variants as materialized (
    select v.* from public.aliexpress_variants_internal(p_tenant_id) v
  ), usual as (
    select distinct on (v.product_id) v.product_id, v.item_id, v.sku_id, v.units, v.share, q.title, q.variant, q.photo_url, q.price, q.properties,
           q.state = 'ok' and q.read_at > clock_timestamp() - interval '3 days' as buyable
      from variants v
      join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = v.item_id and q.sku_id = v.sku_id and q.title is not null
     order by v.product_id, (q.state = 'ok') desc, q.price / v.units, v.turn
  )
  select coalesce(jsonb_agg(thing.data order by thing.asked desc, thing.stake desc), '[]'::jsonb)
    from (
      select things.asked, product.cost * things.units as stake, jsonb_strip_nulls(jsonb_build_object(
               'product_id', product.id, 'need', coalesce(need.need_key, 'web'), 'label', need.label, 'name', product.name, 'units', things.units,
               -- Cómo se cuenta: por par, por juego, por caja o de a una.
               'count', case when need.need_key ~ '^(pastillas|patines):' then 'par'
                             when coalesce(usual.share, 1) < 1 then 'juego'
                             when need.by_eye and box.contents > 1 then 'caja de ' || box.contents
                             else 'unidad' end,
               'item_id', usual.item_id, 'title', usual.title, 'variant', usual.variant, 'pack', usual.units, 'price', usual.price,
               'buyable', usual.buyable,
               'photo', coalesce(usual.photo_url, nullif(product.image_url_optimized, ''), product.image_url),
               'properties', usual.properties,
               'known', (select jsonb_agg(distinct jsonb_build_object('item_id', v.item_id, 'sku_id', v.sku_id))
                           from variants v where v.need_key = need.need_key),
               'judged', (select jsonb_agg(distinct jsonb_build_object('item_id', f.item_id, 'seen', f.seen))
                            from public.aliexpress_finds f where f.tenant_id = p_tenant_id and f.product_id = product.id))) as data
        from things
        join public.products product on product.id = things.product_id and product.tenant_id = p_tenant_id and product.is_active
        left join public.stock_needs need on need.tenant_id = p_tenant_id and need.need_key = things.need_key
        left join public.stock_need_products member on member.tenant_id = p_tenant_id and member.product_id = product.id
        cross join lateral (select public.stock_need_contents_internal(product.name, coalesce(member.bought_cost, product.cost)) as contents) box
        left join usual on usual.product_id = product.id
        left join public.aliexpress_searches done on done.tenant_id = p_tenant_id and done.product_id = product.id
       where coalesce(usual.photo_url, nullif(product.image_url_optimized, ''), product.image_url) is not null
         and (things.asked or need.need_key is not null)
         and (done.searched_at is null
              or done.searched_at < clock_timestamp() - interval '7 days'
              or done.searched_at < clock_timestamp() - interval '20 hours' and (done.error is not null or not coalesce(usual.buyable, false)))
       order by things.asked desc, product.cost * things.units desc
       limit 6) thing
$function$;

create or replace function public.aliexpress_reading_list_internal(p_tenant_id uuid, p_orders_only boolean DEFAULT false)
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
            -- De lo mismo en otras tiendas, las cuatro que salen menos.
            select found.item_id, found.sku_id, found.units, found.wanted, 4
              from (select f.item_id, f.sku_id, f.units, w.units as wanted,
                           row_number() over (partition by f.product_id
                                              order by q.price * ceil(w.units / f.units::numeric) nulls last, f.judged_at desc, f.item_id, f.sku_id) as place
                      from wanted w
                      join public.stock_need_products member on member.tenant_id = p_tenant_id and member.need_key = w.need_key
                      join public.aliexpress_finds f on f.tenant_id = p_tenant_id and f.product_id = member.product_id and f.verdict = 'same'
                      left join public.aliexpress_quotes q on q.tenant_id = p_tenant_id and q.item_id = f.item_id and q.sku_id = f.sku_id
                     where public.aliexpress_finds_mode_internal(p_tenant_id) <> 'off' and coalesce(q.state, 'ok') <> 'item_gone') found
             where found.place <= 4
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
                            from (select * from variants order by turn, item_id, sku_id limit 60) v), '[]'::jsonb),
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

-- 6. Al terminar de leer ----------------------------------------------------------------

create or replace function public.save_aliexpress_search(p_tenant_id uuid, p_run uuid, p_product_id uuid, p_looked integer, p_finds jsonb, p_quotes jsonb, p_model text, p_error text, p_finished boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  perform 1 from public.aliexpress_reads reading
    where reading.tenant_id = p_tenant_id and reading.search_run_id = p_run for update;
  if not found then
    return false;
  end if;
  if p_product_id is not null and exists (
       select 1 from public.products product where product.id = p_product_id and product.tenant_id = p_tenant_id) then
    insert into public.aliexpress_searches as done (tenant_id, product_id, looked, error)
    values (p_tenant_id, p_product_id, coalesce(p_looked, 0), left(p_error, 120))
    on conflict (tenant_id, product_id) do update
      set searched_at = clock_timestamp(), looked = excluded.looked, error = excluded.error;
    -- De una publicación que cambió vale sólo lo que se acaba de ver.
    delete from public.aliexpress_finds old
     using jsonb_to_recordset(coalesce(p_finds, '[]'::jsonb)) as fresh(item_id text)
     where old.tenant_id = p_tenant_id and old.product_id = p_product_id and old.item_id = fresh.item_id;
    insert into public.aliexpress_finds (tenant_id, product_id, item_id, sku_id, verdict, units, differs, reviews, sold, seen, model)
    select p_tenant_id, p_product_id, f.item_id, coalesce(f.sku_id, ''), f.verdict, coalesce(f.units, 1), left(f.differs, 40), f.reviews, f.sold,
           left(f.seen, 64), left(p_model, 80)
      from jsonb_to_recordset(coalesce(p_finds, '[]'::jsonb)) as f(
        item_id text, sku_id text, verdict text, units integer, differs text, reviews integer, sold integer, seen text)
     where f.item_id is not null and f.seen is not null
    on conflict do nothing;
    perform public.keep_aliexpress_quotes_internal(p_tenant_id, p_quotes);
  end if;
  if p_finished then
    update public.aliexpress_reads reading
       set search_finished_at = clock_timestamp(), search_run_id = null, search_error = left(p_error, 120)
     where reading.tenant_id = p_tenant_id;
    begin
      perform public.customer_quote_price_ali_lines_internal(p_tenant_id);
    exception when others then
      raise warning 'customer_quote_ali tenant=% error=%', p_tenant_id, sqlerrm;
    end;
  end if;
  return true;
end;
$function$;

create or replace function public.store_aliexpress_reading(p_tenant_id uuid, p_run uuid, p_quotes jsonb, p_orders jsonb, p_finished boolean, p_error text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
  if coalesce(auth.jwt() ->> 'role', auth.role(), '') <> 'service_role' then
    raise exception 'aliexpress_requires_service_role' using errcode = '42501';
  end if;
  perform 1 from public.aliexpress_reads reading
    where reading.tenant_id = p_tenant_id and reading.run_id = p_run for update;
  if not found then
    return false;
  end if;
  perform public.keep_aliexpress_quotes_internal(p_tenant_id, p_quotes);
  insert into public.aliexpress_orders as known (
    tenant_id, order_id, status, logistics_status, created_text, paid_text, currency, total, store, store_id, lines, packages, read_at, error,
    noted_by, family_at)
  select p_tenant_id, o.order_id, left(o.status, 60), left(o.logistics_status, 60), left(o.created_text, 40), left(o.paid_text, 80),
         o.currency, o.total, left(o.store, 200), left(o.store_id, 40), coalesce(o.lines, '[]'::jsonb), coalesce(o.packages, '[]'::jsonb),
         case when o.error is null then clock_timestamp() end, left(o.error, 120),
         case when o.neighbour then 'neighbour' else 'purchase' end, case when o.family then clock_timestamp() end
    from jsonb_to_recordset(coalesce(p_orders, '[]'::jsonb)) as o(
      order_id text, status text, logistics_status text, created_text text, paid_text text, currency text, total numeric,
      store text, store_id text, lines jsonb, packages jsonb, error text, neighbour boolean, family boolean)
   where o.order_id is not null
  on conflict (tenant_id, order_id) do update
     set status = coalesce(excluded.status, known.status), logistics_status = coalesce(excluded.logistics_status, known.logistics_status),
         created_text = coalesce(excluded.created_text, known.created_text), paid_text = coalesce(excluded.paid_text, known.paid_text),
         currency = coalesce(excluded.currency, known.currency), total = coalesce(excluded.total, known.total),
         store = coalesce(excluded.store, known.store), store_id = coalesce(excluded.store_id, known.store_id),
         -- La foto y la variante se leen una vez.
         lines = case when excluded.error is not null then known.lines else coalesce((
                   select jsonb_agg(coalesce((select old.value from jsonb_array_elements(known.lines) old
                                               where old.value ->> 'item_id' is not distinct from line.value ->> 'item_id'
                                                 and old.value ->> 'sku_id' is not distinct from line.value ->> 'sku_id' limit 1), '{}'::jsonb)
                                    || jsonb_strip_nulls(line.value) order by line.ordinality)
                     from jsonb_array_elements(excluded.lines) with ordinality line), '[]'::jsonb) end,
         packages = case when excluded.error is null then excluded.packages else known.packages end,
         read_at = coalesce(excluded.read_at, known.read_at), error = excluded.error, family_at = coalesce(excluded.family_at, known.family_at);
  if p_finished then
    update public.aliexpress_reads reading
       set finished_at = clock_timestamp(), run_id = null, error = left(p_error, 120)
     where reading.tenant_id = p_tenant_id;
    begin
      perform public.aliexpress_purchases_settle_internal(p_tenant_id);
    exception when others then
      -- Lo leído ya quedó: la pasada de los diez minutos lo vuelve a intentar.
      raise warning 'aliexpress_purchases tenant=% error=%', p_tenant_id, sqlerrm;
    end;
    begin
      perform public.customer_quote_price_ali_lines_internal(p_tenant_id);
    exception when others then
      raise warning 'customer_quote_ali tenant=% error=%', p_tenant_id, sqlerrm;
    end;
    begin
      perform public.ask_aliexpress_search_internal(p_tenant_id);
    exception when others then
      raise warning 'aliexpress_search tenant=% error=%', p_tenant_id, sqlerrm;
    end;
  end if;
  return true;
end;
$function$;

-- 7. Permisos -------------------------------------------------------------------------

revoke all on function public.supplier_promise_days_internal(uuid, uuid, integer) from public, anon, authenticated, service_role;
revoke all on function public.aliexpress_reads_alone_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.aliexpress_asked_on_web_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.aliexpress_same_thing_internal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.customer_quote_price_ali_lines_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.read_web_quotes_on_ali_v1() from public, anon, authenticated, service_role;

-- El reloj de las cotizaciones ya pasaba cada 15 minutos.
do $clock$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is not null then
    perform cron.schedule('vinabike_expire_customer_quote_offers', '7,22,37,52 * * * *',
      'select public.expire_customer_quote_offers_v1(); select public.read_web_quotes_on_ali_v1();');
  end if;
end;
$clock$;

-- 8. Lo que ya estaba esperando --------------------------------------------------------

with waiting as (
  select line.id, days.lead_min, days.lead_max
    from public.customer_quotes quote
    join public.customer_quote_offers offer on offer.quote_id = quote.id and offer.status = 'draft'
    join public.customer_quote_offer_lines line on line.offer_id = offer.id and line.availability = 'pending' and line.lead_days_min is null
   cross join lateral public.supplier_promise_days_internal(quote.tenant_id, line.supplier_id) days
   where quote.status = 'confirming' and line.supplier_id is not null
)
update public.customer_quote_offer_lines line
   set lead_days_min = waiting.lead_min, lead_days_max = waiting.lead_max
  from waiting where waiting.id = line.id;

update public.customer_quote_supplier_tasks task
   set status = 'cancelled', completed_at = clock_timestamp()
  from public.suppliers supplier
 where task.status = 'open' and supplier.id = task.supplier_id
   and public.stock_cart_ali_internal(supplier.website, supplier.name)
   and public.aliexpress_reads_alone_internal(task.tenant_id);

commit;
