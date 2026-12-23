begin;
select no_plan();

-- El mismo repuesto, más barato o mejor, en «Ajustar presupuesto» (20261223120000): qué se ofrece y a
-- cuánto, cómo lo lee el cliente, y que cambiarlo sea todo o nada. Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('a7e00000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Marca', 'marca@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-marca@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo' || n || '-marca@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(21), pg_temp.id(1), 'Persona Marca', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.id(31), pg_temp.id(1), pg_temp.id(21), 'Oxford', 'Polux');
insert into public.product_brands (id, tenant_id, name) values (pg_temp.id(61), pg_temp.id(1), 'Shimano'), (pg_temp.id(62), pg_temp.id(1), 'Tanke');
insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.id(101), pg_temp.id(1), 'Rotores', 'Componentes / Frenos / Rotores'),
  (pg_temp.id(102), pg_temp.id(1), 'Cámaras', 'Componentes / Ruedas / Cámaras'),
  (pg_temp.id(103), pg_temp.id(1), 'Frenos', 'Servicio / Frenos');
update public.product_categories c set full_path = v.p
  from (values (101, 'Componentes / Frenos / Rotores'), (102, 'Componentes / Ruedas / Cámaras'), (103, 'Servicio / Frenos')) v(n, p)
 where c.id = pg_temp.id(v.n) and c.full_path is distinct from v.p;
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id, inventory_qty, stock_quantity, brand_id, brand)
select pg_temp.id(v.n), pg_temp.id(v.t), v.name, 'MAR-' || v.n, v.price, 0, v.service, case when v.service then 'service' else 'product' end,
       v.active, case when v.t = 1 then pg_temp.id(v.cat) end, v.stock, v.stock, pg_temp.id(v.b), v.brand
  from (values (201, 1, 'Disco freno Shimano RT56 160MM', 22000, false, true, 101, 5, 61, null), (202, 1, 'Disco  de Freno 160mm G3 TANKE', 10000, false, true, 101, 4, 62, null),
               (203, 1, 'Rotor sin stock', 9000, false, true, 101, 0, null, 'ZTTO'), (204, 1, 'Disco descontinuado', 8000, false, false, 101, 9, null, null),
               (205, 1, 'Disco 180', 15000, false, true, 101, 9, null, null), (206, 1, 'Disco casi al mismo precio', 21990, false, true, 101, 9, null, null),
               (207, 1, 'Disco único', 30000, false, true, 101, 1, null, 'Lujo'),
               (211, 1, 'CAMARA 26 ORNATE', 5000, false, true, 102, 8, null, 'ORNATE'), (212, 1, 'CAMARA CST 26', 5500, false, true, 102, 3, null, 'CST'),
               (213, 1, 'Camara 26 sin marca', 3990, false, true, 102, 3, null, null), (221, 1, 'Mantener freno', 9000, true, true, 103, null, null, null),
               (301, 2, 'Disco del vecino', 1000, false, true, null, 9, null, null)) v(n, t, name, price, service, active, cat, stock, b, brand);
insert into public.stock_needs (tenant_id, need_key, label, family) values (pg_temp.id(1), 'disco:160', 'Disco de 160 mm', 'Frenos'), (pg_temp.id(1), 'disco:180', 'Disco de 180 mm', 'Frenos'),
  (pg_temp.id(1), 'camara:26', 'Cámara 26', 'Ruedas'), (pg_temp.id(2), 'disco:160', 'Disco de 160 mm', 'Frenos') on conflict do nothing;
insert into public.stock_need_products (tenant_id, product_id, need_key)
select pg_temp.id(v.t), pg_temp.id(v.n), v.k from (values (1, 201, 'disco:160'), (1, 202, 'disco:160'), (1, 203, 'disco:160'), (1, 204, 'disco:160'), (1, 206, 'disco:160'), (1, 207, 'disco:160'),
  (1, 205, 'disco:180'), (1, 211, 'camara:26'), (1, 212, 'camara:26'), (1, 213, 'camara:26'), (2, 301, 'disco:160')) v(t, n, k)
on conflict (tenant_id, product_id) do update set need_key = excluded.need_key;

create function pg_temp.job(p_n integer) returns void language sql as $$
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
    quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
  values (pg_temp.id(p_n), pg_temp.id(1), 'PG-MAR-' || p_n, pg_temp.id(21), pg_temp.id(31), 'quotation', 'pending', now() + interval '7 days',
    'ESPERANDO_APROBACION', (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = 'ESPERANDO_APROBACION'), 'NORMAL', 'Revisión', 0, pg_temp.id(11));
$$;
create function pg_temp.line(p_n integer, p_job integer, p_product integer, p_q numeric default 1, p_side text default 'none', p_price numeric default null) returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, product_id, service_product_id, product_name, product_sku, item_type, quantity, unit_price, total_price, location_key, created_at)
  select pg_temp.id(p_n), pg_temp.id(1), pg_temp.id(p_job), p.id, case when p.is_service then p.id end, p.name, p.sku, case when p.is_service then 'service' else 'product' end,
    p_q, coalesce(p_price, p.price), coalesce(p_price, p.price) * p_q, p_side, now() - interval '2 days' + p_n * interval '1 second'
    from public.products p where p.id = pg_temp.id(p_product);
