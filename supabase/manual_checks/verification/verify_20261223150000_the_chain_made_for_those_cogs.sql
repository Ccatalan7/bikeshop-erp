-- Sólo lectura, después de 20261223150000. En cada bici de ocho piñones, si en la bodega hay una
-- cadena declarada para ocho, ésa es la primera.
with bikes as (
  select bike.id, bike.tenant_id from public.bikes bike
    join public.bike_profiles profile on profile.bike_id = bike.id and profile.tenant_id = bike.tenant_id
   where bike.tenant_id = '5443b130-cc28-45af-a420-cd500b288890' and profile.technical_profile#>>'{values,drivetrainConfig}' ~ 'x8$'
   order by bike.created_at desc limit 5
), offers as (
  select bikes.id, o.place, o.stock, exists (select from jsonb_array_elements(o.answer->'checks') x where x->>'check' = 'cogs' and x#>'{part,v}' ? '8') as made
    from bikes cross join lateral public.job_part_options_internal(bikes.tenant_id, 'chain:chain', null, bikes.id, 'none', 1, null) o
)
select 1 / (case when
    pg_get_functiondef('public.job_part_options_internal(uuid,text,text,uuid,text,numeric,uuid)'::regprocedure) ~ 'counted\.made_for desc, counted\.used desc'
    and not exists (select from offers first where first.place = 1 and not first.made
                       and exists (select from offers o where o.id = first.id and o.made and o.stock > 0))
  then 1 else 0 end) as la_de_esos_pinones_primero;
