-- Un repuesto sin elegir cuesta lo mismo en «Lo que pidió» y en los tres presupuestos (2026-12-23, R-183).
--
-- 1. Los presupuestos seguían con el precio del más usado; ahora los dos usan el del medio
--    (`part_offer_internal`), que en neumáticos, cámaras y piñones también se acerca más a lo cobrado.
-- 2. En «algo más barato», el asistente no sumaba el enrayado de una llanta nueva: la regla que junta
--    «reponer rayos y centrado» en un solo centrado miraba también la llanta.
begin;
set local lock_timeout = '5s';

create or replace function public.part_offer_internal(p_tenant uuid, p_key text, p_search text, p_bike_id uuid, p_side text, p_quantity numeric, p_job_id uuid, p_change boolean default false)
returns jsonb language sql stable set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  with found as materialized (
    select o.*, coalesce(case p_side when 'front' then o.name ~* 'traser' and o.name !~* 'delanter'
                                     when 'rear' then o.name ~* 'delanter' and o.name !~* 'traser' end, false) as other_wheel
      from public.job_part_options_internal(p_tenant, p_key, p_search, p_bike_id, p_side, p_quantity, p_job_id, p_change) o
     where not o.service
  )
  select case when (top.answer->>'offer')::boolean and top.stock >= greatest(p_quantity, 1)
              then jsonb_build_object('best', jsonb_build_object('product_id', top.product_id, 'name', top.name, 'price', top.price, 'stock', top.stock, 'service', false, 'offer', true))
              when top.answer is not null then jsonb_build_object('about', top.price)
              -- El del medio entre los que se pusieron en un año. Si es un pedido, nadie ha puesto ninguno y no
              -- se sabe si calza, no hay con qué decir un precio.
              else jsonb_build_object('about', coalesce((
                select mid.price
                  from (select f.price, sum(f.used) over (order by f.price, f.product_id) as so_far, sum(f.used) over () as uses
                          from found f where f.used > 0 and f.fits is not distinct from top.fits and not f.other_wheel) mid
                 where mid.so_far * 2 >= mid.uses order by mid.so_far limit 1), case when top.fits or not p_change then top.price end)) end
    from found top order by top.place limit 1
$$;

create or replace function public.asked_offer_internal(p_tenant uuid, p_key text, p_kind text, p_said text, p_search text, p_bike_id uuid, p_side text, p_quantity numeric, p_job_id uuid)
returns jsonb language sql stable set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select coalesce((
    select jsonb_build_object('best', jsonb_build_object('product_id', p.id, 'name', btrim(regexp_replace(p.name, '\s+', ' ', 'g')), 'price', p.price, 'service', true))
      from public.quick_review_interventions v
      join public.products p on p.id = v.service_product_id and p.tenant_id = v.tenant_id and p.is_active and p.price > 0
     where v.tenant_id = p_tenant and v.intervention = public.asked_intervention_internal(p_key, p_kind, p_said)),
    -- «Cambio de frenos» o «de transmisión» no tiene un precio: es elegir qué se pone. Una horquilla va de
    -- $90.000 a $550.000, y a veces la trae el cliente.
    case when p_kind = 'change' and p_key not in ('brake:brakes', 'drivetrain:drivetrain', 'accessory:accessories', 'brake_cables:brakes', 'cables:shifting', 'fork:suspension')
         then public.part_offer_internal(p_tenant, p_key, p_search, p_bike_id, p_side, p_quantity, p_job_id, true) end)
$$;

do $quotes$
declare
  works text := pg_get_functiondef((select oid from pg_proc where pronamespace = 'public'::regnamespace and proname = 'job_quote_works_internal'));
  quote text := pg_get_functiondef((select oid from pg_proc where pronamespace = 'public'::regnamespace and proname = 'quick_review_to_quote_v1'));
  works_price constant text := $a$    left join lateral (select o.price + case$a$;
  works_from constant text := $a$ as price from public.job_part_options_internal(p_tenant, item->>'key', item#>>'{required_part,search}', planned.bike_id, item->>'side', 1, p_job_id) o
                        where jsonb_typeof(item->'required_part') = 'object' order by o.place limit 1) guess on true$a$;
  works_once constant text := $a$other.key = 'wheel:truing' and$a$;
  works_asks constant text := $a$coalesce(a->>'side', 'none') as side, rule.covers
      from planned cross join lateral jsonb_array_elements(planned.proposal->'asks') a$a$;
  quote_at constant text := $a$        select o.price from public.job_part_options_internal(tenant,item->>'key',item#>>'{required_part,search}',(proposal->>'bike_id')::uuid,item->>'side',1,(proposal->>'job_id')::uuid) o
         where jsonb_typeof(item->'required_part') = 'object' and not item ? 'product_id'
         order by o.place limit 1) guess on true));$a$;
  price constant text := $b$coalesce(o.offer#>>'{best,price}', o.offer->>'about')::numeric$b$;
begin
  if strpos(works, 'part_offer_internal') > 0 then return; end if;
  if cardinality(string_to_array(works, works_price)) <> 2 or cardinality(string_to_array(works, works_from)) <> 2
     or cardinality(string_to_array(works, works_once)) <> 2 or cardinality(string_to_array(works, works_asks)) <> 2
     or cardinality(string_to_array(quote, quote_at)) <> 2 then
    raise exception 'Revisar la definición actual de los tres presupuestos';
  end if;
  works := replace(works, works_asks, $b$coalesce(a->>'side', 'none') as side, a->>'kind' as kind, rule.covers
      from planned cross join lateral jsonb_array_elements(planned.proposal->'asks') a$b$);
  execute replace(replace(replace(works, works_price, '    left join lateral (select ' || price || ' + case'),
    works_from, $b$ as price from (select public.part_offer_internal(p_tenant, item->>'key', item#>>'{required_part,search}', planned.bike_id, item->>'side', 1, p_job_id) as offer) o
                        where jsonb_typeof(item->'required_part') = 'object') guess on true$b$),
    works_once, $b$other.key = 'wheel:truing' and other.kind <> 'change' and$b$);
  execute replace(quote, quote_at, '        select ' || price || $b$ as price
          from (select public.part_offer_internal(tenant,item->>'key',item#>>'{required_part,search}',(proposal->>'bike_id')::uuid,item->>'side',1,(proposal->>'job_id')::uuid) as offer) o
         where jsonb_typeof(item->'required_part') = 'object' and not item ? 'product_id') guess on true));$b$);
end
$quotes$;

revoke all on function public.part_offer_internal(uuid, text, text, uuid, text, numeric, uuid, boolean) from public, anon, authenticated, service_role;
commit;
