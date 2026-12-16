-- Vuelta atrás de 20261217003000. Borra el registro diario de Instagram, que no
-- se puede volver a leer: antes, copiar las dos tablas.
begin;
drop function if exists public.record_web_presence_instagram_v1(uuid, jsonb, text[], text[], integer, integer);
drop table if exists public.web_presence_instagram_media;
drop table if exists public.web_presence_instagram_daily;
commit;
