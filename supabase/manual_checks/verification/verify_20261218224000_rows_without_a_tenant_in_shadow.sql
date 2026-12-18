-- Verifica 20261218224000_rows_without_a_tenant_in_shadow.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Las 26 tablas del negocio llevan la sombra, con el enganche de la recuperación (R-31).
select 1 / ((select count(*)
               from pg_trigger t
               join pg_class c on c.oid = t.tgrelid
              where c.relnamespace = 'public'::regnamespace
                and t.tgname = 'zz_row_without_tenant_shadow'
                and t.tgenabled = 'O'
                and public.workshop_restore_trigger_hooked_internal(
                  c.relname::text, t.tgname, pg_get_triggerdef(t.oid))) = 26)::integer
       as la_sombra_en_las_26;

-- La recuperación de trabajos no rechaza ninguna tabla por la sombra.
select 1 / (not exists (
              select 1 from public.workshop_restore_tables_internal() t
               where public.workshop_restore_effects_review_internal(to_regclass('public.' || t.table_name))
                     = 'trigger zz_row_without_tenant_shadow'))::integer
       as la_recuperacion_sigue;

-- La sombra está prendida y la app no la lee ni la apaga.
select 1 / ((select enabled from private.rows_without_tenant_switch where singleton)
            and not has_table_privilege('authenticated', 'private.rows_without_tenant', 'select')
            and not has_table_privilege('authenticated', 'private.rows_without_tenant_switch', 'update'))::integer
       as prendida_y_cerrada;
