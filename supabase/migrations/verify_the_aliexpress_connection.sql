-- Lectura después de aplicar 20261228070000_the_aliexpress_connection.sql.
select 1/(case when (select relrowsecurity from pg_class where oid = 'public.aliexpress_connections'::regclass)
  and not has_table_privilege('authenticated', 'public.aliexpress_connections', 'select')
  and not has_table_privilege('anon', 'public.aliexpress_connections', 'select') then 1 else 0 end) as nadie_lee_la_conexion;
select 1/(case when not exists (
    select 1 from unnest(array['authenticated', 'anon']) role_name, unnest(array[
      'public.redeem_aliexpress_state(text)',
      'public.store_aliexpress_connection(uuid,uuid,uuid,text,timestamptz,text,timestamptz,text,text)',
      'public.get_aliexpress_access_token(uuid)',
      'public.redeem_aliexpress_renewal(uuid,text)',
      'public.note_aliexpress_failure(uuid,uuid,text)',
      'public.renew_aliexpress_connections()',
      'public.keep_aliexpress_secret_internal(uuid,uuid,text,text)']) signature
     where has_function_privilege(role_name, signature, 'execute'))
  and has_function_privilege('service_role', 'public.get_aliexpress_access_token(uuid)', 'execute')
  then 1 else 0 end) as solo_el_servidor;
select 1/(case when has_function_privilege('authenticated', 'public.start_aliexpress_connection_v1()', 'execute')
  and has_function_privilege('authenticated', 'public.aliexpress_connection_v1()', 'execute')
  and not has_function_privilege('anon', 'public.start_aliexpress_connection_v1()', 'execute')
  and not has_function_privilege('anon', 'public.aliexpress_connection_v1()', 'execute') then 1 else 0 end) as el_equipo_conecta;
select 1/(case when exists (select 1 from cron.job where jobname = 'vinabike_aliexpress_renewal' and active) then 1 else 0 end) as cada_hora;
select 1/(case when exists (select 1 from public.workshop_backup_policy_internal() where table_name = 'aliexpress_connections')
  and exists (select 1 from public.workshop_backup_policy_internal() where table_name = 'google_business_connections')
  and exists (select 1 from public.workshop_backup_policy_internal() where table_name = 'meta_business_connections')
  then 1 else 0 end) as politica_de_respaldo;
