begin;
select no_plan();

-- El presupuesto dice también lo que puede esperar (20261223100000): lo que el taller dejó para
-- después al elegir el esencial o el recomendado va en «Para más adelante» del papel, y al entregar
-- sólo si iba en un presupuesto enviado. Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('a6d00000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Papel', 'papel@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-papel@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo' || n || '-papel@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(21), pg_temp.id(1), 'Persona Papel', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(21), 'Oxford', 'Bici ' || n, '29' from generate_series(31, 36) n;
insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.id(101), pg_temp.id(1), 'Cadenas', 'Componentes / Transmisión / Cadenas'),
  (pg_temp.id(102), pg_temp.id(1), 'Frenos', 'Servicio / Frenos'),
  (pg_temp.id(103), pg_temp.id(1), 'Limpieza', 'Servicio / Limpieza'),
  (pg_temp.id(104), pg_temp.id(1), 'Mantenciones', 'Servicio / Mantenciones');
update public.product_categories c set full_path = v.p
  from (values (101, 'Componentes / Transmisión / Cadenas'), (102, 'Servicio / Frenos'), (103, 'Servicio / Limpieza'),
               (104, 'Servicio / Mantenciones')) v(n, p)
 where c.id = pg_temp.id(v.n) and c.full_path is distinct from v.p;
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id, inventory_qty)
select pg_temp.id(v.n), pg_temp.id(1), v.name, 'PAP-' || v.n, v.price, 0, v.service, case when v.service then 'service' else 'product' end,
       true, pg_temp.id(v.cat), v.stock
  from (values (201, 'Cadena 8 velocidades', 9000, false, 101, 4),
               (211, 'Regular freno', 4100, true, 102, null), (212, 'Mantener freno', 9200, true, 102, null),
               (213, 'Ajustar maza', 4300, true, null, null), (214, 'Mantener maza', 8400, true, null, null),
               (215, 'Limpiar transmisión', 5500, true, 103, null), (216, 'Limpiar entera', 8600, true, 103, null),
               (217, 'Regular cambio', 4700, true, null, null), (218, 'Mantener cambio', 8800, true, null, null)) v(n, name, price, service, cat, stock);
create function pg_temp.job(p_n integer, p_bike integer, p_request text) returns void language sql as $$
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
    quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
  values (pg_temp.id(p_n), pg_temp.id(1), 'PG-PAP-' || p_n, pg_temp.id(21), pg_temp.id(p_bike), 'quotation', 'pending', now() + interval '7 days',
    'DIAGNOSTICO', (select s.id from public.job_statuses s where s.tenant_id = pg_temp.id(1) and s.code = 'DIAGNOSTICO'), 'NORMAL',
    p_request, 0, pg_temp.id(11));
  insert into public.mechanic_job_bikes (id, tenant_id, job_id, bike_id)
  values (pg_temp.id(p_n + 300), pg_temp.id(1), pg_temp.id(p_n), pg_temp.id(p_bike))
  on conflict (job_id, bike_id) do nothing;
$$;
-- La bici del trabajo, se haya creado sola o no.
create function pg_temp.jb(p_job integer) returns uuid language sql as $$
  select job_bike.id from public.mechanic_job_bikes job_bike where job_bike.job_id = pg_temp.id(p_job) $$;
create function pg_temp.sheet(p_job integer, p_sheet jsonb) returns void language sql as $$
  update public.mechanic_job_bikes set diagnosis_sheet_data = p_sheet where id = pg_temp.jb(p_job) $$;
create function pg_temp.line(p_n integer, p_job integer, p_product integer, p_side text default 'none') returns void language sql as $$
  insert into public.mechanic_job_items (id, tenant_id, job_id, job_bike_id, product_id, service_product_id, product_name, item_type,
    quantity, unit_price, total_price, location_key)
  select pg_temp.id(p_n), pg_temp.id(1), pg_temp.id(p_job), pg_temp.jb(p_job), p.id, case when p.is_service then p.id end, p.name,
    case when p.is_service then 'service' else 'product' end, 1, p.price, p.price, p_side
    from public.products p where p.id = pg_temp.id(p_product);
$$;
create function pg_temp.session(n integer) returns void language sql as $$
  select set_config('request.jwt.claims',json_build_object('role','authenticated','sub',pg_temp.id(n))::text,true);
  select set_config('request.jwt.claim.sub',pg_temp.id(n)::text,true);
$$;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'quick_review', 'on');
insert into public.quick_review_interventions (tenant_id, intervention, service_product_id)
select pg_temp.id(1), v.k, pg_temp.id(v.n) from (values ('adjust_brake', 211), ('service_brake', 212), ('tighten_hub', 213), ('service_hub', 214),
  ('clean_drivetrain', 215), ('full_cleaning', 216), ('adjust_shifting', 217), ('stiff_shift_cable', 218)) v(k, n);
