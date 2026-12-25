-- Lectura después de aplicar 20261225090000_one_schedule_ruled_by_the_erp.sql.

-- Las dos formas de Google dicen la misma semana.
select 1/(case when public.business_hours_week_internal('{"periods":[{"openDay":"MONDAY","openTime":{"hours":10,"minutes":30},"closeDay":"MONDAY","closeTime":{"hours":19}}]}')
  = public.business_hours_week_internal('{"periods":[{"open":{"day":1,"time":"1030"},"close":{"day":1,"time":"1900"}}]}') then 1 else 0 end) as una_sola_forma;

-- Todo horario guardado se entiende, está en la única forma y lo manda el ERP.
select 1/(case when not exists (
  select 1 from public.website_settings hours
   where hours.key = 'business_hours_json'
     and nullif(btrim(coalesce(hours.value, '')), '') is not null
     and (not pg_input_is_valid(hours.value, 'jsonb')
          or public.business_hours_periods_internal(hours.value::jsonb) is distinct from hours.value::jsonb -> 'periods'
          or not exists (
            select 1 from public.website_settings source
             where source.tenant_id = hours.tenant_id
               and source.key = 'business_hours_source'
               and source.value = 'erp_settings'))) then 1 else 0 end) as manda_el_erp;

-- El taller sigue abriendo los mismos días que dice su horario.
select 1/(case when not exists (
  select 1 from public.website_settings hours
   where hours.key = 'business_hours_json' and hours.tenant_id is not null
     and nullif(btrim(coalesce(hours.value, '')), '') is not null
     and jsonb_array_length(hours.value::jsonb -> 'periods')
         <> (select count(*) from public.workshop_week_hours_internal(hours.tenant_id))) then 1 else 0 end) as el_taller_abre_igual;

select 1/(case when (select count(*) from pg_trigger
  where tgname in ('business_hours_one_shape', 'business_hours_changed', 'business_hours_day_changed') and tgenabled = 'O') = 3
  then 1 else 0 end) as disparadores;

select 1/(case when (select count(*) from pg_class
  where oid in ('public.business_hours_places'::regclass, 'public.business_hours_sync'::regclass,
                'public.business_hours_sync_runtime'::regclass, 'public.google_business_connections'::regclass)
    and relrowsecurity) = 4 then 1 else 0 end) as con_seguridad_por_fila;

select 1/(case when not has_table_privilege('authenticated', 'public.google_business_connections', 'select')
  and not has_table_privilege('authenticated', 'public.business_hours_sync', 'select')
  and has_table_privilege('authenticated', 'public.business_hours_places', 'select')
  and not has_table_privilege('authenticated', 'public.business_hours_places', 'update')
  and not has_function_privilege('authenticated', 'public.get_google_business_refresh_token(uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.redeem_business_hours_sync(uuid,text)', 'execute')
  and has_function_privilege('authenticated', 'public.business_hours_board_v1()', 'execute')
  and has_function_privilege('authenticated', 'public.save_business_hours_v1(jsonb)', 'execute')
  and not has_function_privilege('anon', 'public.business_hours_board_v1()', 'execute')
  then 1 else 0 end) as permisos;

select 1/(case when exists (select 1 from cron.job
  where jobname = 'vinabike_business_hours_sync' and active) then 1 else 0 end) as pasada_de_cada_hora;

select 1/(case when (select count(*) from public.workshop_backup_policy_internal()
  where table_name in ('business_hours_places', 'business_hours_sync', 'google_business_connections')) = 3
  then 1 else 0 end) as politica_de_respaldo;