$$;
create function pg_temp.session(n integer) returns void language sql as $$
  select set_config('request.jwt.claims',json_build_object('role','authenticated','sub',pg_temp.id(n))::text,true);
  select set_config('request.jwt.claim.sub',pg_temp.id(n)::text,true);
$$;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'workshop_quote_review_step', 'on'), (pg_temp.id(1), 'quote_kinds', 'on');

select pg_temp.job(41);
-- Dos discos, una cámara que se cobra puesta ($3.000 más que en el catálogo) y un servicio.
select pg_temp.line(401, 41, 201, 2), pg_temp.line(402, 41, 211, 1, 'rear', 8000), pg_temp.line(403, 41, 221, 1, 'front');
insert into public.mechanic_job_quote_versions (tenant_id, job_id, version, total, document, content_hash, first_sent_at, last_sent_at, sends, source)
select pg_temp.id(1), pg_temp.id(41), 1, 61000, public.job_quote_document_projection_internal(pg_temp.id(41), pg_temp.id(1)), 'marca', now() - interval '1 day', now() - interval '1 day', 1, 'envio';

create function pg_temp.sheet(j integer) returns jsonb language sql as $$ select public.job_quote_adjust_v1(pg_temp.id(j)) $$;
create function pg_temp.others(j integer, n integer) returns text language sql as $$
  select l->'part'->>'name' || ' [' || coalesce(l->'part'->>'brand', '') || ']: ' || (select string_agg(concat_ws(' ', o->>'name', o->>'price', o->>'amount', o->>'stock'), ' / ' order by i) from jsonb_array_elements(l->'part'->'others') with ordinality x(o, i))
    from jsonb_array_elements(pg_temp.sheet(j)->'lines') l where l->>'id' = pg_temp.id(n)::text $$;
create function pg_temp.says(j integer, p_out jsonb) returns jsonb language sql as $$ select public.job_quote_adjust_v1(pg_temp.id(j), null, p_out) $$;
create function pg_temp.to_part(n integer, p integer) returns jsonb language sql as $$ select jsonb_build_object('id', pg_temp.id(n), 'to', pg_temp.id(p)) $$;
create function pg_temp.apply(j integer, p_out jsonb, k text, p_seen text default null) returns jsonb language sql as $$
  select public.adjust_job_quote_v1(pg_temp.id(j), p_out, coalesce(p_seen, pg_temp.sheet(j)->>'seen'), 'save', null, null, k) $$;
create function pg_temp.lines(j integer) returns text language sql as $$
  select string_agg(concat_ws('|', i.product_name, i.product_sku, i.quantity::int, i.unit_price::int, i.total_price::int, i.location_key), E'\n' order by i.id) from public.mechanic_job_items i where i.job_id = pg_temp.id(j) $$;

select pg_temp.session(11);

-- 1. Qué se ofrece ------------------------------------------------------------------------
select is(pg_temp.others(41, 401), 'Disco freno Shimano RT56 160MM [Shimano]: Disco de Freno 160mm G3 TANKE 10000 20000 4',
  'los de la misma familia que están en la bodega para las dos ruedas: ni sin stock, ni uno solo, ni descontinuado, ni de otra medida, ni casi al mismo precio');
select is(pg_temp.others(41, 402), 'CAMARA 26 ORNATE [ORNATE]: Camara 26 sin marca 6990 6990 3 / CAMARA CST 26 8500 8500 3', 'lo que se cobra por ponerla se mantiene');
select ok(pg_temp.others(41, 403) is null, 'un servicio no tiene marca que cambiar');
select ok(not (pg_temp.sheet(41)->'lines')::text like '%vecino%', 'nada de otro taller');

-- 2. Cómo lo lee el cliente ----------------------------------------------------------------
select is((select m->>'total' || ' ' || (m->>'later_total') || E'\n' || split_part(split_part(m->>'text', E'\n\n', 2), E'\n\n', 1) from (select pg_temp.says(41, jsonb_build_array(pg_temp.to_part(401, 202), pg_temp.to_part(402, 212))) m) x),
  E'37500 0\n• Disco de freno Tanke, adelante y atrás: $20.000\n• Cámara CST, rueda trasera: $8.500\n• Mantener freno, adelante: $9.000', 'el mensaje dice la marca nueva y su precio, y no deja nada para después');
select is(pg_temp.says(41, jsonb_build_array(pg_temp.to_part(401, 202), jsonb_build_object('id', pg_temp.id(401), 'side', 'front')))->>'total', '27000', 'otra marca y un solo lado, a la vez');
select ok(pg_temp.says(41, jsonb_build_array(pg_temp.to_part(402, 213)))->>'text' like '%• Cámara, rueda trasera: $6.990%', 'sin marca, sólo el precio');

