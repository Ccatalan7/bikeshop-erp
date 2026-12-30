-- Lee lo que dejó 20261231238000, sin tocar nada.
select 1/(case when (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'aliexpress_finds'
                       and column_name in ('alike', 'confirmed', 'confirmed_by', 'confirmed_at', 'stands')) = 5 then 1 else 0 end) as columnas;
select 1/(case when not exists (select 1 from public.aliexpress_finds where stands is distinct from coalesce(confirmed, verdict = 'same')) then 1 else 0 end) as vale_lo_dicho;
select 1/(case when has_function_privilege('authenticated', 'public.aliexpress_find_decide_v1(uuid,text,text,boolean)', 'execute')
                and not has_function_privilege('anon', 'public.aliexpress_find_decide_v1(uuid,text,text,boolean)', 'execute')
                and not has_function_privilege('authenticated', 'public.aliexpress_finds_count_internal(uuid)', 'execute') then 1 else 0 end) as permisos;
-- Apagado mientras nadie lo prenda: ninguna oferta trae lo nuevo.
select 1/(case when not exists (
    select 1 from public.tenants t cross join lateral public.aliexpress_offers_internal(t.id) o
     where not public.aliexpress_finds_count_internal(t.id) and (o.offer ? 'maybe' or o.offer #> '{other,counts}' is not null)) then 1 else 0 end) as apagado;
select 1/(case when (select count(*) from pg_proc where oid in (
    'public.aliexpress_search_list_internal(uuid)'::regprocedure, 'public.aliexpress_better_internal(uuid)'::regprocedure) and prosrc ~ 'stands') = 2 then 1 else 0 end) as funciones;
