begin;
select plan(19);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- B6.1 (20261207200000): «lista para retiro» sale al entrar a Para retirar
-- (Terminado), no en Probado —control de calidad, en el taller— ni en Retiro
-- sin servicio. Y un aviso omitido porque el trabajo siguió de largo se
-- rearma cuando el momento vuelve a pasar de verdad (PG-00674, 2026-11-11).
-- Todo es sintético, a horas fijas del 5 de noviembre de 2026 (Chile, -03);
-- el despacho real a Meta queda apagado en la transacción.
update public.whatsapp_outbox_runtime set enabled = false;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('b6100000-0000-4000-8000-000000000001', 'Lista', 'lista@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('b6100000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'equipo-lista@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = 'b6100000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b6100000-0000-4000-8000-000000000091', 'b6100000-0000-4000-8000-000000000001', 'admin', '{}', true);

insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  ('b6100000-0000-4000-8000-000000000131', 'b6100000-0000-4000-8000-000000000001',
   'lista-test', 'Sintético', true);
insert into public.website_settings (tenant_id, key, value) values
  ('b6100000-0000-4000-8000-000000000001', 'store_url', 'https://lista.example.invalid/');
insert into public.company_settings (tenant_id, key, value) values
  ('b6100000-0000-4000-8000-000000000001', 'workshop_notices_started_at', '2026-11-05T09:00:00Z');

select is(
  public.record_whatsapp_template_reviews_v1('b6100000-0000-4000-8000-000000000001', jsonb_build_array(
    jsonb_build_object('name', 'bicicleta_lista_retiro', 'language', 'es_CL', 'status', 'APPROVED'))),
  1, 'la plantilla de la bici lista está aprobada');

insert into public.customers (id, tenant_id, name, phone, email, auth_user_id, is_active) values
  ('b6100000-0000-4000-8000-000000000011', 'b6100000-0000-4000-8000-000000000001',
   'Cliente Lista', '+56 9 1111 2222', null, null, true),
  ('b6100000-0000-4000-8000-000000000012', 'b6100000-0000-4000-8000-000000000001',
   'Cliente Sin Celular', null, null, null, true);

-- Los estados que hacen falta, con su etapa; uno propio de la tienda en
-- Para retirar.
insert into public.job_statuses (id, tenant_id, name, code, phase, sort_order, is_system, is_active)
select v.id::uuid, 'b6100000-0000-4000-8000-000000000001', v.name, v.code, v.phase, v.sort_order, false, true
  from (values
    ('b6100000-0000-4000-8000-000000000501', 'En Curso', 'EN_CURSO', 'in_progress', 30),
    ('b6100000-0000-4000-8000-000000000502', 'Probado', 'PROBADO', 'in_progress', 50),
    ('b6100000-0000-4000-8000-000000000503', 'Terminado', 'FINALIZADO', 'complete', 60),
    ('b6100000-0000-4000-8000-000000000504', 'Retiro sin servicio', 'RETIRO_SIN_SERVICIO', 'complete', 65),
    ('b6100000-0000-4000-8000-000000000505', 'Lista para retiro', 'LISTA_RETIRO', 'complete', 66)
  ) as v(id, name, code, phase, sort_order)
 where not exists (
   select 1 from public.job_statuses existing
    where existing.tenant_id = 'b6100000-0000-4000-8000-000000000001' and existing.code = v.code);
update public.job_statuses set stage = 'para_retirar'
 where tenant_id = 'b6100000-0000-4000-8000-000000000001' and code = 'LISTA_RETIRO';
create temporary table st on commit drop as
select code, id, stage from public.job_statuses
 where tenant_id = 'b6100000-0000-4000-8000-000000000001';

-- Trabajos sembrados sin sus comandos, en el estado de su caso a las 10:15.
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type,
  workflow_kind, intake_kind, status, status_id, approved_by_customer, client_request, total_cost, created_by)
select v.id::uuid, 'b6100000-0000-4000-8000-000000000001', v.customer::uuid, v.number, 'service',
       'service', 'bike', v.code, (select id from st where code = v.code), false, 'Mantención', 20000,
       'b6100000-0000-4000-8000-000000000091'
  from (values
    -- L1: pasa a Probado, el control de calidad.
    ('b6100000-0000-4000-8000-000000000201', 'b6100000-0000-4000-8000-000000000011', 'PG-L1', 'PROBADO'),
    -- L2: se devuelve sin servicio.
    ('b6100000-0000-4000-8000-000000000202', 'b6100000-0000-4000-8000-000000000011', 'PG-L2', 'RETIRO_SIN_SERVICIO'),
    -- L3: un estado propio de la tienda en Para retirar.
    ('b6100000-0000-4000-8000-000000000203', 'b6100000-0000-4000-8000-000000000011', 'PG-L3', 'LISTA_RETIRO'),
    -- L4: Terminado a las 10:00 y de vuelta a En Curso a las 10:01.
    ('b6100000-0000-4000-8000-000000000204', 'b6100000-0000-4000-8000-000000000011', 'PG-L4', 'EN_CURSO'),
    -- L5: Terminado a las 10:00, y sigue Terminado.
    ('b6100000-0000-4000-8000-000000000205', 'b6100000-0000-4000-8000-000000000011', 'PG-L5', 'FINALIZADO'),
    -- L6: Terminado a las 10:00, sin celular.
    ('b6100000-0000-4000-8000-000000000206', 'b6100000-0000-4000-8000-000000000012', 'PG-L6', 'FINALIZADO')
  ) as v(id, customer, number, code);

