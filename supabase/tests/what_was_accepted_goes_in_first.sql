begin;
select no_plan();

-- Al terminar una bici se avisa si el cliente aceptó algo más y nadie lo agregó (20261231219000). Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as $$ select ('acce9700-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Suma', 'suma@example.invalid', 'America/Santiago', true), (pg_temp.id(2), 'Taller Vecino', 'vecino-suma@example.invalid', 'America/Santiago', true);

set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, phone, is_active) values (pg_temp.id(21), pg_temp.id(1), 'Persona Una', '+56 9 0000 0021', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.id(31), pg_temp.id(1), pg_temp.id(21), 'Marca', 'Modelo');
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, status, status_id, workflow_kind, job_type, intake_kind, total_cost)
select pg_temp.id(n), pg_temp.id(1), 'SU-' || n, pg_temp.id(21), pg_temp.id(31), 'EN_CURSO',
       (select st.id from public.job_statuses st where st.tenant_id = pg_temp.id(1) and upper(st.code) = 'EN_CURSO' limit 1), 'service', 'service', 'bike', 9000
  from generate_series(101, 104) n;
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, order_index) select pg_temp.id(n + 1000), pg_temp.id(1), pg_temp.id(n), pg_temp.id(31), 0 from generate_series(101, 104) n;
create function pg_temp.dijo(p_n integer, p_job integer, p_payload jsonb, p_state text default 'proposed', p_tenant integer default 1, p_ago interval default '1 hour') returns void language sql as $$
  insert into public.chat_review_actions (id, tenant_id, review_id, conversation_id, job_id, kind, confidence, quote, reason, evidence_message_ids, payload, state, created_at)
  values (pg_temp.id(p_n), pg_temp.id(p_tenant), pg_temp.id(9), pg_temp.id(8), pg_temp.id(p_job), 'task', 'alta', 'dale', 'aceptó', array[pg_temp.id(7)], p_payload, p_state, now() - p_ago) $$;
-- Un disco y pastillas; una línea que cambia de precio; uno ya agregado; y una tarea que no toca el trabajo.
select pg_temp.dijo(201, 101, '{"lineas": [{"nombre": "Pastillas de freno", "precio": 8000, "cantidad": 1}, {"nombre": "Disco 160", "precio": 7000, "cantidad": 2}]}'),
       pg_temp.dijo(202, 102, '{"cambios": [{"nombre": "Limpieza", "antes": 4000, "precio": 7000, "cantidad": 1}]}'),
       pg_temp.dijo(203, 103, '{"lineas": [{"nombre": "Cadena", "precio": 9000, "cantidad": 1}]}', 'applied'),
       pg_temp.dijo(204, 104, '{"tarea_titulo": "Preguntar el color"}');
set local session_replication_role = origin;

create function pg_temp.plan(p_n integer) returns jsonb language sql as $$
  select plan->'accepted' from public.job_move_plans_internal_v1(pg_temp.id(1), array[pg_temp.id(p_n)]) $$;

select is(pg_temp.plan(101), null, 'apagado, el plan es el de siempre');
select ok(not (select plan ? 'accepted' from public.job_move_plans_internal_v1(pg_temp.id(1), array[pg_temp.id(101)])), 'y ni siquiera lo nombra');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'job_accepted_mode', 'on');

select is(pg_temp.plan(101), jsonb_build_object('id', pg_temp.id(201), 'names', jsonb_build_array('Pastillas de freno', 'Disco 160'), 'amount', 22000), 'qué aceptó, cuánto suma y con qué se agrega');
select is(pg_temp.plan(102), jsonb_build_object('id', pg_temp.id(202), 'names', jsonb_build_array('Limpieza'), 'amount', 3000), 'un cambio de precio suma sólo la diferencia');
select is(pg_temp.plan(103), null, 'lo que ya se agregó no se pregunta');
select is(pg_temp.plan(104), null, 'una tarea sin nada que cobrar tampoco');
select is((select count(*) from public.job_move_plans_internal_v1(pg_temp.id(1), array[pg_temp.id(101), pg_temp.id(102), pg_temp.id(103)]) where plan ? 'accepted'), 2::bigint, 'con varios, cada uno con lo suyo');

set local session_replication_role = replica;
select pg_temp.dijo(205, 101, '{"lineas": [{"nombre": "Disco 180", "precio": 12000}]}', 'proposed', 1, '5 minutes'),
       pg_temp.dijo(206, 103, '{"lineas": [{"nombre": "De otro taller", "precio": 1}]}', 'proposed', 2),
       pg_temp.dijo(207, 104, '{"lineas": [{"nombre": "Parche", "precio": "gratis", "cantidad": null}, {"precio": 5000}]}');
set local session_replication_role = origin;
select is(pg_temp.plan(101)->'names', '["Disco 180"]'::jsonb, 'lo último que aceptó manda');
select is(pg_temp.plan(103), null, 'lo de otro taller no se ve');
select is(pg_temp.plan(104), jsonb_build_object('id', pg_temp.id(207), 'names', jsonb_build_array('Parche')), 'un precio que no es un número no rompe el plan');
update public.company_settings set value = 'off' where tenant_id = pg_temp.id(1) and key = 'job_accepted_mode';
select is(pg_temp.plan(101), null, 'se apaga sin publicar nada');

select * from finish();
rollback;
