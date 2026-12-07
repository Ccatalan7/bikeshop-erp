-- B2.3 del plan del ciclo del trabajo (R-27): los hechos del trabajo como
-- líneas en la conversación (`conversation_job_events_v1`). Necesita la forma
-- de producción (`workshop_customer_notices`):
-- scripts/db/test_production_shape.sh. Datos sintéticos, con rollback.
begin;
select plan(12);

select has_function('public', 'conversation_job_events_v1', array['uuid', 'timestamp with time zone'],
  'la lectura de los hechos del chat existe');
select ok(not has_function_privilege('anon', 'public.conversation_job_events_v1(uuid,timestamptz)', 'EXECUTE'),
  'sin sesión no se lee');
select is((select prosecdef from pg_proc where oid = 'public.conversation_job_events_v1(uuid,timestamptz)'::regprocedure),
  false, 'lee como quien llama');

-- Dos talleres. En el primero, un coworker, dos clientes y sus trabajos.
insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('b2300000-0000-4000-8000-000000000001', 'Chat con trabajos', 'chat@example.invalid', 'America/Santiago'),
  ('b2300000-0000-4000-8000-000000000002', 'Otro taller', 'otro@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b2300000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'chat@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('b2300000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'otro@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles
 where user_id in ('b2300000-0000-4000-8000-000000000011', 'b2300000-0000-4000-8000-000000000012');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b2300000-0000-4000-8000-000000000011', 'b2300000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('b2300000-0000-4000-8000-000000000012', 'b2300000-0000-4000-8000-000000000002', 'admin', '{}', true);

insert into public.customers (id, tenant_id, name, is_active) values
  ('b2300000-0000-4000-8000-000000000101', 'b2300000-0000-4000-8000-000000000001', 'Cliente del chat', true),
  ('b2300000-0000-4000-8000-000000000102', 'b2300000-0000-4000-8000-000000000001', 'Otro cliente', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('b2300000-0000-4000-8000-000000000301', 'b2300000-0000-4000-8000-000000000001',
   'b2300000-0000-4000-8000-000000000101', 'Scott', 'Aspect 960'),
  ('b2300000-0000-4000-8000-000000000302', 'b2300000-0000-4000-8000-000000000001',
   'b2300000-0000-4000-8000-000000000101', 'Trek', 'Marlin 5');

-- Los estados vienen con el taller y su etapa sale del código (B0.1).
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by
) values
  -- 201: vinculado, en recepción, presupuesto de 43.000.
  ('b2300000-0000-4000-8000-000000000201', 'b2300000-0000-4000-8000-000000000001', 'PG-B23-1',
   'b2300000-0000-4000-8000-000000000101', 'b2300000-0000-4000-8000-000000000301',
   'quotation', 'pending', now() + interval '7 days',
   'PENDIENTE', (select id from public.job_statuses where tenant_id = 'b2300000-0000-4000-8000-000000000001' and code = 'PENDIENTE'), 'NORMAL', 'Mantención', 43000, 'b2300000-0000-4000-8000-000000000011'),
  -- 202: vinculado y entregado.
  ('b2300000-0000-4000-8000-000000000202', 'b2300000-0000-4000-8000-000000000001', 'PG-B23-2',
   'b2300000-0000-4000-8000-000000000101', 'b2300000-0000-4000-8000-000000000302',
   'service', null, null,
   'ENTREGADO', (select id from public.job_statuses where tenant_id = 'b2300000-0000-4000-8000-000000000001' and code = 'ENTREGADO'), 'NORMAL', 'Frenos', 25000, 'b2300000-0000-4000-8000-000000000011'),
  -- 203: del mismo cliente, abierto y sin vincular.
  ('b2300000-0000-4000-8000-000000000203', 'b2300000-0000-4000-8000-000000000001', 'PG-B23-3',
   'b2300000-0000-4000-8000-000000000101', null,
   'service', null, null,
   'EN_CURSO', (select id from public.job_statuses where tenant_id = 'b2300000-0000-4000-8000-000000000001' and code = 'EN_CURSO'), 'NORMAL', 'Rueda suelta', 12000, 'b2300000-0000-4000-8000-000000000011'),
  -- 204: del mismo cliente, cerrado y sin vincular: no aparece.
  ('b2300000-0000-4000-8000-000000000204', 'b2300000-0000-4000-8000-000000000001', 'PG-B23-4',
   'b2300000-0000-4000-8000-000000000101', null,
   'service', null, null,
   'CANCELADO', (select id from public.job_statuses where tenant_id = 'b2300000-0000-4000-8000-000000000001' and code = 'CANCELADO'), 'NORMAL', 'Viejo', 0, 'b2300000-0000-4000-8000-000000000011'),
  -- 205: de otro cliente: no aparece en el chat del primero.
  ('b2300000-0000-4000-8000-000000000205', 'b2300000-0000-4000-8000-000000000001', 'PG-B23-5',
   'b2300000-0000-4000-8000-000000000102', null,
   'service', null, null,
   'EN_CURSO', (select id from public.job_statuses where tenant_id = 'b2300000-0000-4000-8000-000000000001' and code = 'EN_CURSO'), 'NORMAL', 'Ajeno', 9000, 'b2300000-0000-4000-8000-000000000011'),
  -- 206: vinculado pero borrado: no aparece (abajo).
  ('b2300000-0000-4000-8000-000000000206', 'b2300000-0000-4000-8000-000000000001', 'PG-B23-6',
   'b2300000-0000-4000-8000-000000000101', null,
   'service', null, null,
   'EN_CURSO', (select id from public.job_statuses where tenant_id = 'b2300000-0000-4000-8000-000000000001' and code = 'EN_CURSO'), 'NORMAL', 'Borrado', 5000, 'b2300000-0000-4000-8000-000000000011');
-- 206 se elimina por su comando, con su huella.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b2300000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b2300000-0000-4000-8000-000000000011', true);
select public.set_mechanic_job_archived(
  'b2300000-0000-4000-8000-000000000206', true, 'Duplicado', 'b23-eliminar');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
-- 202 se pagó entero sin factura enlazada.
update public.mechanic_jobs set is_paid = true
 where id = 'b2300000-0000-4000-8000-000000000202';
-- Un presupuesto se aprueba con al menos una línea.
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values ('b2300000-0000-4000-8000-000000000001', 'b2300000-0000-4000-8000-000000000201',
  'Mantención', 'service', 1, 43000, 43000, 'none');

-- El chat de WhatsApp del cliente: el cliente es el vínculo principal y los
-- trabajos quedan como vínculos secundarios, como en producción.
insert into public.conversations (id, tenant_id, type, channel, title, status, created_by)
values
  ('b2300000-0000-4000-8000-000000000401', 'b2300000-0000-4000-8000-000000000001',
   'support', 'whatsapp', 'Cliente del chat', 'active', null),
  ('b2300000-0000-4000-8000-000000000402', 'b2300000-0000-4000-8000-000000000001',
   'support', 'whatsapp', 'Otro cliente', 'active', null);
insert into public.conversation_contexts (conversation_id, context_type, context_id, is_primary, tenant_id, added_at)
values
  ('b2300000-0000-4000-8000-000000000401', 'customer', 'b2300000-0000-4000-8000-000000000101', true,
   'b2300000-0000-4000-8000-000000000001', now() - interval '3 days'),
  ('b2300000-0000-4000-8000-000000000401', 'job', 'b2300000-0000-4000-8000-000000000201', false,
   'b2300000-0000-4000-8000-000000000001', now() - interval '1 day'),
  ('b2300000-0000-4000-8000-000000000401', 'job', 'b2300000-0000-4000-8000-000000000202', false,
   'b2300000-0000-4000-8000-000000000001', now() - interval '20 days'),
  ('b2300000-0000-4000-8000-000000000401', 'job', 'b2300000-0000-4000-8000-000000000206', false,
   'b2300000-0000-4000-8000-000000000001', now() - interval '2 days'),
  -- El segundo chat quedó con un trabajo como principal («Vincular chat»).
  ('b2300000-0000-4000-8000-000000000402', 'job', 'b2300000-0000-4000-8000-000000000205', true,
   'b2300000-0000-4000-8000-000000000001', now() - interval '1 day');

-- El coworker registra el sí en el mesón.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b2300000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b2300000-0000-4000-8000-000000000011', true);
select public.register_mechanic_job_approval_v1(
  'b2300000-0000-4000-8000-000000000201', 'in_person', null, 'b23-meson');

-- Se deshace y se vuelve a registrar por teléfono.
select public.undo_mechanic_job_approval_v1(
  (select id from public.mechanic_job_approvals
    where job_id = 'b2300000-0000-4000-8000-000000000201' and undone_at is null),
  'Se registró por error');
select public.register_mechanic_job_approval_v1(
  'b2300000-0000-4000-8000-000000000201', 'phone', null, 'b23-telefono');

-- El taller lo pasa a En curso por el comando de siempre.
select public.transition_mechanic_job_status(
  'b2300000-0000-4000-8000-000000000201',
  (select id from public.job_statuses
    where tenant_id = 'b2300000-0000-4000-8000-000000000001' and code = 'EN_CURSO'),
  'b23-en-curso');

-- El presupuesto salió por WhatsApp hace una hora.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.workshop_customer_notices (
  tenant_id, job_id, customer_id, kind, channel, source_id, source_at,
  recipient, state, available_at, expires_at, sent_at
) values (
  'b2300000-0000-4000-8000-000000000001', 'b2300000-0000-4000-8000-000000000201',
  'b2300000-0000-4000-8000-000000000101', 'quote_ready', 'whatsapp',
  'b2300000-0000-4000-8000-000000000201', now() - interval '1 hour',
  '+56900000000', 'sent', now() - interval '1 hour', now() + interval '1 day',
  now() - interval '1 hour'
);
-- Uno de otro trabajo del mismo cliente que no está en el chat: no aparece.
insert into public.workshop_customer_notices (
  tenant_id, job_id, customer_id, kind, channel, source_id, source_at,
  recipient, state, available_at, expires_at, sent_at
) values (
  'b2300000-0000-4000-8000-000000000001', 'b2300000-0000-4000-8000-000000000204',
  'b2300000-0000-4000-8000-000000000101', 'quote_ready', 'whatsapp',
  'b2300000-0000-4000-8000-000000000204', now() - interval '2 hours',
  '+56900000000', 'sent', now() - interval '2 hours', now() + interval '1 day',
  now() - interval '2 hours'
);

-- Un relleno del historial con la hora equivocada, ya corregido (deshecho):
-- no es un hecho del taller y no da línea.
insert into public.mechanic_job_approvals (
  tenant_id, job_id, scope, channel, approved_total, snapshot, evidence,
  approved_at, operation_key, undone_at, undo_reason
) values (
  'b2300000-0000-4000-8000-000000000001', 'b2300000-0000-4000-8000-000000000201',
  'quote', 'whatsapp_text', null, '{}'::jsonb, '{"backfill": true}'::jsonb,
  now() - interval '3 hours', 'backfill:b23-corregido', now() - interval '1 minute',
  'Relleno corregido'
);

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b2300000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b2300000-0000-4000-8000-000000000011', true);

create temp table hechos as
select * from public.conversation_job_events_v1('b2300000-0000-4000-8000-000000000401');

select is((select string_agg(kind, ',' order by kind) from hechos where job_number = 'PG-B23-1'),
          'approval_undone,approved,approved,quote_sent,status',
          'presupuesto, aprobado, deshecho, aprobado otra vez y el estado');
select is((select kind from hechos where job_number = 'PG-B23-1' order by occurred_at limit 1),
          'quote_sent', 'van en el orden en que pasaron: el presupuesto salió antes');
select is((select string_agg(coalesce(label, '-') || ':' || coalesce(amount::bigint::text, '-'), ',' order by label, kind)
             from hechos where kind in ('approved', 'approval_undone')),
          'En persona:43000,En persona:43000,Por teléfono:43000',
          'cada aprobación dice su canal y su monto');
select is((select label from hechos where kind = 'status'),
          (select name from public.job_statuses
            where tenant_id = 'b2300000-0000-4000-8000-000000000001' and code = 'EN_CURSO'),
          'el estado se dice con el nombre del taller');
select is((select count(*)::int from hechos where job_number = 'PG-B23-4'),
          0, 'lo de un trabajo cerrado y sin vincular no entra');
select is((select count(*)::int from hechos where label = 'WhatsApp escrito'),
          0, 'un relleno corregido no da línea de aprobado ni de deshecho');
select is((select count(*)::int
             from public.conversation_job_events_v1('b2300000-0000-4000-8000-000000000401',
                                                     now() + interval '1 minute')),
          0, 'desde una hora futura no hay hechos');

-- Otro taller no lee los hechos.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b2300000-0000-4000-8000-000000000012"}', true);
select set_config('request.jwt.claim.sub', 'b2300000-0000-4000-8000-000000000012', true);
select is((select count(*)::int from public.conversation_job_events_v1('b2300000-0000-4000-8000-000000000401')),
          0, 'otro taller no ve los hechos del chat');

-- Sin sesión tampoco.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select is((select count(*)::int from public.conversation_job_events_v1('b2300000-0000-4000-8000-000000000401')),
          0, 'sin taller activo no hay hechos');

select * from finish();
rollback;
