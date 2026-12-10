-- Verifica 20261210021700_mechanic_job_milestones_approval_at_closing.sql
-- (R-47). Cada consulta divide por la comparación: una cuenta distinta falla
-- con «division by zero», nunca devuelve cero filas.

-- Una conversión del presupuesto anotada antes del cierre vale como la
-- aprobación que anotó el taller. Antes de esta migración ninguna valía.
select 1 / (count(*) > 0)::integer as conversion_before_closing_counts
  from public.mechanic_job_milestones_internal_v1('5443b130-cc28-45af-a420-cd500b288890') m
  join public.mechanic_jobs j on j.id = m.job_id
 where m.approved_source = 'trabajo'
   and j.converted_at is not null
   and abs(extract(epoch from m.approved_at - j.converted_at)) < 5;

-- Sólo el cierre es un sello: ninguna aprobación tomada del trabajo queda a
-- menos de 2 minutos de «lista» o de la entrega.
select 1 / (count(*) = 0)::integer as closing_is_the_only_stamp
  from public.mechanic_job_milestones_internal_v1('5443b130-cc28-45af-a420-cd500b288890') m
 where m.approved_source = 'trabajo'
   and (abs(extract(epoch from m.approved_at - m.ready_at)) < 120
        or abs(extract(epoch from m.approved_at - m.delivered_at)) < 120);

-- Una aprobación tomada del trabajo es la guardada, tal cual.
select 1 / (count(*) = 0)::integer as stored_approval_kept_as_is
  from public.mechanic_job_milestones_internal_v1('5443b130-cc28-45af-a420-cd500b288890') m
 where m.approved_source = 'trabajo'
   and m.approved_at is distinct from m.legacy_approved_at;

-- Sigue respondiendo por cada trabajo, una vez, y sigue siendo interna.
select 1 / ((select count(*) from public.mechanic_job_milestones_internal_v1('5443b130-cc28-45af-a420-cd500b288890'))
            = (select count(*) from public.mechanic_jobs j
                where j.tenant_id = '5443b130-cc28-45af-a420-cd500b288890' and j.deleted_at is null)
            and not has_function_privilege('anon', 'public.mechanic_job_milestones_internal_v1(uuid, uuid[])', 'execute')
            and not has_function_privilege('authenticated', 'public.mechanic_job_milestones_internal_v1(uuid, uuid[])', 'execute')
           )::integer as still_every_job_and_internal;
