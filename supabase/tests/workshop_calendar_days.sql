begin;
select plan(39);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- R-48 (20261209214700): el calendario del taller. Todo es sintético, en
-- diciembre de 2026 y en 2027 (Chile, -03 en verano). El taller abre de lunes
-- a viernes de 10:30 a 19:00 y los sábados de 10:30 a 15:30. El despacho real
-- a Meta queda apagado en la transacción.
update public.whatsapp_outbox_runtime set enabled = false;

-- Los feriados que la prueba usa, por si la copia no los trae.
insert into public.chile_public_holidays (holiday_date, name, source) values
  ('2026-12-25', 'Navidad', 'prueba'),
  ('2027-01-01', 'Año Nuevo', 'prueba'),
  ('2027-03-26', 'Viernes Santo', 'prueba'),
  ('2027-03-27', 'Sábado Santo', 'prueba'),
  ('2027-05-01', 'Día del Trabajo', 'prueba')
on conflict (holiday_date) do nothing;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('b4800000-0000-4000-8000-000000000001', 'Calendario', 'calendario@example.invalid', 'America/Santiago', true),
  ('b4800000-0000-4000-8000-000000000002', 'Otro taller', 'otro-calendario@example.invalid', 'America/Santiago', true);
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('b4800000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'admin-calendario@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('b4800000-0000-4000-8000-000000000092', 'authenticated', 'authenticated',
   'mecanico-otro@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles
 where user_id in ('b4800000-0000-4000-8000-000000000091', 'b4800000-0000-4000-8000-000000000092');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b4800000-0000-4000-8000-000000000091', 'b4800000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('b4800000-0000-4000-8000-000000000092', 'b4800000-0000-4000-8000-000000000002', 'mechanic', '{}', true);

insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  ('b4800000-0000-4000-8000-000000000131', 'b4800000-0000-4000-8000-000000000001',
   'calendario-test', 'Sintético', true);
insert into public.website_settings (tenant_id, key, value) values
  ('b4800000-0000-4000-8000-000000000001', 'business_hours_json', jsonb_build_object('periods',
    jsonb_build_array(
      jsonb_build_object('open', jsonb_build_object('day', 1, 'time', '1030'), 'close', jsonb_build_object('day', 1, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 2, 'time', '1030'), 'close', jsonb_build_object('day', 2, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 3, 'time', '1030'), 'close', jsonb_build_object('day', 3, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 4, 'time', '1030'), 'close', jsonb_build_object('day', 4, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 5, 'time', '1030'), 'close', jsonb_build_object('day', 5, 'time', '1900')),
      jsonb_build_object('open', jsonb_build_object('day', 6, 'time', '1030'), 'close', jsonb_build_object('day', 6, 'time', '1530')))
  )::text);
insert into public.company_settings (tenant_id, key, value) values
  ('b4800000-0000-4000-8000-000000000001', 'workshop_notices_started_at', '2026-12-01T09:00:00Z');

-- ---------------------------------------------------------------------------
-- La siembra
-- ---------------------------------------------------------------------------

select is(
  (select count(*)::integer from public.workshop_calendar_days calendar
    where calendar.tenant_id = 'b4800000-0000-4000-8000-000000000001'),
  (select count(*)::integer from public.chile_public_holidays),
  'un taller nuevo recibe todos los feriados nacionales');
select is(
  (select string_agg(to_char(calendar.day, 'YYYY-MM-DD') || ':' || calendar.closed || ':' || calendar.origin, ',' order by calendar.day)
     from public.workshop_calendar_days calendar
    where calendar.tenant_id = 'b4800000-0000-4000-8000-000000000001'
      and calendar.day in ('2026-12-25', '2027-01-01', '2027-03-26', '2027-03-27', '2027-05-01')),
  '2026-12-25:true:holiday,2027-01-01:true:holiday,2027-03-26:true:holiday,2027-03-27:false:holiday,2027-05-01:true:holiday',
  'los feriados de lunes a viernes y los irrenunciables entran cerrados; el Sábado Santo, abierto');
select ok(public.chile_holiday_irrenunciable_internal('2027-09-19')
      and not public.chile_holiday_irrenunciable_internal('2027-09-17'),
  'el 19-sep es irrenunciable y el feriado adicional del 17, no');

-- ---------------------------------------------------------------------------
-- El turno abierto siguiente
-- ---------------------------------------------------------------------------

select is(public.workshop_notice_open_slot_internal('b4800000-0000-4000-8000-000000000001',
            '2026-12-25 12:00:00-03'), '2026-12-26 10:30:00-03'::timestamptz,
  'lo que caería el 25-dic sale el sábado 26 a las 10:30');
select is(public.workshop_notice_open_slot_internal('b4800000-0000-4000-8000-000000000001',
            '2026-12-24 19:30:00-03'), '2026-12-26 10:30:00-03'::timestamptz,
  'la noche del 24, también al sábado 26');
select is(public.workshop_notice_open_slot_internal('b4800000-0000-4000-8000-000000000001',
            '2026-12-31 20:00:00-03'), '2027-01-02 10:30:00-03'::timestamptz,
  'la noche del 31, con el 1-ene cerrado, el sábado 2 a las 10:30');
select is(public.workshop_notice_open_slot_internal('b4800000-0000-4000-8000-000000000001',
            '2026-12-12 11:00:00-03'), '2026-12-12 11:00:00-03'::timestamptz,
  'un sábado normal sigue abierto');
select is(public.workshop_notice_open_slot_internal('b4800000-0000-4000-8000-000000000001',
            '2027-03-27 11:00:00-03'), '2027-03-27 11:00:00-03'::timestamptz,
  'el Sábado Santo, un feriado que el taller trabaja, sigue abierto');
select is(public.workshop_notice_open_slot_internal('b4800000-0000-4000-8000-000000000001',
            '2027-03-26 08:00:00-03'), '2027-03-27 10:30:00-03'::timestamptz,
  'el Viernes Santo pasa al sábado a las 10:30');
select is(public.workshop_notice_open_slot_internal('b4800000-0000-4000-8000-000000000002',
            '2026-12-25 12:00:00-03'), '2026-12-25 12:00:00-03'::timestamptz,
  'sin horario, la hora tal cual: nunca se pierde');

-- ---------------------------------------------------------------------------
-- Las horas abiertas, para las métricas
-- ---------------------------------------------------------------------------

select is(public.workshop_open_hours_internal('b4800000-0000-4000-8000-000000000001',
            '2026-12-14 00:00:00-03', '2026-12-21 00:00:00-03'), 47.5::numeric,
  'una semana normal: cinco días de 8,5 h y el sábado de 5 h');
select is(public.workshop_open_hours_internal('b4800000-0000-4000-8000-000000000001',
            '2026-12-21 00:00:00-03', '2026-12-28 00:00:00-03'), 39::numeric,
  'la semana de Navidad tiene 8,5 h menos');
select is(public.workshop_open_hours_internal('b4800000-0000-4000-8000-000000000001',
            '2026-12-24 18:00:00-03', '2026-12-26 11:00:00-03'), 1.5::numeric,
  'un tramo que cruza el feriado cuenta sólo lo abierto: 1 h el 24 y 30 min el 26');
select is(public.workshop_open_hours_internal('b4800000-0000-4000-8000-000000000001',
            '2026-12-26 11:00:00-03', '2026-12-24 18:00:00-03'), 0::numeric,
  'un tramo al revés da 0');

-- ---------------------------------------------------------------------------
-- La pasada de los recordatorios
-- ---------------------------------------------------------------------------

insert into public.customers (id, tenant_id, name, phone, email, auth_user_id, is_active) values
  ('b4800000-0000-4000-8000-000000000011', 'b4800000-0000-4000-8000-000000000001',
   'Camila Prueba', '+56 9 1111 2222', null, null, true);
insert into public.job_statuses (id, tenant_id, name, code, phase, sort_order, is_system, is_active)
select v.id::uuid, 'b4800000-0000-4000-8000-000000000001', v.name, v.code, v.phase, v.sort_order, false, true
  from (values
    ('b4800000-0000-4000-8000-000000000503', 'Terminado', 'FINALIZADO', 'complete', 60)
  ) as v(id, name, code, phase, sort_order)
 where not exists (
   select 1 from public.job_statuses existing
    where existing.tenant_id = 'b4800000-0000-4000-8000-000000000001' and existing.code = v.code);

set local session_replication_role = replica;
insert into public.mechanic_jobs (id, tenant_id, customer_id, job_number, job_type,
  workflow_kind, intake_kind, status, status_id, approved_by_customer, quotation_status,
  client_request, total_cost, created_by)
values ('b4800000-0000-4000-8000-000000000221', 'b4800000-0000-4000-8000-000000000001',
        'b4800000-0000-4000-8000-000000000011', 'PG-C1', 'service', 'quotation', 'bike', 'FINALIZADO',
        (select id from public.job_statuses
          where tenant_id = 'b4800000-0000-4000-8000-000000000001' and code = 'FINALIZADO'),
        false, 'approved', 'Mantención', 20000, 'b4800000-0000-4000-8000-000000000091');
set local session_replication_role = origin;

insert into public.conversations (id, tenant_id, type, channel, status, counterparty_type, is_group,
  context_type, context_id, created_by, last_message_at) values
  ('b4800000-0000-4000-8000-000000000401', 'b4800000-0000-4000-8000-000000000001', 'support', 'whatsapp',
   'active', 'customer', false, 'job', 'b4800000-0000-4000-8000-000000000221',
   'b4800000-0000-4000-8000-000000000091', '2026-12-22 12:00:00-03');
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type,
  message_direction, created_at) values
  ('b4800000-0000-4000-8000-000000000621', 'b4800000-0000-4000-8000-000000000401',
   'b4800000-0000-4000-8000-000000000091', 'b4800000-0000-4000-8000-000000000001',
   'lista C1', 'text', 'outbound', '2026-12-22 12:00:00-03');
-- Lista el martes 22 a las 12:00: el recordatorio de los 3 días vence el
-- 25-dic y el de los 10 días, el 1-ene.
insert into public.workshop_customer_notices (id, tenant_id, job_id, customer_id, kind, channel,
  source_id, source_at, actor_id, recipient, state, template_name, message_id, attempt_count,
  available_at, expires_at, sent_at)
values ('b4800000-0000-4000-8000-000000000721', 'b4800000-0000-4000-8000-000000000001',
        'b4800000-0000-4000-8000-000000000221', 'b4800000-0000-4000-8000-000000000011', 'ready',
        'whatsapp', gen_random_uuid(), '2026-12-22 12:00:00-03', 'b4800000-0000-4000-8000-000000000091',
        '56911112222', 'sent', 'taller_sintetica', 'b4800000-0000-4000-8000-000000000621', 1,
        '2026-12-22 12:00:00-03', '2026-12-23 12:00:00-03', '2026-12-22 12:00:00-03');

create temporary view recordatorio as
select notice.occurrence, notice.state, notice.reason, notice.available_at,
       notice.expires_at - notice.available_at as vida
  from public.workshop_customer_notices notice
 where notice.tenant_id = 'b4800000-0000-4000-8000-000000000001'
   and notice.job_id = 'b4800000-0000-4000-8000-000000000221'
   and notice.kind = 'pickup_reminder'
   and notice.channel = 'whatsapp';

-- Sin interruptor, en sombra.
select is(public.workshop_notice_remind_internal('b4800000-0000-4000-8000-000000000001',
            '2026-12-25 12:00:00-03'), 1,
  'el 25-dic a las 12:00 vence el recordatorio de los 3 días');
select is((select state || ':' || reason from recordatorio where occurrence = 1), 'skipped:shadow',
  'en sombra se anota con su motivo, como antes');
select is((select available_at from recordatorio where occurrence = 1), '2026-12-26 10:30:00-03'::timestamptz,
  'y para el sábado 26 a las 10:30, el turno abierto siguiente');

-- Encendido.
insert into public.company_settings (tenant_id, key, value) values
  ('b4800000-0000-4000-8000-000000000001', 'workshop_notice_reminders_mode', 'on');
select is(public.workshop_notice_remind_internal('b4800000-0000-4000-8000-000000000001',
            '2027-01-01 12:00:00-03'), 1,
  'el 1-ene a las 12:00 vence el de los 10 días');
select is((select state || ':' || coalesce(reason, '-') || ':' || available_at::text from recordatorio where occurrence = 2),
  'pending:-:' || '2027-01-02 10:30:00-03'::timestamptz::text,
  'encendido, queda por salir el sábado 2 a las 10:30');
create temporary table vida_antes on commit drop as
select occurrence, vida from recordatorio;

-- ---------------------------------------------------------------------------
-- Corregir el calendario
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'b4800000-0000-4000-8000-000000000091', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'b4800000-0000-4000-8000-000000000091', true);

