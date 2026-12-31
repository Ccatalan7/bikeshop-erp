select 1/(case when (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects'
                       and policyname in ('vinabike-assets read', 'vinabike-assets insert', 'vinabike-assets update', 'vinabike-assets delete',
                                          'bug_screenshots_select', 'bug_screenshots_insert', 'bug_screenshots_delete')
                       and coalesce(qual, with_check) like '%user_tenant_id()%' and coalesce(qual, with_check) like '%photo_names_no_shop(name)%') = 7 then 1 else 0 end) as las_siete_miran_el_taller;
select 1/(case when (select coalesce(qual, '') = coalesce(with_check, '-') from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'vinabike-assets update')
           then 1 else 0 end) as cambiar_mira_lo_mismo_antes_y_despues;
select 1/(case when not exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and permissive = 'PERMISSIVE' and cmd <> 'SELECT'
                                   and coalesce(qual, with_check) ~ '^\(bucket_id = ''[a-z-]+''::text\)$')
           then 1 else 0 end) as ninguna_mira_solo_el_espacio;
select 1/(case when has_function_privilege('authenticated', 'private.photo_names_no_shop(text)', 'execute')
                and not has_function_privilege('anon', 'private.photo_names_no_shop(text)', 'execute') then 1 else 0 end) as solo_con_cuenta;
