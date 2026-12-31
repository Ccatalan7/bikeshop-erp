begin;
select no_plan();
-- @migration: en el ensayo contra producción, la migración va aquí.

-- Lo que se deja para después queda anotado, y lo que falta dice con qué se agrega (20261231750000).
-- Necesita la forma de producción: scripts/db/test_production_shape.sh. Todo inventado; nada sale por WhatsApp.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('e5b00000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;

select is((select string_agg(r, ', ') from unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, 'public.job_quote_works_internal(uuid, uuid, boolean)', 'execute')), null, 'es de adentro');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values (pg_temp.k(1), 'Taller Casillas', 'casillas@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  (pg_temp.k(11), 'authenticated', 'authenticated', 'equipo-casillas@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = pg_temp.k(11);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values (pg_temp.k(11), pg_temp.k(1), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.k(21), pg_temp.k(1), 'Persona Casillas', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size)
select pg_temp.k(n), pg_temp.k(1), pg_temp.k(21), 'Oxford', 'Bici ' || n, '29' from generate_series(31, 34) n;
insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.k(101), pg_temp.k(1), 'Cadenas', 'Componentes / Transmisión / Cadenas'), (pg_temp.k(102), pg_temp.k(1), 'Pastillas', 'Componentes / Frenos / Pastillas'),
  (pg_temp.k(103), pg_temp.k(1), 'Frenos', 'Servicio / Frenos'), (pg_temp.k(104), pg_temp.k(1), 'Ruedas', 'Servicio / Ruedas'), (pg_temp.k(105), pg_temp.k(1), 'Limpieza', 'Servicio / Limpieza');
update public.product_categories c set full_path = v.p
  from (values (101, 'Componentes / Transmisión / Cadenas'), (102, 'Componentes / Frenos / Pastillas'), (103, 'Servicio / Frenos'), (104, 'Servicio / Ruedas'), (105, 'Servicio / Limpieza')) v(n, p)
 where c.id = pg_temp.k(v.n) and c.full_path is distinct from v.p;
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id, inventory_qty)
select pg_temp.k(v.n), pg_temp.k(1), v.name, 'CAS-' || v.n, v.price, 0, v.service, case when v.service then 'service' else 'product' end, true, pg_temp.k(v.cat), v.stock
  from (values (201, 'Cadena 8 velocidades', 16000, false, 101, 4), (202, 'Pastilla de freno resina', 8000, false, 102, 6),
    (203, 'Regulación de freno', 6000, true, 103, null), (204, 'Mantención de freno', 9000, true, 103, null),
    (205, 'Mantención de maza', 12000, true, 104, null), (206, 'Ajuste de maza', 5000, true, 104, null), (207, 'Limpieza de transmisión', 10000, true, 105, null)) v(n, name, price, service, cat, stock);
insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), 'quick_review', 'on'), (pg_temp.k(1), 'quote_kinds', 'on');
insert into public.quick_review_interventions (tenant_id, intervention, service_product_id) values
  (pg_temp.k(1), 'adjust_brake', pg_temp.k(203)), (pg_temp.k(1), 'service_brake', pg_temp.k(204)), (pg_temp.k(1), 'service_hub', pg_temp.k(205)),
  (pg_temp.k(1), 'tighten_hub', pg_temp.k(206)), (pg_temp.k(1), 'clean_drivetrain', pg_temp.k(207));

create function pg_temp.job(p_n integer, p_bike integer, p_sheet jsonb) returns void language sql as $$
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status, quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
  values (pg_temp.k(p_n), pg_temp.k(1), 'PG-CAS-' || p_n, pg_temp.k(21), pg_temp.k(p_bike), 'quotation', 'pending', now() + interval '7 days', 'DIAGNOSTICO',
    (select s.id from public.job_statuses s where s.tenant_id = pg_temp.k(1) and s.code = 'DIAGNOSTICO'), 'NORMAL', 'Diagnóstico general', 0, pg_temp.k(11));
  insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id, diagnosis_sheet_data) values (pg_temp.k(p_n + 300), pg_temp.k(1), pg_temp.k(p_n), pg_temp.k(p_bike), p_sheet)
  on conflict (job_id, bike_id) do update set diagnosis_sheet_data = excluded.diagnosis_sheet_data;
