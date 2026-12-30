-- Read-back de 20261231222000_how_many_bikes_fit_today.sql.
select 1 / (case when to_regprocedure('public.workshop_day_fit_internal(uuid, timestamptz)') is not null and to_regprocedure('public.workshop_day_fit_v1()') is not null then 1 else 0 end) as piezas;
select 1 / (case when has_function_privilege('authenticated', 'public.workshop_day_fit_v1()', 'execute')
                  and not has_function_privilege('anon', 'public.workshop_day_fit_v1()', 'execute')
                  and not has_function_privilege('authenticated', 'public.workshop_day_fit_internal(uuid, timestamptz)', 'execute') then 1 else 0 end) as permisos;
-- Con el taller abierto trae seis pasos, y ninguno sube.
select 1 / (case when not exists (
  select from public.stock_need_runs run
   cross join lateral (select public.workshop_day_fit_internal(run.tenant_id, clock_timestamp()) -> 'chances' as chances) fit
   where fit.chances is not null
     and (jsonb_array_length(fit.chances) <> 6 or exists (select from generate_series(1, 5) i where (fit.chances ->> i)::numeric > (fit.chances ->> (i - 1))::numeric))) then 1 else 0 end) as baja;
select 1 / (case when not exists (select from public.company_settings where key = 'today_day_fit_mode' and value = 'on') then 1 else 0 end) as apagada;
