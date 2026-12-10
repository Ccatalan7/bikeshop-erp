begin;
select plan(43);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- R-47 (20261210004300 y 20261210021700): los hitos de cada trabajo, en
-- sombra, y la regla de «trabajo de prueba» de la base. Todo es sintético, en diciembre de 2026
-- (Chile, -03 en verano). El taller abre de lunes a viernes de 10:30 a 19:00
-- y los sábados de 10:30 a 15:30; el viernes 25 es Navidad y cierra.

insert into public.chile_public_holidays (holiday_date, name, source) values
  ('2026-12-25', 'Navidad', 'prueba')
on conflict (holiday_date) do nothing;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('b4700000-0000-4000-8000-000000000001', 'Hitos', 'hitos@example.invalid', 'America/Santiago', true),
  ('b4700000-0000-4000-8000-000000000002', 'Otro taller', 'otro-hitos@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.website_settings (tenant_id, key, value) values
  ('b4700000-0000-4000-8000-000000000001', 'business_hours_json', jsonb_build_object('periods',
    jsonb_build_array(
      jsonb_build_object('open', jsonb_build_object('day', 1, 'time', '1030'), 'close', jsonb_build_object('day', 1, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 2, 'time', '1030'), 'close', jsonb_build_object('day', 2, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 3, 'time', '1030'), 'close', jsonb_build_object('day', 3, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 4, 'time', '1030'), 'close', jsonb_build_object('day', 4, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 5, 'time', '1030'), 'close', jsonb_build_object('day', 5, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 6, 'time', '1030'), 'close', jsonb_build_object('day', 6, 'time', '1530')))
  )::text);

select is(
  (select calendar.closed from public.workshop_calendar_days calendar
    where calendar.tenant_id = 'b4700000-0000-4000-8000-000000000001' and calendar.day = '2026-12-25'),
  true, 'el calendario del taller cierra Navidad');

insert into public.customers (id, tenant_id, name, is_active) values
  ('b4700000-0000-4000-8000-000000000011', 'b4700000-0000-4000-8000-000000000001', 'Ana Prueba', true),
  ('b4700000-0000-4000-8000-000000000012', 'b4700000-0000-4000-8000-000000000001', 'Test Cliente', true),
  ('b4700000-0000-4000-8000-000000000013', 'b4700000-0000-4000-8000-000000000002', 'Otra Clienta', true);

insert into public.job_statuses (id, tenant_id, name, code, phase, sort_order, is_system, is_active)
select v.id::uuid, v.tenant::uuid, v.name, v.code, v.phase, v.sort_order, false, true
  from (values
    ('b4700000-0000-4000-8000-000000000501', 'b4700000-0000-4000-8000-000000000001', 'Pendiente', 'PENDIENTE', 'todo', 0),
    ('b4700000-0000-4000-8000-000000000502', 'b4700000-0000-4000-8000-000000000001', 'COMENZAR', 'COMENZAR', 'in_progress', 4),
    ('b4700000-0000-4000-8000-000000000503', 'b4700000-0000-4000-8000-000000000001', 'En Curso', 'EN_CURSO', 'in_progress', 3),
    ('b4700000-0000-4000-8000-000000000504', 'b4700000-0000-4000-8000-000000000001', 'Terminado', 'FINALIZADO', 'complete', 1),
    ('b4700000-0000-4000-8000-000000000505', 'b4700000-0000-4000-8000-000000000001', 'Entregado', 'ENTREGADO', 'complete', 3),
    ('b4700000-0000-4000-8000-000000000506', 'b4700000-0000-4000-8000-000000000002', 'Terminado', 'FINALIZADO', 'complete', 1)
  ) as v(id, tenant, name, code, phase, sort_order)
 where not exists (
   select 1 from public.job_statuses existing
    where existing.tenant_id = v.tenant::uuid and existing.code = v.code);
create temporary table st on commit drop as
select tenant_id, code, id from public.job_statuses
 where tenant_id in ('b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000002');

-- Los trabajos, sembrados sin sus comandos ni sus disparadores.
set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type,
  workflow_kind, intake_kind, status, status_id, approved_by_customer, quotation_status,
  client_request, total_cost, arrival_date, approved_at, started_at, completed_at,
  delivered_at, deleted_at, created_by)
