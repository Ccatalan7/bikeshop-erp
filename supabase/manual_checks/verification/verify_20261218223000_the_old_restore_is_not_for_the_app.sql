-- Verifica 20261218223000_the_old_restore_is_not_for_the_app.sql. Corre en solo lectura.
-- Cada consulta divide por la comparación: si falla, «division by zero».

select 1 / (not has_function_privilege('authenticated', 'public.restore_backup(uuid,uuid)', 'execute')
            and not has_function_privilege('anon', 'public.restore_backup(uuid,uuid)', 'execute')
            and not has_function_privilege('authenticated', 'public.restore_backup_preflight(uuid,uuid)', 'execute')
            and not has_function_privilege('anon', 'public.restore_backup_preflight(uuid,uuid)', 'execute')
            and not has_function_privilege('service_role', 'public.restore_backup_internal(uuid,uuid)', 'execute')
            and not has_function_privilege('authenticated', 'public.restore_backup_internal(uuid,uuid)', 'execute'))::integer
       as la_en_sitio_fuera_de_la_app;

-- La que usa la app sigue abierta.
select 1 / (has_function_privilege('authenticated', 'public.restore_backup_merge(uuid,uuid)', 'execute')
            and has_function_privilege('authenticated', 'public.restore_backup_merge_preflight(uuid,uuid)', 'execute'))::integer
       as la_mezcla_sigue;