insert into public.mechanic_job_status_transitions (id, tenant_id, job_id, occurred_at, from_status,
  to_status, to_status_id, to_stage, to_phase, to_triggers_completion, to_triggers_delivery, actor_user_id)
select v.id::uuid, 'b6100000-0000-4000-8000-000000000001', v.job::uuid, v.at::timestamptz, v.from_code,
       v.to_code, (select id from st where code = v.to_code), v.to_stage,
       case when v.to_code in ('EN_CURSO', 'PROBADO') then 'in_progress' else 'complete' end,
       v.to_code = 'FINALIZADO', false, 'b6100000-0000-4000-8000-000000000091'
  from (values
    ('b6100000-0000-4000-8000-000000000301', 'b6100000-0000-4000-8000-000000000201', '2026-11-05 10:00:00-03', 'EN_CURSO', 'PROBADO', 'taller'),
    ('b6100000-0000-4000-8000-000000000302', 'b6100000-0000-4000-8000-000000000202', '2026-11-05 10:00:00-03', 'EN_CURSO', 'RETIRO_SIN_SERVICIO', 'para_retirar'),
    -- Una fila sin su etapa: la regla la lee del estado.
    ('b6100000-0000-4000-8000-000000000303', 'b6100000-0000-4000-8000-000000000203', '2026-11-05 10:00:00-03', 'EN_CURSO', 'LISTA_RETIRO', null),
    ('b6100000-0000-4000-8000-000000000304', 'b6100000-0000-4000-8000-000000000204', '2026-11-05 10:00:00-03', 'EN_CURSO', 'FINALIZADO', 'para_retirar'),
    ('b6100000-0000-4000-8000-000000000314', 'b6100000-0000-4000-8000-000000000204', '2026-11-05 10:01:00-03', 'FINALIZADO', 'EN_CURSO', 'taller'),
    ('b6100000-0000-4000-8000-000000000305', 'b6100000-0000-4000-8000-000000000205', '2026-11-05 10:00:00-03', 'EN_CURSO', 'FINALIZADO', 'para_retirar'),
    ('b6100000-0000-4000-8000-000000000306', 'b6100000-0000-4000-8000-000000000206', '2026-11-05 10:00:00-03', 'EN_CURSO', 'FINALIZADO', 'para_retirar')
  ) as v(id, job, at, from_code, to_code, to_stage);
set local session_replication_role = origin;

create temporary view lista_avisos as
select job.job_number, notice.state, notice.reason, notice.source_id, notice.template_name
  from public.workshop_customer_notices notice
  join public.mechanic_jobs job on job.id = notice.job_id and job.tenant_id = notice.tenant_id
 where notice.tenant_id = 'b6100000-0000-4000-8000-000000000001'
   and notice.kind = 'ready' and notice.channel = 'whatsapp';

-- ---------------------------------------------------------------------------
-- La pasada de las 10:15
-- ---------------------------------------------------------------------------

select ok((public.process_workshop_customer_notices_v1('2026-11-05 10:15:00-03') ->> 'in_hours')::boolean,
  'la pasada de las 10:15 corre en horario');

select is((select count(*)::integer from lista_avisos where job_number = 'PG-L1'), 0,
  'Probado no es «lista»: es el control de calidad, en el taller');
select is((select count(*)::integer from lista_avisos where job_number = 'PG-L2'), 0,
  'Retiro sin servicio tampoco es «lista»');
select is((select state || ':' || coalesce(template_name, '') from lista_avisos where job_number = 'PG-L3'),
  'sent:bicicleta_lista_retiro',
  'un estado propio en Para retirar avisa, aunque la fila no traiga su etapa');
select is((select state || ':' || coalesce(reason, '') from lista_avisos where job_number = 'PG-L4'),
  'skipped:job_moved_on', 'el Terminado que volvió a En Curso al minuto no sale');
select is((select state from lista_avisos where job_number = 'PG-L5'), 'sent',
  'el Terminado de siempre sale');
select is((select state || ':' || coalesce(reason, '') from lista_avisos where job_number = 'PG-L6'),
  'skipped:no_mobile', 'sin celular se omite con su motivo');

-- ---------------------------------------------------------------------------
-- A las 11:00 los tres pasan otra vez a Terminado
-- ---------------------------------------------------------------------------

set local session_replication_role = replica;
update public.mechanic_jobs
   set status = 'FINALIZADO', status_id = (select id from st where code = 'FINALIZADO')
 where id = 'b6100000-0000-4000-8000-000000000204';
