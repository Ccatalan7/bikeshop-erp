-- B4.2, segunda parte (20261207170000): el motivo de un cambio de estado,
-- deshacer el cambio recién hecho y el aviso al reabrir con la regla
-- encendida. Por el mismo comando de siempre; nunca frena. Datos sintéticos,
-- con rollback.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(23);

-- Desde 20261215003000 el comando lleva además el paso, el canal del sí y el
-- estado que se veía, todos opcionales: la llamada de seis sigue igual.
select has_function('public', 'transition_mechanic_job_status_v2',
  array['uuid', 'uuid', 'text', 'text', 'text', 'uuid', 'text', 'text', 'uuid'],
  'el comando con motivo existe');
select ok(not has_function_privilege('anon',
  'public.transition_mechanic_job_status_v2(uuid,uuid,text,text,text,uuid,text,text,uuid)', 'EXECUTE'),
  'sin sesión no se llama');

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('b4200000-0000-4000-8000-000000000001', 'Motivos', 'motivos-b42@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b4200000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'admin-b42@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
-- Crear el taller deja una identidad puesta en la sesión: se limpia.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles where user_id = 'b4200000-0000-4000-8000-000000000011';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b4200000-0000-4000-8000-000000000011', 'b4200000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values
  ('b4200000-0000-4000-8000-000000000101', 'b4200000-0000-4000-8000-000000000001', 'Cliente Motivos', true);

create temp table st on commit drop as
select code, id from public.job_statuses
 where tenant_id = 'b4200000-0000-4000-8000-000000000001';

insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, client_request, status, status_id, created_by)
values ('b4200000-0000-4000-8000-000000000201', 'b4200000-0000-4000-8000-000000000001', 'PG-B42-1',
        'b4200000-0000-4000-8000-000000000101', 'Mantención', 'PENDIENTE',
        (select id from st where code = 'PENDIENTE'), 'b4200000-0000-4000-8000-000000000011');

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b4200000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b4200000-0000-4000-8000-000000000011', true);

create temp table r on commit drop as
select 'adelante'::text as paso, public.transition_mechanic_job_status_v2(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'EN_CURSO'), 'b42:1') as respuesta;

create temp view ultimo as
select * from public.mechanic_job_status_transitions
 where job_id = 'b4200000-0000-4000-8000-000000000201'
 order by occurred_at desc, created_at desc limit 1;

select is((select (respuesta->>'transition_id')::uuid from r where paso = 'adelante'),
  (select id from ultimo), 'la respuesta trae la fila del registro, para deshacerla');
select is((select coalesce(reason_code, 'sin motivo') || ':' || needs_reason::text from ultimo),
  'sin motivo:false', 'hacia adelante, sin motivo');
select is(current_setting('vinabike.job_status_reason_code', true), '',
  'el comando no deja el motivo puesto en la sesión');

-- Volver atrás con su motivo.
insert into r select 'atras', public.transition_mechanic_job_status_v2(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'PENDIENTE'), 'b42:2',
  'pedido_cliente', '  Cambió de idea  ');
select is((select move_kind || ':' || reason_code || ':' || reason_note || ':' || needs_reason::text from ultimo),
  'atras:pedido_cliente:Cambió de idea:true', 'volver atrás guarda su motivo y su nota');

-- Repetir la misma llave no hace otro cambio y vuelve a dar la fila.
insert into r select 'repetida', public.transition_mechanic_job_status_v2(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'PENDIENTE'), 'b42:2',
  'pedido_cliente', 'Cambió de idea');
select is((select (respuesta->>'replay')::boolean from r where paso = 'repetida'), true,
  'la misma llave es una repetición');
select is((select respuesta->>'transition_id' from r where paso = 'repetida'),
  (select respuesta->>'transition_id' from r where paso = 'atras'), 'con la misma fila del registro');

-- Un cambio sin motivo pasa igual y queda para revisar.
insert into r select 'sin_motivo', public.transition_mechanic_job_status(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'EN_CURSO'), 'b42:3');
insert into r select 'atras_sin_motivo', public.transition_mechanic_job_status_v2(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'PENDIENTE'), 'b42:4');
select is((select coalesce(reason_code, 'sin motivo') || ':' || needs_reason::text from ultimo),
  'sin motivo:true', 'volver atrás sin motivo pasa igual y queda marcado');

