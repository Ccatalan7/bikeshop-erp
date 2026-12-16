begin;
select no_plan();

-- Precios de servicios por aprobar (20261216234000 a 20261216235500): qué dice la lista, cuánto
-- se cobra, cuánto cobran otros y quién puede cambiarla. Necesita la forma de
-- producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- 1. Quién puede qué.
select is((select string_agg(t || ' ' || r || ' ' || p, ', ' order by t, r, p)
     from unnest(array['service_market_prices', 'service_price_proposals', 'product_price_changes']) t
    cross join unnest(array['anon', 'authenticated']) r
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) p
    where has_table_privilege(r, 'public.' || t, p)), null, 'las tablas no se tocan desde afuera');
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['public.service_prices_now_internal(uuid)', 'public.agent_today_prices_internal(uuid, uuid, timestamptz)',
       'public.service_prices_decides_internal(uuid)', 'private.product_price_change_note()', 'public.service_prices_v1()', 'public.service_prices_apply_v1(jsonb, boolean)',
       'public.service_price_keep_v1(uuid, boolean)', 'public.service_market_prices_add_v1(text, jsonb, text, text)',
       'public.service_market_price_remove_v1(uuid)', 'public.agent_today_title_internal(text, jsonb)',
       'public.agent_today_line_internal(text, jsonb, timestamptz, text)']) f
    cross join unnest(array['anon', 'service_role']) r
    where has_function_privilege(r, f::regprocedure, 'execute')), null, 'nadie entra sin su sesión');
select is((select string_agg(f, ', ' order by f)
     from unnest(array['service_prices_now_internal(uuid)', 'agent_today_prices_internal(uuid, uuid, timestamptz)', 'service_prices_decides_internal(uuid)', 'service_prices_v1()',
       'service_prices_apply_v1(jsonb, boolean)', 'service_price_keep_v1(uuid, boolean)',
       'service_market_prices_add_v1(text, jsonb, text, text)', 'service_market_price_remove_v1(uuid)']) f
    where has_function_privilege('authenticated', ('public.' || f)::regprocedure, 'execute')),
  'service_market_price_remove_v1(uuid), service_market_prices_add_v1(text, jsonb, text, text), service_price_keep_v1(uuid, boolean), service_prices_apply_v1(jsonb, boolean), service_prices_v1()',
  'lo interno no se llama desde la app');

