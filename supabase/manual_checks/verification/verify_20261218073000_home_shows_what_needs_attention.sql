-- Verifica 20261218073000_home_shows_what_needs_attention.sql.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- La lectura del Inicio existe, es de quien tiene sesión y nunca de anon.
select 1 / (has_function_privilege('authenticated', 'public.home_queues_v1()', 'execute')
            and not has_function_privilege('anon', 'public.home_queues_v1()', 'execute'))::integer
       as home_for_staff_only;

-- La lectura interna no se llama desde afuera.
select 1 / (not has_function_privilege('authenticated', 'public.home_queues_internal(uuid, timestamptz)', 'execute')
            and not has_function_privilege('anon', 'public.home_queues_internal(uuid, timestamptz)', 'execute'))::integer
       as internal_closed;

-- Las filas salen de las etapas del trabajo y del seguimiento de repuestos.
select 1 / (pg_get_functiondef('public.home_queues_internal(uuid, timestamptz)'::regprocedure) like '%para_retirar%'
            and pg_get_functiondef('public.home_queues_internal(uuid, timestamptz)'::regprocedure) like '%job_parts_read_internal%'
            and pg_get_functiondef('public.home_queues_internal(uuid, timestamptz)'::regprocedure) like '%job_is_test_internal%')::integer
       as reads_one_rule;

-- Con datos reales devuelve las cinco partes.
select 1 / (public.home_queues_internal((select id from public.tenants where is_active order by created_at limit 1))
              ?& array['today', 'pickup', 'stalled', 'approval', 'parts', 'in_shop'])::integer
       as answers_every_part;
