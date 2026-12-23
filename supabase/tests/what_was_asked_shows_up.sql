begin;
select no_plan();

-- Lo pedido que falta, a la vista (20261218190000): en el formulario, en «Hoy», en lo que
-- la bici se llevó sin hacer, con «No hace falta» y su interruptor. Necesita la forma de
-- producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('a5c50000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Visto', 'visto@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-visto@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo' || n || '-visto@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(21), pg_temp.id(1), 'Persona Visto', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(21), 'Oxford', 'Bici ' || n, '29' from generate_series(31, 34) n;
insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.id(101), pg_temp.id(1), 'Cámaras', 'Componentes / Ruedas / Cámaras'),
  (pg_temp.id(102), pg_temp.id(1), 'Frenos', 'Servicio / Frenos');
update public.product_categories c set full_path = v.p
  from (values (101, 'Componentes / Ruedas / Cámaras'), (102, 'Servicio / Frenos')) v(n, p)
 where c.id = pg_temp.id(v.n) and c.full_path is distinct from v.p;
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id, inventory_qty)
select pg_temp.id(v.n), pg_temp.id(1), v.name, 'VIS-' || v.n, v.price, 0, v.service, case when v.service then 'service' else 'product' end,
       true, pg_temp.id(v.cat), v.stock
  from (values (201, 'CAMARA 29 X 1.75/2.35 V/AMERICANA 48mm', 9000, false, 101, 4),
               (211, 'Mantención de freno', 9000, true, 102, null)) v(n, name, price, service, cat, stock);

create function pg_temp.job(p_n integer, p_bike integer, p_request text, p_sheet jsonb default null) returns void language sql as $$
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
    quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
  values (pg_temp.id(p_n), pg_temp.id(1), 'PG-VIS-' || p_n, pg_temp.id(21), pg_temp.id(p_bike), 'quotation', 'pending', now() + interval '7 days',
    'DIAGNOSTICO', (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = 'DIAGNOSTICO'), 'NORMAL',
    p_request, 0, pg_temp.id(11));
  insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, diagnosis_sheet_data)
  values (pg_temp.id(p_n + 300), pg_temp.id(1), pg_temp.id(p_n), pg_temp.id(p_bike), coalesce(p_sheet, '{}'::jsonb))
  on conflict (job_id, bike_id) do update set diagnosis_sheet_data = excluded.diagnosis_sheet_data;
$$;
create function pg_temp.line(p_n integer, p_job integer, p_product integer, p_side text default 'none') returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, service_product_id, product_name, item_type, quantity, unit_price, total_price, location_key)
  select pg_temp.id(p_n), pg_temp.id(1), pg_temp.id(p_job), p.id, case when p.is_service then p.id end, p.name,
    case when p.is_service then 'service' else 'product' end, 1, p.price, p.price, p_side
    from public.products p where p.id = pg_temp.id(p_product);
$$;
create function pg_temp.missing(p_job integer, p_later boolean default false) returns text language sql as $$
  select string_agg(concat_ws(' · ', gap.name, gap.detail, gap.reason), ', ' order by gap.ord)
    from public.job_gaps_internal(pg_temp.id(1), array[pg_temp.id(p_job)], p_later) gap $$;
create function pg_temp.form(p_job integer, p_bike integer, p_lines jsonb default '[]', p_sheet jsonb default '{}') returns text language sql as $$
  select string_agg(concat_ws(' · ', gap.name, gap.detail, gap.reason), ', ')
    from public.job_diagnosis_gaps_v1(p_sheet, p_lines, pg_temp.id(p_job), pg_temp.id(p_bike)) gap $$;

-- 1. En lo guardado: «Hoy», el asistente y la historia de la bici.
select pg_temp.job(41, 31, 'CAMBIO DE CAMARA TRASERA. REVISIÓN DE FRENOS', '{"front_brake": {"pad_wear_percent": 90}}');
select is(pg_temp.missing(41),
  'Pastillas o patines · Adelante · Cambio urgente, Cámara · Atrás · Cambio pedido, Freno · Atrás · Revisión pedida',
  'primero lo de la hoja, después lo pedido; el freno de adelante ya lo dice la hoja');
