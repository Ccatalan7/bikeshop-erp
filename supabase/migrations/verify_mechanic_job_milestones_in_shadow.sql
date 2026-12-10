-- Verifica 20261210004300_mechanic_job_milestones_in_shadow.sql (R-47).
-- Cada consulta divide por la comparación: una cuenta distinta falla con
-- «division by zero», nunca devuelve cero filas.

-- La tabla de trabajos activos lee la regla de la base y ya no la tiene
-- escrita adentro.
select 1 / (position('mechanic_job_is_test_fixture_internal' in p.prosrc) > 0
            and position('test perfil' in p.prosrc) = 0)::integer as active_table_reads_the_rule
  from pg_catalog.pg_proc p
 where p.oid = 'public.workshop_active_jobs_internal_v1(uuid)'::regprocedure;

-- La regla responde como la de la app.
select 1 / (public.mechanic_job_is_test_fixture_internal(null, null, null, null, null, ' Test ', null, null, null, null)
            and public.mechanic_job_is_test_fixture_internal(null, null, null, null, null, 'Test Cliente', null, null, null, null)
            and not public.mechanic_job_is_test_fixture_internal(null, null, null, null, null, 'Testarossa', null, null, null, null)
            and public.mechanic_job_is_test_fixture_internal(null, null, null, null, null, 'Ana', 'TEST', null, null, null)
            and public.mechanic_job_is_test_fixture_internal(null, null, null, null, '[TEST] revisar', 'Ana', null, null, null, null)
            and public.mechanic_job_is_test_fixture_internal(null, null, null, null, null, 'Ana', null, null, null, 'SANDBOX-1')
            and not public.mechanic_job_is_test_fixture_internal('PG-1', 'Mantención', null, null, null, 'Ana', 'Trek', 'Marlin', 2022, null)
           )::integer as rule_answers_like_the_app;

-- Las dos funciones son internas: ni anon ni authenticated las ejecutan.
select 1 / (not has_function_privilege('anon', 'public.mechanic_job_is_test_fixture_internal(text, text, text, text, text, text, text, text, integer, text)', 'execute')
            and not has_function_privilege('authenticated', 'public.mechanic_job_is_test_fixture_internal(text, text, text, text, text, text, text, text, integer, text)', 'execute')
            and not has_function_privilege('anon', 'public.mechanic_job_milestones_internal_v1(uuid, uuid[])', 'execute')
            and not has_function_privilege('authenticated', 'public.mechanic_job_milestones_internal_v1(uuid, uuid[])', 'execute')
           )::integer as functions_are_internal;

-- Los hitos responden por cada trabajo del taller, una vez.
select 1 / ((select count(*) from public.mechanic_job_milestones_internal_v1('5443b130-cc28-45af-a420-cd500b288890'))
            = (select count(*) from public.mechanic_jobs j
                where j.tenant_id = '5443b130-cc28-45af-a420-cd500b288890' and j.deleted_at is null)
            and (select count(distinct m.job_id) from public.mechanic_job_milestones_internal_v1('5443b130-cc28-45af-a420-cd500b288890') m)
            = (select count(*) from public.mechanic_jobs j
                where j.tenant_id = '5443b130-cc28-45af-a420-cd500b288890' and j.deleted_at is null)
           )::integer as every_job_answered_once;

-- Ningún inicio sin fuente, ninguno después de «lista», y los dos tipos
-- de inicio existen con los trabajos reales.
select 1 / (count(*) filter (where m.started_at is not null
                               and m.started_source is distinct from 'en_curso'
                               and m.started_source is distinct from 'comenzar_tarde') = 0
            and count(*) filter (where m.started_at is null and m.started_source is not null) = 0
            and count(*) filter (where m.started_at > m.ready_at) = 0
            and count(*) filter (where m.started_source = 'en_curso') > 0
            and count(*) filter (where m.legacy_start_invented) > 0
           )::integer as no_start_invented
  from public.mechanic_job_milestones_internal_v1('5443b130-cc28-45af-a420-cd500b288890') m;

-- Un trabajo pedido por su id responde sólo él.
select 1 / ((select count(*) from public.mechanic_job_milestones_internal_v1(
               '5443b130-cc28-45af-a420-cd500b288890',
               array[(select j.id from public.mechanic_jobs j
                       where j.tenant_id = '5443b130-cc28-45af-a420-cd500b288890'
                         and j.deleted_at is null
                       order by j.arrival_date desc limit 1)])) = 1)::integer as one_job_by_id;

-- Una aprobación tomada del trabajo nunca es el sello de la conversión ni el
-- del cierre.
select 1 / (count(*) = 0)::integer as no_approval_from_a_stamp
  from public.mechanic_job_milestones_internal_v1('5443b130-cc28-45af-a420-cd500b288890') m
  join public.mechanic_jobs j on j.id = m.job_id
 where m.approved_source = 'trabajo'
   and ((j.converted_at is not null and abs(extract(epoch from m.approved_at - j.converted_at)) < 5)
        or abs(extract(epoch from m.approved_at - m.ready_at)) < 120
        or abs(extract(epoch from m.approved_at - m.delivered_at)) < 120);
