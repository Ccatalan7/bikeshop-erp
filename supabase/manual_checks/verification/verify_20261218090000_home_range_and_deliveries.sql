-- Verifica 20261218090000_home_range_and_deliveries.sql.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- El tramo se lee y se guarda sólo por sus funciones, con sesión; nunca anon.
select 1 / (has_function_privilege('authenticated', 'public.home_preferences_v1()', 'execute')
            and has_function_privilege('authenticated', 'public.home_chart_range_set_v1(text, date, date)', 'execute')
            and not has_function_privilege('anon', 'public.home_preferences_v1()', 'execute')
            and not has_function_privilege('anon', 'public.home_chart_range_set_v1(text, date, date)', 'execute')
            and not has_table_privilege('authenticated', 'public.home_preferences', 'select'))::integer
       as range_for_staff_only;

-- La tabla existe con su regla de fechas.
select 1 / (exists (select 1 from pg_constraint
                     where conrelid = 'public.home_preferences'::regclass
                       and conname = 'home_preferences_custom_dates'))::integer
       as custom_dates_rule;

-- Las entregas: la lectura con sesión, la interna cerrada.
select 1 / (has_function_privilege('authenticated', 'public.home_deliveries_v1(date, date)', 'execute')
            and not has_function_privilege('anon', 'public.home_deliveries_v1(date, date)', 'execute')
            and not has_function_privilege('authenticated', 'public.home_deliveries_internal(uuid, date, date)', 'execute'))::integer
       as deliveries_for_staff_only;

-- Con datos reales: un día por fila en las últimas ocho semanas.
select 1 / (jsonb_array_length(public.home_deliveries_internal(
              (select id from public.tenants where is_active order by created_at limit 1),
              current_date - 55, current_date)) = 56)::integer
       as one_row_per_day;