-- 2. Un taller con seis meses de trabajos.
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e7f0000-0000-4000-8000-000000000001', 'Taller Precio', 'precio@example.invalid', 'America/Santiago', true),
  ('5e7f0000-0000-4000-8000-000000000002', 'Taller Vecino', 'vecino-precio@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id::uuid, 'authenticated', 'authenticated', v.mail, '', now(), '{}', '{}', now(), now()
  from (values ('5e7f0000-0000-4000-8000-000000000091', 'duena-precio@example.invalid'),
               ('5e7f0000-0000-4000-8000-000000000092', 'mecanico-precio@example.invalid'),
               ('5e7f0000-0000-4000-8000-000000000093', 'vecino-precio@example.invalid'),
               ('5e7f0000-0000-4000-8000-000000000094', 'meson-precio@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id::text like '5e7f0000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e7f0000-0000-4000-8000-000000000091', '5e7f0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5e7f0000-0000-4000-8000-000000000092', '5e7f0000-0000-4000-8000-000000000001', 'mechanic', '{}', true),
  ('5e7f0000-0000-4000-8000-000000000093', '5e7f0000-0000-4000-8000-000000000002', 'admin', '{}', true),
  -- La cuenta del mesón: administra, pero los precios no los decide.
  ('5e7f0000-0000-4000-8000-000000000094', '5e7f0000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.products (id, tenant_id, name, sku, price, cost, is_active, is_service, product_type, is_published, show_on_website) values
  ('5e7f0000-0000-4000-8000-000000000101', '5e7f0000-0000-4000-8000-000000000001', 'Servicio uno', 'S1', 8000, 0, true, true, 'service', true, true),
  ('5e7f0000-0000-4000-8000-000000000102', '5e7f0000-0000-4000-8000-000000000001', 'Servicio dos', 'S2', 4000, 0, true, true, 'service', true, false),
  ('5e7f0000-0000-4000-8000-000000000103', '5e7f0000-0000-4000-8000-000000000001', 'Casi nunca', 'S3', 9000, 0, true, true, 'service', false, false),
  ('5e7f0000-0000-4000-8000-000000000104', '5e7f0000-0000-4000-8000-000000000001', 'Cámara', 'P1', 5000, 2000, true, false, 'product', false, false),
  ('5e7f0000-0000-4000-8000-000000000105', '5e7f0000-0000-4000-8000-000000000001', 'Apagado', 'S4', 3000, 0, false, true, 'service', false, false),
  ('5e7f0000-0000-4000-8000-000000000201', '5e7f0000-0000-4000-8000-000000000002', 'Del vecino', 'V1', 7000, 0, true, true, 'service', false, false);
insert into public.sales_invoices (id, tenant_id, invoice_number, date, status, items, voided_at)
select gen_random_uuid(), '5e7f0000-0000-4000-8000-000000000001', 'P-' || v.n, now() - v.days * interval '1 day', v.status, v.items::jsonb, v.voided
  from (values
    -- Doce veces: ocho a 10.000 (sobre la lista) y cuatro a 8.000 → 9.333.
    (1, 10, 'paid', '[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "quantity": 8, "unit_price": 10000}]', null::timestamptz),
    (2, 40, 'confirmed', '[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "quantity": 4, "unit_price": 8000}, {"product_id": "5e7f0000-0000-4000-8000-000000000104", "quantity": 1, "unit_price": 5000}]', null),
    (3, 20, 'paid', '[{"product_id": "5e7f0000-0000-4000-8000-000000000102", "quantity": 6, "unit_price": 4000}]', null),
    -- Nada de esto cuenta.
    (4, 20, 'draft', '[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "quantity": 50, "unit_price": 1}]', null),
    (5, 20, 'cancelled', '[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "quantity": 50, "unit_price": 1}]', null),
    (6, 20, 'paid', '[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "quantity": 50, "unit_price": 1}]', now()),
    (7, 300, 'paid', '[{"product_id": "5e7f0000-0000-4000-8000-000000000103", "quantity": 90, "unit_price": 9000}]', null)) v(n, days, status, items, voided);
insert into public.service_price_proposals (tenant_id, product_id, price, seen_price, reason) values
  ('5e7f0000-0000-4000-8000-000000000001', '5e7f0000-0000-4000-8000-000000000101', 12000, 8000, 'Se cobra sobre la lista'),
  ('5e7f0000-0000-4000-8000-000000000002', '5e7f0000-0000-4000-8000-000000000201', 9000, 7000, 'Del vecino');
insert into public.company_settings (tenant_id, key, value) values ('5e7f0000-0000-4000-8000-000000000001', 'agent_today_owner', '5e7f0000-0000-4000-8000-000000000091');
set local session_replication_role = origin;

select is((select string_agg(concat_ws(' ', s.sku, s.price::integer, s.charged, s.per_month, s.times || '/' || s.above || '/' || s.below, s.gain), ' | ' order by s.sku)
             from public.service_prices_now_internal('5e7f0000-0000-4000-8000-000000000001') s),
  'S1 8000 9333 2.0 2/1/0 5300 | S2 4000 4000 1.0 1/0/0',
  'cuánto se cobra y cuánto entraría de más, contado contra lo que ya se cobra; lo raro y lo apagado no sale');

-- Cobrar bajo la lista no infla lo que entraría: cuenta desde la lista. Y una
-- baja resta.
create function pg_temp.suma(p_price numeric, p_list numeric) returns numeric language plpgsql as $f$
declare v numeric;
begin
  set local session_replication_role = replica;
  update public.products set price = p_list where id = '5e7f0000-0000-4000-8000-000000000101';
  update public.service_price_proposals set price = p_price where product_id = '5e7f0000-0000-4000-8000-000000000101';
  select s.gain into v from public.service_prices_now_internal('5e7f0000-0000-4000-8000-000000000001') s where s.sku = 'S1';
  update public.products set price = 8000 where id = '5e7f0000-0000-4000-8000-000000000101';
  update public.service_price_proposals set price = 12000 where product_id = '5e7f0000-0000-4000-8000-000000000101';
  set local session_replication_role = origin;
  return v;
end;
$f$;
select is(array[pg_temp.suma(12000, 10000), pg_temp.suma(9000, 8000), pg_temp.suma(7000, 8000)], array[4000, 0, -2000]::numeric[],
  'desde la lista si se cobra menos, nada si ya se cobra más, y una baja resta');

-- 3. Lo que ve cada uno.
create function pg_temp.entra(p_sub text) returns void language sql as $f$
  select set_config('request.jwt.claims', json_build_object('sub', p_sub, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_sub, true);
$f$;
grant execute on function pg_temp.entra(text) to authenticated;
set local role authenticated;
select throws_ok($$select public.service_prices_v1()$$, '42501', 'service_prices_forbidden', 'sin sesión, nada');
select pg_temp.entra('5e7f0000-0000-4000-8000-000000000093');
select is((select string_agg(s->>'sku', ',') from jsonb_array_elements(public.service_prices_v1()->'services') s), 'V1', 'el vecino ve sólo lo suyo');
select throws_ok($$select public.service_prices_apply_v1('[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "price": 1, "seen": 8000}]')$$,
  '22023', 'service_prices_unknown', 'y no cambia lo de otro taller');
select throws_ok($$select public.service_market_prices_add_v1('Otro', '[{"product_id": "5e7f0000-0000-4000-8000-000000000201", "price": 1000}, {"product_id": "5e7f0000-0000-4000-8000-000000000101", "price": 1000}]')$$,
  '22023', 'service_prices_unknown', 'ni le anota nada');
select is((select string_agg(s->>'market', ',') from jsonb_array_elements(public.service_prices_v1()->'services') s), '[]', 'y lo suyo tampoco quedó a medias');

select pg_temp.entra('5e7f0000-0000-4000-8000-000000000092');
select is(public.service_prices_v1()->>'can_decide', 'false', 'quien repara mira los precios');
select throws_ok($$select public.service_prices_apply_v1('[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "price": 12000, "seen": 8000}]')$$,
  '42501', 'service_prices_forbidden', 'pero no los cambia');
select throws_ok($$select public.service_price_keep_v1('5e7f0000-0000-4000-8000-000000000101')$$, '42501', 'service_prices_forbidden', 'ni descarta');
select pg_temp.entra('5e7f0000-0000-4000-8000-000000000094');
select is((select concat_ws(' ', r->>'can_decide', (select string_agg(concat_ws(':', s->>'sku', s->>'proposal', s->>'gain'), ',') from jsonb_array_elements(r->'services') s))
             from public.service_prices_v1() r), 'false S1,S2', 'la cuenta del mesón, aunque administre, no ve lo propuesto: nadie lo cobra antes');
select throws_ok($$select public.service_prices_apply_v1('[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "price": 12000, "seen": 8000}]')$$,
  '42501', 'service_prices_forbidden', 'ni lo aprueba de un toque');
select throws_ok($$select public.service_price_keep_v1('5e7f0000-0000-4000-8000-000000000101')$$, '42501', 'service_prices_forbidden', 'ni lo descarta');
select pg_temp.entra('5e7f0000-0000-4000-8000-000000000093');
select is(public.service_prices_v1()->>'can_decide', 'true', 'donde no hay nadie anotado, decide quien administra');
select pg_temp.entra('5e7f0000-0000-4000-8000-000000000092');
-- Preguntar afuera sí puede cualquiera del equipo.
select is(public.service_market_prices_add_v1(' Taller Uno ', '[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "price": 11500}, {"product_id": "5e7f0000-0000-4000-8000-000000000103", "price": 11000}]', 'Calle Larga'),
  2, 'anota de una vez lo que cobra otro, también de lo que casi no se hace');
select is(public.service_market_prices_add_v1('Taller Dos', '[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "price": 15000}]', null, 'https://example.com/precios'), 1, 'con su página si la tiene');
select is(public.service_market_prices_add_v1('taller uno', '[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "price": 12000, "note": "$24.000 los dos"}]', 'calle larga'), 1, 'volver a preguntar lo pone al día');
select is((select string_agg(concat_ws(' ', m->>'source', m->>'price', m->>'note'), ' | ' order by m->>'price') from jsonb_array_elements(public.service_prices_v1()->'services') s, jsonb_array_elements(s->'market') m where s->>'sku' = 'S1'),
  'Taller Uno 12000 $24.000 los dos | Taller Dos 15000', 'y dice con qué se compara');
select throws_ok($$select public.service_market_prices_add_v1('Taller Tres', '[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "price": 0}]')$$, '23514', null, 'un precio en cero no es un precio');
select throws_ok($$select public.service_market_prices_add_v1('Taller Tres', '[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "price": 100}]', null, 'javascript:x')$$, '23514', null, 'ni cualquier enlace una página');
select throws_ok($$select public.service_market_prices_add_v1('  ', '[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "price": 100}]')$$, '23514', null, 'y siempre dice de quién es');
select throws_ok($$select public.service_market_prices_add_v1('Taller Tres', '[]')$$, '22023', 'service_prices_invalid', 'sin precios no hay nada que anotar');
select is((select string_agg(concat_ws(' ', s->>'sku', s->>'market_price', (select string_agg(m->>'source', '+' order by m->>'price') from jsonb_array_elements(s->'market') m)), ' | ' order by s->>'sku')
             from jsonb_array_elements(public.service_prices_v1()->'services') s),
  'S1 13500 Taller Uno+Taller Dos | S2 | S3 11000 Taller Uno', 'y queda al lado del nuestro, con el del medio');
select lives_ok($$select public.service_market_price_remove_v1((select (m->>'id')::uuid from jsonb_array_elements(public.service_prices_v1()->'services') s,
  jsonb_array_elements(s->'market') m where m->>'source' = 'Taller Dos'))$$, 'si se anotó mal, se saca');
select is((select count(*)::integer from jsonb_array_elements(public.service_prices_v1()->'services') s, jsonb_array_elements(s->'market') m), 2, 'sólo ése');

-- 4. «Hoy», sólo para quien decide.
reset role;
select is((select string_agg(concat_ws(' ', n.kind, n.grp, n.audience, n.data->>'count', n.data->>'gain'), ' | ')
             from public.agent_today_prices_internal('5e7f0000-0000-4000-8000-000000000001', null, now()) n),
  'price_review calm owner 1 5300', 'una fila con cuántos y cuánto entraría de más');
select is((select count(*)::integer from jsonb_array_elements(public.agent_today_list_internal('5e7f0000-0000-4000-8000-000000000001', '5e7f0000-0000-4000-8000-000000000091', now())) n
            where n->>'kind' = 'price_review'), 1, 'y entra a la lista del día');
select is(public.agent_today_line_internal('price_review', '{"count": 9, "gain": 31500}', now(), 'America/Santiago'), 'Aprobar 9 precios de servicios · +$31.500 al mes', 'el asistente la lee igual');
select is(public.agent_today_title_internal('price_review', '{}'), 'Precios de servicios', 'y ya hecha tiene nombre');

-- 5. Aprobar.
set local role authenticated;
select pg_temp.entra('5e7f0000-0000-4000-8000-000000000091');
select is(public.service_prices_v1()->>'can_decide', 'true', 'la dueña decide');
select throws_ok($$select public.service_prices_apply_v1('[{"product_id": "5e7f0000-0000-4000-8000-000000000102", "price": 5000, "seen": 4000}, {"product_id": "5e7f0000-0000-4000-8000-000000000101", "price": 12000, "seen": 7000}]')$$,
  'PT409', 'service_prices_changed', 'si un precio cambió entre medio, no se pisa');
select is((select string_agg((s->>'price')::numeric::integer::text, ',' order by s->>'sku') from jsonb_array_elements(public.service_prices_v1()->'services') s where s->>'sku' in ('S1', 'S2')),
  '8000,4000', 'y no queda ninguno a medias');
select throws_ok($$select public.service_prices_apply_v1('[{"product_id": "5e7f0000-0000-4000-8000-000000000104", "price": 6000, "seen": 5000}]')$$, '22023', 'service_prices_unknown', 'un producto no se cambia por aquí');
select throws_ok($$select public.service_prices_apply_v1('[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "price": 12000.5, "seen": 8000}]')$$, '22023', 'service_prices_invalid', 'ni con centavos');
select is(public.service_prices_apply_v1('[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "price": 11000, "seen": 8000}, {"product_id": "5e7f0000-0000-4000-8000-000000000102", "price": 5000, "seen": 4000}]'),
  2, 'se aprueba en lote, también con otro precio del propuesto');
select is((select string_agg(concat_ws(' ', s->>'sku', (s->>'price')::numeric::integer, s->'proposal'->>'price'), ' | ' order by s->>'sku') from jsonb_array_elements(public.service_prices_v1()->'services') s where s->>'sku' in ('S1', 'S2')),
  'S1 11000 | S2 5000', 'la lista cambió y no queda nada por decidir');
select is((select string_agg(concat_ws(' ', s->>'sku', (s#>>'{changed,from}')::numeric::integer), ' | ' order by s->>'sku') from jsonb_array_elements(public.service_prices_v1()->'services') s),
  'S1 8000 | S2 4000 | S3', 'y cada una dice de cuánto venía');
reset role;
select is((select string_agg(concat_ws(' ', a.state, a.applied_price, a.actor is not null), ' | ') from public.service_price_proposals a where a.tenant_id = '5e7f0000-0000-4000-8000-000000000001'),
  'applied 11000 t', 'queda quién y con cuál');
select is((select string_agg(concat_ws(' ', c.old_price::integer, c.new_price::integer, c.actor = '5e7f0000-0000-4000-8000-000000000091'), ' | ' order by c.old_price desc) from public.product_price_changes c where c.tenant_id = '5e7f0000-0000-4000-8000-000000000001'),
  '8000 11000 t | 4000 5000 t', 'y cada cambio de precio se anota');
select is((select count(*)::integer from public.agent_today_prices_internal('5e7f0000-0000-4000-8000-000000000001', null, now())), 0, '«Hoy» ya no la pide');
update public.products set price = 11000, name = 'Servicio primero' where id = '5e7f0000-0000-4000-8000-000000000101';
select is((select count(*)::integer from public.product_price_changes c where c.tenant_id = '5e7f0000-0000-4000-8000-000000000001'), 2, 'guardar sin cambiar el precio no anota nada');

-- 6. Deshacer.
set local role authenticated;
select is(public.service_prices_apply_v1('[{"product_id": "5e7f0000-0000-4000-8000-000000000101", "price": 8000, "seen": 11000}, {"product_id": "5e7f0000-0000-4000-8000-000000000102", "price": 4000, "seen": 5000}]', true), 2, 'se deshace entero');
select is((select string_agg(concat_ws(' ', s->>'sku', (s->>'price')::numeric::integer, s->'proposal'->>'price'), ' | ' order by s->>'sku') from jsonb_array_elements(public.service_prices_v1()->'services') s where s->>'sku' in ('S1', 'S2')),
  'S1 8000 12000 | S2 4000', 'vuelve el precio y vuelve la propuesta');

-- 7. Queda igual.
select lives_ok($$select public.service_price_keep_v1('5e7f0000-0000-4000-8000-000000000101')$$, 'queda igual');
select is((select s->'proposal' from jsonb_array_elements(public.service_prices_v1()->'services') s where s->>'sku' = 'S1'), null, 'y no se vuelve a ofrecer');
select lives_ok($$select public.service_price_keep_v1('5e7f0000-0000-4000-8000-000000000101', true)$$, 'también se deshace');
select is((select s->'proposal'->>'price' from jsonb_array_elements(public.service_prices_v1()->'services') s where s->>'sku' = 'S1'), '12000', 'y vuelve la misma');
reset role;
select is((select string_agg(a.state, ',') from public.service_price_proposals a where a.tenant_id = '5e7f0000-0000-4000-8000-000000000002'), 'open', 'lo del vecino sigue como estaba');

select * from finish();
rollback;
