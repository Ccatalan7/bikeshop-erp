-- Sólo lectura, después de 20261223060000. Nadie puede llamar estas funciones: el cálculo se
-- comprueba desde el dueño de la base, y los permisos por el catálogo.
with fits as (
  select p.oid, p.oid::regprocedure::text as name from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and (p.proname like 'fit\_%\_internal' or p.proname = 'product_fit_facts_internal')
), wheel as (
  select '{"size":[{"v":622,"c":"verified"}],"width":[{"v":28,"c":"verified"}],"valve":[{"v":"schrader","c":"verified"}]}'::jsonb as said
), part as (
  select '{"rows":{"c":"verified","v":[{"bsd":622,"lo":25,"hi":32}]},"valve":[{"v":"schrader","c":"verified"}]}'::jsonb as made
)
select 1 / (case when
    (select count(*) from fits) = 11
    and not exists (select from fits cross join (values ('anon'), ('authenticated'), ('service_role')) who(role)
                     where has_function_privilege(who.role, fits.oid, 'execute'))
    and (select public.fit_judge_internal(jsonb_build_object('family', 'tube', 'wheel', said, 'part', made))->>'verdict' from wheel, part) = 'fits'
    and (select public.fit_judge_internal(jsonb_build_object('family', 'tube', 'wheel', said - 'width', 'part', made))->>'ask' from wheel, part) = 'tire_size'
    and public.fit_wheel_sizes_internal('29"') = '[622]'::jsonb
    and public.fit_tire_size_internal('54-622', 'declared', 'x')#>>'{width,v}' = '54'
    -- El motor anterior sigue apagado.
    and not public.workshop_compatibility_checks_enabled()
  then 1 else 0 end) as calcula_en_silencio;