select throws_ok(
  $$select public.set_workshop_calendar_day_v1('2026-12-25', false)$$,
  '22023', 'workshop_calendar_irrenunciable', 'Navidad no se abre');
select is(public.set_workshop_calendar_day_v1('2027-01-02', true, 'Inventario')
            - 'irrenunciable',
  jsonb_build_object('day', '2027-01-02', 'closed', true, 'name', 'Inventario', 'origin', 'workshop'),
  'un cierre propio se anota con su nombre');
select is((select available_at from recordatorio where occurrence = 2), '2027-01-04 10:30:00-03'::timestamptz,
  'lo que iba a salir ese día pasa al lunes 4 a las 10:30');
select is((select vida from recordatorio where occurrence = 2),
  (select vida from vida_antes where occurrence = 2),
  'con la misma vida');
select is(public.set_workshop_calendar_day_v1('2026-12-26', true, 'Inventario') ->> 'closed', 'true',
  'cerrar el sábado 26');
select is((select state || ':' || reason || ':' || available_at::text from recordatorio where occurrence = 1),
  'skipped:shadow:' || '2026-12-28 10:30:00-03'::timestamptz::text,
  'corre también lo anotado en sombra, al lunes 28');

select is(public.set_workshop_calendar_day_v1('2027-03-27', true) ->> 'closed', 'true',
  'un feriado que el taller trabajaba se puede cerrar');