select is((public.agent_today_missing_internal(pg_temp.id(1), array[pg_temp.id(41)])->(pg_temp.id(41)::text)->'asks'->1)::text,
  '{"name": "Cámara", "detail": "Atrás", "reason": "Cambio pedido", "quantity": 1}', '«Hoy» lo lee igual');
select pg_temp.line(501, 41, 201, 'rear');
select pg_temp.line(502, 41, 211, 'rear');
select is(pg_temp.missing(41), 'Pastillas o patines · Adelante · Cambio urgente', 'con su línea en cada lado, lo pedido está');

select pg_temp.job(42, 32, 'CAMBIO DE PUÑOS');
update public.mechanic_jobs set created_at = timestamptz '2026-12-01 12:00:00-03' where id = pg_temp.id(42);
select is(pg_temp.missing(42), 'Puños · Cambio pedido', 'en un trabajo abierto falta');
select is(pg_temp.missing(42, true), null, 'pero la historia de la bici cuenta desde que existe la regla');

-- 1b. Cuando no queda nada por revisar, «Hoy» pide el presupuesto (20261223270000).
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'quick_review', 'on'), (pg_temp.id(1), 'job_move_mode', 'off')
  on conflict (tenant_id, key) do update set value = excluded.value;
create temporary table llegan (n integer, request text, ago interval) on commit drop;
insert into llegan values (51, 'Cambio de cámara trasera', '3 hours'), (52, 'Cambio de cámara trasera', '10 minutes'),
  (53, 'Cambio de cámara trasera y revisar freno trasero', '3 hours'), (54, null, '3 hours');
-- Directo, como queda una bici recibida: sin avisos ni la normalización de una cotización nueva.
set local session_replication_role = replica;
insert into public.bikes (id, tenant_id, customer_id, brand, model)
select pg_temp.id(n + 500), pg_temp.id(1), pg_temp.id(21), 'Oxford', 'Llega ' || n from llegan;
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, workflow_kind, intake_kind, quotation_status,
  quotation_valid_until, status, status_id, client_request, total_cost, status_updated_at, arrival_date, created_at)
select pg_temp.id(n), pg_temp.id(1), 'PG-VIS-' || n, pg_temp.id(21), pg_temp.id(n + 500), 'quotation', 'quotation', 'bike', 'pending',
  now() + interval '7 days', 'PENDIENTE', (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = 'PENDIENTE'),
  request, 0, now() - ago, now() - ago, now() - ago from llegan;
insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, diagnosis_sheet_data)
select pg_temp.id(n + 300), pg_temp.id(1), pg_temp.id(n), pg_temp.id(n + 500), '{}' from llegan;
set local session_replication_role = origin;
create function pg_temp.hoy(p_n integer) returns text language sql as $$
  select concat_ws(' ', i->>'kind', i->>'group', i#>>'{job,step}') from jsonb_array_elements(public.agent_today_v1()->'items') i where i#>>'{job,id}' = pg_temp.id(p_n)::text $$;
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);
select is(pg_temp.hoy(51), 'job_diagnose workshop diagnose', 'con el plan de antes no hay paso que abrir: sigue igual');
update public.company_settings set value = 'on' where tenant_id = pg_temp.id(1) and key = 'job_move_mode';
select is(pg_temp.hoy(51), 'job_quote first prepare_quote', 'pidió algo concreto: se presupuesta, y va primero');
select is(pg_temp.hoy(52), 'job_quote workshop prepare_quote', 'recién llegada, en su lugar de siempre');
select is(pg_temp.hoy(53), 'job_diagnose workshop diagnose', 'si pidió revisar algo, primero se revisa');
select is(pg_temp.hoy(54), 'job_diagnose workshop diagnose', 'sin pedido, también');
update public.mechanic_job_bikes set diagnosis_sheet_data = '{"front_brake": {"symptom_keys": ["none"]}, "rear_brake": {"symptom_keys": ["low_power"]}}' where id = pg_temp.id(353);
select is(pg_temp.hoy(53), 'job_quote first prepare_quote', 'ya revisada, se presupuesta');
select is((select string_agg(step->>'code', ',' order by n) from public.mechanic_job_step_plans_internal(pg_temp.id(1), array[pg_temp.id(51)]) p
            cross join lateral jsonb_array_elements(p.plan->'steps') with ordinality x(step, n)), 'diagnose,prepare_quote',
  'la tabla sigue proponiendo el diagnóstico, y el presupuesto se puede abrir');
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- 2. En el formulario, con las líneas de la pantalla.
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);
select pg_temp.job(43, 33, 'REVISIÓN DE MAZA TRASERA. CAMBIO DE CAMARA TRASERA');
select is(pg_temp.form(43, 33), 'Maza · Atrás · Revisión pedida, Cámara · Atrás · Cambio pedido', 'recién recibida, lo pedido');
select is(pg_temp.form(43, 33, ('[{"product_id": "' || pg_temp.id(201) || '", "item_type": "product", "name": "CAMARA 29", "side": "rear"}]')::jsonb),
  'Maza · Atrás · Revisión pedida', 'una cámara en la pantalla, aunque no esté guardada, ya cuenta');
