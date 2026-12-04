-- La base avisa cuando se está ahogando (20261204020000, 20261204030000).
-- Corridas, usuarios y taller inventados; todo se deshace al final.
begin;
select plan(25);

-- ---------------------------------------------------------------------------
-- 1. El veredicto, con los números medidos en producción
-- ---------------------------------------------------------------------------
select is(public.database_strain_verdict_internal(84, 0, 42, 0), false,
  'a normal ten minutes: 84 runs, none late');
select is(public.database_strain_verdict_internal(84, 76, 42, 38), true,
  'the afternoon of 2026-12-03: 76 of 84 late or not started');
select is(public.database_strain_verdict_internal(84, 10, 42, 10), false,
  'one bad stretch alone (2026-11-30) does not ring');
select is(public.database_strain_verdict_internal(84, 30, 42, 2), false,
  'it was bad and it is over: the last five minutes are fine');
select is(public.database_strain_verdict_internal(84, 26, 42, 11), true,
  'a third late and still going rings');
select is(public.database_strain_verdict_internal(10, 10, 5, 5), false,
  'with fewer than fifteen runs it has no opinion');
select is(public.database_strain_verdict_internal(null, null, null, null), false,
  'no numbers is not strain');

-- ---------------------------------------------------------------------------
-- 2. La lectura de las corridas programadas
-- ---------------------------------------------------------------------------
create temporary table strain_clock as
select date_trunc('minute', now()) + interval '1 day' as t;

-- Ochenta corridas de tareas con horario de cron en los diez minutos antes de
-- t: en cada minuto, cuatro a su hora, tres tarde (5 s) y una que no partió.
-- El número de corrida va explícito: la secuencia de pg_cron no es de quien
-- corre la prueba.
insert into cron.job_run_details (runid, jobid, job_pid, database, username, command, status, return_message, start_time, end_time)
select 9900000000 + m * 10 + n, 990001, 1, current_database(), current_user, 'select 1',
       case when n = 8 then 'failed' else 'succeeded' end,
       case when n = 8 then 'job startup timeout' else '1 row' end,
       (select t from strain_clock) - make_interval(mins => m)
         + case when n <= 4 then interval '0.2 seconds' else interval '5 seconds' end,
       (select t from strain_clock) - make_interval(mins => m) + interval '6 seconds'
  from generate_series(1, 10) m, generate_series(1, 8) n;

-- Una tarea de «cada 30 segundos» parte a cualquier segundo: no cuenta.
-- Se programa por la función de pg_cron (la tabla no es de quien corre la
-- prueba) y no llega a correr: la transacción se deshace.
create temporary table strain_seconds_job as
select cron.schedule('strain-test-seconds', '30 seconds', 'select 1') as jobid;
insert into cron.job_run_details (runid, jobid, job_pid, database, username, command, status, return_message, start_time, end_time)
select 9900001000 + m, (select jobid from strain_seconds_job), 1, current_database(), current_user, 'select 1', 'succeeded', '1 row',
       (select t from strain_clock) - make_interval(mins => m) + interval '30 seconds',
       (select t from strain_clock) - make_interval(mins => m) + interval '31 seconds'
  from generate_series(1, 10) m;

select is(
  (public.database_strain_reading_internal((select t from strain_clock))->>'runs')::integer,
  80, 'the reading counts the cron-scheduled runs of the last ten minutes');
select is(
  (public.database_strain_reading_internal((select t from strain_clock))->>'bad')::integer,
  40, 'late by more than three seconds, or not started, is bad');
select is(
  (public.database_strain_reading_internal((select t from strain_clock))->>'recent_runs')::integer,
  40, 'half of them in the last five minutes');
select is(
  (public.database_strain_reading_internal((select t from strain_clock))->>'recent_bad')::integer,
  20, 'and half of those bad');
select is(
  (public.database_strain_reading_internal((select t from strain_clock))->>'strained')::boolean,
  true, 'that is a strained database');
select is(
  (public.database_strain_reading_internal((select t from strain_clock) + interval '2 hours')->>'strained')::boolean,
  false, 'two hours later there is nothing to read, and no strain');

-- Una hora pasada se lee del historial entero, no de las últimas corridas
-- (20261204030000): veinte corridas de un día de 2001, la mitad tarde. Su
-- número es menor que el de las de arriba, como en la tabla real, donde el
-- número crece con la hora.
create temporary table strain_past as
select timestamptz '2001-03-04 12:00:00+00' as t;
insert into cron.job_run_details (runid, jobid, job_pid, database, username, command, status, return_message, start_time, end_time)
select 9800000000 + m * 10 + n, 990001, 1, current_database(), current_user, 'select 1', 'succeeded', '1 row',
       (select t from strain_past) - make_interval(mins => m)
         + case when n = 1 then interval '0.2 seconds' else interval '5 seconds' end,
       (select t from strain_past) - make_interval(mins => m) + interval '6 seconds'
  from generate_series(1, 10) m, generate_series(1, 2) n;
