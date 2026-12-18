-- Cada servicio de frenos pregunta lo suyo (2026-12-18).
--
-- Los servicios se enlazaron a sus perfiles de preguntas en marzo
-- (20260319_service_wizard_profiles), antes de que existieran los perfiles de
-- cáliper y de piolas de freno (20260416173000). Dos quedaron con un perfil
-- ajeno y los perfiles nuevos sin ningún servicio:
--   * «Mantención de cáliper de freno» (NNV88) preguntaba como una mantención
--     general de freno (pastillas, líquido) y no por pistones pegados ni sellos
--     que filtran: ahora usa `caliper_service`.
--   * «Reemplazo de fundas y piolas + regulación de frenos» (M006) preguntaba
--     como una regulación (pastillas, disco, cambiar piezas) y no si va la funda
--     ni qué freno mecánico es: ahora usa `brake_cable_replace_adjust`.
-- Las reglas del diagnóstico tratan los cuatro perfiles de freno igual
-- (`job_line_part_internal`), así que la línea se lee como antes; cambia sólo lo
-- que se pregunta al agregarla. Se reconoce el servicio por su código y su
-- nombre, en cada taller que lo tenga. Lo encontró GPT al cruzar los enlaces
-- con el catálogo; medido en producción el mismo día.

begin;

set local lock_timeout = '5s';

with wanted (sku, name_like, from_key, to_key) as (
  values ('NNV88', '%cáliper%', 'brake_service_general', 'caliper_service'),
         ('NNV88', '%caliper%', 'brake_service_general', 'caliper_service'),
         ('M006', '%piolas%freno%', 'brake_adjustment', 'brake_cable_replace_adjust')
), target as (
  select distinct m.id as mapping_id, to_profile.id as to_profile_id
    from wanted w
    join public.products p on p.sku = w.sku and lower(p.name) like w.name_like
    join public.service_product_profile_mappings m on m.product_id = p.id and m.tenant_id = p.tenant_id and m.status = 'active'
    join public.service_profiles from_profile on from_profile.id = m.service_profile_id and from_profile.key = w.from_key
    join public.service_profiles to_profile on to_profile.key = w.to_key and to_profile.tenant_id is null and to_profile.is_active
)
update public.service_product_profile_mappings m
   set service_profile_id = target.to_profile_id, updated_at = clock_timestamp()
  from target
 where m.id = target.mapping_id;

commit;