create function pg_temp.quote(j integer, kind text default null, remove text[] default '{}', restore text[] default '{}', choose jsonb default '{}', preview boolean default false)
returns jsonb language sql as $$ select public.quick_review_to_quote_v1(pg_temp.jb(j), remove, restore, preview, choose, kind) $$;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'quote_kinds', 'on');
create function pg_temp.later(j integer) returns text language sql as $$
  select coalesce(string_agg(concat_ws('|', l->>'name', l->>'detail', l->>'reason', l->>'safety', l->>'amount'), E'\n' order by n), '')
    from jsonb_array_elements(public.job_quote_document_projection_internal(pg_temp.id(j), pg_temp.id(1))->'later') with ordinality x(l, n) $$;
create function pg_temp.receipt(j integer) returns text language sql as $$
  select coalesce(string_agg(l->>'name', ', ' order by n), '')
    from jsonb_array_elements(public.job_delivery_document_snapshot_internal(pg_temp.id(1), pg_temp.id(j))->'later') with ordinality x(l, n) $$;

select pg_temp.job(41, 31, 'Diagnóstico para dejar operativa');
select pg_temp.session(11);
select pg_temp.sheet(41, '{"rear_brake":{"symptom_keys":["low_power"]},"front_brake":{"symptom_keys":["rubbing"]},"rear_wheel":{"hub_bearing_condition":"rough","rim_condition":"ok"},
  "front_wheel":{"hub_bearing_condition":"rough","rim_condition":"ok"},"drivetrain":{"chain_wear_percent":80,"cassette_condition":"worn","chain_lubrication_status":"dirty"}}');
set constraints quick_review_follow_sheet immediate;

select pg_temp.quote(41, 'complete');
select is(pg_temp.later(41), '', 'con el completo no queda nada para después');
select pg_temp.quote(41, 'essential');
select is(pg_temp.later(41), E'Limpiar transmisión|Transmisión sucia|5500\nRegular freno|Adelante|Roza|4100\nCadena|Muy gastada\nPiñón|Gastado, sólo si salta\nMantener maza|Adelante y atrás|Gira áspero|16800',
  'el esencial dice lo que espera, primero lo que conviene: dónde, cómo está y cuánto cuesta');
select is((select round(sum((l->>'total')::numeric)) from jsonb_array_elements(public.job_quote_document_projection_internal(pg_temp.id(41), pg_temp.id(1))->'lines') l), 4100::numeric, 'sin sumarlo al total');
select is(pg_temp.receipt(41), '', 'lo que no se le ha dicho al cliente no va en el comprobante');

-- Lo que alguien quitó a mano o ya hace otra línea no espera -------------------------------
select pg_temp.quote(41, 'recommended');
select pg_temp.quote(41, remove => array['dirt:cleaning:none']);
select pg_temp.quote(41, 'essential');
select ok(pg_temp.later(41) not like '%Limpiar%', 'lo quitado no se ofrece');
select pg_temp.line(501, 41, 214);
select ok(pg_temp.later(41) not like '%Mantener maza%', 'lo que ya está en el trabajo tampoco');
delete from public.mechanic_job_items where id = pg_temp.id(501);

-- Al entregar, sólo lo que iba en un presupuesto enviado -----------------------------------
insert into public.mechanic_job_quote_versions (tenant_id, job_id, version, total, document, content_hash, first_sent_at, last_sent_at, sends, source)
select pg_temp.id(1), pg_temp.id(41), 1, 4100, public.job_quote_document_projection_internal(pg_temp.id(41), pg_temp.id(1)), 'papel', now() + interval '1 minute', now() + interval '1 minute', 1, 'envio';
select is(pg_temp.receipt(41), 'Regular freno, Cadena, Piñón, Mantener maza', 'en el comprobante va lo que el cliente ya sabía');
select pg_temp.line(502, 41, 201);
select is(pg_temp.receipt(41), 'Regular freno, Piñón, Mantener maza', 'menos lo que al final se hizo');

update public.company_settings set value = 'off' where tenant_id = pg_temp.id(1) and key = 'quote_kinds';
select is(pg_temp.later(41) || pg_temp.receipt(41), '', 'apagado, el papel de antes');
select ok(not has_function_privilege('authenticated', 'public.quote_waiting_paper_internal(uuid,uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.job_paper_all_later_internal(uuid,uuid,boolean)', 'execute'), 'nadie llama las de adentro');
select * from finish();
rollback;