select v.id::uuid, v.tenant::uuid, v.customer::uuid, v.number, 'service',
       'quotation', 'bike', v.code,
       (select st.id from st where st.tenant_id = v.tenant::uuid and st.code = v.code),
       false, 'pending', 'Mantención', 20000,
       v.arrival::timestamptz, v.approved::timestamptz, v.started::timestamptz,
       v.completed::timestamptz, v.delivered::timestamptz, v.deleted::timestamptz,
       'b4700000-0000-4000-8000-000000000091'
  from (values
    -- H1: todo medido.
    ('b4700000-0000-4000-8000-000000000201', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H1', 'ENTREGADO',
     '2026-12-14 10:00:00-03', '2026-12-14 15:00:00-03', '2026-12-15 11:00:00-03', '2026-12-15 16:00:00-03', '2026-12-16 12:00:00-03', null),
    -- H2: «Comenzar» el miércoles a las 18:10; terminada el jueves. El inicio
    -- guardado es el del término.
    ('b4700000-0000-4000-8000-000000000202', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H2', 'FINALIZADO',
     '2026-12-16 10:00:00-03', '2026-12-16 11:00:00-03', '2026-12-17 14:00:00-03', '2026-12-17 14:00:00-03', null, null),
    -- H3: «Comenzar» el jueves 24 a las 18:00; Navidad cierra.
    ('b4700000-0000-4000-8000-000000000203', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H3', 'FINALIZADO',
     '2026-12-24 10:00:00-03', null, null, '2026-12-26 13:00:00-03', null, null),
    -- H4: «Comenzar» a mediodía, sin «En curso».
    ('b4700000-0000-4000-8000-000000000204', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H4', 'FINALIZADO',
     '2026-12-14 10:00:00-03', null, null, '2026-12-14 17:00:00-03', null, null),
    -- H5: terminada directo; el inicio guardado es el del término.
    ('b4700000-0000-4000-8000-000000000205', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H5', 'FINALIZADO',
     '2026-12-14 09:00:00-03', null, '2026-12-14 16:30:30-03', '2026-12-14 16:30:00-03', null, null),
    -- H6: entregada sin pasar por «lista».
    ('b4700000-0000-4000-8000-000000000206', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H6', 'ENTREGADO',
     '2026-12-15 10:00:00-03', null, null, null, '2026-12-15 12:00:00-03', null),
    -- H7: terminada, reabierta y terminada otra vez.
    ('b4700000-0000-4000-8000-000000000207', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H7', 'FINALIZADO',
     '2026-12-14 10:00:00-03', null, '2026-12-14 11:00:00-03', '2026-12-14 13:00:00-03', null, null),
    -- H8: un «En curso» deshecho.
    ('b4700000-0000-4000-8000-000000000208', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H8', 'FINALIZADO',
     '2026-12-15 09:00:00-03', null, null, '2026-12-15 15:00:00-03', null, null),
    -- H9 y H10: terminadas en tanda por la misma persona.
    ('b4700000-0000-4000-8000-000000000209', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H9', 'FINALIZADO',
     '2026-12-16 09:00:00-03', null, null, '2026-12-16 18:50:00-03', null, null),
    ('b4700000-0000-4000-8000-000000000210', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H10', 'FINALIZADO',
     '2026-12-16 09:00:00-03', null, null, '2026-12-16 18:51:00-03', null, null),
    -- H11: «Comenzar» tarde, pero aprobada al día siguiente.
    ('b4700000-0000-4000-8000-000000000211', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H11', 'FINALIZADO',
     '2026-12-16 10:00:00-03', '2026-12-17 12:00:00-03', null, '2026-12-17 17:00:00-03', null, null),
    -- H12: de antes del registro de cambios.
    ('b4700000-0000-4000-8000-000000000212', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H12', 'ENTREGADO',
     '2026-11-02 10:00:00-03', null, '2026-11-03 15:00:20-03', '2026-11-03 15:00:00-03', '2026-11-04 11:00:00-03', null),
    -- H13: de prueba.
    ('b4700000-0000-4000-8000-000000000213', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000012', 'PG-H13', 'EN_CURSO',
     '2026-12-14 10:00:00-03', null, '2026-12-14 10:30:00-03', null, null, null),
    -- H14: «Comenzar» tarde y terminada esa misma tarde.
    ('b4700000-0000-4000-8000-000000000214', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H14', 'FINALIZADO',
     '2026-12-14 10:00:00-03', '2026-12-14 11:00:00-03', null, '2026-12-14 18:30:00-03', null, null),
    -- H16: terminada sola; en el otro taller, la misma persona termina otro
    -- trabajo un minuto después.
    ('b4700000-0000-4000-8000-000000000216', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H16', 'FINALIZADO',
     '2026-12-17 09:00:00-03', null, null, '2026-12-17 12:00:00-03', null, null),
    -- H17: borrado.
    ('b4700000-0000-4000-8000-000000000217', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H17', 'FINALIZADO',
     '2026-12-14 10:00:00-03', null, null, '2026-12-14 12:00:00-03', null, '2026-12-14 13:00:00-03'),
    -- H18: el presupuesto se convirtió el martes a las 10:00, antes del
    -- cierre: es cuando el taller anotó el sí.
    ('b4700000-0000-4000-8000-000000000218', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000011', 'PG-H18', 'FINALIZADO',
     '2026-12-14 16:00:00-03', null, null, '2026-12-15 15:00:00-03', null, null),
    -- O1: del otro taller.
    ('b4700000-0000-4000-8000-000000000215', 'b4700000-0000-4000-8000-000000000002', 'b4700000-0000-4000-8000-000000000013', 'PG-O1', 'FINALIZADO',
     '2026-12-17 09:00:00-03', null, null, '2026-12-17 12:01:00-03', null, null)
  ) as v(id, tenant, customer, number, code, arrival, approved, started, completed, delivered, deleted);

