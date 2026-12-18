-- Lo que el Inicio pone arriba (20261218073000). Datos sintéticos, con rollback.
--   * Por retirar cuenta lo terminado y lo que falta cobrar.
--   * Por aprobar deja fuera un presupuesto vencido.
--   * Esperando repuesto cuenta desde que el trabajo lo necesita, nunca antes de existir.
--   * Detenido es más de siete días sin moverse y sin otro motivo a la vista.
--   * En el taller no cuenta cotizaciones sueltas, trabajos de prueba ni lo cerrado.
--   * Cada taller ve lo suyo; sin sesión no se lee.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('ba5e0000-0000-4000-8000-000000000001', 'Taller Inicio', 'inicio@example.invalid', 'America/Santiago', true),
  ('ba5e0000-0000-4000-8000-000000000002', 'Otro Inicio', 'otro-inicio@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('ba5e0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'admin-inicio@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('ba5e0000-0000-4000-8000-000000000093', 'authenticated', 'authenticated', 'otro-inicio@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id::text like 'ba5e0000-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('ba5e0000-0000-4000-8000-000000000091', 'ba5e0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('ba5e0000-0000-4000-8000-000000000093', 'ba5e0000-0000-4000-8000-000000000002', 'admin', '{}', true);

insert into public.job_statuses (tenant_id, name, code, phase, sort_order, is_system, is_active)
select t.id, v.name, v.code, v.phase, v.sort_order, false, true
  from (values ('ba5e0000-0000-4000-8000-000000000001'::uuid), ('ba5e0000-0000-4000-8000-000000000002'::uuid)) t(id)
  cross join (values ('Pendiente', 'PENDIENTE', 'todo', 1), ('Esperando Aprobación', 'ESPERANDO_APROBACION', 'in_progress', 4),
                     ('Comenzar', 'COMENZAR', 'in_progress', 5), ('En Curso', 'EN_CURSO', 'in_progress', 6),
                     ('En Pausa', 'EN_PAUSA', 'in_progress', 7), ('Terminado', 'FINALIZADO', 'complete', 10),
                     ('Entregado', 'ENTREGADO', 'complete', 11)) v(name, code, phase, sort_order)
on conflict (tenant_id, code) do nothing;

create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', 'ba5e0000-0000-4000-8000-0000000000' || p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce('ba5e0000-0000-4000-8000-0000000000' || p_user, ''), true);
$$;
create function pg_temp.t(n text default '1') returns uuid language sql immutable as $$ select ('ba5e0000-0000-4000-8000-00000000000' || n)::uuid $$;
create function pg_temp.j(n text) returns uuid language sql immutable as $$ select ('ba5e0000-0000-4000-8000-0000000004' || n)::uuid $$;
create function pg_temp.c(n text) returns uuid language sql immutable as $$ select ('ba5e0000-0000-4000-8000-0000000005' || n)::uuid $$;
create function pg_temp.estado(p_tenant uuid, p_code text) returns uuid language sql stable as $$
  select id from public.job_statuses where tenant_id = p_tenant and upper(code) = p_code limit 1 $$;
create function pg_temp.lee() returns jsonb language sql as $$ select public.home_queues_v1() $$;

set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, is_active) values
  (pg_temp.c('01'), pg_temp.t(), 'Ana Ejemplo', true),
  (pg_temp.c('02'), pg_temp.t(), 'Test Uno', true),
  (pg_temp.c('03'), pg_temp.t('2'), 'Beto Ejemplo', true);
-- R1 y R2 terminados; AP espera el sí; AX tiene el presupuesto vencido; ST está en pausa
-- hace nueve días; FR se movió hace dos; PT espera un repuesto; LQ es una cotización sin
-- bicicleta; TS es de prueba; DL ya se entregó; B1 es del otro taller.
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, job_type, quotation_status, quotation_valid_until,
  workflow_kind, intake_kind, status, status_id, priority, total_cost, is_paid, created_at, status_updated_at, completed_at)
