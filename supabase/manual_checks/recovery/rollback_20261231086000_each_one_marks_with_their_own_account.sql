-- Saca el reloj control con la cuenta de cada uno. Las marcas hechas se quedan: son asistencias como cualquiera.
-- La app que lo usa contesta «No se registró»; marcar sigue siendo posible en Asistencias, con quien maneja personal.
begin;
set local lock_timeout = '3s';
drop function if exists public.staff_clock_v1();
drop function if exists public.staff_clock_mark_v1(uuid, text);
drop function if exists public.staff_clock_mark_internal(uuid, uuid, text, text);
drop function if exists public.staff_clock_place_internal();
drop function if exists public.staff_clock_reaches_internal(uuid, uuid);
notify pgrst, 'reload schema';
commit;
