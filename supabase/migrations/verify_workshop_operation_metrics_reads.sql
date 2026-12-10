-- Verifica 20261210081853_workshop_operation_metrics_reads.sql (métricas del
-- taller). Cada consulta divide por la comparación: una cuenta distinta falla
-- con «division by zero», nunca devuelve cero filas. Antes de aplicar falla
-- porque las funciones no existen.

-- Las tres lecturas son de un empleado con sesión, nunca de anon; las reglas
-- son internas.
select 1 / (has_function_privilege('authenticated', 'public.workshop_job_tramos_v1(uuid[])', 'execute')
            and has_function_privilege('authenticated', 'public.workshop_job_stage_detail_v1(uuid)', 'execute')
            and has_function_privilege('authenticated', 'public.workshop_operation_metrics_v1(date, date)', 'execute')
            and not has_function_privilege('anon', 'public.workshop_job_tramos_v1(uuid[])', 'execute')
            and not has_function_privilege('anon', 'public.workshop_job_stage_detail_v1(uuid)', 'execute')
            and not has_function_privilege('anon', 'public.workshop_operation_metrics_v1(date, date)', 'execute')
            and not has_function_privilege('authenticated', 'public.mechanic_job_tramos_internal_v1(uuid, uuid[], timestamptz)', 'execute')
            and not has_function_privilege('authenticated', 'public.workshop_job_stage_detail_internal_v1(uuid, uuid, timestamptz)', 'execute')
            and not has_function_privilege('authenticated', 'public.workshop_operation_metrics_internal_v1(uuid, date, date, timestamptz)', 'execute')
            and not has_function_privilege('authenticated', 'public.workshop_open_clock_internal(uuid, timestamptz, timestamptz)', 'execute')
            and not has_function_privilege('authenticated', 'public.workshop_open_position_internal(timestamptz[], timestamptz[], numeric[], timestamptz)', 'execute')
            and not has_function_privilege('authenticated', 'public.mechanic_job_status_pauses_internal(text)', 'execute')
            and not has_function_privilege('anon', 'public.mechanic_job_tramos_internal_v1(uuid, uuid[], timestamptz)', 'execute')
           )::integer as reads_for_employees_rules_internal;

-- Cada trabajo abierto de Viñabike tiene un solo tramo en curso. Abierto: ni
-- en una etapa cerrada ni con el estado en texto «Entregado» o «Cancelado».
select 1 / ((select count(*) from public.mechanic_job_tramos_internal_v1(
               '5443b130-cc28-45af-a420-cd500b288890',
               (select array_agg(job.id)
                  from public.mechanic_jobs job
                  left join public.job_statuses status
                    on status.id = job.status_id and status.tenant_id = job.tenant_id
                 where job.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
                   and job.deleted_at is null
                   and coalesce(status.stage, '') <> 'cerrado'
                   and upper(btrim(coalesce(job.status, ''))) not in ('ENTREGADO', 'CANCELADO'))) t
              where t.ongoing)
            = (select count(*)
                 from public.mechanic_jobs job
                 left join public.job_statuses status
                   on status.id = job.status_id and status.tenant_id = job.tenant_id
                where job.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
                  and job.deleted_at is null
                  and coalesce(status.stage, '') <> 'cerrado'
                  and upper(btrim(coalesce(job.status, ''))) not in ('ENTREGADO', 'CANCELADO'))
           )::integer as one_ongoing_tramo_per_open_job;

-- En todos los trabajos del taller, cada tramo empieza donde termina el
-- anterior y ninguno está vacío.
select 1 / (count(*) filter (where t.ends_at <= t.starts_at) = 0
            and count(*) filter (where t.previous_end is not null
                                   and t.previous_end <> t.starts_at) = 0
            and count(distinct t.job_id) > 600
           )::integer as tramos_without_gaps
  from (select tramo.*, lag(tramo.ends_at) over (partition by tramo.job_id order by tramo.seq) as previous_end
          from public.mechanic_job_tramos_internal_v1('5443b130-cc28-45af-a420-cd500b288890') tramo) t;

-- La celda y el detalle dicen el mismo tramo.
select 1 / (count(*) > 0
            and count(*) filter (where (public.workshop_job_stage_detail_internal_v1(
                   '5443b130-cc28-45af-a420-cd500b288890', t.job_id) -> 'current' ->> 'kind')
                 is distinct from t.kind) = 0
           )::integer as cell_and_detail_agree
  from public.mechanic_job_tramos_internal_v1(
         '5443b130-cc28-45af-a420-cd500b288890',
         (select array_agg(job.id)
            from public.mechanic_jobs job
            left join public.job_statuses status
              on status.id = job.status_id and status.tenant_id = job.tenant_id
           where job.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
             and job.deleted_at is null
             and coalesce(status.stage, '') <> 'cerrado')) t
 where t.ongoing;

-- Las métricas responden con los trabajos reales, sin los de prueba. Se
-- calculan una vez (materialized): referidas desde el filtro, se repetirían
-- por cada trabajo.
with x as materialized (
  select public.workshop_operation_metrics_internal_v1('5443b130-cc28-45af-a420-cd500b288890') as m
), real_received as materialized (
  select count(*) as n
    from x
   cross join public.mechanic_job_milestones_internal_v1('5443b130-cc28-45af-a420-cd500b288890') ms
   where not ms.is_test_fixture
     and ms.received_at >= ((x.m ->> 'from')::date::timestamp at time zone 'America/Santiago')
)
select 1 / ((x.m -> 'path' -> 'respuesta' ->> 'n')::integer > 0
            and (x.m -> 'path' -> 'retiro' ->> 'n')::integer > 0
            and (x.m -> 'lead' ->> 'n')::integer > 0
            and (x.m ->> 'day_hours')::numeric > 0
            and (x.m -> 'coverage' ->> 'received')::integer = real_received.n
            and jsonb_array_length(x.m -> 'deliveries' -> 'weeks') > 0
           )::integer as metrics_answer_real_jobs
  from x
 cross join real_received;
