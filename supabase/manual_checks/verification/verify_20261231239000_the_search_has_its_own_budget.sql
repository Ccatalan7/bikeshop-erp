-- Lee lo que dejó 20261231239000, sin tocar nada.
select 1/(case when exists (select 1 from information_schema.columns
                             where table_schema = 'public' and table_name = 'ai_usage_events' and column_name = 'task' and is_nullable = 'YES') then 1 else 0 end) as columna;
select 1/(case when not has_function_privilege('authenticated', 'public.aliexpress_search_room_internal(uuid)', 'execute')
                and not has_function_privilege('anon', 'public.aliexpress_search_room_internal(uuid)', 'execute')
                and not has_function_privilege('service_role', 'public.aliexpress_search_room_internal(uuid)', 'execute') then 1 else 0 end) as permisos;
select 1/(case when (select prosrc ~ 'aliexpress_search_room_internal' and prosrc ~ 'thing\.asked or thing\.place' from pg_proc
                      where oid = 'public.aliexpress_search_list_internal(uuid)'::regprocedure) then 1 else 0 end) as la_lista_lo_mira;
-- Lo que cabe va de 0 a 6, y con menos de US$5 del mes no cabe nada.
select 1/(case when not exists (
    select 1 from public.tenants t cross join lateral (select public.aliexpress_search_room_internal(t.id) as things) room
     where room.things is null or room.things not between 0 and 6
        or room.things > 0 and (private.ai_credit_standing(t.id) #>> '{workspaceCap,remainingMicrousd}')::bigint < 5000000) then 1 else 0 end) as lo_que_cabe;
