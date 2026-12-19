-- Volver primero al gateway que usa v8. V7, v8 y el vocabulario quedan intactos.
begin;
set local lock_timeout = '5s';
drop function if exists public.assistant_search_inventory_v9(text,text,text,jsonb,jsonb,text,text,integer,text,text);
drop function if exists assistant_runtime.inventory_tube_coverage_internal_v1(jsonb);
drop function if exists assistant_runtime.inventory_dimensions_internal_v1(uuid,uuid[],jsonb,jsonb);
drop function if exists assistant_runtime.inventory_part_internal_v1(uuid,text,text,text);
commit;