-- 3. Lo que no se puede ----------------------------------------------------------------------
create temp table antes as select pg_temp.lines(41) l;
select is((select string_agg(pg_temp.apply(41, jsonb_build_array(pg_temp.to_part(v.line, v.part)), 'no-' || v.part)->>'reason', ', ') from (values (401, 205), (401, 203), (401, 204), (401, 207), (401, 301), (403, 202), (499, 202)) v(line, part)),
  'quote_changed, quote_changed, quote_changed, quote_changed, quote_changed, quote_changed, quote_changed', 'otra medida, sin stock, descontinuado, no alcanza, de otro taller, para un servicio o en otra línea: no se cambia');
select throws_ok($$ select pg_temp.apply(41, jsonb_build_array(jsonb_build_object('id', pg_temp.id(401), 'to', 'tanke')), 'mal') $$, '22023', null, 'lo que no se entiende no pasa por «sacar la línea»');
select is(pg_temp.lines(41), (select l from antes), 'y todo sigue igual');
select ok(pg_temp.says(41, jsonb_build_array(pg_temp.to_part(401, 203)))->>'seen' is null and pg_temp.says(41, jsonb_build_array(pg_temp.to_part(401, 202)))->>'seen' is not null,
  'si ese repuesto ya no está, el mensaje va sin huella y la hoja se vuelve a leer');

-- 4. Cambiarlo ---------------------------------------------------------------------------------
select is((select concat_ws(' ', r->>'ok', r->>'before', r->>'total', r->>'later_total') from (select pg_temp.apply(41, jsonb_build_array(pg_temp.to_part(401, 202), pg_temp.to_part(402, 212), jsonb_build_object('id', pg_temp.id(403))), 'cambia') r) x),
  'true 61000 28500 9000', 'dos marcas y un trabajo para después, en una sola orden');
select is(pg_temp.lines(41), E'Disco de Freno 160mm G3 TANKE|MAR-202|2|10000|20000|none\nCAMARA CST 26|MAR-212|1|8500|8500|rear', 'las líneas quedan con el repuesto, su código y su precio');
select is((select string_agg(d.product_name || ' ' || (d.restored_at is not null), ', ' order by d.product_name) from public.mechanic_job_declined_items d where d.job_id = pg_temp.id(41)),
  'CAMARA 26 ORNATE true, Disco freno Shimano RT56 160MM true, Mantener freno false', 'lo reemplazado no figura como algo que quedó fuera');
select is((select e.description from public.mechanic_job_timeline e where e.job_id = pg_temp.id(41) and e.event_type = 'quote_adjusted'),
  'Presupuesto ajustado · $61.000 → $28.500 · Disco de freno: Shimano → Tanke, Cámara: ORNATE → CST · para después: Mantener freno', 'la historia dice de qué marca a cuál');
select is(pg_temp.apply(41, jsonb_build_array(pg_temp.to_part(401, 202)), 'cambia', 'x')->>'duplicate', 'true', 'la misma orden otra vez es una sola');
select is(pg_temp.others(41, 401), 'Disco de Freno 160mm G3 TANKE [Tanke]: Disco casi al mismo precio 21990 43980 9 / Disco freno Shimano RT56 160MM 22000 44000 5', 'y se puede volver al de antes');
select is(pg_temp.apply(41, jsonb_build_array(pg_temp.to_part(401, 201)), 'vuelve')->>'total', '52500', 'volver también es un toque');

-- 5. El asistente, y apagado ---------------------------------------------------------------------
select is((select string_agg(concat_ws(' ', o->>'name', o->>'amount'), ' / ' order by i) from jsonb_array_elements(public.job_quote_kinds_v1(pg_temp.id(41))->'works') w cross join lateral jsonb_array_elements(w->'other_parts') with ordinality x(o, i) where w->>'line_id' = pg_temp.id(402)::text),
  'Camara 26 sin marca 6990 / CAMARA 26 ORNATE 8000', 'el asistente ve el más barato y el más caro, con lo que costaría la línea');
update public.company_settings set value = 'off' where tenant_id = pg_temp.id(1) and key = 'quote_kinds';
select ok(pg_temp.others(41, 401) is null, 'apagado, la hoja de antes');
select is(pg_temp.apply(41, jsonb_build_array(pg_temp.to_part(401, 202)), 'apagado')->>'reason', 'quote_changed', 'y no se cambia nada');

select ok(not exists (select from unnest(array['same_part_options_internal(uuid,uuid)', 'line_same_part_internal(uuid,uuid)', 'job_quote_swaps_internal(jsonb)', 'job_quote_swaps_ok_internal(uuid,uuid,jsonb)',
    'job_quote_lines_with_internal(uuid,uuid,jsonb)', 'job_quote_out_internal(jsonb)']) f cross join unnest(array['anon', 'authenticated', 'service_role']) r where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'nadie llama las de adentro');
select * from finish();
rollback;
