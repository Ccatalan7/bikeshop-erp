-- La nota de calidad de una marca en un tipo de pieza (20261230010000): la
-- propone Claude, manda la del equipo, y se lee al lado del costo, con lo que el
-- taller ya sabe de ella (20261230011000). Necesita la
-- forma de producción: scripts/db/test_production_shape.sh. Todo inventado.
begin;
select no_plan();
set local client_min_messages = error;

create temp table ids as select
  gen_random_uuid() as tenant, gen_random_uuid() as vecino, gen_random_uuid() as jefa, gen_random_uuid() as clienta, gen_random_uuid() as vecina,
  gen_random_uuid() as buena, gen_random_uuid() as simple, gen_random_uuid() as ajena, gen_random_uuid() as compartida,
  gen_random_uuid() as uno, gen_random_uuid() as dos, gen_random_uuid() as tres, gen_random_uuid() as sola, gen_random_uuid() as norte;
grant select on ids to authenticated;

set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
select tenant, 'Taller Notas', 'notas@example.invalid', 'America/Santiago', true from ids
union all select vecino, 'Taller Vecino', 'vecino-notas@example.invalid', 'America/Santiago', true from ids;
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id, 'authenticated', 'authenticated', v.mail, '', now(), '{}', '{}', now(), now()
  from ids, lateral (values (jefa, 'jefa-notas@example.invalid'), (clienta, 'clienta-notas@example.invalid'), (vecina, 'vecina-notas@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id in (select jefa from ids union all select clienta from ids union all select vecina from ids);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
select jefa, tenant, 'manager', '{}'::jsonb, true from ids union all select vecina, vecino, 'admin', '{}'::jsonb, true from ids;
insert into public.product_brands (id, tenant_id, name)
select buena, tenant, 'Marca Buena' from ids union all select simple, tenant, 'Marca Simple' from ids
union all select ajena, vecino, 'Marca Ajena' from ids union all select compartida, null, 'Marca Compartida De Prueba' from ids;
insert into public.suppliers (id, tenant_id, name) select norte, tenant, 'Distribuidora Norte' from ids;
insert into public.products (id, tenant_id, name, sku, brand_id, inventory_qty, stock_quantity, price, cost, is_active, is_service)
select uno, tenant, 'Cámara Simple 29', 'N1', simple, 1, 1, 7000, 2990, true, false from ids
union all select dos, tenant, 'Cámara Buena 29', 'N2', buena, 0, 0, 7000, 2770, true, false from ids
union all select tres, tenant, 'Cámara Compartida 29', 'N3', compartida, 0, 0, 7000, 2400, true, false from ids
union all select sola, tenant, 'Cámara sin marca 29', 'N4', null, 2, 2, 6000, 1500, true, false from ids;
insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, rhythm, used_year)
select tenant, 'camara:29:auto', 'Cámara 29, válvula auto', 'Cámaras', false, 'always', 48 from ids
union all select tenant, 'neumatico:29:mtb', 'Neumático 29 MTB', 'Neumáticos', false, 'always', 10 from ids;
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id)
select tenant, uno, 'camara:29:auto', 30, current_date - 10, 2990, norte from ids
union all select tenant, dos, 'camara:29:auto', 10, current_date - 20, 2770, norte from ids
union all select tenant, tres, 'camara:29:auto', 5, current_date - 900, 2400, norte from ids
union all select tenant, sola, 'camara:29:auto', 3, null, null, null from ids;
insert into public.company_settings (tenant_id, key, value) select tenant, 'stock_forecast_mode', 'off' from ids;
set local session_replication_role = origin;

create function pg_temp.soy(p_who uuid) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_who, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', coalesce(p_who::text, ''), true);
$$;
create function pg_temp.ficha(p_name text) returns jsonb language sql as $$
  select p from jsonb_array_elements(public.stock_needs_v1()->'needs') n, jsonb_array_elements(n->'products') p where p->>'name' = p_name
$$;

