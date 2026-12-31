select 1/(case when (select relrowsecurity from pg_class where oid = 'public.store_photo_takes'::regclass)
                and not has_table_privilege('authenticated', 'public.store_photo_takes', 'select')
                and not has_table_privilege('anon', 'public.store_photo_takes', 'select')
           then 1 else 0 end) as quien_la_saco_no_se_lee_suelto;
select 1/(case when has_function_privilege('authenticated', 'public.store_photos_v1(boolean)', 'execute')
                and has_function_privilege('authenticated', 'public.store_photo_save_v1(uuid, text, text, jsonb, text)', 'execute')
                and has_function_privilege('authenticated', 'public.store_photo_missing_v1(uuid, boolean)', 'execute')
                and not exists (select 1 from unnest(array['store_photos_v1(boolean)', 'store_photo_save_v1(uuid, text, text, jsonb, text)', 'store_photo_missing_v1(uuid, boolean)']) f
                                 where has_function_privilege('anon', ('public.' || f)::regprocedure, 'execute'))
           then 1 else 0 end) as las_saca_el_equipo;
select 1/(case when not exists (select 1 from unnest(array['store_photos_today_internal(uuid, uuid, timestamptz)', 'store_photos_waiting_internal(uuid, timestamptz)',
                    'store_photos_daily_internal(uuid)', 'store_photos_since_internal(uuid, timestamptz)']) f
                 where has_function_privilege('authenticated', ('public.' || f)::regprocedure, 'execute')
                    or has_function_privilege('anon', ('public.' || f)::regprocedure, 'execute'))
           then 1 else 0 end) as lo_de_adentro_no_se_llama_desde_afuera;
select 1/(case when pg_get_functiondef('public.agent_today_v1()'::regprocedure) like '%store_photos_today_internal(v_tenant, v_actor, v_now)%' then 1 else 0 end) as hoy_las_dice;
select 1/(case when pg_get_functiondef('public.stock_count_groups_internal(uuid, timestamptz)'::regprocedure) like '%store_photo_takes%' then 1 else 0 end) as lo_que_no_esta_se_cuenta;
select 1/(case when pg_get_functiondef('public.workshop_backup_policy_internal()'::regprocedure) like '%''store_photo_takes''%' then 1 else 0 end) as no_se_recupera_con_un_trabajo;
-- La lista es la de la tienda: ni una de más ni una de menos.
select 1/(case when not exists (
             select 1 from public.tenants t
              where (select count(*) from public.store_photos_waiting_internal(t.id, now()))
                 <> (select count(*) from public.products p
                      where p.tenant_id = t.id and p.is_active and coalesce(p.stock_quantity, p.inventory_qty, 0) > 0
                        and public.catalog_product_web_block_v1(p, public.catalog_web_policy_v1(t.id)) = 'missing_image'
                        and not exists (select 1 from public.store_photo_takes take where take.product_id = p.id and take.outcome = 'missing' and take.undone_at is null)))
           then 1 else 0 end) as son_las_que_la_tienda_no_muestra;
