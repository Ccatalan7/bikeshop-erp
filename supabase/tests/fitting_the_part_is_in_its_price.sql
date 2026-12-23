begin;
select no_plan();
-- Ponerlo va dentro del precio del repuesto (20261223160000). Precios sintéticos.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('a5e00000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Puesto', 'puesto@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Lejano', 'lejano-puesto@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'equipo' || n || '-puesto@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array[11, 12]) n;
delete from public.user_profiles where user_id in (pg_temp.id(11), pg_temp.id(12));
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true), (pg_temp.id(12), pg_temp.id(2), 'admin', '{}', true);
insert into public.customers (id, tenant_id, name, is_active) values (pg_temp.id(21), pg_temp.id(1), 'Persona Puesto', true);
insert into public.bikes (id, tenant_id, customer_id, brand, model, wheel_size)
select pg_temp.id(n), pg_temp.id(1), pg_temp.id(21), 'Oxford', 'Bici ' || n, '29' from generate_series(31, 36) n;
insert into public.product_categories (id, tenant_id, name, full_path) values
  (pg_temp.id(101), pg_temp.id(1), 'Pastillas', 'Componentes / Frenos / Pastillas'),
  (pg_temp.id(102), pg_temp.id(1), 'Frenos', 'Servicio / Frenos'),
  (pg_temp.id(103), pg_temp.id(1), 'Piñones', 'Componentes / Transmisión / Piñones'),
  (pg_temp.id(104), pg_temp.id(1), 'Mantenciones', 'Servicio / Mantenciones'),
  (pg_temp.id(105), pg_temp.id(1), 'Neumáticos', 'Componentes / Ruedas / Neumáticos'),
  (pg_temp.id(106), pg_temp.id(1), 'Cámaras', 'Componentes / Ruedas / Cámaras'),
  (pg_temp.id(107), pg_temp.id(1), 'Ruedas', 'Servicio / Ruedas');
update public.product_categories c set full_path = v.p
  from (values (101, 'Componentes / Frenos / Pastillas'), (102, 'Servicio / Frenos'), (103, 'Componentes / Transmisión / Piñones'),
               (104, 'Servicio / Mantenciones'), (105, 'Componentes / Ruedas / Neumáticos'),
               (106, 'Componentes / Ruedas / Cámaras'), (107, 'Servicio / Ruedas')) v(n, p)
 where c.id = pg_temp.id(v.n) and c.full_path is distinct from v.p;
insert into public.products (id, tenant_id, name, sku, price, cost, is_service, product_type, is_active, category_id, inventory_qty)
select pg_temp.id(v.n), pg_temp.id(1), v.name, 'PUE-' || v.n, v.price, 0, v.service, case when v.service then 'service' else 'product' end,
       true, pg_temp.id(v.cat), v.stock
  from (values (201, 'Pastilla cerámica', 8000, false, 101, 9), (202, 'Piñón 7 vel', 12000, false, 103, 5), (203, 'Neumático 29x2.2', 25000, false, 105, 4), (204, 'Cámara 29x2.2', 5000, false, 106, 6),
               (211, 'Regular freno', 4100, true, 102, null), (212, 'Mantener freno', 9200, true, 102, null),
               (213, 'Mantención completa', 30000, true, 104, null)) v(n, name, price, service, cat, stock);
create function pg_temp.job(p_n integer, p_bike integer, p_request text) returns void language sql as $$
  insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, quotation_status,
    quotation_valid_until, status, status_id, priority, client_request, total_cost, created_by)
  values (pg_temp.id(p_n), pg_temp.id(1), 'PG-PUE-' || p_n, pg_temp.id(21), pg_temp.id(p_bike), 'quotation', 'pending', now() + interval '7 days',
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
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'quick_review', 'on'), (pg_temp.id(1), 'quote_kinds', 'on'), (pg_temp.id(1), 'fit_families', 'chain');
insert into public.quick_review_interventions (tenant_id, intervention, service_product_id) values
  (pg_temp.id(1), 'adjust_brake', pg_temp.id(211)), (pg_temp.id(1), 'service_brake', pg_temp.id(212));
