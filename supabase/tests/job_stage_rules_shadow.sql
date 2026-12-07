-- B4.1 del plan del ciclo del trabajo (20261207160000): cada cambio de
-- estado congela su etapa, su clase y si la regla pide motivo; las reglas
-- parten en sombra y el interruptor las cambia sin publicar la app. Nunca
-- frena un cambio de estado. Datos sintéticos, con rollback.
begin;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select plan(27);

select has_column('public', 'mechanic_job_status_transitions', 'from_stage', 'la fila guarda la etapa de origen');
select has_column('public', 'mechanic_job_status_transitions', 'needs_reason', 'y si la regla pide motivo');
select has_trigger('public', 'mechanic_job_status_transitions',
  'trg_mechanic_job_status_transitions_freeze_stage', 'un disparador congela la etapa');
select ok(not has_function_privilege('authenticated', 'public.job_stage_rules_mode(uuid)', 'EXECUTE'),
  'el modo de otro taller no se lee');
select ok(has_function_privilege('authenticated', 'public.job_stage_rules_mode_v1()', 'EXECUTE')
      and not has_function_privilege('anon', 'public.job_stage_rules_mode_v1()', 'EXECUTE'),
  'el de la sesión, sólo con sesión');
select ok(not has_function_privilege('anon', 'public.job_stage_rules_set_mode_v1(text)', 'EXECUTE'),
  'sin sesión no se cambia');

insert into public.tenants (id, shop_name, owner_email, timezone) values
  ('b4100000-0000-4000-8000-000000000001', 'Etapas en sombra', 'etapas-b41@example.invalid', 'America/Santiago');
insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('b4100000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'admin-b41@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now()),
  ('b4100000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'mecanico-b41@example.invalid', '', now(), '{}'::jsonb, '{}'::jsonb, now(), now());
-- Crear el taller deja una identidad puesta en la sesión: se limpia.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
delete from public.user_profiles
 where user_id in ('b4100000-0000-4000-8000-000000000011', 'b4100000-0000-4000-8000-000000000012');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('b4100000-0000-4000-8000-000000000011', 'b4100000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('b4100000-0000-4000-8000-000000000012', 'b4100000-0000-4000-8000-000000000001', 'mechanic', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values
  ('b4100000-0000-4000-8000-000000000101', 'b4100000-0000-4000-8000-000000000001', 'Cliente Etapas', true);

create temp table st on commit drop as
select code, id from public.job_statuses
 where tenant_id = 'b4100000-0000-4000-8000-000000000001';

insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, client_request, status, status_id, created_by)
values ('b4100000-0000-4000-8000-000000000201', 'b4100000-0000-4000-8000-000000000001', 'PG-B41-1',
        'b4100000-0000-4000-8000-000000000101', 'Mantención', 'PENDIENTE',
        (select id from st where code = 'PENDIENTE'), 'b4100000-0000-4000-8000-000000000011');

-- Recorre las etapas: adelante, atrás, adelante hasta cerrar, reabrir y cancelar.
update public.mechanic_jobs set status = 'EN_CURSO', status_id = (select id from st where code = 'EN_CURSO')
 where id = 'b4100000-0000-4000-8000-000000000201';
update public.mechanic_jobs set status = 'ESPERANDO_REPUESTOS', status_id = (select id from st where code = 'ESPERANDO_REPUESTOS')
 where id = 'b4100000-0000-4000-8000-000000000201';
update public.mechanic_jobs set status = 'PENDIENTE', status_id = (select id from st where code = 'PENDIENTE')
 where id = 'b4100000-0000-4000-8000-000000000201';
update public.mechanic_jobs set status = 'FINALIZADO', status_id = (select id from st where code = 'FINALIZADO')
 where id = 'b4100000-0000-4000-8000-000000000201';
update public.mechanic_jobs set status = 'ENTREGADO', status_id = (select id from st where code = 'ENTREGADO')
 where id = 'b4100000-0000-4000-8000-000000000201';
update public.mechanic_jobs set status = 'EN_CURSO', status_id = (select id from st where code = 'EN_CURSO')
 where id = 'b4100000-0000-4000-8000-000000000201';

create temp table moves on commit drop as
select row_number() over (order by occurred_at, created_at, id) as n, *
from public.mechanic_job_status_transitions
where job_id = 'b4100000-0000-4000-8000-000000000201';

select is((select count(*)::int from moves), 7, 'siete cambios en el registro');
select is((select string_agg(move_kind, ',' order by n) from moves),
  'inicio,adelante,libre,atras,adelante,adelante,reapertura',
  'cada cambio con su clase, congelada en la fila');
select is((select string_agg(coalesce(from_stage, '-') || '>' || coalesce(to_stage, '-'), ',' order by n) from moves),
  '->recepcion,recepcion>taller,taller>taller,taller>recepcion,recepcion>para_retirar,para_retirar>cerrado,cerrado>taller',
  'con la etapa de origen y destino de ese día');
select is((select string_agg(n::text, ',' order by n) from moves where needs_reason), '4,7',
  'piden motivo volver atrás entre etapas y reabrir; moverse dentro del taller no');
select is((select count(*)::int from moves where stage_rules_mode = 'shadow'), 7,
  'sin interruptor, las reglas están en sombra');

-- La etapa queda congelada aunque el estado cambie de etapa después.
update public.job_statuses set stage = 'con_cliente'
 where tenant_id = 'b4100000-0000-4000-8000-000000000001' and code = 'EN_CURSO';
select is((select to_stage from public.mechanic_job_status_transitions where id = (select id from moves where n = 2)),
  'taller', 'cambiar la etapa de un estado no reescribe la historia');
select is((select to_stage || ':' || move_kind from public.mechanic_job_stage_moves where id = (select id from moves where n = 2)),
  'taller:adelante', 'y la vista lee lo congelado');
select is((select count(*)::int from public.mechanic_job_stage_moves
            where tenant_id = 'b4100000-0000-4000-8000-000000000001'),
  (select count(*)::int from public.mechanic_job_status_transitions
    where tenant_id = 'b4100000-0000-4000-8000-000000000001'),
  'la vista cuenta lo mismo que el registro');
update public.job_statuses set stage = 'taller'
 where tenant_id = 'b4100000-0000-4000-8000-000000000001' and code = 'EN_CURSO';

-- El interruptor: lo cambia quien puede cambiar la configuración del taller.
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b4100000-0000-4000-8000-000000000012"}', true);
select set_config('request.jwt.claim.sub', 'b4100000-0000-4000-8000-000000000012', true);
select is(public.job_stage_rules_mode_v1(), 'shadow', 'un mecánico lee el modo del taller');
select throws_ok($$select public.job_stage_rules_set_mode_v1('on')$$, '42501', null,
  'pero no lo cambia');

select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"b4100000-0000-4000-8000-000000000011"}', true);
select set_config('request.jwt.claim.sub', 'b4100000-0000-4000-8000-000000000011', true);
select throws_ok($$select public.job_stage_rules_set_mode_v1('a veces')$$, '22023', null,
  'sólo off, shadow u on');
