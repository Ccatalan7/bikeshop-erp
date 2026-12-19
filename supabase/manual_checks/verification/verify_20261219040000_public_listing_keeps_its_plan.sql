-- Verifica 20261219040000_public_listing_keeps_its_plan.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

select 1 / ((select 'plan_cache_mode=force_generic_plan' = any (proconfig) from pg_proc
              where oid = 'public.get_public_products(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)'::regprocedure)
            and (select 'plan_cache_mode=auto' = any (proconfig) and position('where r.id = any (p_product_ids)' in prosrc) > 0
                    and position('where lower(r.sku) = lower(btrim(p_sku))' in prosrc) > 0 from pg_proc
              where oid = 'public.get_public_products_without_inventory_reservations(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)'::regprocedure))::integer
       as la_lectura_guarda_su_plan;

select 1 / (bool_and(has_function_privilege(r, 'public.get_public_products(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)', 'execute'))
            and not has_function_privilege('anon', 'public.get_public_products_without_inventory_reservations(uuid,uuid[],uuid[],text,text,text,boolean,text,integer,integer)', 'execute'))::integer
       as los_permisos_siguen_igual
  from unnest(array['anon', 'authenticated', 'service_role']) r;