create function pg_temp.quote(j integer, kind text default null, remove text[] default '{}', restore text[] default '{}', choose jsonb default '{}', preview boolean default false)
returns jsonb language sql as $$ select public.quick_review_to_quote_v1(pg_temp.jb(j), remove, restore, preview, choose, kind) $$;
create function pg_temp.sums(p jsonb) returns text language sql as $$
  select string_agg((k->>'kind') || ' ' || round((k->>'total')::numeric) || case when (k->>'about')::boolean then '≈' else '' end, ', ' order by n) from jsonb_array_elements(p->'kinds') with ordinality x(k, n) $$;
create function pg_temp.lines(j integer) returns text language sql as $$
  select coalesce(string_agg(i.product_name || ' ' || round(i.unit_price), ', ' order by i.product_name, i.location_key), '') from public.mechanic_job_items i where i.job_id = pg_temp.id(j) $$;
create function pg_temp.pick(slot text, n integer) returns jsonb language sql as $$ select jsonb_build_object(slot, pg_temp.id(n)) $$;

select pg_temp.job(41, 31, null);
select pg_temp.job(42, 32, null);
select pg_temp.job(43, 33, null);
select pg_temp.job(44, 34, null);
select pg_temp.session(11);
set constraints quick_review_follow_sheet immediate;

-- Sin un monto escrito, el precio del catálogo ----------------------------------------------
select pg_temp.sheet(41, '{"front_brake":{"pad_wear_percent":60}}');
select is(pg_temp.sums(pg_temp.quote(41, preview => true)), 'complete 8000≈', 'sin monto no se suma nada');
select throws_ok($$select public.set_install_price_v1('chain:chain', 4000)$$, '22023', null, 'la cadena ya lleva la puesta en su precio');
select throws_ok($$select public.set_install_price_v1('pads:brakes', 40)$$, '22023', null, 'un monto que no es de esto');
select ok(public.set_install_price_v1('pads:brakes', 4000) is not null and public.set_install_price_v1('sprockets:sprockets', 3500) is not null and public.set_install_price_v1('tire:tires', 2000) is not null, 'los escribe el dueño');
select pg_temp.session(12);
select is((select count(*) from public.install_prices_v1() where amount is not null), 0::bigint, 'el otro taller no los tiene');
select pg_temp.session(11);
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'agent_today_owner', pg_temp.id(12)::text);
select throws_ok($$select public.set_install_price_v1('pads:brakes', 9000)$$, '42501', null, 'otra persona del taller no los cambia');
delete from public.company_settings where tenant_id = pg_temp.id(1) and key = 'agent_today_owner';

-- Solas llevan la puesta ---------------------------------------------------------------------
select is(pg_temp.sums(pg_temp.quote(41, preview => true)), 'complete 12000≈', 'unas pastillas solas, puestas');
select ok(pg_temp.quote(41, preview => true)->'items' @> '[{"key":"pads:brakes","estimate":12000,"installed":4000,"unit_price":null}]', 'y se dice cuánto es de eso');
select pg_temp.quote(41, 'recommended', choose => pg_temp.pick('pads:brakes:front', 201));
select is(pg_temp.lines(41), 'Pastilla cerámica 12000', 'así queda la línea');
select is((select quick_review_origin->>'installed' from public.mechanic_job_items where job_id = pg_temp.id(41)), '4000', 'anotado cuánto es la puesta');
select is((select total_cost from public.mechanic_jobs where id = pg_temp.id(41)), 12000::numeric, 'y suma eso');
select is((select price from public.products where id = pg_temp.id(201)), 8000::numeric, 'el catálogo no cambia');
create temp table before_again as select * from public.mechanic_job_items where job_id = pg_temp.id(41);
select pg_temp.quote(41, 'recommended');
select is((select to_jsonb(i) - 'updated_at' from public.mechanic_job_items i where job_id = pg_temp.id(41)), (select to_jsonb(b) - 'updated_at' from before_again b), 'pasar otra vez no la suma dos veces');

