-- Verifica 20261218111000_danger_on_either_side_counts.sql.
-- Cada consulta divide por la comparación: si falla, «division by zero».

-- Un peligro atrás cuenta aunque adelante vaya primero, y al revés.
select 1 / (public.job_reason_is_safety_internal('brakes', 'Suena adelante · Frena poco atrás')
            and public.job_reason_is_safety_internal('brakes', 'Frena poco adelante · Suena atrás'))::integer
       as either_side_counts;

-- Dos motivos sin peligro no suman uno, y sin motivo no hay peligro.
select 1 / (not public.job_reason_is_safety_internal('brakes', 'Suena adelante · Roza atrás')
            and not public.job_reason_is_safety_internal('brakes', null))::integer
       as no_false_alarm;
