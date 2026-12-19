-- Primero volver al gateway que usaba v7. Ésta no se ha modificado.
begin;
set local lock_timeout = '5s';
drop function if exists public.assistant_search_inventory_v8(text,text,text,jsonb,jsonb,text,text,integer,text,text);
drop function if exists public.assistant_tube_match_internal_v1(jsonb,text,jsonb);
drop function if exists public.assistant_tube_measure_internal_v1(text);
commit;