-- Con el freno regulado, no ------------------------------------------------------------------
select pg_temp.sheet(41, '{"front_brake":{"pad_wear_percent":60,"symptom_keys":["rubbing"]}}');
select is(pg_temp.lines(41), 'Pastilla cerámica 8000, Regular freno 4100', 'regular ese freno ya es ponerlas');
select ok(not exists (select from public.mechanic_job_items where job_id = pg_temp.id(41) and quick_review_origin ? 'installed'), 'sin puesta anotada');
select pg_temp.quote(41, remove => array['brake:brakes:front']);
select is(pg_temp.lines(41), 'Pastilla cerámica 12000', 'si se quita la regulación, las pastillas la vuelven a llevar');
select pg_temp.quote(41, restore => array['brake:brakes:front']);
select is(pg_temp.lines(41), 'Pastilla cerámica 8000, Regular freno 4100', 'y al reponerla se descuenta');
-- El otro freno no cuenta.
select pg_temp.sheet(41, '{"front_brake":{"pad_wear_percent":60},"rear_brake":{"symptom_keys":["rubbing"]}}');
select is(pg_temp.lines(41), 'Pastilla cerámica 12000, Regular freno 4100', 'regular el de atrás no pone las de adelante');

-- Cada presupuesto con lo que lleva ------------------------------------------------------------
select pg_temp.sheet(42, '{"front_brake":{"pad_wear_percent":60,"symptom_keys":["noise"]}}');
select is(pg_temp.sums(pg_temp.quote(42, preview => true)), 'recommended 12000≈, complete 17200≈', 'en el recomendado van solas; en el completo, con la mantención del freno');
select ok(pg_temp.quote(42, preview => true)#>'{kinds,0,lines,pads:brakes:front}' @> '{"estimate":12000,"installed":4000}'
      and pg_temp.quote(42, preview => true)#>'{kinds,1,lines,pads:brakes:front}' = '{"estimate":8000}', 'y cada uno trae el suyo');
select pg_temp.quote(42, 'recommended', choose => pg_temp.pick('pads:brakes:front', 201));
select is(pg_temp.lines(42), 'Pastilla cerámica 12000', 'recomendado');
select pg_temp.quote(42, 'complete');
select is(pg_temp.lines(42), 'Mantener freno 9200, Pastilla cerámica 8000', 'completo');
select pg_temp.quote(42, 'recommended');
select is(pg_temp.lines(42), 'Pastilla cerámica 12000', 'y de vuelta');

-- Una mantención puesta a mano ---------------------------------------------------------------
select pg_temp.line(501, 43, 213);
select pg_temp.sheet(43, '{"front_brake":{"pad_wear_percent":60},"drivetrain":{"cassette_condition":"replace"},"rear_wheel":{"tire_condition":"worn"}}');
select is(pg_temp.sums(pg_temp.quote(43, preview => true)), 'complete 50500≈', 'con la mantención completa las pastillas van a su precio; el piñón y el neumático llevan la puesta');
delete from public.mechanic_job_items where id = pg_temp.id(501);
select is(pg_temp.sums(pg_temp.quote(43, preview => true)), 'complete 54500≈', 'sin ella, las tres');
select public.set_install_price_v1('tire:tires', 0);
select is(pg_temp.sums(pg_temp.quote(43, preview => true)), 'complete 52500≈', 'en cero no se suma');

-- Lo que espera también se cobraría puesto -----------------------------------------------------
select pg_temp.quote(43, 'recommended', choose => pg_temp.pick('pads:brakes:front', 201) || pg_temp.pick('sprockets:sprockets:none', 202) || pg_temp.pick('tire:tires:rear', 203));
select is(pg_temp.lines(43), 'Neumático 29x2.2 25000, Pastilla cerámica 12000, Piñón 7 vel 15500', 'los tres en el trabajo');
select pg_temp.sheet(43, '{"front_brake":{"pad_wear_percent":60},"rear_brake":{"symptom_keys":["low_power"]}}');
select pg_temp.quote(43, 'essential');
select is(pg_temp.lines(43), 'Regular freno 4100', 'en el esencial las pastillas esperan');
select ok(public.quote_waiting_paper_internal(pg_temp.id(1), pg_temp.id(43)) @> '[{"name":"Pastilla cerámica","amount":12000}]'
       or public.quote_waiting_paper_internal(pg_temp.id(1), pg_temp.id(43)) @> '[{"name":"Pastillas de freno","amount":12000}]', 'y el papel dice lo que costaría hacerlo después');

-- La cámara: una sola instalación con el neumático de esa rueda (20261223180000) ------------------
select public.set_install_price_v1('tire:tires', 2000), public.set_install_price_v1('tube:tubes', 2000);
select pg_temp.job(45, 35, null);
select pg_temp.sheet(45, '{"rear_wheel":{"tube_condition":"flat"}}');
select is(pg_temp.sums(pg_temp.quote(45, preview => true)), 'complete 7000≈', 'pinchada: la cámara, puesta');
select ok(pg_temp.quote(45, preview => true)->'items' @> '[{"key":"tube:tubes","side":"rear","need":"vital","kinds":["essential","recommended","complete"],"reason":"Pinchada"}]', 'y no espera en ninguno');
select pg_temp.sheet(45, '{"rear_wheel":{"tube_condition":"flat","tire_condition":"worn"}}');
select is(pg_temp.sums(pg_temp.quote(45, preview => true)), 'essential 7000≈, complete 32000≈', 'con el neumático nuevo en esa rueda, la cámara va a su precio');
select pg_temp.quote(45, 'recommended', choose => pg_temp.pick('tube:tubes:rear', 204) || pg_temp.pick('tire:tires:rear', 203));
select is(pg_temp.lines(45), 'Cámara 29x2.2 5000, Neumático 29x2.2 27000', 'las dos en el trabajo');
select pg_temp.quote(45, 'essential');
select is(pg_temp.lines(45), 'Cámara 29x2.2 7000', 'y sola, puesta');
select pg_temp.sheet(45, '{"rear_wheel":{"tube_condition":"flat","tire_condition":"worn"},"front_wheel":{"tire_condition":"worn"}}');
select pg_temp.quote(45, 'recommended', remove => array['tire:tires:rear']);
select ok(pg_temp.lines(45) like 'Cámara 29x2.2 7000%', 'el neumático de la otra rueda no la pone, ni uno que se quitó');

-- Una app anterior guarda la hoja sin conocer la cámara ------------------------------------------
create function pg_temp.old_app(p_job integer, p_wheel jsonb) returns void language sql as $$
  update public.mechanic_job_bikes set diagnosis_sheet_data = jsonb_build_object('rear_wheel', '{"tire_condition":null,"rim_condition":null,"spoke_condition":null,"tubeless_status":null}'::jsonb || p_wheel) where id = pg_temp.jb(p_job) $$;
create function pg_temp.tube(p_job integer) returns text language sql as $$
  select diagnosis_sheet_data#>>'{rear_wheel,tube_condition}' from public.mechanic_job_bikes where id = pg_temp.jb(p_job) $$;
select pg_temp.old_app(45, '{"tire_condition":"worn","rim_condition":"ok"}');
select is(pg_temp.tube(45), 'flat', 'no borra «Pinchado»');
select pg_temp.old_app(45, '{"tire_condition":"worn","tube_condition":null}');
select is(pg_temp.tube(45), null, 'la nueva sí lo puede sacar');
select pg_temp.sheet(45, '{"rear_wheel":{"tube_condition":"flat"}}');
select pg_temp.sheet(45, '{"rear_wheel":{"tire_condition":"ok"}}');
select is(pg_temp.tube(45), null, 'y el diagnóstico rápido, que escribe sólo lo que marca, también');

-- Lo que calcula el asistente de un trabajo con líneas ------------------------------------------
select pg_temp.sheet(44, '{"front_brake":{"pad_wear_percent":60}}');
create function pg_temp.missing(j integer) returns text language sql as $$
  select string_agg((w->>'why') || ' ' || (w->>'amount'), ', ' order by w->>'why') from jsonb_array_elements(public.job_quote_kinds_v1(pg_temp.id(j))->'works') w where (w->>'missing')::boolean $$;
select is(pg_temp.missing(44), 'Gastadas 12000', 'lo que falta cotizar, puesto');
select pg_temp.line(502, 44, 211, 'front');
select is(pg_temp.missing(44), 'Gastadas 8000', 'con ese freno regulado, sin la puesta');

-- El formulario agrega con el mismo precio, mirando las líneas que hay en la pantalla ------------
create function pg_temp.gap(p_sheet jsonb, p_lines jsonb) returns text language sql as $$
  select string_agg(g.key || ' ' || coalesce(g.install::text, '—'), ', ' order by g.key) from public.job_diagnosis_gaps_v1(p_sheet, p_lines, pg_temp.id(44), pg_temp.id(34)) g $$;
create function pg_temp.said_line(n integer, side text) returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object('product_id', p.id, 'item_type', case when p.is_service then 'service' else 'product' end, 'name', p.name, 'side', side)) from public.products p where p.id = pg_temp.id(n) $$;
select is(pg_temp.gap('{"front_brake":{"pad_wear_percent":60},"drivetrain":{"chain_wear_percent":75,"cassette_condition":"replace"}}', '[]'), 'chain:chain —, pads:brakes 4000, sprockets:sprockets 3500', 'lo que falta, con su puesta');
select is(pg_temp.gap('{"front_brake":{"pad_wear_percent":60}}', pg_temp.said_line(211, 'front')), 'pads:brakes —', 'con ese freno regulado en la pantalla, sin ella');
select is(pg_temp.gap('{"front_brake":{"pad_wear_percent":60}}', pg_temp.said_line(211, 'rear')), 'pads:brakes 4000', 'el otro freno no cuenta');
select is(pg_temp.gap('{"front_brake":{"pad_wear_percent":60}}', pg_temp.said_line(213, 'none')), 'pads:brakes —', 'la mantención completa las pone');
select is(pg_temp.gap('{"front_brake":{"pad_wear_percent":60},"rear_brake":{"pad_wear_percent":60}}', pg_temp.said_line(211, 'front')), 'pads:brakes 4000', 'faltan las dos y se regula una: se suma');
select is(pg_temp.gap('{"front_brake":{"symptom_keys":["low_power"]}}', '[]'), 'brake:brakes —', 'un servicio no lleva puesta');
select is(pg_temp.gap('{"rear_wheel":{"tube_condition":"flat"}}', '[]'), 'tube:tubes 2000', 'la cámara, puesta');
select is(pg_temp.gap('{"rear_wheel":{"tube_condition":"flat","tire_condition":"worn"}}', '[]'), 'tire:tires 2000, tube:tubes —', 'faltan las dos en esa rueda: una sola instalación');
select is(pg_temp.gap('{"rear_wheel":{"tube_condition":"flat"}}', pg_temp.said_line(203, 'rear')), 'tube:tubes —', 'con el neumático ya puesto en la pantalla');
select is(pg_temp.gap('{"rear_wheel":{"tube_condition":"flat"}}', pg_temp.said_line(203, 'front')), 'tube:tubes 2000', 'en la otra rueda, no');
select ok(pg_temp.gap('{"rear_wheel":{"tube_condition":"flat"}}', pg_temp.said_line(204, 'rear')) is null, 'y puesta, ya no falta');

