-- Vuelta atrás de 20261230170000. Antes, la puerta de Claude tiene que volver a usar la v1.
begin;
drop function public.assistant_available_funds_v2(numeric);
commit;
