-- Con qué se compara el precio de otro taller (2026-12-16).
--
-- Un taller cobra «ajuste de frenos, $8.000» por los dos y éste cobra por cada
-- uno: en la lista va la mitad, y sin decirlo el enlace muestra otra cifra. La
-- nota dice de dónde sale: «$8.000 los dos frenos».

begin;

set local lock_timeout = '5s';

alter table public.service_market_prices add column if not exists note text;

do $do$
begin
  if not exists (select 1 from pg_constraint where conname = 'service_market_prices_note' and conrelid = 'public.service_market_prices'::regclass) then
    alter table public.service_market_prices add constraint service_market_prices_note check (note is null or length(note) <= 80);
  end if;
end;
$do$;

create or replace function public.service_prices_now_internal(p_tenant_id uuid)
returns table (product_id uuid, name text, sku text, price numeric, on_web boolean, per_month numeric, charged numeric,
  times integer, above integer, below integer, market jsonb, market_price numeric, proposal jsonb, gain numeric, changed jsonb)
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  with today as (
    select (clock_timestamp() at time zone public.workshop_time_zone_internal(p_tenant_id))::date as d
  ), services as (
    select p.id, p.name, p.sku, p.price, coalesce(p.show_on_website and p.is_published, false) as on_web
      from public.products p
     where p.tenant_id = p_tenant_id and p.is_service and p.is_active and p.merged_into_product_id is null
  ), lines as (
    select s.id, s.price, (item.value->>'quantity')::numeric as quantity, (item.value->>'unit_price')::numeric as unit_price
      from today
      join public.sales_invoices i on i.tenant_id = p_tenant_id and i.date >= today.d - 183 and i.voided_at is null
       and coalesce(i.status, '') not in ('cancelled', 'draft', 'void', 'voided')
      cross join lateral jsonb_array_elements(case when jsonb_typeof(i.items) = 'array' then i.items else '[]'::jsonb end) item
      join services s on s.id::text = item.value->>'product_id'
     where coalesce(item.value->>'quantity', '') ~ '^\d+(\.\d+)?$' and coalesce(item.value->>'unit_price', '') ~ '^\d+(\.\d+)?$'
  ), used as (
    select l.id, round(sum(l.quantity) / 6.0, 1) as per_month, round(sum(l.quantity * l.unit_price) / nullif(sum(l.quantity), 0)) as charged,
           count(*)::integer as times, (count(*) filter (where l.unit_price > l.price))::integer as above,
           (count(*) filter (where l.unit_price < l.price))::integer as below
      from lines l where l.quantity > 0 and l.unit_price > 0 group by l.id
  ), others as (
    select m.product_id as id, round(percentile_cont(0.5) within group (order by m.price)::numeric) as middle,
           jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', m.id, 'source', m.source, 'place', m.place, 'price', m.price,
             'url', m.url, 'read_on', m.read_on, 'note', m.note)) order by m.price, m.source) as list
      from public.service_market_prices m where m.tenant_id = p_tenant_id group by m.product_id
  )
  select s.id, s.name, s.sku, s.price, s.on_web, coalesce(u.per_month, 0), u.charged, coalesce(u.times, 0), coalesce(u.above, 0),
         coalesce(u.below, 0), coalesce(o.list, '[]'::jsonb), o.middle,
         case when a.id is not null then jsonb_build_object('id', a.id, 'price', a.price, 'reason', a.reason, 'created_at', a.created_at) end,
         case when a.price > s.price then
                greatest(round((a.price - greatest(u.charged, s.price)) * coalesce(u.per_month, 0), -2), 0)
              when a.price < s.price then round((a.price - s.price) * coalesce(u.per_month, 0), -2) end,
         last.changed
    from services s
    left join used u on u.id = s.id
    left join others o on o.id = s.id
    left join public.service_price_proposals a on a.tenant_id = p_tenant_id and a.product_id = s.id and a.state = 'open'
      and a.price is distinct from s.price
    left join lateral (
      select jsonb_build_object('from', c.old_price, 'at', c.changed_at) as changed
        from public.product_price_changes c
       where c.tenant_id = p_tenant_id and c.product_id = s.id and c.new_price = s.price
       order by c.changed_at desc, c.id desc limit 1
    ) last on true
   where a.id is not null or o.id is not null or u.per_month >= 1
$function$;

create or replace function public.service_market_prices_add_v1(p_source text, p_prices jsonb,
  p_place text default null, p_url text default null)
returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_tenant uuid := public.user_tenant_id();
  v_given integer;
  v_saved integer;
begin
  if v_tenant is null or not public.messaging_is_staff_in_tenant(v_tenant) then
    raise exception 'service_prices_forbidden' using errcode = '42501';
  end if;
  if jsonb_typeof(p_prices) is distinct from 'array' or jsonb_array_length(p_prices) not between 1 and 100 then
    raise exception 'service_prices_invalid' using errcode = '22023';
  end if;
  select count(distinct g.product_id) into v_given from jsonb_to_recordset(p_prices) g(product_id uuid, price numeric);
  insert into public.service_market_prices as m (tenant_id, product_id, source, place, price, note, url, read_on, actor)
  select distinct on (g.product_id) v_tenant, p.id, btrim(p_source), nullif(btrim(p_place), ''), g.price, nullif(btrim(g.note), ''),
         nullif(btrim(p_url), ''),
         (clock_timestamp() at time zone public.workshop_time_zone_internal(v_tenant))::date, auth.uid()
    from jsonb_to_recordset(p_prices) g(product_id uuid, price numeric, note text)
    join public.products p on p.tenant_id = v_tenant and p.id = g.product_id and p.is_service
   order by g.product_id
  on conflict (tenant_id, product_id, lower(source), lower(coalesce(place, ''))) do update
     set price = excluded.price, note = excluded.note, url = coalesce(excluded.url, m.url), read_on = excluded.read_on, actor = excluded.actor;
  get diagnostics v_saved = row_count;
  if v_saved <> v_given then
    raise exception 'service_prices_unknown' using errcode = '22023';
  end if;
  return v_saved;
end;
$function$;

revoke all on function public.service_prices_now_internal(uuid) from public, anon, authenticated, service_role;
revoke all on function public.service_market_prices_add_v1(text, jsonb, text, text) from public, anon, authenticated, service_role;
grant execute on function public.service_market_prices_add_v1(text, jsonb, text, text) to authenticated;

commit;