-- Cuánto se ha cobrado ------------------------------------------------------------------------
select is((select string_agg(part || ' ' || amount, ', ' order by part) from public.install_prices_v1() where amount is not null), 'Cámara 2000, Neumático 2000, Pastillas o patines 4000, Piñón o cassette 3500', 'los montos a la vista');
select ok((select usual = 4000 and usual_times >= 1 and times >= usual_times and unless_serviced and decides from public.install_prices_v1() where key = 'pads:brakes'), 'con lo que se ha estado cobrando');
select ok(exists (select from assistant_runtime.data_calculations_internal_v1() c where c.name = 'install_prices_v1'), 'el asistente lo encuentra');
select is((select count(*) from unnest(array['install_price_internal(uuid,text)', 'fitted_elsewhere_internal(uuid,uuid,uuid,text,text,uuid[])', 'install_prices_v1()', 'set_install_price_v1(text,numeric)',
    'quote_kind_applied_internal(jsonb,text,text[],jsonb,text[])']) f where has_function_privilege('service_role', ('public.' || f)::regprocedure, 'execute')), 0::bigint, 'el servidor no las necesita');
select ok(not has_function_privilege('anon', 'public.install_prices_v1()', 'execute') and not has_function_privilege('anon', 'public.set_install_price_v1(text,numeric)', 'execute')
  and not has_function_privilege('anon', 'public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid,text)', 'execute') and has_function_privilege('authenticated', 'public.job_diagnosis_gaps_v1(jsonb,jsonb,uuid,uuid,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.install_price_internal(uuid,text)', 'execute')
  and not has_function_privilege('authenticated', 'public.fitted_elsewhere_internal(uuid,uuid,uuid,text,text,uuid[])', 'execute')
  and not has_function_privilege('authenticated', 'public.quote_kind_applied_internal(jsonb,text,text[],jsonb,text[])', 'execute'), 'nadie llama las de adentro');
select * from finish();
rollback;