$$;
create function pg_temp.jb(p_job integer) returns uuid language sql as $$ select b.id from public.mechanic_job_bikes b where b.job_id = pg_temp.k(p_job) $$;
-- Recién puesta, y nunca enviada.
create function pg_temp.line(p_n integer, p_job integer, p_product integer, p_side text default 'none', p_q numeric default 1, p_minutes integer default 5) returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, job_bike_id, product_id, service_product_id, product_name, item_type, quantity, unit_price, total_price, location_key, created_at)
  select pg_temp.k(p_n), pg_temp.k(1), pg_temp.k(p_job), pg_temp.jb(p_job), p.id, case when p.is_service then p.id end, p.name, case when p.is_service then 'service' else 'product' end,
    p_q, p.price, p.price * p_q, p_side, clock_timestamp() - p_minutes * interval '1 minute' from public.products p where p.id = pg_temp.k(p_product);
$$;
create function pg_temp.save(p_job integer, p_key text, variadic p_out text[]) returns jsonb language sql as $$
  select public.adjust_job_quote_v1(pg_temp.k(p_job), (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', pg_temp.k(split_part(one, ' ', 1)::integer), 'side', nullif(split_part(one, ' ', 2), '')))) from unnest(p_out) one),
    public.job_quote_adjust_v1(pg_temp.k(p_job))->>'seen', 'save', null, null, p_key)
$$;
-- «Cadena soon», y con qué se agrega lo que falta: «Mantención de maza, atrás later 12000 +205».
create function pg_temp.works(p_job integer, p_what text) returns text language sql as $$
  select string_agg(concat_ws(' ', w->>'work', case when (w->>'asked')::boolean then 'asked' end, w->>'need', w->>'amount', case when (w->>'about')::boolean then 'más o menos' end,
                              '+' || right(w#>>'{gap,best,product_id}', 3)), ', ' order by (w->>'n')::integer)
    from jsonb_array_elements(public.job_quote_kinds_v1(pg_temp.k(p_job), null)->'works') w where w ? p_what $$;
create function pg_temp.pending(p_bike integer, p_job integer default null) returns text language sql as $$
  select string_agg(concat_ws(' ', p.short_name, p.detail, p.quantity::int, p.total::int, p.basis), ', ' order by p.total)
    from public.bike_pending_work_internal(pg_temp.k(1), array[pg_temp.k(p_bike)], pg_temp.k(p_job)) p $$;
select set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', pg_temp.k(11))::text, true), set_config('request.jwt.claim.sub', pg_temp.k(11)::text, true);

-- 1. Una línea de cinco minutos que se deja para después.
select pg_temp.job(301, 31, '{"drivetrain": {"chain_wear_percent": 75, "chain_lubrication_status": "dirty"}, "rear_wheel": {"hub_bearing_condition": "rough"}}');
select pg_temp.line(401, 301, 201), pg_temp.line(402, 301, 207, 'none', 1, 4);
select is(pg_temp.works(301, 'line_id'), 'Cadena soon 16000, Limpieza de transmisión soon 10000', 'lo que lleva el presupuesto');
select is(pg_temp.works(301, 'missing'), 'Mantención de maza, atrás later 12000 +205', 'y lo que nadie agregó, con el servicio que se cobra por eso');
select is(pg_temp.pending(31, 301), null, 'todavía no espera nada');
select is((select concat_ws('|', r->>'ok', r->>'total', r->>'later_total') from (select pg_temp.save(301, 'c-1', '401') as r) s), 'true|10000|16000', 'se deja la cadena');
select is(pg_temp.pending(31, 301), 'Cadena 1 16000 job', 'queda anotada, aunque llevara cinco minutos y no se haya enviado');
select is(pg_temp.works(301, 'waits'), 'Cadena soon 16000', 'y sigue en su grupo');
select is((select w->>'why' from jsonb_array_elements(public.job_quote_kinds_v1(pg_temp.k(301), null)->'works') w where w ? 'waits'), 'Muy gastada', 'con su porqué');
select is((select (w->>'waits')::uuid from jsonb_array_elements(public.job_quote_kinds_v1(pg_temp.k(301), null)->'works') w where w ? 'waits'),
  (select id from public.mechanic_job_declined_items where item_id = pg_temp.k(401) and restored_at is null), 'dice cuál es, para devolverla');
select is(pg_temp.works(301, 'missing'), 'Mantención de maza, atrás later 12000 +205', 'sin contarla además como algo que falta');
select ok(not exists (select from public.job_gaps_internal(pg_temp.k(1), array[pg_temp.k(301)], false) g where g.key = 'chain:chain'), 'ni el formulario la vuelve a pedir');
select is((select k->>'total' from jsonb_array_elements(public.job_quote_kinds_v1(pg_temp.k(301), null)->'kinds') k where k->>'kind' = 'complete'), '38000', 'el completo la lleva');
select is((select count(*)::int from public.job_quote_works_internal(pg_temp.k(1), pg_temp.k(301), false)), 1, 'sin lo que falta, sólo lo que lleva');

-- 2. Se marca otra vez: vuelve la misma.
select lives_ok($$ select public.restore_mechanic_job_declined_line_v1((select id from public.mechanic_job_declined_items where item_id = pg_temp.k(401) and restored_at is null), 'c-2') $$, 'vuelve');
select is(pg_temp.works(301, 'line_id'), 'Cadena soon 16000, Limpieza de transmisión soon 10000', 'en su lugar');
select ok(pg_temp.works(301, 'waits') is null and pg_temp.pending(31, 301) is null, 'y ya no espera');
select ok(exists (select from public.mechanic_job_items where id = pg_temp.k(401)), 'es la misma línea');

-- 3. Quitarla recién puesta es una corrección, como siempre.
delete from public.mechanic_job_items where id = pg_temp.k(401);
select is(pg_temp.pending(31, 301), null, 'no queda pendiente');
select is(pg_temp.works(301, 'missing'), 'Cadena soon 16000 más o menos, Mantención de maza, atrás later 12000 +205', 'y el diagnóstico la vuelve a pedir');
select is((select w#>>'{gap,key}' || ' ' || (w#>>'{gap,search}') || ' ' || (w#>>'{gap,side}') || ' ' || (w#>>'{gap,service}') from jsonb_array_elements(public.job_quote_kinds_v1(pg_temp.k(301), null)->'works') w where w->>'work' = 'Cadena'),
  'chain:chain cadena none false', 'con lo necesario para elegirla');
select is((select (w#>>'{gap,job_bike_id}')::uuid from jsonb_array_elements(public.job_quote_kinds_v1(pg_temp.k(301), null)->'works') w where w->>'work' = 'Cadena'), pg_temp.jb(301), 'y en qué bici');

-- 4. «No hace falta» se respeta; si está peor, se pide otra vez.
select lives_ok($$ select public.dismiss_job_diagnosis_gap_v1(pg_temp.jb(301), 'chain:chain', 'Cadena', 'Muy gastada') $$, 'no hace falta la cadena');
select is(pg_temp.works(301, 'missing'), 'Mantención de maza, atrás later 12000 +205', 'deja de faltar');
select lives_ok($$ select public.dismiss_job_diagnosis_gap_v1(pg_temp.jb(301), 'chain:chain', 'Cadena', 'Muy gastada', false) $$, 'se deshace');
select is(pg_temp.works(301, 'missing'), 'Cadena soon 16000 más o menos, Mantención de maza, atrás later 12000 +205', 'y vuelve a faltar');
select lives_ok($$ select public.dismiss_job_diagnosis_gap_v1(pg_temp.jb(301), 'chain:chain', 'Cadena', 'Gastada') $$, 'cuando estaba menos gastada');
select is(pg_temp.works(301, 'missing'), 'Cadena soon 16000 más o menos, Mantención de maza, atrás later 12000 +205', 'ahora está peor: falta');

-- 5. Dos trabajos del mismo freno: el que ya estaba no reemplaza al que se deja; el que se agrega después, sí.
select pg_temp.job(302, 32, '{"front_brake": {"symptom_keys": ["low_power"]}, "rear_brake": {"symptom_keys": ["low_power"]}}');
select pg_temp.line(411, 302, 203, 'front', 1, 9), pg_temp.line(412, 302, 204, 'front', 1, 3), pg_temp.line(413, 302, 204, 'rear', 1, 2);
select is((select r->>'ok' from (select pg_temp.save(302, 'c-3', '411') as r) s), 'true', 'se deja la regulación');
select is(pg_temp.pending(32, 302), 'Regulación de freno Delantero 1 6000 job', 'la mantención ya estaba: no la reemplaza');
select is(pg_temp.works(302, 'waits'), 'Regulación de freno · Delantero vital 6000', 'espera, y sigue siendo de lo urgente');
select pg_temp.line(414, 302, 203, 'front', 1, 0);
select is(pg_temp.pending(32, 302), null, 'puesta otra igual después, ya no espera');

-- 6. Un lado de algo que viene de a dos.
select pg_temp.job(303, 33, '{"front_brake": {"pad_wear_percent": 80}, "rear_brake": {"pad_wear_percent": 80}}');
select pg_temp.line(421, 303, 202, 'none', 2), pg_temp.line(422, 303, 207);
select is((select r->>'total' from (select pg_temp.save(303, 'c-4', '421 front') as r) s), '18000', 'se deja la de adelante');
select is(pg_temp.pending(33, 303), 'Pastillas de freno Delantero 1 8000 job', 'queda anotada con su lado');
select is(pg_temp.works(303, 'missing'), null, 'y no vuelve a faltar');

-- 7. La misma orden otra vez no la anota dos veces.
select is((select r->>'duplicate' from (select pg_temp.save(303, 'c-4', '421 front') as r) s), 'true', 'repetida, ya está');
select is((select count(*)::int from public.mechanic_job_declined_items where job_id = pg_temp.k(303) and operation_key like 'later:%'), 1, 'una sola vez');

-- 8. Lo que pidió el cliente se descarta con el motivo que trae, y no vuelve.
select pg_temp.job(304, 34, '{}');
update public.mechanic_job_bikes set work_requested = 'Cambiar la cadena' where job_id = pg_temp.k(304);
-- Nadie ha puesto una en este taller, y no se sabe cuál calza: sin precio.
select is(pg_temp.works(304, 'missing'), 'Cadena asked vital más o menos', 'pidió la cadena y nadie la puso');
create function pg_temp.asked() returns jsonb language sql as $$
  select w->'gap' from jsonb_array_elements(public.job_quote_kinds_v1(pg_temp.k(304), null)->'works') w where w ? 'missing' $$;
select is(pg_temp.asked()->>'reason', 'Cambio pedido', 'con qué motivo se descarta');
select lives_ok($$ select public.dismiss_job_diagnosis_gap_v1(pg_temp.jb(304), pg_temp.asked()->>'key', 'Cadena', pg_temp.asked()->>'reason') $$, 'no hace falta');
select is(pg_temp.works(304, 'missing'), null, 'deja de faltar');
select ok(not exists (select from public.job_gaps_internal(pg_temp.k(1), array[pg_temp.k(304)], false) g where g.key = 'chain:chain'), 'tampoco en el formulario');

-- 9. Vencido por fecha: se guarda sin tocar la vigencia; presentarlo otra vez lo reabre. El que alguien cerró, no.
select pg_temp.job(305, 31, '{}');
select pg_temp.line(431, 305, 203), pg_temp.line(432, 305, 207), pg_temp.line(433, 305, 205);
update public.mechanic_jobs set quotation_valid_until = now() - interval '3 days' where id = pg_temp.k(305);
create function pg_temp.valid() returns text language sql as $$ select case when quotation_valid_until is null then 'sin plazo' when quotation_valid_until < now() then 'vencida' else 'vigente' end from public.mechanic_jobs where id = pg_temp.k(305) $$;
select ok((public.job_quote_adjust_v1(pg_temp.k(305))->>'ok')::boolean, 'se puede leer para ajustarlo');
select is((select concat_ws('|', r->>'ok', r->>'reason', r->>'total') from (select pg_temp.save(305, 'c-5', '431') as r) s), 'true|22000', 'se deja una línea para después');
select is(pg_temp.valid(), 'vencida', 'guardarlo no cambia la vigencia');
select is((select concat_ws('|', r->>'ok', r->>'reason') from (
  select public.adjust_job_quote_v1(pg_temp.k(305), jsonb_build_array(jsonb_build_object('id', pg_temp.k(432))), public.job_quote_adjust_v1(pg_temp.k(305))->>'seen', 'send', null, null, 'c-6') as r) s), 'false|no_mobile', 'sin celular no sale');
select ok(pg_temp.valid() = 'vencida' and exists (select from public.mechanic_job_items where id = pg_temp.k(432)), 'y todo queda como estaba');
select is((select r->>'ok' from (
  select public.adjust_job_quote_v1(pg_temp.k(305), jsonb_build_array(jsonb_build_object('id', pg_temp.k(432))), public.job_quote_adjust_v1(pg_temp.k(305))->>'seen', 'approve', 'in_person', null, 'c-7') as r) s), 'true', 'dijo que sí en el local');
select is(pg_temp.valid(), 'sin plazo', 'se reabrió');
select pg_temp.job(306, 31, '{}');
select pg_temp.line(441, 306, 203), pg_temp.line(442, 306, 207);
update public.mechanic_jobs set quotation_status = 'rejected' where id = pg_temp.k(306);
select is((public.job_quote_adjust_v1(pg_temp.k(306)))->>'reason', 'quote_rejected', 'el que rechazó no se ajusta');

select * from finish();
rollback;