select is(public.workshop_notice_open_slot_internal('b4800000-0000-4000-8000-000000000001',
            '2027-03-27 11:00:00-03'), '2027-03-29 10:30:00-03'::timestamptz,
  'y la pasada lo salta hasta el lunes');
select is(public.set_workshop_calendar_day_v1('2027-03-27', false) - 'irrenunciable',
  jsonb_build_object('day', '2027-03-27', 'closed', false, 'name', 'Sábado Santo', 'origin', 'holiday'),
  'volver a abrirlo conserva el feriado con su nombre');
select is(public.set_workshop_calendar_day_v1('2027-01-02', false) ->> 'origin', null,
  'abrir un cierre propio lo borra: el día vuelve a su semana');
select is((select available_at from recordatorio where occurrence = 2), '2027-01-04 10:30:00-03'::timestamptz,
  'lo que ya se corrió no se adelanta');

select is(
  (select string_agg(to_char(day, 'YYYY-MM-DD') || ':' || closed || ':' || irrenunciable, ',' order by day)
     from public.workshop_calendar_v1('2026-12-20', '2027-01-10')),
  '2026-12-25:true:true,2026-12-26:true:false,2027-01-01:true:true',
  'el calendario se lee con sus irrenunciables');
select is(
  (select sum(week_hours) from public.workshop_calendar_v1('2026-12-20', '2027-01-10') where closed),
  22::numeric,
  'y con lo que cada cierre le quita a la semana: 8,5 h, 5 h y 8,5 h');