-- 1. Quién puede qué.
select is((select string_agg(r || ' ' || p, ', ') from unnest(array['anon', 'authenticated']) r
            cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE']) p where has_table_privilege(r, 'public.part_grades', p)),
  null, 'la tabla no se toca desde afuera');
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['part_grade_save_v1(text, uuid, uuid, numeric, text)', 'part_grade_propose_internal(uuid, jsonb)', 'part_grade_json_internal(public.part_grades)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'part_grade_json_internal(public.part_grades): service_role, part_grade_propose_internal(uuid, jsonb): service_role, part_grade_save_v1(text, uuid, uuid, numeric, text): authenticated',
  'el equipo la pone; proponer de a varias es interno');

-- 2. Lo que propone Claude: por el nombre de la marca, la propia o la compartida.
select is((select public.part_grade_propose_internal(tenant, jsonb_build_array(
    jsonb_build_object('kind', 'camara', 'brand', 'marca buena', 'grade', 4.5, 'reason', 'Marca de referencia.'),
    jsonb_build_object('kind', 'camara', 'brand', 'Marca Simple', 'grade', 3, 'reason', 'Cumple.'),
    jsonb_build_object('kind', 'camara', 'brand', 'Marca Compartida De Prueba', 'grade', 4),
    jsonb_build_object('kind', 'camara', 'brand', 'Marca Ajena', 'grade', 5),
    jsonb_build_object('kind', 'camara', 'product_id', sola, 'grade', 2, 'reason', 'Sin marca conocida.'))) from ids),
  4, 'entran las que calzan; la marca de otro taller no');
select pg_temp.soy(jefa) from ids;
select is(pg_temp.ficha('Cámara Buena 29')->'grade', '{"value": 4.5, "reason": "Marca de referencia.", "proposed": 4.5}'::jsonb, 'la nota de la marca llega a su ficha');
select is(pg_temp.ficha('Cámara Compartida 29')->'grade'->>'value', '4.0', 'también la de una marca del catálogo compartido');
select is(pg_temp.ficha('Cámara Buena 29')->>'brand', 'Marca Buena', 'con el nombre de la marca');
select is(pg_temp.ficha('Cámara sin marca 29')->'grade', '{"own": true, "value": 2.0, "reason": "Sin marca conocida.", "proposed": 2.0}'::jsonb, 'y una ficha sin marca tiene la suya');

-- 3. La del equipo manda, y el motivo es de quien la puso.
select is((select public.part_grade_save_v1('camara', simple, null, 2.5) - 'at' from ids), '{"team": true, "value": 2.5, "proposed": 3.0}'::jsonb,
  'corregir la nota deja la propuesta guardada y no hereda su motivo');
select is((select public.part_grade_save_v1('camara', simple, null, 2.5, 'Se cortan en la válvula')->>'reason' from ids), 'Se cortan en la válvula', 'con su motivo');
select is((select public.part_grade_save_v1('camara', simple, null, 2)->>'reason' from ids), 'Se cortan en la válvula', 'cambiar otra vez la nota no lo borra');
select is((select public.part_grade_save_v1('camara', simple, null, 2, '') ? 'reason' from ids), false, 'dejarlo vacío sí');
select is((select public.part_grade_propose_internal(tenant, '[{"kind":"camara","brand":"Marca Simple","grade":3.5,"reason":"Otra lectura."}]') from ids), 1, 'Claude puede proponer de nuevo');
select is(pg_temp.ficha('Cámara Simple 29')->'grade'->>'value', '2.0', 'sin tocar la que puso el equipo');
select is((select public.part_grade_save_v1('camara', simple, null, null) from ids), '{"value": 3.5, "reason": "Otra lectura.", "proposed": 3.5}'::jsonb, 'sin nota vuelve a la propuesta');

-- 4. Una ficha sola no arrastra a su marca.
select is((select public.part_grade_save_v1('camara', null, dos, 3)->>'own' from ids), 'true', 'la nota de una sola ficha');
select is(pg_temp.ficha('Cámara Buena 29')->'grade'->>'value', '3.0', 'manda sobre la de su marca');
select is((select grade from public.part_grades, ids where brand_id = buena and part_grades.tenant_id = ids.tenant), 4.5, 'que sigue igual para las demás');
select is((select public.part_grade_save_v1('camara', null, dos, null) from ids), null, 'sin nota ni propuesta, se va');
select is(pg_temp.ficha('Cámara Buena 29')->'grade'->>'value', '4.5', 'y vuelve a valer la de la marca');

-- 5. Lo que no entra.
select throws_ok(format('select public.part_grade_save_v1(''camara'', %L, null, 4.2)', simple), '22023', 'part_grade_invalid', 'de a media nota') from ids;
select throws_ok(format('select public.part_grade_save_v1(''camara'', %L, null, 6)', simple), '22023', 'part_grade_invalid', 'hasta cinco') from ids;
select throws_ok(format('select public.part_grade_save_v1(''casco'', %L, null, 4)', simple), '22023', 'part_grade_unknown', 'un tipo que el taller no tiene') from ids;
select throws_ok(format('select public.part_grade_save_v1(''camara'', %L, null, 4)', ajena), '22023', 'part_grade_unknown', 'una marca de otro taller') from ids;
select throws_ok(format('select public.part_grade_save_v1(''camara'', %L, %L, 4)', simple, uno), '22023', 'part_grade_unknown', 'una marca o una ficha, no las dos') from ids;
select throws_ok(format('select public.part_grade_save_v1(''neumatico'', null, %L, 4)', uno), '22023', 'part_grade_unknown', 'una ficha de otro tipo') from ids;
select pg_temp.soy(clienta) from ids;
select throws_ok(format('select public.part_grade_save_v1(''camara'', %L, null, 4)', simple), '42501', 'part_grade_forbidden', 'quien no es del equipo no la pone') from ids;
select pg_temp.soy(vecina) from ids;
select throws_ok(format('select public.part_grade_save_v1(''camara'', %L, null, 4)', simple), '22023', 'part_grade_unknown', 'ni un taller sobre la marca de otro') from ids;
select is((select count(*)::integer from public.part_grades, ids where part_grades.tenant_id = vecino), 0, 'y el vecino no tiene notas de este');

-- 6. Lo que lee el asistente: cuántas hay, la nota y lo que costó, primero lo que
-- se puede comprar.
select pg_temp.soy(jefa) from ids;
select is((select substr(i->>'detail', position('Fichas del grupo' in i->>'detail'))
             from jsonb_array_elements(public.assistant_list_stock_needs_v1('cámara 29', 'all', 20)->'items') i),
  'Fichas del grupo (cuántas hay, nota de calidad y último costo): Cámara Simple 29 (1, nota 3,5, 2990 en Distribuidora Norte); Cámara sin marca 29 (2, nota 2); '
  'Cámara Buena 29 (0, nota 4,5, 2770 en Distribuidora Norte); Cámara Compartida 29 (0, nota 4)', 'primero lo que hay y lo que se puede comprar; un costo de hace años no se dice');

-- 7. Cómo le ha ido: en cuántos trabajos entregados se puso y en cuántos hubo que
-- poner otra del mismo tipo antes de cuatro meses.
set local session_replication_role = replica;
create temp table bicis as select gen_random_uuid() as una, gen_random_uuid() as otra, gen_random_uuid() as tercera;
create temp table hechos (job uuid default gen_random_uuid(), bike uuid, product uuid, arrived date, delivered date);
insert into hechos (bike, product, arrived, delivered)
select una, uno, date '2026-03-01', date '2026-03-03' from bicis, ids          -- se puso…
union all select una, dos, date '2026-05-01', date '2026-05-02' from bicis, ids -- …y a los dos meses hubo que poner otra
union all select otra, uno, date '2026-03-01', date '2026-03-02' from bicis, ids
union all select otra, dos, date '2026-09-01', date '2026-09-02' from bicis, ids -- seis meses después ya no cuenta
union all select tercera, uno, date '2026-06-01', null from bicis, ids;          -- sin entregar todavía
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, arrival_date, delivered_at, status)
select job, tenant, 'T-' || substr(job::text, 1, 8), clienta, bike, arrived, delivered, 'x' from hechos, ids;
insert into public.mechanic_job_items (tenant_id, job_id, product_id, product_name, quantity, unit_price, total_price)
select tenant, job, product, 'Cámara', 1, 1, 1 from hechos, ids;
set local session_replication_role = origin;
select pg_temp.soy(jefa) from ids;
select is((select public.part_grade_record_v1('camara', simple) from ids), '{"put": 2, "again": 1}'::jsonb, 'dos puestas y entregadas; una se volvió a cambiar antes de cuatro meses');
select is((select public.part_grade_record_v1('camara', buena) from ids), '{"put": 2, "again": 0}'::jsonb, 'lo que vino después no se le cuenta a la que se puso al final');
select is((select public.part_grade_record_v1('camara', null, uno) from ids), '{"put": 2, "again": 1}'::jsonb, 'o de una ficha sola');
select is((select public.part_grade_record_v1('neumatico', simple) from ids), '{"put": 0, "again": 0}'::jsonb, 'en otro tipo de pieza, nada');
select pg_temp.soy(vecina) from ids;
select is((select public.part_grade_record_v1('camara', simple) from ids), '{"put": 0, "again": 0}'::jsonb, 'otro taller no ve los trabajos de éste');
select pg_temp.soy(clienta) from ids;
select throws_ok(format('select public.part_grade_record_v1(''camara'', %L)', simple), '42501', 'part_grade_forbidden', 'ni quien no es del equipo') from ids;

select * from finish();
rollback;