select throws_ok($$select public.transition_mechanic_job_status_v2(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'EN_CURSO'), 'b42:5',
  'porque si')$$, '22023', null, 'un motivo desconocido no se acepta');

-- Deshacer el cambio recién hecho: vuelve sin motivo y no cuenta como atrás.
insert into r select 'terminar', public.transition_mechanic_job_status_v2(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'FINALIZADO'), 'b42:6');
insert into r select 'deshacer', public.transition_mechanic_job_status_v2(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'PENDIENTE'), 'b42:7',
  null, null, (select (respuesta->>'transition_id')::uuid from r where paso = 'terminar'));
select is((select status from public.mechanic_jobs where id = 'b4200000-0000-4000-8000-000000000201'),
  'PENDIENTE', 'deshacer vuelve al estado anterior');
select is((select undoes_transition_id from ultimo),
  (select (respuesta->>'transition_id')::uuid from r where paso = 'terminar'), 'y dice qué deshizo');
select is((select move_kind || ':' || needs_reason::text from ultimo), 'atras:false',
  'deshacer no pide motivo ni cuenta para revisar');

select throws_ok($$select public.transition_mechanic_job_status_v2(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'EN_CURSO'), 'b42:8',
  null, null, (select (respuesta->>'transition_id')::uuid from r where paso = 'adelante'))$$,
  'P0001', 'job_status_undo_expired', 'no se deshace un cambio que ya no es el último');
select throws_ok($$select public.transition_mechanic_job_status_v2(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'EN_CURSO'), 'b42:9',
  null, null, (select (respuesta->>'transition_id')::uuid from r where paso = 'deshacer'))$$,
  'P0001', 'job_status_undo_expired', 'ni hacia otro estado que el anterior');

update public.mechanic_job_status_transitions
   set occurred_at = occurred_at - interval '11 minutes'
 where id = (select (respuesta->>'transition_id')::uuid from r where paso = 'deshacer');
select throws_ok($$select public.transition_mechanic_job_status_v2(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'FINALIZADO'), 'b42:10',
  null, null, (select (respuesta->>'transition_id')::uuid from r where paso = 'deshacer'))$$,
  'P0001', 'job_status_undo_expired', 'ni pasados diez minutos');

-- Reabrir: en sombra no avisa; con la regla encendida, avisa una vez.
insert into r select 'entregar', public.transition_mechanic_job_status_v2(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'ENTREGADO'), 'b42:11');
insert into r select 'reabrir_sombra', public.transition_mechanic_job_status_v2(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'EN_CURSO'), 'b42:12',
  'reclamo', 'Volvió con ruido');
select is((select count(*)::int from public.erp_notifications
            where tenant_id = 'b4200000-0000-4000-8000-000000000001' and type = 'mechanic_job_reopened'),
  0, 'en sombra, reabrir no avisa');
select is((select move_kind || ':' || needs_reason::text from ultimo), 'reapertura:true',
  'pero queda anotado que habría pedido motivo');

select is(public.job_stage_rules_set_mode_v1('on'), 'on', 'el administrador enciende la regla');
insert into r select 'entregar2', public.transition_mechanic_job_status_v2(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'ENTREGADO'), 'b42:13');
insert into r select 'reabrir', public.transition_mechanic_job_status_v2(
  'b4200000-0000-4000-8000-000000000201', (select id from st where code = 'EN_CURSO'), 'b42:14',
  'reclamo', 'Volvió con ruido');
select is((select count(*)::int from public.erp_notifications
            where tenant_id = 'b4200000-0000-4000-8000-000000000001' and type = 'mechanic_job_reopened'),
  1, 'con la regla encendida, reabrir avisa');
select is((select body || ' · ' || (data->>'reason_code') from public.erp_notifications
            where tenant_id = 'b4200000-0000-4000-8000-000000000001' and type = 'mechanic_job_reopened'),
  'PG-B42-1 · Entregado → En Curso · reclamo', 'con el trabajo, el cambio y el motivo');
select is((select entity_id from public.erp_notifications
            where tenant_id = 'b4200000-0000-4000-8000-000000000001' and type = 'mechanic_job_reopened'),
  (select (respuesta->>'transition_id')::uuid from r where paso = 'reabrir'), 'uno por cambio');
select is((select count(*)::int from public.mechanic_job_stage_moves
            where job_id = 'b4200000-0000-4000-8000-000000000201' and reason_code is not null),
  3, 'la vista trae los motivos');

select * from finish();
rollback;