insert into public.mechanic_job_status_transitions (id, tenant_id, job_id, occurred_at, from_status,
  to_status, to_status_id, to_stage, to_phase, to_triggers_completion, to_triggers_delivery, actor_user_id)
select v.id::uuid, 'b6100000-0000-4000-8000-000000000001', v.job::uuid, v.at::timestamptz, v.from_code,
       v.to_code, (select id from st where code = v.to_code),
       case v.to_code when 'FINALIZADO' then 'para_retirar' else 'taller' end,
       case v.to_code when 'FINALIZADO' then 'complete' else 'in_progress' end,
       v.to_code = 'FINALIZADO', false, 'b6100000-0000-4000-8000-000000000091'
  from (values
    ('b6100000-0000-4000-8000-000000000324', 'b6100000-0000-4000-8000-000000000204', '2026-11-05 11:00:00-03', 'EN_CURSO', 'FINALIZADO'),
    ('b6100000-0000-4000-8000-000000000315', 'b6100000-0000-4000-8000-000000000205', '2026-11-05 10:30:00-03', 'FINALIZADO', 'EN_CURSO'),
    ('b6100000-0000-4000-8000-000000000325', 'b6100000-0000-4000-8000-000000000205', '2026-11-05 11:00:00-03', 'EN_CURSO', 'FINALIZADO'),
    ('b6100000-0000-4000-8000-000000000316', 'b6100000-0000-4000-8000-000000000206', '2026-11-05 10:30:00-03', 'FINALIZADO', 'EN_CURSO'),
    ('b6100000-0000-4000-8000-000000000326', 'b6100000-0000-4000-8000-000000000206', '2026-11-05 11:00:00-03', 'EN_CURSO', 'FINALIZADO')
  ) as v(id, job, at, from_code, to_code);
set local session_replication_role = origin;

select ok((public.process_workshop_customer_notices_v1('2026-11-05 11:15:00-03') ->> 'in_hours')::boolean,
  'la pasada de las 11:15 corre en horario');

select is((select state || ':' || source_id::text from lista_avisos where job_number = 'PG-L4'),
  'sent:b6100000-0000-4000-8000-000000000324',
  'el falso comienzo ya no bloquea: sale con el Terminado de las 11:00');
select is((select count(*)::integer from lista_avisos where job_number = 'PG-L4'), 1,
  'y se rearma en su misma fila');
select is((select state || ':' || source_id::text from lista_avisos where job_number = 'PG-L5'),
  'sent:b6100000-0000-4000-8000-000000000305',
  'lo que ya salió vale una vez por trabajo');
select is((select state || ':' || reason || ':' || source_id::text from lista_avisos where job_number = 'PG-L6'),
  'skipped:no_mobile:b6100000-0000-4000-8000-000000000306',
  'lo omitido por otra razón no se rearma');

select ok((public.process_workshop_customer_notices_v1('2026-11-05 11:16:00-03') ->> 'in_hours')::boolean,
  'una pasada más, a las 11:16');
select is((select string_agg(job_number || ':' || state, ',' order by job_number) from lista_avisos),
  'PG-L3:sent,PG-L4:sent,PG-L5:sent,PG-L6:skipped',
  'no arma nada de nuevo: cuatro avisos, L3, L4, L5 y L6');

-- ---------------------------------------------------------------------------
-- Las reglas, sueltas
-- ---------------------------------------------------------------------------

select ok(public.workshop_notice_rearms_internal('delivered', 'skipped', 'job_moved_on',
            '2026-11-05 10:00:00-03', '2026-11-05 11:00:00-03'),
  'una entrega deshecha y repetida también se rearma');
select ok(not public.workshop_notice_rearms_internal('quote_ready', 'skipped', 'job_moved_on',
            '2026-11-05 10:00:00-03', '2026-11-05 11:00:00-03')
          and not public.workshop_notice_rearms_internal('received', 'skipped', 'job_moved_on',
            '2026-11-05 10:00:00-03', '2026-11-05 11:00:00-03'),
  'la recepción y el presupuesto no se rearman');
select ok(not public.workshop_notice_rearms_internal('ready', 'skipped', 'job_moved_on',
            '2026-11-05 11:00:00-03', '2026-11-05 10:00:00-03'),
  'un momento más viejo nunca rearma');
select ok(not public.workshop_notice_ready_status_internal(
            'b6100000-0000-4000-8000-000000000001', null, 'RETIRO_SIN_SERVICIO', 'para_retirar', false)
          and not public.workshop_notice_ready_status_internal(
            'b6100000-0000-4000-8000-000000000001', null, 'PROBADO', 'taller', false)
          and public.workshop_notice_ready_status_internal(
            'b6100000-0000-4000-8000-000000000001', null, 'FINALIZADO', null, false),
  'lista es Para retirar o Terminado; nunca Probado ni Retiro sin servicio');

select * from finish();
rollback;