select is(public.job_stage_rules_set_mode_v1('on'), 'on', 'el administrador la enciende');
select is(public.job_stage_rules_mode_v1(), 'on', 'y se lee encendida');

update public.mechanic_jobs set status = 'PENDIENTE', status_id = (select id from st where code = 'PENDIENTE')
 where id = 'b4100000-0000-4000-8000-000000000201';
select is((select stage_rules_mode || ':' || move_kind || ':' || needs_reason::text
             from public.mechanic_job_status_transitions
            where job_id = 'b4100000-0000-4000-8000-000000000201'
            order by occurred_at desc, created_at desc limit 1),
  'on:atras:true', 'un cambio con la regla encendida guarda el modo');

select is(public.job_stage_rules_set_mode_v1('off'), 'off', 'y la apaga');
update public.mechanic_jobs set status = 'CANCELADO', status_id = (select id from st where code = 'CANCELADO')
 where id = 'b4100000-0000-4000-8000-000000000201';
select is((select stage_rules_mode || ':' || move_kind || ':' || needs_reason::text
             from public.mechanic_job_status_transitions
            where job_id = 'b4100000-0000-4000-8000-000000000201'
            order by occurred_at desc, created_at desc limit 1),
  'off:cancelacion:true', 'cancelar también pide motivo (con la regla apagada sólo se anota)');
select is((select count(*)::int from public.company_settings
            where tenant_id = 'b4100000-0000-4000-8000-000000000001' and key = 'job_stage_rules_mode'),
  1, 'el interruptor es una sola fila por taller');

-- Una fila que ya trae su etapa (una restauración) la conserva.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
insert into public.mechanic_job_status_transitions (
  tenant_id, job_id, from_status, from_status_id, to_status, to_status_id,
  from_stage, to_stage, move_kind, stage_rules_mode, needs_reason
) values (
  'b4100000-0000-4000-8000-000000000001', 'b4100000-0000-4000-8000-000000000201',
  'PENDIENTE', (select id from st where code = 'PENDIENTE'),
  'EN_CURSO', (select id from st where code = 'EN_CURSO'),
  'recepcion', 'con_cliente', 'adelante', 'shadow', false
);
select is((select to_stage || ':' || move_kind || ':' || stage_rules_mode
             from public.mechanic_job_status_transitions
            where job_id = 'b4100000-0000-4000-8000-000000000201'
            order by occurred_at desc, created_at desc limit 1),
  'con_cliente:adelante:shadow', 'una fila restaurada conserva su etapa y su modo');

-- Nunca frena: si leer el modo falla, el cambio de estado pasa igual.
create or replace function public.job_stage_rules_mode(p_tenant_id uuid)
returns text language plpgsql stable as $$
begin
  raise exception 'falla a propósito';
end;
$$;
update public.mechanic_jobs set status = 'EN_CURSO', status_id = (select id from st where code = 'EN_CURSO')
 where id = 'b4100000-0000-4000-8000-000000000201';
select is((select status from public.mechanic_jobs where id = 'b4100000-0000-4000-8000-000000000201'),
  'EN_CURSO', 'el cambio de estado pasó');
select is((select to_stage || ':' || coalesce(stage_rules_mode, 'sin modo')
             from public.mechanic_job_status_transitions
            where job_id = 'b4100000-0000-4000-8000-000000000201'
            order by occurred_at desc, created_at desc limit 1),
  'taller:sin modo', 'y su fila quedó con lo que alcanzó a congelar');

-- Un estado sin etapa nunca pide motivo.
insert into public.job_statuses (id, tenant_id, name, code, phase, sort_order, is_system, is_active)
values ('b4100000-0000-4000-8000-000000000301', 'b4100000-0000-4000-8000-000000000001',
        'Lavado', 'LAVADO', 'in_progress', 99, false, true);
update public.mechanic_jobs set status = 'LAVADO', status_id = 'b4100000-0000-4000-8000-000000000301'
 where id = 'b4100000-0000-4000-8000-000000000201';
select is((select move_kind || ':' || needs_reason::text
             from public.mechanic_job_status_transitions
            where job_id = 'b4100000-0000-4000-8000-000000000201'
            order by occurred_at desc, created_at desc limit 1),
  'sin_etapa:false', 'un estado sin etapa no pide motivo');

select * from finish();
rollback;
