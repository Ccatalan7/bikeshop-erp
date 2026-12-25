-- Lectura después de aplicar 20261225130000_the_instagram_key_renews_itself.sql.
select 1/(case when (select relrowsecurity from pg_class where oid = 'public.meta_business_connections'::regclass)
  and not has_table_privilege('authenticated', 'public.meta_business_connections', 'select') then 1 else 0 end) as nadie_lee_la_conexion;
select 1/(case when not has_function_privilege('authenticated', 'public.redeem_meta_renewal(uuid,text)', 'execute')
  and not has_function_privilege('anon', 'public.redeem_meta_renewal(uuid,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.store_meta_business_credential(uuid,text,timestamptz)', 'execute')
  and not has_function_privilege('authenticated', 'public.renew_meta_connections()', 'execute')
  and has_function_privilege('service_role', 'public.redeem_meta_renewal(uuid,text)', 'execute') then 1 else 0 end) as solo_el_servidor;
select 1/(case when exists (select 1 from cron.job where jobname = 'vinabike_meta_renewal' and active) then 1 else 0 end) as una_vez_al_dia;
select 1/(case when exists (select 1 from public.workshop_backup_policy_internal() where table_name = 'meta_business_connections') then 1 else 0 end) as politica_de_respaldo;