select is(
  (public.database_strain_reading_internal((select t from strain_past))->>'runs')::integer,
  20, 'a past hour is read from the whole history');
select is(
  (public.database_strain_reading_internal((select t from strain_past))->>'bad')::integer,
  10, 'with the same count of late runs');
select ok(
  position('d.runid > v_from' in pg_get_functiondef('public.database_strain_reading_internal(timestamptz)'::regprocedure)) > 0
  and position('or d.runid' in pg_get_functiondef('public.database_strain_reading_internal(timestamptz)'::regprocedure)) = 0,
  'now and a past hour are two reads chosen beforehand: the live pass can use the key of the run history');

-- ---------------------------------------------------------------------------
-- 3. El aviso: uno por administrador activo, a lo más uno por hora
-- ---------------------------------------------------------------------------
insert into public.tenants (id, shop_name) values
  ('5f740000-0000-4000-8000-000000000001', 'Base ahogada');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
)
select id, 'authenticated', 'authenticated', email, '', now(), '{}'::jsonb,
       jsonb_build_object('tenant_id', '5f740000-0000-4000-8000-000000000001'), now(), now()
  from (values
    ('5f740000-0000-4000-8000-000000000091'::uuid, 'ahogada-admin-1@example.invalid'),
    ('5f740000-0000-4000-8000-000000000092'::uuid, 'ahogada-admin-2@example.invalid'),
    ('5f740000-0000-4000-8000-000000000093'::uuid, 'ahogada-mecanico@example.invalid'),
    ('5f740000-0000-4000-8000-000000000094'::uuid, 'ahogada-admin-inactivo@example.invalid')
  ) as people(id, email);
delete from public.user_profiles
 where user_id in (
   '5f740000-0000-4000-8000-000000000091', '5f740000-0000-4000-8000-000000000092',
   '5f740000-0000-4000-8000-000000000093', '5f740000-0000-4000-8000-000000000094');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5f740000-0000-4000-8000-000000000091', '5f740000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5f740000-0000-4000-8000-000000000092', '5f740000-0000-4000-8000-000000000001', 'admin', '{}', null),
  ('5f740000-0000-4000-8000-000000000093', '5f740000-0000-4000-8000-000000000001', 'mechanic', '{}', true),
  ('5f740000-0000-4000-8000-000000000094', '5f740000-0000-4000-8000-000000000001', 'admin', '{}', false);

create temporary table strain_reading as
select public.database_strain_reading_internal((select t from strain_clock)) as r;

select is(
  public.database_strain_alert_internal(
    (select r from strain_reading) || '{"strained": false}'::jsonb,
    (select t from strain_clock)),
  0, 'a reading without strain leaves no notice');

select lives_ok(
  $$select public.database_strain_alert_internal(
      (select r from strain_reading), (select t from strain_clock))$$,
  'a strained reading is told');
select is(
  (select array_agg(recipient_user_id order by recipient_user_id)
     from public.erp_notifications
    where tenant_id = '5f740000-0000-4000-8000-000000000001'
      and type = 'database_strain'),
  array[
    '5f740000-0000-4000-8000-000000000091'::uuid,
    '5f740000-0000-4000-8000-000000000092'::uuid
  ],
  'one notice for each active administrator; not the mechanic, not the inactive one');
select is(
  (select title || ' · ' || severity || ' · ' || (data->>'bad')
     from public.erp_notifications
    where tenant_id = '5f740000-0000-4000-8000-000000000001'
      and type = 'database_strain'
      and recipient_user_id = '5f740000-0000-4000-8000-000000000091'),
  'La base de datos está lenta · warning · 40',
  'the notice says it plainly and keeps the reading');
select is(
  (select body from public.erp_notifications
    where tenant_id = '5f740000-0000-4000-8000-000000000001'
      and type = 'database_strain'
      and recipient_user_id = '5f740000-0000-4000-8000-000000000091'),
  'El ERP y la tienda pueden responder lento. En los últimos 10 minutos, 40 de 80 tareas automáticas partieron tarde o no partieron.',
  'and what it means for the shop');

-- La misma lectura cinco y cincuenta minutos después: ya saben.
select lives_ok(
  $$select public.database_strain_alert_internal(
      (select r from strain_reading), (select t from strain_clock) + interval '5 minutes')$$,
  'the next pass, still strained, does not fail');
select is(
  (select count(*) from public.erp_notifications
    where tenant_id = '5f740000-0000-4000-8000-000000000001'
      and type = 'database_strain'),
  2::bigint, 'and does not tell them again within the hour');

-- Pasada la hora, si sigue ahogada, se vuelve a avisar.
select lives_ok(
  $$select public.database_strain_alert_internal(
      (select r from strain_reading), (select t from strain_clock) + interval '61 minutes')$$,
  'an hour later it is told again');
select is(
  (select count(*) from public.erp_notifications
    where tenant_id = '5f740000-0000-4000-8000-000000000001'
      and type = 'database_strain'),
  4::bigint, 'once more for each administrator');

select * from finish();
rollback;