insert into public.mechanic_job_status_transitions (id, tenant_id, job_id, occurred_at,
  to_status, to_status_id, to_phase, to_triggers_start, to_triggers_completion,
  to_triggers_delivery, actor_user_id, undoes_transition_id)
select v.id::uuid, v.tenant::uuid, v.job::uuid, v.at::timestamptz, v.code,
       (select st.id from st where st.tenant_id = v.tenant::uuid and st.code = v.code),
       case v.code when 'PENDIENTE' then 'todo'
                   when 'FINALIZADO' then 'complete' when 'ENTREGADO' then 'complete'
                   else 'in_progress' end,
       v.code = 'EN_CURSO', v.code = 'FINALIZADO', v.code = 'ENTREGADO',
       v.actor::uuid, v.undoes::uuid
  from (values
    ('b4700000-0000-4000-8000-000000000301', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000201', '2026-12-14 15:05:00-03', 'COMENZAR',   'b4700000-0000-4000-8000-000000000091', null),
    ('b4700000-0000-4000-8000-000000000302', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000201', '2026-12-15 11:00:00-03', 'EN_CURSO',   'b4700000-0000-4000-8000-000000000091', null),
    ('b4700000-0000-4000-8000-000000000303', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000201', '2026-12-15 16:00:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000091', null),
    ('b4700000-0000-4000-8000-000000000304', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000201', '2026-12-16 12:00:00-03', 'ENTREGADO',  'b4700000-0000-4000-8000-000000000091', null),
    ('b4700000-0000-4000-8000-000000000311', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000202', '2026-12-16 18:10:00-03', 'COMENZAR',   'b4700000-0000-4000-8000-000000000092', null),
    ('b4700000-0000-4000-8000-000000000312', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000202', '2026-12-17 14:00:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000092', null),
    ('b4700000-0000-4000-8000-000000000321', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000203', '2026-12-24 18:00:00-03', 'COMENZAR',   'b4700000-0000-4000-8000-000000000091', null),
    ('b4700000-0000-4000-8000-000000000322', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000203', '2026-12-26 13:00:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000091', null),
    ('b4700000-0000-4000-8000-000000000331', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000204', '2026-12-14 12:00:00-03', 'COMENZAR',   'b4700000-0000-4000-8000-000000000091', null),
    ('b4700000-0000-4000-8000-000000000332', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000204', '2026-12-14 17:00:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000091', null),
    ('b4700000-0000-4000-8000-000000000341', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000205', '2026-12-14 16:30:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000092', null),
    ('b4700000-0000-4000-8000-000000000351', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000206', '2026-12-15 12:00:00-03', 'ENTREGADO',  'b4700000-0000-4000-8000-000000000092', null),
    ('b4700000-0000-4000-8000-000000000361', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000207', '2026-12-14 11:00:00-03', 'EN_CURSO',   'b4700000-0000-4000-8000-000000000091', null),
    ('b4700000-0000-4000-8000-000000000362', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000207', '2026-12-14 13:00:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000091', null),
    ('b4700000-0000-4000-8000-000000000363', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000207', '2026-12-14 15:00:00-03', 'EN_CURSO',   'b4700000-0000-4000-8000-000000000091', null),
    ('b4700000-0000-4000-8000-000000000364', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000207', '2026-12-14 16:00:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000091', null),
    ('b4700000-0000-4000-8000-000000000371', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000208', '2026-12-15 10:45:00-03', 'EN_CURSO',   'b4700000-0000-4000-8000-000000000092', null),
    ('b4700000-0000-4000-8000-000000000372', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000208', '2026-12-15 10:46:00-03', 'PENDIENTE',  'b4700000-0000-4000-8000-000000000092', 'b4700000-0000-4000-8000-000000000371'),
    ('b4700000-0000-4000-8000-000000000373', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000208', '2026-12-15 15:00:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000092', null),
    ('b4700000-0000-4000-8000-000000000381', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000209', '2026-12-16 18:50:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000093', null),
    ('b4700000-0000-4000-8000-000000000382', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000210', '2026-12-16 18:51:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000093', null),
    ('b4700000-0000-4000-8000-000000000391', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000211', '2026-12-16 17:30:00-03', 'COMENZAR',   'b4700000-0000-4000-8000-000000000094', null),
    ('b4700000-0000-4000-8000-000000000392', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000211', '2026-12-17 17:00:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000094', null),
    ('b4700000-0000-4000-8000-000000000393', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000213', '2026-12-14 10:30:00-03', 'EN_CURSO',   'b4700000-0000-4000-8000-000000000095', null),
    ('b4700000-0000-4000-8000-000000000394', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000214', '2026-12-14 18:00:00-03', 'COMENZAR',   'b4700000-0000-4000-8000-000000000095', null),
    ('b4700000-0000-4000-8000-000000000395', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000214', '2026-12-14 18:30:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000095', null),
    ('b4700000-0000-4000-8000-000000000396', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000216', '2026-12-17 12:00:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000094', null),
    ('b4700000-0000-4000-8000-000000000397', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000217', '2026-12-14 12:00:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000096', null),
    ('b4700000-0000-4000-8000-000000000399', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000218', '2026-12-15 15:00:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000097', null),
    ('b4700000-0000-4000-8000-000000000398', 'b4700000-0000-4000-8000-000000000002', 'b4700000-0000-4000-8000-000000000215', '2026-12-17 12:01:00-03', 'FINALIZADO', 'b4700000-0000-4000-8000-000000000094', null)
  ) as v(id, tenant, job, at, code, actor, undoes);

-- Las aprobaciones: la primera de H1 se deshizo.
insert into public.mechanic_job_approvals (id, tenant_id, job_id, scope, channel, actor_id,
  approved_at, undone_at, operation_key) values
  ('b4700000-0000-4000-8000-000000000401', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000201',
   'quote', 'whatsapp_text', 'b4700000-0000-4000-8000-000000000091', '2026-12-14 14:00:00-03', '2026-12-14 14:10:00-03', 'r47-h1-a'),
  ('b4700000-0000-4000-8000-000000000402', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000201',
   'quote', 'whatsapp_button', null, '2026-12-14 15:00:00-03', null, 'r47-h1-b'),
  ('b4700000-0000-4000-8000-000000000403', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000203',
   'quote', 'erp', 'b4700000-0000-4000-8000-000000000091', '2026-12-24 12:00:00-03', null, 'r47-h3'),
  ('b4700000-0000-4000-8000-000000000404', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000211',
   'quote', 'in_person', 'b4700000-0000-4000-8000-000000000094', '2026-12-17 12:00:00-03', null, 'r47-h11');

-- Los avisos del presupuesto: H1 salió por WhatsApp y después por correo; el
-- de H2 no salió.
insert into public.workshop_customer_notices (id, tenant_id, job_id, customer_id, kind, channel,
  source_id, source_at, state, available_at, expires_at, sent_at) values
  ('b4700000-0000-4000-8000-000000000701', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000201',
   'b4700000-0000-4000-8000-000000000011', 'quote_ready', 'whatsapp', gen_random_uuid(), '2026-12-14 12:00:00-03',
   'sent', '2026-12-14 12:00:00-03', '2026-12-15 12:00:00-03', '2026-12-14 12:00:00-03'),
  ('b4700000-0000-4000-8000-000000000702', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000201',
   'b4700000-0000-4000-8000-000000000011', 'quote_ready', 'email', gen_random_uuid(), '2026-12-14 12:00:00-03',
   'sent', '2026-12-14 12:05:00-03', '2026-12-15 12:00:00-03', '2026-12-14 12:05:00-03'),
  ('b4700000-0000-4000-8000-000000000703', 'b4700000-0000-4000-8000-000000000001', 'b4700000-0000-4000-8000-000000000202',
   'b4700000-0000-4000-8000-000000000011', 'quote_ready', 'whatsapp', gen_random_uuid(), '2026-12-16 11:00:00-03',
   'skipped', '2026-12-16 11:00:00-03', '2026-12-17 11:00:00-03', null);
-- Dos aprobaciones guardadas que son sellos del cierre: H4, la conversión
-- del presupuesto al terminar; H16, marcada al cerrar. La de H18 es una
-- conversión anotada antes del cierre.
update public.mechanic_jobs
   set approved_at = '2026-12-14 17:00:00-03', converted_at = '2026-12-14 17:00:00-03'
 where id = 'b4700000-0000-4000-8000-000000000204';
update public.mechanic_jobs
   set approved_at = '2026-12-15 10:00:00-03', converted_at = '2026-12-15 10:00:00-03'
 where id = 'b4700000-0000-4000-8000-000000000218';
update public.mechanic_jobs
   set approved_at = '2026-12-17 12:01:00-03'
 where id = 'b4700000-0000-4000-8000-000000000216';
set local session_replication_role = origin;

create temporary table h on commit drop as
select j.job_number, m.*
  from public.mechanic_job_milestones_internal_v1('b4700000-0000-4000-8000-000000000001') m
  join public.mechanic_jobs j on j.id = m.job_id;

-- ---------------------------------------------------------------------------
-- Qué trabajos responde
-- ---------------------------------------------------------------------------

select is((select string_agg(job_number, ',' order by job_number) from h),
  'PG-H1,PG-H10,PG-H11,PG-H12,PG-H13,PG-H14,PG-H16,PG-H18,PG-H2,PG-H3,PG-H4,PG-H5,PG-H6,PG-H7,PG-H8,PG-H9',
  'cada trabajo del taller, sin el borrado ni los del otro taller');
select is((select count(*)::integer from public.mechanic_job_milestones_internal_v1(
            'b4700000-0000-4000-8000-000000000001', array['b4700000-0000-4000-8000-000000000201'::uuid])),
  1, 'pedido por su id, responde sólo ese trabajo');
select is((select count(*)::integer from public.mechanic_job_milestones_internal_v1(
            'b4700000-0000-4000-8000-000000000001', array['b4700000-0000-4000-8000-000000000215'::uuid])),
  0, 'un trabajo de otro taller no responde');

-- ---------------------------------------------------------------------------
-- H1: todo medido
-- ---------------------------------------------------------------------------

select is((select quote_sent_at from h where job_number = 'PG-H1'), '2026-12-14 12:00:00-03'::timestamptz,
  'presupuesto enviado: el primer aviso que salió');
select is((select quote_sent_channel from h where job_number = 'PG-H1'), 'whatsapp', 'con su canal');
select is((select approved_at || ' ' || approved_source || ' ' || approved_channel from h where job_number = 'PG-H1'),
  '2026-12-14 15:00:00-03'::timestamptz || ' aprobacion whatsapp_button',
  'aprobación: la del registro que no se deshizo, con su canal');
select is((select queued_at from h where job_number = 'PG-H1'), '2026-12-14 15:05:00-03'::timestamptz, '«Comenzar»');
select is((select queued_late from h where job_number = 'PG-H1'), false, 'marcado antes de las 17:00');
select is((select started_at || ' ' || started_source from h where job_number = 'PG-H1'),
  '2026-12-15 11:00:00-03'::timestamptz || ' en_curso', 'inicio medido: el primer «En curso»');
select is((select ready_at || ' ' || ready_source from h where job_number = 'PG-H1'),
  '2026-12-15 16:00:00-03'::timestamptz || ' estado', 'lista: el primer estado que termina');
select is((select delivered_at || ' ' || delivered_source from h where job_number = 'PG-H1'),
  '2026-12-16 12:00:00-03'::timestamptz || ' estado', 'entregada: el primer estado que entrega');
select is((select array[ready_in_batch, delivered_without_ready, reopened, legacy_start_invented] from h where job_number = 'PG-H1'),
  array[false, false, false, false], 'sin tanda, con «lista», sin reabrir y con su inicio real guardado');

-- ---------------------------------------------------------------------------
-- El inicio que no se midió
-- ---------------------------------------------------------------------------

select is((select started_at || ' ' || started_source from h where job_number = 'PG-H2'),
  '2026-12-17 10:30:00-03'::timestamptz || ' comenzar_tarde',
  '«Comenzar» desde las 17:00 ya aprobado: la apertura siguiente, estimada');
select is((select queued_late from h where job_number = 'PG-H2'), true, 'marcado a las 18:10');
select is((select approved_at || ' ' || approved_source || ' ' || coalesce(approved_channel, '-') from h where job_number = 'PG-H2'),
  '2026-12-16 11:00:00-03'::timestamptz || ' trabajo -', 'sin registro, la aprobación guardada en el trabajo, sin canal');
select is((select quote_sent_at from h where job_number = 'PG-H2'), null::timestamptz, 'un aviso que no salió no es un envío');
select is((select array[coalesce(approved_at::text, '-'), coalesce(approved_source, '-'), legacy_approved_at::text] from h where job_number = 'PG-H4'),
  array['-', '-', ('2026-12-14 17:00:00-03'::timestamptz)::text],
  'la conversión al cerrar es un sello, no la decisión del cliente: desconocida, y queda la guardada');
select is((select array[coalesce(approved_at::text, '-'), legacy_approved_at::text] from h where job_number = 'PG-H16'),
  array['-', ('2026-12-17 12:01:00-03'::timestamptz)::text],
  'una aprobación marcada al cerrar tampoco');
select is((select approved_at || ' ' || approved_source from h where job_number = 'PG-H18'),
  '2026-12-15 10:00:00-03'::timestamptz || ' trabajo',
  'una conversión anotada antes del cierre es cuando el taller anotó el sí');
select is((select coalesce(approved_channel, '-') from h where job_number = 'PG-H18'), '-',
  'y no tiene canal');
select is((select legacy_start_invented from h where job_number = 'PG-H2'), true,
  'el inicio guardado es el del término, aunque hubo «Comenzar»');
select is((select started_at from h where job_number = 'PG-H3'), '2026-12-26 10:30:00-03'::timestamptz,
  'Navidad cierra: la apertura siguiente es el sábado');
select is((select array[started_at::text, started_source] from h where job_number = 'PG-H4'),
  array[null::text, null::text], '«Comenzar» a mediodía sin «En curso»: inicio desconocido');
select is((select queued_late from h where job_number = 'PG-H4'), false, 'a mediodía no es tarde');
select is((select array[started_at::text, started_source] from h where job_number = 'PG-H11'),
  array[null::text, null::text], '«Comenzar» tarde antes de aprobar: desconocido');
select is((select array[started_at::text, started_source] from h where job_number = 'PG-H14'),
  array[null::text, null::text], 'la apertura siguiente queda después de «lista»: desconocido');
select is((select array[started_at::text, started_source] from h where job_number = 'PG-H5'),
  array[null::text, null::text], 'terminada directo: inicio desconocido');
select is((select legacy_start_invented from h where job_number = 'PG-H5'), true,
  'y el inicio guardado fue inventado al terminar');
select is((select array[started_at::text, coalesce(legacy_start_invented, false)::text] from h where job_number = 'PG-H8'),
  array[null::text, 'false'], 'un «En curso» deshecho no cuenta');
select is((select count(*)::integer from h where started_at > ready_at), 0, 'ningún inicio después de «lista»');

-- ---------------------------------------------------------------------------
-- Las marcas
-- ---------------------------------------------------------------------------

select is((select array[ready_at::text, delivered_at::text] from h where job_number = 'PG-H6'),
  array[null::text, ('2026-12-15 12:00:00-03'::timestamptz)::text], 'entregada sin «lista»');
select is((select array[delivered_without_ready, ready_in_batch] from h where job_number = 'PG-H6'),
  array[true, null], 'se marca, y la tanda no aplica');
select is((select started_at || ' ' || ready_at || ' ' || reopened from h where job_number = 'PG-H7'),
  '2026-12-14 11:00:00-03'::timestamptz || ' ' || '2026-12-14 13:00:00-03'::timestamptz || ' true',
  'reabierta: el inicio y «lista» son los primeros, y se marca');
select is((select string_agg(job_number || ':' || ready_in_batch, ',' order by job_number) from h
            where job_number in ('PG-H9', 'PG-H10', 'PG-H16', 'PG-H4')),
  'PG-H10:true,PG-H16:false,PG-H4:false,PG-H9:true',
  'en tanda: la misma persona terminó otro trabajo del taller a menos de 3 minutos');
select is((select array[has_moves::text, ready_source, delivered_source, coalesce(delivered_without_ready::text, '-'), legacy_start_invented::text]
             from h where job_number = 'PG-H12'),
  array['false', 'trabajo', 'trabajo', '-', 'true'], 'sin cambios registrados: las horas del trabajo, con su fuente');

-- ---------------------------------------------------------------------------
-- La regla de «trabajo de prueba»
-- ---------------------------------------------------------------------------

select is((select string_agg(job_number, ',') from h where is_test_fixture), 'PG-H13',
  'el trabajo de «Test Cliente» es de prueba');
select ok(not exists (
    select 1 from public.workshop_active_jobs_internal_v1('b4700000-0000-4000-8000-000000000001') active
     where active.job_number = 'PG-H13')
  and exists (
    select 1 from public.workshop_active_jobs_internal_v1('b4700000-0000-4000-8000-000000000001') active
     where active.job_number = 'PG-H2'),
  'la tabla de trabajos activos deja fuera el de prueba con la misma regla');
select ok(public.mechanic_job_is_test_fixture_internal(null, null, null, null, null, 'TEST', null, null, null, null)
      and not public.mechanic_job_is_test_fixture_internal(null, null, null, null, null, 'Testarossa', null, null, null, null)
      and public.mechanic_job_is_test_fixture_internal(null, null, null, null, null, 'Ana', 'Test', 'Bike', null, null)
      and not public.mechanic_job_is_test_fixture_internal(null, null, null, null, null, 'Ana', null, null, null, null),
  'cliente o bici que se llaman «test»; una bici sin nombre no es de prueba');
select ok(public.mechanic_job_is_test_fixture_internal(null, 'Revisar [TEST]', null, null, null, 'Ana', null, null, null, null)
      and public.mechanic_job_is_test_fixture_internal(null, null, null, null, 'datos de test perfil', 'Ana', null, null, null, null)
      and public.mechanic_job_is_test_fixture_internal(null, null, null, null, null, 'Ana', null, null, null, 'DUMMY-9')
      and not public.mechanic_job_is_test_fixture_internal('PG-9', 'Mantención testeada', null, null, null, 'Ana', 'Trek', 'Marlin', 2022, 'WTU1'),
  'las marcas de prueba del texto, y una palabra parecida no lo es');

-- ---------------------------------------------------------------------------
-- Quién la puede llamar
-- ---------------------------------------------------------------------------

select ok(not has_function_privilege('anon', 'public.mechanic_job_milestones_internal_v1(uuid, uuid[])', 'execute')
      and not has_function_privilege('authenticated', 'public.mechanic_job_milestones_internal_v1(uuid, uuid[])', 'execute'),
  'los hitos son internos');
select ok(not has_function_privilege('anon', 'public.mechanic_job_is_test_fixture_internal(text, text, text, text, text, text, text, text, integer, text)', 'execute')
      and not has_function_privilege('authenticated', 'public.mechanic_job_is_test_fixture_internal(text, text, text, text, text, text, text, text, integer, text)', 'execute'),
  'la regla de prueba es interna');
select is((select p.prosecdef from pg_catalog.pg_proc p
            where p.oid = 'public.mechanic_job_is_test_fixture_internal(text, text, text, text, text, text, text, text, integer, text)'::regprocedure),
  false, 'la regla va sin security definer, para incrustarse');

select * from finish();
rollback;
