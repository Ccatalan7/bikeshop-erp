-- Vuelta atrás de 20261218203000_the_search_forgives_a_typo.sql: el buscador
-- vuelve a la búsqueda exacta, con su nombre y sus permisos de antes.
begin;

drop function if exists public.global_search_v1(uuid, text, integer, text[]);

alter function public.global_search_records_v1(uuid, text, integer, text[])
  rename to global_search_v1;

revoke all on function public.global_search_v1(uuid, text, integer, text[]) from public, anon;
grant execute on function public.global_search_v1(uuid, text, integer, text[]) to authenticated, service_role;

comment on function public.global_search_v1(uuid, text, integer, text[]) is
  'Buscador rápido del ERP: los registros de una consulta, por taller y por permisos (gastos, pagos, banco y plata de proveedores sólo con can_manage_tenant_accounting). Ver docs/architecture/canonical-ui-surfaces.md, «Buscador global».';

drop function if exists public.global_search_correct_v1(uuid, jsonb, boolean, boolean);
drop function if exists public.global_search_words_v1(uuid, boolean, boolean);
drop function if exists public.global_search_typo_distance_v1(text, text, integer);
drop function if exists public.global_search_grammar_words_v1();

commit;
