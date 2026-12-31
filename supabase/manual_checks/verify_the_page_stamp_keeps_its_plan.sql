-- Lectura de 20261231490000 (R-53): la huella de las páginas guarda su plan y contesta como siempre.
select 1 / (case when (select p.prosecdef and p.provolatile = 's' and l.lanname = 'plpgsql'
                              and p.proconfig @> array['search_path=""', 'plan_cache_mode=force_generic_plan']
                         from pg_proc p join pg_language l on l.oid = p.prolang
                        where p.oid = 'public.get_public_storefront_change_stamp_v1(uuid)'::regprocedure)
  then 1 else 0 end) as guarda_su_plan;
select 1 / (case when has_function_privilege('anon', 'public.get_public_storefront_change_stamp_v1(uuid)', 'execute')
  and has_function_privilege('service_role', 'public.get_public_storefront_change_stamp_v1(uuid)', 'execute')
  and not has_function_privilege('anon', 'private.public_storefront_watched_tables_v1()', 'execute') then 1 else 0 end) as la_misma_puerta;
select 1 / (case when count(*) > 0 and bool_and(asked.stamp ~ '^[0-9a-f]{32}$') and count(distinct asked.stamp) >= 2 then 1 else 0 end) as contesta_por_taller
  from public.tenants shop cross join lateral (select public.get_public_storefront_change_stamp_v1(shop.id) as stamp) asked;
