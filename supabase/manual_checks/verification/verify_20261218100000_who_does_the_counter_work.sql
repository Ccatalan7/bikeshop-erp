-- Verifica 20261218100000_who_does_the_counter_work.sql.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- La lectura es de quien tiene sesión y nunca de anon.
select 1 / (has_function_privilege('authenticated', 'public.counter_work_share_v1(date, date)', 'execute')
            and not has_function_privilege('anon', 'public.counter_work_share_v1(date, date)', 'execute'))::integer
       as share_for_staff_only;

-- La lectura interna no se llama desde afuera.
select 1 / (not has_function_privilege('authenticated', 'public.counter_work_share_internal(uuid, timestamptz, timestamptz)', 'execute')
            and not has_function_privilege('anon', 'public.counter_work_share_internal(uuid, timestamptz, timestamptz)', 'execute'))::integer
       as internal_closed;

-- La pública exige poder ver la contabilidad del taller y atribuye por las marcas.
select 1 / (pg_get_functiondef('public.counter_work_share_v1(date, date)'::regprocedure) like '%can_manage_tenant_accounting%'
            and pg_get_functiondef('public.counter_work_share_internal(uuid, timestamptz, timestamptz)'::regprocedure) like '%attendances%'
            and pg_get_functiondef('public.counter_work_share_internal(uuid, timestamptz, timestamptz)'::regprocedure) like '%shop_manual_teacher%')::integer
       as reads_attendance;

-- Contesta sus cinco partes, y con el taller que tiene marcas, alguna tarea.
select 1 / (public.counter_work_share_internal((select id from public.tenants where is_active order by created_at limit 1),
              clock_timestamp() - interval '56 days', clock_timestamp()) ?& array['expert', 'from', 'to', 'tasks', 'weeks']
            and jsonb_array_length(public.counter_work_share_internal(
              (select a.tenant_id from public.attendances a group by a.tenant_id order by count(*) desc limit 1),
              clock_timestamp() - interval '56 days', clock_timestamp()) -> 'tasks') > 0)::integer
       as answers_every_part;