select pg_temp.j(v.n), v.tenant, 'PG-I-' || v.n, v.customer, v.kind, v.quote, v.valid,
       v.kind, v.intake, v.code, pg_temp.estado(v.tenant, v.code), 'NORMAL', v.total, v.paid,
       now() - make_interval(days => v.age), now() - make_interval(days => v.moved), v.done
  from (values
    ('01', pg_temp.t(), pg_temp.c('01'), 'service', null::text, null::timestamptz, 'bike', 'FINALIZADO', 50000, false, 6, 3, now() - interval '3 days'),
    ('02', pg_temp.t(), pg_temp.c('01'), 'service', null, null, 'bike', 'FINALIZADO', 20000, true, 4, 1, now() - interval '1 day'),
    ('03', pg_temp.t(), pg_temp.c('01'), 'service', 'pending', now() + interval '10 days', 'bike', 'ESPERANDO_APROBACION', 30000, false, 10, 10, null),
    ('04', pg_temp.t(), pg_temp.c('01'), 'service', 'pending', now() - interval '1 day', 'bike', 'ESPERANDO_APROBACION', 40000, false, 2, 2, null),
    ('05', pg_temp.t(), pg_temp.c('01'), 'service', null, null, 'bike', 'EN_PAUSA', 18000, false, 12, 9, null),
    ('06', pg_temp.t(), pg_temp.c('01'), 'service', null, null, 'bike', 'EN_CURSO', 9000, false, 4, 2, null),
    ('07', pg_temp.t(), pg_temp.c('01'), 'service', null, null, 'bike', 'COMENZAR', 9000, false, 15, 15, null),
    ('08', pg_temp.t(), pg_temp.c('01'), 'quotation', 'pending', null, 'unspecified', 'PENDIENTE', 160000, false, 30, 30, null),
    ('09', pg_temp.t(), pg_temp.c('02'), 'service', null, null, 'bike', 'EN_PAUSA', 9000, false, 20, 20, null),
    ('10', pg_temp.t(), pg_temp.c('01'), 'service', null, null, 'bike', 'ENTREGADO', 9000, true, 40, 30, now() - interval '30 days'),
    ('11', pg_temp.t('2'), pg_temp.c('03'), 'service', null, null, 'bike', 'EN_PAUSA', 9000, false, 20, 20, null)
  ) v(n, tenant, customer, kind, quote, valid, intake, code, total, paid, age, moved, done);
-- PT necesita una pieza que nadie ha pedido, anotada hace cuatro días.
insert into public.supply_needs (id, tenant_id, origin_kind, mechanic_job_id, original_description, quantity, unit,
  identity_state, supply_state, usage_state, created_at)
values ('ba5e0000-0000-4000-8000-000000000601', pg_temp.t(), 'mechanic_job', pg_temp.j('07'), 'Cámara 29', 1, 'unit',
        'unresolved', 'open', 'pending', now() - interval '4 days');
set local session_replication_role = origin;

-- 1. Quién puede -------------------------------------------------------------------

select ok(has_function_privilege('authenticated', 'public.home_queues_v1()', 'execute'), 'una sesión puede leer el Inicio');
select ok(not has_function_privilege('authenticated', 'public.home_queues_internal(uuid, timestamptz)', 'execute'),
  'la lectura interna no se llama desde afuera');
select throws_ok($$ select pg_temp.lee() $$, '42501', 'home_queues_forbidden', 'sin sesión no se lee');

-- 2. Lo que ve el taller ------------------------------------------------------------

select pg_temp.entra('91');
select is((pg_temp.lee()#>>'{pickup,count}')::int, 2, 'por retirar: los dos terminados');
select is((pg_temp.lee()#>>'{pickup,to_collect}')::numeric, 50000::numeric, 'por cobrar: sólo lo que no está pagado');
select is(pg_temp.lee()#>>'{pickup,jobs,0,number}', 'PG-I-01', 'el que lleva más días va primero');
select is((pg_temp.lee()#>>'{pickup,jobs,0,days}')::int, 3, 'días desde que se terminó');

select is((pg_temp.lee()#>>'{approval,count}')::int, 1, 'por aprobar: sin el presupuesto vencido');
select is(pg_temp.lee()#>>'{approval,jobs,0,number}', 'PG-I-03', 'por aprobar: el que espera el sí');
select is((pg_temp.lee()#>>'{approval,amount}')::numeric, 30000::numeric, 'por aprobar: su monto');

select is((pg_temp.lee()#>>'{parts,count}')::int, 1, 'esperando repuesto: el que necesita la pieza');
select is((pg_temp.lee()#>>'{parts,jobs,0,days}')::int, 4, 'esperando repuesto: desde que se anotó la pieza');
select is(pg_temp.lee()#>>'{parts,jobs,0,parts,0,step}', 'missing', 'la pieza todavía no se pide');

select is((pg_temp.lee()#>>'{stalled,count}')::int, 1, 'detenidos: sólo el que lleva más de siete días sin otro motivo');
select is(pg_temp.lee()#>>'{stalled,jobs,0,number}', 'PG-I-05', 'detenido: el que está en pausa');
select is((pg_temp.lee()#>>'{stalled,jobs,0,days}')::int, 9, 'detenido: días sin moverse');

select is((pg_temp.lee()#>>'{in_shop,count}')::int, 5,
  'en el taller: sin la cotización suelta, el de prueba, los terminados ni el entregado');
select is((select string_agg(age->>'count', ' ' order by ord) from jsonb_array_elements(pg_temp.lee()#>'{in_shop,ages}') with ordinality a(age, ord)),
  '1 1 1 2', 'en el taller por antigüedad');
select ok(position('PG-I-08' in pg_temp.lee()::text) = 0 and position('PG-I-09' in pg_temp.lee()::text) = 0,
  'ni la cotización suelta ni el trabajo de prueba salen');

-- 3. Cada taller lo suyo -----------------------------------------------------------

select pg_temp.entra('93');
select is((pg_temp.lee()#>>'{stalled,count}')::int, 1, 'el otro taller ve su trabajo detenido');
select ok(position('PG-I-0' in pg_temp.lee()::text) = 0, 'y nada del primero');

select * from finish();
rollback;
