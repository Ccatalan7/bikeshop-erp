select
  1/(case when (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                 where n.nspname = 'public' and p.proname in ('stock_need_internal', 'stock_need_before_internal', 'stock_need_mode_internal',
                                                              'stock_lines_follow_product_internal')) = 4 then 1 else 0 end) as cuatro_funciones,
  1/(case when not exists (select 1 from unnest(array['stock_need_internal(text, text, jsonb)', 'stock_need_before_internal(text, text, jsonb)',
                                                      'stock_need_mode_internal(uuid)', 'stock_lines_follow_product_internal(uuid)']) f
                            cross join unnest(array['anon', 'authenticated', 'service_role']) r
                            where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')) then 1 else 0 end) as nadie_de_afuera,
  1/(case when (select need_key from public.stock_need_internal('Maza', 'Maza trasera hilo 36H disco', null)) = 'maza:trasera:hilo:36:disco' then 1 else 0 end) as la_maza_de_disco_aparte,
  1/(case when (select need_key from public.stock_need_internal('Herraduras', 'Freno tiro lateral', '{"groups":"before"}')) = 'herraduras' then 1 else 0 end) as con_el_ajuste_como_antes,
  1/(case when not exists (select 1 from public.stock_needs need
                            where not exists (select 1 from public.company_settings s where s.tenant_id = need.tenant_id and s.key = 'stock_need_groups')) then 1 else 0 end) as cada_taller_con_su_ajuste,
  1/(case when position('stock_lines_follow_product_internal' in pg_get_functiondef('public.refresh_stock_needs_internal(uuid)'::regprocedure)) > 0 then 1 else 0 end) as el_carro_sigue_a_su_producto;
