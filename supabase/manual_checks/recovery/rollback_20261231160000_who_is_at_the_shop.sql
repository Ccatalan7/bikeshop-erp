-- Vuelta atrás de 20261231160000. Antes: que nada la llame (`today_handoff_mode` apagado).
begin;
drop function if exists public.shop_person_here_v1(boolean);
drop function if exists public.shop_person_at_internal(uuid, uuid, timestamptz, boolean);
drop function if exists public.shop_people_here_internal(uuid, timestamptz);
commit;
