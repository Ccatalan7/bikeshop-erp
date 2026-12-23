-- El precio aproximado de lo que se pide cambiar es el del medio, no el del más usado (2026-12-23, R-183).
--
-- Comparado con lo cobrado en un año, el más usado erraba el doble: unos pedales ≈ $30.000 (se cobran a
-- $15.000), un juego de dirección ≈ $800 (un espaciador; $11.500), una tija ≈ $18.000 ($6.000), una manilla de
-- cambio ≈ $2.800 ($18.500). El del medio, contando cuántas veces se puso cada uno, baja el error de $15.000 a
-- $4.000 en pedales, de $10.700 a $6.500 en manillas y de $8.000 a $4.000 en cambios traseros.
begin;
set local lock_timeout = '5s';
create or replace function public.asked_offer_internal(p_tenant uuid, p_key text, p_kind text, p_said text, p_search text, p_bike_id uuid, p_side text, p_quantity numeric, p_job_id uuid)
returns jsonb language sql stable set search_path to 'pg_catalog', 'public', 'pg_temp' as $$
  select coalesce((
    select jsonb_build_object('best', jsonb_build_object('product_id', p.id, 'name', btrim(regexp_replace(p.name, '\s+', ' ', 'g')), 'price', p.price, 'service', true))
      from public.quick_review_interventions v
      join public.products p on p.id = v.service_product_id and p.tenant_id = v.tenant_id and p.is_active and p.price > 0
     where v.tenant_id = p_tenant and v.intervention = public.asked_intervention_internal(p_key, p_kind, p_said)), (
    with found as materialized (
      select o.*, coalesce(case p_side when 'front' then o.name ~* 'traser' and o.name !~* 'delanter'
                                       when 'rear' then o.name ~* 'delanter' and o.name !~* 'traser' end, false) as other_wheel
        from public.job_part_options_internal(p_tenant, p_key, p_search, p_bike_id, p_side, p_quantity, p_job_id, true) o
       where p_kind = 'change' and not o.service
         -- «Cambio de frenos» o «de transmisión» no tiene un precio: es elegir qué se pone. Una horquilla va de
         -- $90.000 a $550.000, y a veces la trae el cliente.
         and p_key not in ('brake:brakes', 'drivetrain:drivetrain', 'accessory:accessories', 'brake_cables:brakes', 'cables:shifting', 'fork:suspension')
    )
    select case when (top.answer->>'offer')::boolean and top.stock >= greatest(p_quantity, 1)
                then jsonb_build_object('best', jsonb_build_object('product_id', top.product_id, 'name', top.name, 'price', top.price, 'stock', top.stock, 'service', false, 'offer', true))
                when top.answer is not null then jsonb_build_object('about', top.price)
                -- El del medio entre los que se pusieron en un año. Si nadie ha puesto ninguno y no se sabe si
                -- calza, no hay con qué decir un precio.
                else jsonb_build_object('about', coalesce((
                  select mid.price
                    from (select f.price, sum(f.used) over (order by f.price, f.product_id) as so_far, sum(f.used) over () as uses
                            from found f where f.used > 0 and f.fits is not distinct from top.fits and not f.other_wheel) mid
                   where mid.so_far * 2 >= mid.uses order by mid.so_far limit 1), case when top.fits then top.price end)) end
      from found top order by top.place limit 1))
$$;
commit;
