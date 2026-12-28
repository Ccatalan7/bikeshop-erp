-- Lectura después de aplicar 20261228080000_what_aliexpress_costs_today.sql.
select 1/(case when not exists (
    select 1 from unnest(array['authenticated', 'anon']) role_name,
                  unnest(array['public.aliexpress_quotes', 'public.aliexpress_orders', 'public.aliexpress_reads']) t
     where has_table_privilege(role_name, t, 'select'))
  and (select bool_and(relrowsecurity) from pg_class
        where oid in ('public.aliexpress_quotes'::regclass, 'public.aliexpress_orders'::regclass, 'public.aliexpress_reads'::regclass))
  then 1 else 0 end) as nadie_lee_las_tablas;
select 1/(case when not exists (
    select 1 from unnest(array['authenticated', 'anon']) role_name, unnest(array[
      'public.redeem_aliexpress_reading(uuid,text)',
      'public.store_aliexpress_reading(uuid,uuid,jsonb,jsonb,boolean,text)',
      'public.ask_aliexpress_reading_internal(uuid)',
      'public.aliexpress_variants_internal(uuid)',
      'public.aliexpress_reading_list_internal(uuid)',
      'public.read_aliexpress_every_day()']) signature
     where has_function_privilege(role_name, signature, 'execute'))
  and has_function_privilege('authenticated', 'public.aliexpress_prices_v1()', 'execute')
  and has_function_privilege('authenticated', 'public.refresh_aliexpress_prices_v1()', 'execute')
  and not has_function_privilege('anon', 'public.aliexpress_prices_v1()', 'execute')
  and has_function_privilege('service_role', 'public.redeem_aliexpress_reading(uuid,text)', 'execute')
  then 1 else 0 end) as cada_uno_lo_suyo;
select 1/(case when exists (select 1 from cron.job where jobname = 'vinabike_aliexpress_prices' and active) then 1 else 0 end) as cada_madrugada;
select 1/(case when (select count(*) from public.workshop_backup_policy_internal()
    where table_name in ('aliexpress_connections', 'aliexpress_quotes', 'aliexpress_orders', 'aliexpress_reads')) = 4
  then 1 else 0 end) as politica_de_respaldo;
-- Las variantes ya identificadas alcanzan para lo que hoy falta pedir ahí.
select 1/(case when (select count(*) from public.aliexpress_variants_internal('5443b130-cc28-45af-a420-cd500b288890')) >= 20
  and not exists (select 1 from public.aliexpress_variants_internal('5443b130-cc28-45af-a420-cd500b288890') where units < 1 or share <= 0)
  then 1 else 0 end) as variantes_conocidas;
