-- Verifica 20261219053719_home_basis_has_its_star.sql.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- La base se guarda sólo con sesión, por su función; la tabla sigue cerrada.
select 1 / (has_function_privilege('authenticated', 'public.home_money_basis_set_v1(text)', 'execute')
            and has_function_privilege('authenticated', 'public.home_preferences_v1()', 'execute')
            and has_function_privilege('authenticated', 'public.home_chart_range_set_v1(text, date, date)', 'execute')
            and not has_function_privilege('anon', 'public.home_money_basis_set_v1(text)', 'execute')
            and not has_function_privilege('anon', 'public.home_preferences_v1()', 'execute')
            and not has_table_privilege('authenticated', 'public.home_preferences', 'select'))::integer
       as basis_for_staff_only;

-- La columna acepta sólo las dos bases y no trae ninguna por defecto.
select 1 / (exists (select 1 from pg_constraint
                     where conrelid = 'public.home_preferences'::regclass
                       and conname = 'home_preferences_money_basis')
            and exists (select 1 from information_schema.columns
                         where table_schema = 'public' and table_name = 'home_preferences'
                           and column_name = 'money_basis'
                           and is_nullable = 'YES' and column_default is null))::integer
       as two_bases_and_no_default;

-- La lectura trae las dos estrellas.
select 1 / (position('moneyBasis' in procedure.prosrc) > 0
            and position('chartRange' in procedure.prosrc) > 0)::integer
       as both_stars_are_read
  from pg_proc procedure
 where procedure.oid = 'public.home_preferences_v1()'::regprocedure;

-- Las filas de antes conservan su tramo.
select 1 / (not exists (select 1 from public.home_preferences where chart_range is null))::integer
       as ranges_kept;