-- Otro taller, sin permiso de ajustes.
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'b4800000-0000-4000-8000-000000000092', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'b4800000-0000-4000-8000-000000000092', true);
select throws_ok(
  $$select public.set_workshop_calendar_day_v1('2027-02-01', true, 'Vacaciones')$$,
  '42501', 'workshop_calendar_not_allowed', 'sin permiso de ajustes no se corrige');
select is((select count(*)::integer from public.workshop_calendar_v1('2026-12-20', '2027-01-10')
            where name = 'Inventario'), 0,
  'otro taller no lee los cierres de éste');
set local role authenticated;
create temporary table ajeno on commit drop as
select count(*)::integer as filas from public.workshop_calendar_days
 where tenant_id = 'b4800000-0000-4000-8000-000000000001';
reset role;
select is((select filas from ajeno), 0, 'ni por la tabla');

select ok(not has_function_privilege('anon', 'public.set_workshop_calendar_day_v1(date,boolean,text)', 'EXECUTE')
      and not has_function_privilege('anon', 'public.workshop_calendar_v1(date,date)', 'EXECUTE')
      and not has_function_privilege('authenticated', 'public.workshop_open_hours_internal(uuid,timestamptz,timestamptz)', 'EXECUTE')
      and not has_function_privilege('authenticated', 'public.workshop_calendar_seed_internal(uuid,date)', 'EXECUTE'),
  'los comandos no son de anon y lo interno no es de nadie');

-- ---------------------------------------------------------------------------
-- Un feriado nacional nuevo
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', 'b4800000-0000-4000-8000-000000000091', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'b4800000-0000-4000-8000-000000000091', true);
select is(public.set_workshop_calendar_day_v1('2027-11-09', true, 'Vacaciones') ->> 'origin', 'workshop',
  'el taller anota sus vacaciones');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.chile_public_holidays (holiday_date, name, source) values
  ('2027-11-02', 'Feriado de prueba', 'prueba'),
  ('2027-11-09', 'Feriado de prueba', 'prueba'),
  ('2027-11-13', 'Feriado de prueba en sábado', 'prueba')
on conflict (holiday_date) do nothing;
select is(
  (select string_agg(to_char(calendar.day, 'YYYY-MM-DD') || ':' || calendar.closed || ':' || calendar.origin || ':' || calendar.name,
                     ',' order by calendar.day)
     from public.workshop_calendar_days calendar
    where calendar.tenant_id = 'b4800000-0000-4000-8000-000000000001'
      and calendar.day in ('2027-11-02', '2027-11-09', '2027-11-13')),
  '2027-11-02:true:holiday:Feriado de prueba,2027-11-09:true:workshop:Vacaciones,2027-11-13:false:holiday:Feriado de prueba en sábado',
  'un feriado nacional nuevo entra solo, cerrado, y en sábado abierto; lo que el taller decidió no se pisa');
select is(
  (select count(*)::integer from public.workshop_calendar_days calendar
    where calendar.tenant_id = 'b4800000-0000-4000-8000-000000000002'
      and calendar.day in ('2027-11-02', '2027-11-09', '2027-11-13')), 3,
  'y entra a todos los talleres');

select * from finish();
rollback;