select is(pg_temp.form(43, 33, '[]', '{"rear_wheel": {"hub_bearing_condition": "ok"}}'), 'Cámara · Atrás · Cambio pedido',
  'y la hoja que miró la maza la da por revisada');
select is((select string_agg(gap.job_bike_id::text, ',') from public.job_diagnosis_gaps_v1('{}', '[]', pg_temp.id(43), pg_temp.id(33)) gap),
  pg_temp.id(343)::text || ',' || pg_temp.id(343)::text, 'cada aviso sabe de qué bici es');

-- 3. «No hace falta».
select lives_ok($$ select public.dismiss_job_diagnosis_gap_v1(pg_temp.id(343), 'bearing:hubs', 'Maza', 'Revisión pedida') $$,
  'se marca lo pedido');
select is(pg_temp.form(43, 33), 'Cámara · Atrás · Cambio pedido', 'y deja de pedirse');
select is(pg_temp.missing(43), 'Cámara · Atrás · Cambio pedido', 'también en «Hoy»');
select lives_ok($$ select public.dismiss_job_diagnosis_gap_v1(pg_temp.id(343), 'tube:tubes', 'Cámara', 'Cambio pedido') $$,
  'lo pedido que la hoja no tiene también');
select is(pg_temp.form(43, 33), null, 'y no queda nada');
select throws_ok($$ select public.dismiss_job_diagnosis_gap_v1(pg_temp.id(343), 'grips:cockpit', 'Puños', 'Cambio pedido') $$,
  '22023', 'Eso no lo pide el diagnóstico.', 'lo que nadie pidió no se marca');
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(12))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(12)::text, true);
select is(pg_temp.form(43, 33), null, 'el taller vecino no ve nada');

-- 4. El interruptor.
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.id(11))::text, true);
select set_config('request.jwt.claim.sub', pg_temp.id(11)::text, true);
select pg_temp.job(44, 34, 'CAMBIO DE CADENA', '{"front_brake": {"pad_wear_percent": 90}}');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'request_gaps', 'off');
select is(pg_temp.form(44, 34, '[]', '{"front_brake": {"pad_wear_percent": 90}}'), 'Pastillas o patines · Adelante · Cambio urgente',
  'apagado, sólo la hoja');
select is(pg_temp.missing(44), 'Pastillas o patines · Adelante · Cambio urgente', 'también en lo guardado');
select set_config('request.jwt.claims', '{}', true);

-- 5. Es interna.
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['job_request_gaps_on_internal(uuid)', 'job_sheet_gaps_saved_internal(uuid,uuid[],boolean)',
       'job_gaps_internal(uuid,uuid[],boolean)', 'job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid,text)',
       'dismiss_job_diagnosis_gap_v1(uuid,text,text,text,boolean)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'dismiss_job_diagnosis_gap_v1(uuid,text,text,text,boolean): authenticated, job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid,text): authenticated',
  'sólo el formulario y «No hace falta» se llaman con sesión');

select * from finish();
rollback;
