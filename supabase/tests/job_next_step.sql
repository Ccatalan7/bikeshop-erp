-- El siguiente paso de un trabajo (flujo del trabajo, bloque 1,
-- 20261215003000): qué sigue en cada trabajo, lo que el botón proponía en
-- cada cambio, el estado como consecuencia de la acción y la vuelta de cada
-- paso. Necesita la forma de producción (`workshop_customer_notices`,
-- `whatsapp_channels`): scripts/db/test_production_shape.sh. Datos
-- sintéticos, con rollback.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(82);

-- 1. Quién puede qué.
select has_function('public', 'transition_mechanic_job_status_v2',
  array['uuid', 'uuid', 'text', 'text', 'text', 'uuid', 'text', 'text', 'uuid'],
  'el cambio de estado lleva el paso, el canal del sí y el estado que se veía');
select ok(to_regprocedure('public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid)') is null,
  'sin una segunda versión con la que PostgREST se confunda');
select ok(not has_function_privilege('anon',
  'public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid,text,text,uuid)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.mechanic_job_next_steps_v1(uuid[])', 'EXECUTE'),
  'sin sesión no se llama ni se lee');
select ok(has_function_privilege('authenticated', 'public.mechanic_job_next_steps_v1(uuid[])', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.job_next_step_set_mode_v1(text)', 'EXECUTE'),
  'el taller lee lo que sigue y el administrador mueve el interruptor');
select ok(not has_function_privilege('authenticated',
    'public.mechanic_job_follow_step_internal(uuid,uuid,text,text,uuid)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.mechanic_job_unfollow_step_internal(uuid,uuid,uuid)', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.mechanic_job_step_plans_internal(uuid,uuid[])', 'EXECUTE')
  and not has_function_privilege('authenticated',
    'public.mechanic_job_remember_plan_internal(uuid,uuid)', 'EXECUTE'),
  'las piezas internas no se llaman desde afuera');

-- 2. Qué sigue, sin datos: la función pura.
select is(public.mechanic_job_next_step_codes('PENDIENTE', 'recepcion', null, 'quotation', 'bike',
    'pending', 0, false, null, 0, false, null, true, false),
  array['diagnose', 'start', 'finish'], 'recién llegado y sin monto: diagnosticar, empezar o terminar');
select is(public.mechanic_job_next_step_codes('DIAGNOSTICO', 'recepcion', null, 'quotation', 'bike',
    'pending', 0, false, null, 0, false, null, true, false),
  array['prepare_quote', 'start'], 'diagnosticado sin monto: armar el presupuesto');
select is(public.mechanic_job_next_step_codes('DIAGNOSTICO', 'recepcion', null, 'quotation', 'bike',
    'pending', 55000, false, null, 55000, false, null, true, false),
  array['send_quote', 'approve', 'finish'], 'con monto y WhatsApp: enviar el presupuesto');
select is(public.mechanic_job_next_step_codes('DIAGNOSTICO', 'recepcion', null, 'quotation', 'bike',
    'pending', 55000, false, null, 55000, false, null, false, false),
  array['approve', 'finish'], 'sin celular para WhatsApp: registrar la aprobación');
select is(public.mechanic_job_next_step_codes('ESPERANDO_APROBACION', 'con_cliente', null, 'quotation',
    'bike', 'pending', 110000, false, null, 110000, true, 110000, true, false),
  array['approve', 'resend_quote', 'decline'], 'enviado y sin respuesta: la aprobación, reenviar o el no');
select is(public.mechanic_job_next_step_codes('ESPERANDO_APROBACION', 'con_cliente', null, 'quotation',
    'bike', 'pending', 84000, false, null, 84000, true, 68000, true, false),
  array['resend_quote', 'approve', 'decline'], 'cambió después de enviarlo: reenviar');
select is(public.mechanic_job_next_step_codes('COMENZAR', 'taller', null, 'quotation', 'bike',
    'approved', 52000, true, 52000, 52000, true, 52000, true, false),
  array['start', 'finish'], 'aprobado y en la cola: empezar');
select is(public.mechanic_job_next_step_codes('EN_CURSO', 'taller', null, 'quotation', 'bike',
    'approved', 161000, true, 149000, 161000, true, 149000, true, false),
  array['ask_change', 'notify_change', 'approve_change'], 'subió después del sí: pedir la aprobación de la diferencia');
select is(public.mechanic_job_next_step_codes('EN_CURSO', 'taller', null, 'service', 'bike',
    null, 12000, true, 12000, 12000, false, null, true, false),
  array['finish', 'missing_part', 'pause'], 'en curso: terminar');
select is(public.mechanic_job_next_step_codes('ESPERANDO_REPUESTOS', 'taller', 'taller', 'service', 'bike',
    null, 18000, true, 18000, 8000, false, null, true, false),
  array['part_arrived', 'continue_without'], 'una espera primero se cierra');
select is(public.mechanic_job_next_step_codes('CONTACTAR', 'con_cliente', 'para_retirar', 'service', 'bike',
    null, 73000, false, null, 73000, false, null, true, false),
  array['contacted', 'collect', 'deliver'], 'el llamado para retirar vuelve a terminado');
select is(public.mechanic_job_next_step_codes('FINALIZADO', 'para_retirar', null, 'service', 'bike',
    null, 73000, false, null, 73000, false, null, true, false),
  array['collect', 'deliver', 'back_to_workshop'], 'terminado con saldo: cobrar, y entregar es otro paso');
select is(public.mechanic_job_next_step_codes('FINALIZADO', 'para_retirar', null, 'service', 'bike',
    null, 5000, false, null, 0, false, null, true, false),
  array['deliver', 'back_to_workshop'], 'pagada y sin retirar: entregar');
select is(public.mechanic_job_next_step_codes('FINALIZADO', 'para_retirar', null, 'quotation', 'bike',
    'pending', 14000, false, null, 14000, false, null, true, false),
  array['approve', 'collect', 'deliver', 'back_to_workshop'],
  'terminada sin la aprobación anotada: primero lo que falta de recepción');
select is(public.mechanic_job_next_step_codes('COMENZAR', 'taller', null, 'quotation', 'bike',
    'pending', 47000, false, null, 47000, true, 55000, true, false),
  array['approve', 'start', 'finish'], 'en el taller sin la aprobación: registrarla, y empezar sigue ahí');
select is(public.mechanic_job_next_step_codes('EN_PAUSA', 'taller', 'taller', 'quotation', 'bike',
    'pending', 18000, false, null, 18000, false, null, true, false),
  array['approve', 'resume', 'finish'], 'en pausa sin la aprobación, lo mismo');
select is(public.mechanic_job_next_step_codes('CONTACTAR', 'con_cliente', 'para_retirar', 'quotation', 'bike',
    'pending', 14000, false, null, 14000, false, null, true, false),
  array['approve', 'contacted', 'collect', 'deliver'],
  'un llamado por una terminada sin aprobación no la devuelve a recepción');
select is(public.mechanic_job_next_step_codes('RETIRO_SIN_SERVICIO', 'para_retirar', null, 'quotation', 'bike',
    'pending', 14000, false, null, 14000, false, null, true, false),
  array['picked_up', 'back_to_workshop'], 'se va sin servicio: no se espera ninguna aprobación');
select is(public.mechanic_job_step_target_code('to_workshop'), 'COMENZAR',
  'pasar al taller la deja en la cola');
select is(public.mechanic_job_next_step_codes('FINALIZADO', 'para_retirar', null, 'warranty', 'bike',
    null, 20000, false, null, 20000, false, null, true, true),
  array['deliver', 'back_to_workshop'], 'una garantía cubierta se entrega sin cobrar');
select is(public.mechanic_job_next_step_codes('ENTREGADO', 'cerrado', null, 'service', 'bike',
    null, 25000, false, null, 25000, false, null, true, false),
  array['collect'], 'entregado que todavía debe: cobrar');
select is(public.mechanic_job_next_step_codes('PRESUPUESTO', 'con_cliente', null, 'quotation',
    'unspecified', 'pending', 30000, false, null, 30000, false, null, true, false),
  array['send_quote', 'approve', 'decline'], 'una cotización sin bici se manda y se contesta');
select is(public.mechanic_job_next_step_codes('PENDIENTE', 'recepcion', null, 'quotation', 'bike',
    'pending', 40000, false, null, 40000, false, null, true, false),
  array['approve', 'send_quote', 'finish'], 'llegó con el precio acordado: el sí del mesón');
select is(public.mechanic_job_next_step_codes('CANCELADO', 'cerrado', null, 'service', 'bike',
    null, 0, false, null, 0, false, null, true, false),
  '{}'::text[], 'cancelado: nada');

-- 3. Un taller con sus trabajos.
insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('b1500000-0000-4000-8000-000000000001', 'Siguiente paso', 'paso@example.invalid', 'America/Santiago'),
  ('b1500000-0000-4000-8000-000000000002', 'Otro taller', 'otro-paso@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b1500000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'admin-paso@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('b1500000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'otro-paso@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles
 where user_id in ('b1500000-0000-4000-8000-000000000011', 'b1500000-0000-4000-8000-000000000012');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b1500000-0000-4000-8000-000000000011', 'b1500000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('b1500000-0000-4000-8000-000000000012', 'b1500000-0000-4000-8000-000000000002', 'admin', '{}', true);
insert into public.whatsapp_channels (id, tenant_id, phone_number_id, display_name, is_active) values
  ('b1500000-0000-4000-8000-000000000021', 'b1500000-0000-4000-8000-000000000001',
   'paso-telefono', 'Taller', true);
insert into public.customers (id, tenant_id, name, phone, is_active) values
  ('b1500000-0000-4000-8000-000000000101', 'b1500000-0000-4000-8000-000000000001',
   'Cliente con celular', '+56 9 1234 5678', true),
  ('b1500000-0000-4000-8000-000000000102', 'b1500000-0000-4000-8000-000000000002',
   'Cliente de otro taller', '+56 9 8765 4321', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('b1500000-0000-4000-8000-000000000301', 'b1500000-0000-4000-8000-000000000001',
   'b1500000-0000-4000-8000-000000000101', 'Bianchi', 'Advantage'),
  ('b1500000-0000-4000-8000-000000000302', 'b1500000-0000-4000-8000-000000000002',
   'b1500000-0000-4000-8000-000000000102', 'Trek', 'Marlin');

-- Un taller nuevo trae ocho estados; el de Viñabike, dieciséis. Los que usan
-- estos pasos, con la etapa que les da su código.
insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active)
select 'b1500000-0000-4000-8000-000000000001', v.name, v.code, 'in_progress', v.sort_order, false, true
from (values ('COMENZAR', 'COMENZAR', 9), ('Contactar', 'CONTACTAR', 10),
             ('En Pausa', 'EN_PAUSA', 11), ('Retiro sin servicio', 'RETIRO_SIN_SERVICIO', 12))
  as v(name, code, sort_order);

create temp table st on commit drop as
select tenant_id, upper(code) as code, id from public.job_statuses
 where tenant_id in ('b1500000-0000-4000-8000-000000000001', 'b1500000-0000-4000-8000-000000000002');

insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
  quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by
)
select v.id::uuid, 'b1500000-0000-4000-8000-000000000001', v.number,
       'b1500000-0000-4000-8000-000000000101', v.bike::uuid, v.kind,
       case when v.kind = 'quotation' then 'pending' end,
       case when v.kind = 'quotation' then now() + interval '10 days' end,
       v.code, (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = v.code),
       'NORMAL', v.request, v.total, 'b1500000-0000-4000-8000-000000000011'
from (values
  -- 201: diagnosticado, presupuesto de 55.000 sin enviar.
  ('b1500000-0000-4000-8000-000000000201', 'PG-B15-1', 'b1500000-0000-4000-8000-000000000301', 'quotation', 'DIAGNOSTICO', 'Diagnóstico', 55000::numeric),
  -- 202: recién llegado, sin monto.
  ('b1500000-0000-4000-8000-000000000202', 'PG-B15-2', 'b1500000-0000-4000-8000-000000000301', 'quotation', 'PENDIENTE', 'Revisión', 0),
  -- 203: un servicio en curso.
  ('b1500000-0000-4000-8000-000000000203', 'PG-B15-3', 'b1500000-0000-4000-8000-000000000301', 'service', 'EN_CURSO', 'Frenos', 12000),
  -- 204: una cotización sin bici.
  ('b1500000-0000-4000-8000-000000000204', 'PG-B15-4', null, 'quotation', 'PENDIENTE', 'Cotiza una rueda', 30000),
  -- 205: terminado, por cobrar.
  ('b1500000-0000-4000-8000-000000000205', 'PG-B15-5', 'b1500000-0000-4000-8000-000000000301', 'service', 'FINALIZADO', 'Mantención', 73000),
  -- 206: cancelado.
  ('b1500000-0000-4000-8000-000000000206', 'PG-B15-6', 'b1500000-0000-4000-8000-000000000301', 'service', 'CANCELADO', 'No vino', 0),
  -- 208: esperando la respuesta del cliente.
  ('b1500000-0000-4000-8000-000000000208', 'PG-B15-8', 'b1500000-0000-4000-8000-000000000301', 'quotation', 'ESPERANDO_APROBACION', 'Transmisión', 84000)
) as v(id, number, bike, kind, code, request, total);
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, status, status_id, priority,
  client_request, total_cost, created_by
) values
  ('b1500000-0000-4000-8000-000000000207', 'b1500000-0000-4000-8000-000000000002', 'PG-B15-7',
   'b1500000-0000-4000-8000-000000000102', 'b1500000-0000-4000-8000-000000000302', 'service',
   'EN_CURSO', (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000002' and code = 'EN_CURSO'),
   'NORMAL', 'Ajeno', 9000, 'b1500000-0000-4000-8000-000000000012');
-- Un presupuesto se aprueba con al menos una línea.
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
select 'b1500000-0000-4000-8000-000000000001', v.job_id::uuid, 'Servicio', 'service', 1,
       v.amount, v.amount, 'none'
from (values ('b1500000-0000-4000-8000-000000000201', 55000::numeric),
             ('b1500000-0000-4000-8000-000000000203', 12000),
             ('b1500000-0000-4000-8000-000000000204', 30000),
             ('b1500000-0000-4000-8000-000000000205', 73000),
             ('b1500000-0000-4000-8000-000000000208', 84000)) as v(job_id, amount);

select is((select string_agg(job_number || ':' || workflow_kind || ':' || intake_kind, ' ' order by job_number)
             from public.mechanic_jobs where job_number in ('PG-B15-1', 'PG-B15-4')),
  'PG-B15-1:quotation:bike PG-B15-4:quotation:unspecified',
  'la cotización sin bici no tiene nada en el taller');

select is((select string_agg(job_number || ':' || total_cost::bigint, ' ' order by job_number)
             from public.mechanic_jobs where job_number in ('PG-B15-1', 'PG-B15-8')),
  'PG-B15-1:55000 PG-B15-8:84000', 'el total sale de sus líneas');

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b1500000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b1500000-0000-4000-8000-000000000011', true);

create temp view ultimo as
select t.* from public.mechanic_job_status_transitions t
 order by t.occurred_at desc, t.created_at desc limit 1;

-- 4. En sombra: no se ve nada y el registro anota.
select is(public.mechanic_job_next_steps_v1(), '{"mode": "shadow", "jobs": []}'::jsonb,
  'en sombra la app no recibe trabajos y no muestra el botón');
select ok((public.transition_mechanic_job_status_v2(
  'b1500000-0000-4000-8000-000000000202',
  (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'DIAGNOSTICO'),
  'b15:menu-diagnostico')) ? 'transition_id', 'el menú cambia el estado como siempre');
select is((select next_step_mode || ' ' || array_to_string(next_steps, ',') || ' '
                  || array_to_string(next_step_targets, ',') || ' ' || coalesce(step, 'menú')
             from ultimo),
  'shadow diagnose,start,finish DIAGNOSTICO,EN_CURSO,FINALIZADO menú', 'el registro guarda lo que el botón proponía');
select is((select agreement from public.mechanic_job_step_agreement
            where job_id = 'b1500000-0000-4000-8000-000000000202'
            order by occurred_at desc limit 1),
  'menu_igual_al_boton', 'y si la persona hizo lo mismo');

select public.register_mechanic_job_approval_v1(
  'b1500000-0000-4000-8000-000000000208', 'phone', null, 'b15:sombra-si');
select is((select status from public.mechanic_jobs where id = 'b1500000-0000-4000-8000-000000000208'),
  'ESPERANDO_APROBACION', 'en sombra el sí no mueve el trabajo');
select public.undo_mechanic_job_approval_v1(
  (select id from public.mechanic_job_approvals
    where job_id = 'b1500000-0000-4000-8000-000000000208' and undone_at is null), 'Prueba');

-- 5. Encendido.
select throws_ok($$select public.job_next_step_set_mode_v1('casi')$$, '22023', null,
  'un modo desconocido no se acepta');
select is(public.job_next_step_set_mode_v1('on'), 'on', 'el administrador lo enciende');

create temp table plan on commit drop as
select value as plan from jsonb_array_elements(public.mechanic_job_next_steps_v1() -> 'jobs');

select is((select string_agg(job.job_number, ' ' order by job.job_number)
             from plan join public.mechanic_jobs job on job.id = (plan.plan ->> 'job_id')::uuid),
  'PG-B15-1 PG-B15-2 PG-B15-3 PG-B15-4 PG-B15-5 PG-B15-8',
  'trae los abiertos del taller, sin los cerrados ni los de otro taller');
select is((select jsonb_path_query_array(plan, '$.steps[*].code') || jsonb_path_query_array(plan, '$.steps[*].target_code')
             from plan where plan ->> 'job_id' = 'b1500000-0000-4000-8000-000000000201'),
  '["send_quote", "approve", "finish", "ESPERANDO_APROBACION", "COMENZAR", "FINALIZADO"]'::jsonb,
  'diagnosticado con monto: enviar el presupuesto, cada paso con su estado');
select is((select (plan ->> 'needs_approval') || ' ' || (plan ->> 'can_message') || ' '
                  || ((plan ->> 'total')::numeric)::bigint
             from plan where plan ->> 'job_id' = 'b1500000-0000-4000-8000-000000000201'),
  'true true 55000', 'sabe que falta el sí y que el cliente tiene WhatsApp');
select is((select jsonb_path_query_array(plan, '$.steps[*].code') || jsonb_path_query_array(plan, '$.steps[*].target_code')
             from plan where plan ->> 'job_id' = 'b1500000-0000-4000-8000-000000000204'),
  '["send_quote", "approve", "decline", "ESPERANDO_APROBACION", "CANCELADO"]'::jsonb,
  'una cotización sin bici: el sí sólo se anota y el no la cierra');
select is(public.mechanic_job_next_steps_v1(array['b1500000-0000-4000-8000-000000000207'::uuid]) -> 'jobs',
  '[]'::jsonb, 'un trabajo de otro taller no se lee');

-- 6. «Empezar» sin el sí: el mismo toque lo anota, y «Deshacer» se lo lleva.
create temp table r on commit drop as
select 'empezar'::text as paso, public.transition_mechanic_job_status_v2(
  'b1500000-0000-4000-8000-000000000201',
  (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'EN_CURSO'),
  'b15:empezar', null, null, null, 'start', 'in_person',
  (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'DIAGNOSTICO')) as respuesta;

select is((select status || ' ' || quotation_status from public.mechanic_jobs
            where id = 'b1500000-0000-4000-8000-000000000201'),
  'EN_CURSO approved', 'empezó, y el presupuesto quedó aprobado');
select is((select channel from public.mechanic_job_approvals
            where job_id = 'b1500000-0000-4000-8000-000000000201' and undone_at is null),
  'in_person', 'con el sí en el mesón anotado');
select is((select step || ' ' || step_source || ' ' || array_to_string(next_steps, ',')
             from ultimo where job_id = 'b1500000-0000-4000-8000-000000000201'),
  'start boton send_quote,approve,finish', 'el registro dice el paso y lo que se proponía antes del sí');
select is((select step_approval_id from ultimo),
  (select id from public.mechanic_job_approvals
    where job_id = 'b1500000-0000-4000-8000-000000000201' and undone_at is null),
  'y la aprobación que nació con el cambio');
select is((select jsonb_path_query_array(respuesta, '$.next_steps.jobs[0].steps[*].code') from r where paso = 'empezar'),
  '["finish", "missing_part", "pause"]'::jsonb, 'la respuesta trae lo que sigue ahora');
select is((select agreement from public.mechanic_job_step_agreement
            where id = (select (respuesta ->> 'transition_id')::uuid from r where paso = 'empezar')),
  'boton', 'y cuenta como botón');

insert into r select 'deshacer', public.transition_mechanic_job_status_v2(
  'b1500000-0000-4000-8000-000000000201',
  (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'DIAGNOSTICO'),
  'b15:deshacer-empezar', null, null, (select (respuesta ->> 'transition_id')::uuid from r where paso = 'empezar'));
select is((select status || ' ' || quotation_status from public.mechanic_jobs
            where id = 'b1500000-0000-4000-8000-000000000201'),
  'DIAGNOSTICO pending', 'deshacer devuelve el estado y el presupuesto queda por aprobar');
select is((select count(*)::int from public.mechanic_job_approvals
            where job_id = 'b1500000-0000-4000-8000-000000000201' and undone_at is null),
  0, 'sin el sí que nació con el cambio');
select is((select (respuesta ->> 'replay')::boolean from (
    select public.transition_mechanic_job_status_v2(
      'b1500000-0000-4000-8000-000000000201',
      (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'DIAGNOSTICO'),
      'b15:deshacer-empezar', null, null,
      (select (respuesta ->> 'transition_id')::uuid from r where paso = 'empezar')) as respuesta) repetida),
  true, 'repetir el deshacer perdido devuelve su recibo, sin error');

-- 7. Lo que la persona estaba viendo.
select throws_ok($$select public.transition_mechanic_job_status_v2(
  'b1500000-0000-4000-8000-000000000201',
  (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'EN_CURSO'),
  'b15:visto-viejo', null, null, null, 'start', null,
  (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'COMENZAR'))$$,
  'P0001', 'job_status_moved', 'si otro equipo ya lo movió, el paso no corre');
select is((select (respuesta ->> 'changed')::boolean from (
    select public.transition_mechanic_job_status_v2(
      'b1500000-0000-4000-8000-000000000201',
      (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'DIAGNOSTICO'),
      'b15:ya-esta', null, null, null, 'diagnose', null,
      (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'PENDIENTE')) as respuesta) igual),
  false, 'pero si ya está donde el paso lo deja, no es un error');
select is((select (respuesta ->> 'changed')::boolean from (
    select public.transition_mechanic_job_status_v2(
      'b1500000-0000-4000-8000-000000000203',
      (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'EN_CURSO'),
      'b15:paso-raro', null, null, null, 'Paso Desconocido!') as respuesta) raro),
  false, 'un paso que la base no conoce no frena el cambio');

-- 8. «No aceptó»: el no queda anotado, y se deshace con el cambio.
insert into r select 'no_acepto', public.transition_mechanic_job_status_v2(
  'b1500000-0000-4000-8000-000000000208',
  (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'RETIRO_SIN_SERVICIO'),
  'b15:no-acepto', null, null, null, 'decline', null,
  (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'ESPERANDO_APROBACION'));
select is((select status || ' ' || quotation_status from public.mechanic_jobs
            where id = 'b1500000-0000-4000-8000-000000000208'),
  'RETIRO_SIN_SERVICIO rejected', 'no aceptó: para retirar, con el presupuesto rechazado');
select is((select jsonb_path_query_array(respuesta, '$.next_steps.jobs[0].steps[*].code')
                  || jsonb_path_query_array(respuesta, '$.next_steps.jobs[0].steps[0].target_code')
             from r where paso = 'no_acepto'),
  '["picked_up", "back_to_workshop", "CANCELADO"]'::jsonb,
  'lo que sigue es que la retire: se cierra sin comprobante ni garantía');
insert into r select 'deshacer_no', public.transition_mechanic_job_status_v2(
  'b1500000-0000-4000-8000-000000000208',
  (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'ESPERANDO_APROBACION'),
  'b15:deshacer-no', null, null, (select (respuesta ->> 'transition_id')::uuid from r where paso = 'no_acepto'));
select is((select status || ' ' || quotation_status from public.mechanic_jobs
            where id = 'b1500000-0000-4000-8000-000000000208'),
  'ESPERANDO_APROBACION pending', 'deshacer vuelve a esperar la respuesta');

-- 9. El sí del cliente mueve el trabajo; el sí deshecho lo devuelve.
select public.register_mechanic_job_approval_v1(
  'b1500000-0000-4000-8000-000000000208', 'phone', null, 'b15:si-telefono');
select is((select status from public.mechanic_jobs where id = 'b1500000-0000-4000-8000-000000000208'),
  'COMENZAR', 'aprobado: queda en la cola del taller sin que nadie lo mueva');
select is((select step || ' ' || step_source from ultimo), 'approve accion',
  'el registro dice que fue consecuencia del sí');
select is((select step_approval_id from ultimo),
  (select id from public.mechanic_job_approvals
    where job_id = 'b1500000-0000-4000-8000-000000000208' and undone_at is null),
  'con la aprobación que lo movió');
select public.undo_mechanic_job_approval_v1(
  (select id from public.mechanic_job_approvals
    where job_id = 'b1500000-0000-4000-8000-000000000208' and undone_at is null), 'Se anotó mal');
select is((select status from public.mechanic_jobs where id = 'b1500000-0000-4000-8000-000000000208'),
  'ESPERANDO_APROBACION', 'deshacer el sí lo devuelve a esperar');
select is((select agreement from public.mechanic_job_step_agreement
            where job_id = 'b1500000-0000-4000-8000-000000000208'
            order by occurred_at desc limit 1),
  'deshecho', 'y la vuelta queda como deshecha, no como vuelta atrás');

-- Un sí a un trabajo que ya está en el taller no lo mueve.
select public.register_mechanic_job_approval_v1(
  'b1500000-0000-4000-8000-000000000203', 'in_person', null, 'b15:si-en-curso');
select is((select status from public.mechanic_jobs where id = 'b1500000-0000-4000-8000-000000000203'),
  'EN_CURSO', 'en el taller, el sí no lo mueve');

-- 10. El presupuesto que sale deja el trabajo esperando.
select is(public.mechanic_job_follow_step_internal(
  'b1500000-0000-4000-8000-000000000001', 'b1500000-0000-4000-8000-000000000201',
  'send_quote', 'b15:envio'), true, 'el presupuesto salió');
select is((select status from public.mechanic_jobs where id = 'b1500000-0000-4000-8000-000000000201'),
  'ESPERANDO_APROBACION', 'y el trabajo espera la respuesta');
select is((select step || ' ' || step_source from ultimo), 'send_quote accion',
  'como consecuencia del envío');
select is(public.mechanic_job_follow_step_internal(
  'b1500000-0000-4000-8000-000000000001', 'b1500000-0000-4000-8000-000000000203',
  'send_quote', 'b15:envio-en-curso'), false, 'un trabajo en el taller se queda donde está');
select is(current_setting('vinabike.job_step', true), '', 'el paso no queda puesto en la sesión');

-- 11. Las esperas vuelven a donde estaban.
select public.transition_mechanic_job_status_v2(
  'b1500000-0000-4000-8000-000000000203',
  (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'EN_PAUSA'),
  'b15:pausar', null, null, null, 'pause');
select is((select jsonb_path_query_array(plan, '$.steps[*].code') || jsonb_path_query_array(plan, '$.steps[*].target_code')
             || jsonb_build_array(plan #>> '{wait,from_code}')
             from (select value as plan from jsonb_array_elements(public.mechanic_job_next_steps_v1(
               array['b1500000-0000-4000-8000-000000000203'::uuid]) -> 'jobs')) p),
  '["resume", "finish", "EN_CURSO", "FINALIZADO", "EN_CURSO"]'::jsonb,
  'en pausa: reanudar vuelve a en curso, que es de donde salió');
select public.transition_mechanic_job_status_v2(
  'b1500000-0000-4000-8000-000000000205',
  (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'CONTACTAR'),
  'b15:llamar');
select is((select jsonb_path_query_array(plan, '$.steps[*].code') || jsonb_path_query_array(plan, '$.steps[*].target_code')
             from (select value as plan from jsonb_array_elements(public.mechanic_job_next_steps_v1(
               array['b1500000-0000-4000-8000-000000000205'::uuid]) -> 'jobs')) p),
  '["contacted", "collect", "deliver", "FINALIZADO", "ENTREGADO"]'::jsonb,
  'un llamado desde terminado vuelve a terminado');
select is((select plan #>> '{wait,from_stage}'
             from (select value as plan from jsonb_array_elements(public.mechanic_job_next_steps_v1(
               array['b1500000-0000-4000-8000-000000000205'::uuid]) -> 'jobs')) p),
  'para_retirar', 'y la pantalla sabe que sigue en la entrega');

-- 11b. Los hechos de cada fase y a qué estado lleva cada paso.
select is((select (plan #>> '{facts,workflow_kind}') || ' ' || (plan #>> '{facts,intake_kind}') || ' '
                  || (plan #> '{facts}' ? 'started_at')::text || ' '
                  || (plan #> '{facts}' ? 'finished_at')::text || ' '
                  || coalesce(plan #>> '{facts,approval,channel}', 'sin aprobación')
             from (select value as plan from jsonb_array_elements(public.mechanic_job_next_steps_v1(
               array['b1500000-0000-4000-8000-000000000203'::uuid]) -> 'jobs')) p),
  'service bike true false in_person', 'trae lo que pasó, y lo que no pasó no viene');
select is((select string_agg(key || ':' || (value ->> 'code'), ' ' order by key)
             from jsonb_each(public.mechanic_job_next_steps_v1(
               array['b1500000-0000-4000-8000-000000000203'::uuid]) -> 'targets')
            where key in ('to_workshop', 'finish', 'deliver')),
  'deliver:ENTREGADO finish:FINALIZADO to_workshop:COMENZAR',
  'la pantalla sabe a qué estado lleva cada paso de cualquier fase');
select ok(not has_function_privilege('authenticated',
    'public.mechanic_job_phase_facts_internal(uuid,uuid[])', 'EXECUTE')
  and not has_function_privilege('anon',
    'public.mechanic_job_phase_facts_internal(uuid,uuid[])', 'EXECUTE'),
  'los hechos se leen sólo por la lectura de la app');

-- 11c. Registrar la aprobación de un trabajo que ya está en el taller no lo
-- mueve, y el paso lo dice.
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status, quotation_valid_until,
  status, status_id, priority, client_request, total_cost, created_by
) values (
  'b1500000-0000-4000-8000-000000000210', 'b1500000-0000-4000-8000-000000000001', 'PG-B15-10',
  'b1500000-0000-4000-8000-000000000101', 'b1500000-0000-4000-8000-000000000301', 'quotation', 'pending',
  now() + interval '10 days', 'COMENZAR',
  (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'COMENZAR'),
  'NORMAL', 'Frenos', 12000, 'b1500000-0000-4000-8000-000000000011');
insert into public.mechanic_job_items (tenant_id, job_id, product_name, item_type, quantity,
  unit_price, total_price, location_key)
values ('b1500000-0000-4000-8000-000000000001', 'b1500000-0000-4000-8000-000000000210',
  'Servicio', 'service', 1, 12000, 12000, 'none');
select is((select jsonb_path_query_array(plan, '$.steps[*].code') || jsonb_build_array(plan #> '{steps,0,target_code}')
             from (select value as plan from jsonb_array_elements(public.mechanic_job_next_steps_v1(
               array['b1500000-0000-4000-8000-000000000210'::uuid]) -> 'jobs')) p),
  '["approve", "start", "finish", null]'::jsonb, 'en el taller, registrar la aprobación no lleva a otro estado');
select public.register_mechanic_job_approval_v1(
  'b1500000-0000-4000-8000-000000000210', 'whatsapp_text', null, 'b15:si-por-whatsapp');
select is((select job.status || ' ' || job.quotation_status || ' '
                  || (plan #>> '{facts,approval,channel}') || ' ' || (plan #>> '{steps,0,code}')
             from public.mechanic_jobs job,
                  (select value as plan from jsonb_array_elements(public.mechanic_job_next_steps_v1(
                    array['b1500000-0000-4000-8000-000000000210'::uuid]) -> 'jobs')) p
            where job.id = 'b1500000-0000-4000-8000-000000000210'),
  'COMENZAR approved whatsapp_text start', 'queda anotada, sigue en la cola y lo que sigue es empezar');

-- 12. Volver al taller con su motivo.
select public.transition_mechanic_job_status_v2(
  'b1500000-0000-4000-8000-000000000205',
  (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'EN_CURSO'),
  'b15:volver', 'fallo_prueba', 'Suena el pedalier', null, 'back_to_workshop');
select is((select step || ' ' || reason_code || ' ' || reason_note from ultimo),
  'back_to_workshop fallo_prueba Suena el pedalier', 'falló en la prueba: el motivo queda con el paso');

-- 13. Un trabajo viejo sin estado elegido toma la etapa de su código
-- (20261215013000).
insert into public.mechanic_jobs (
  id, tenant_id, job_number, customer_id, bike_id, job_type, status, status_id,
  priority, client_request, total_cost, created_by
) values (
  'b1500000-0000-4000-8000-000000000209', 'b1500000-0000-4000-8000-000000000001', 'PG-B15-9',
  'b1500000-0000-4000-8000-000000000101', 'b1500000-0000-4000-8000-000000000301', 'service',
  'FINALIZADO', null, 'NORMAL', 'Viejo', 0, 'b1500000-0000-4000-8000-000000000011');
update public.mechanic_jobs set status_id = null, status = 'FINALIZADO'
 where id = 'b1500000-0000-4000-8000-000000000209';
select is((select stage || ' ' || status_code from public.mechanic_job_step_facts_internal(
             'b1500000-0000-4000-8000-000000000001',
             array['b1500000-0000-4000-8000-000000000209'::uuid])),
  'para_retirar FINALIZADO', 'sin estado elegido, la etapa sale del código');

-- 14. Apagado: no se lee ni se anota.
select is(public.job_next_step_set_mode_v1('off'), 'off', 'se apaga sin publicar la app');
select is(public.mechanic_job_next_steps_v1(), '{"mode": "off", "jobs": []}'::jsonb,
  'apagado, la app no recibe trabajos');
select public.transition_mechanic_job_status_v2(
  'b1500000-0000-4000-8000-000000000203',
  (select id from st where tenant_id = 'b1500000-0000-4000-8000-000000000001' and code = 'EN_CURSO'),
  'b15:apagado');
select is((select next_steps from ultimo), null::text[], 'apagado, el registro no anota la propuesta');

select * from finish();
rollback;
