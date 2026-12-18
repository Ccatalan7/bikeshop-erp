-- Verifica 20261218150000_each_brake_service_asks_its_own_questions.sql.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Ningún cáliper ni reemplazo de piolas de freno sigue con el perfil ajeno.
select 1 / (not exists (
  select 1
    from public.service_product_profile_mappings m
    join public.products p on p.id = m.product_id and p.tenant_id = m.tenant_id
    join public.service_profiles sp on sp.id = m.service_profile_id
   where m.status = 'active'
     and ((p.sku = 'NNV88' and (lower(p.name) like '%cáliper%' or lower(p.name) like '%caliper%') and sp.key = 'brake_service_general')
       or (p.sku = 'M006' and lower(p.name) like '%piolas%freno%' and sp.key = 'brake_adjustment'))))::integer
       as no_foreign_profile;

-- Los dos perfiles propios ya tienen quien los use.
select 1 / ((select count(*) from public.service_product_profile_mappings m
               join public.service_profiles sp on sp.id = m.service_profile_id
              where m.status = 'active' and sp.key in ('caliper_service', 'brake_cable_replace_adjust')) >= 2)::integer
       as own_profiles_used;
