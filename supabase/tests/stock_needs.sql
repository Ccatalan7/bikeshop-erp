begin;
select no_plan();

-- Lo que no puede faltar (20261216190000, 20261216193000, 20261216201500 y 20261216220000): qué sirve para lo mismo, cuánto se
-- va, cuánto falta y quién puede decidirlo. Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- 1. Quién puede qué.
select is((select string_agg(t || ' ' || r || ' ' || p, ', ' order by t, r, p)
     from unnest(array['stock_needs', 'stock_need_products', 'stock_need_choices', 'stock_need_checks', 'stock_need_runs', 'stock_need_asks']) t
    cross join unnest(array['anon', 'authenticated']) r
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) p
    where has_table_privilege(r, 'public.' || t, p)), null, 'las tablas no se tocan desde afuera');
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['stock_need_fold_internal(text)', 'stock_need_internal(text, text, jsonb)',
       'stock_need_text_family_internal(text)', 'stock_need_facts_internal(uuid)', 'refresh_stock_needs_internal(uuid)',
       'refresh_stock_needs_all_internal()', 'supplier_incoming_lines_internal(uuid)', 'supplier_incoming_products_internal(uuid)',
       'stock_need_asks_open_internal(uuid)', 'stock_need_ask_sent_internal(uuid, uuid, timestamptz)', 'stock_need_ask_v1(uuid, jsonb, uuid)', 'stock_need_ask_cancel_v1(uuid[])',
       'stock_needs_now_internal(uuid)', 'agent_today_stock_internal(uuid, uuid, timestamptz)',
       'agent_today_list_internal(uuid, uuid, timestamptz)', 'stock_needs_v1()',
       'stock_need_decide_v1(text, text, integer, text)', 'stock_need_check_v1(text, text)',
       'assistant_list_stock_needs_v1(text, text, integer)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'assistant_list_stock_needs_v1(text, text, integer): authenticated, stock_need_ask_cancel_v1(uuid[]): authenticated, stock_need_ask_v1(uuid, jsonb, uuid): authenticated, stock_need_check_v1(text, text): authenticated, stock_need_decide_v1(text, text, integer, text): authenticated, stock_needs_v1(): authenticated, supplier_incoming_products_internal(uuid): service_role',
  'el equipo mira, decide y anota lo que vio; lo demás es interno');

-- 2. Qué sirve para lo mismo. Manda la ficha; el nombre responde si falta.
create temp table casos (familia text, nombre text, ficha jsonb, espera text) on commit drop;
insert into casos values
  ('Cámaras', 'Cámara Uno 29x1.75/2.40 A/V 48mm', '{"wheel_size":"29\"","valve_standard":"Auto (Schrader / americana)","tube_min_mm":"44.5","tube_max_mm":"61"}', 'Cámara 29, válvula auto'),
  ('Cámaras', 'CAMARA 29 X 1.75/2.35 V/FRANCESA 48mm', null, 'Cámara 29, válvula francesa'),
  ('Cámaras', 'Camara Dos 29x1.9 FV48', null, 'Cámara 29, válvula francesa'),
  ('Cámaras', 'CAMARA 27,5 X 1.50/2.20 V/AUTO 48MM', null, 'Cámara 27.5, válvula auto'),
  ('Cámaras', 'Camara 700x19/25 VF 60mm', null, 'Cámara 700 de ruta, válvula francesa'),
  ('Cámaras', 'Camara 700 x 28/38C V/AUTO 48MM', null, 'Cámara 700 urbana, válvula auto'),
  ('Cámaras', 'Camara 700x35/45 VA 48mm', null, 'Cámara 700 ancha, válvula auto'),
  ('Cámaras', 'CAMARA 26 X 1.25/1.75 V/AUTO', null, 'Cámara 26 delgada, válvula auto'),
  ('Cámaras', 'CAMARA 26 X 1.50/2.20 V/AUTO', null, 'Cámara 26, válvula auto'),
  ('Cámaras', 'CAMARA 26 X 2.30/2.50 V/AUTO', null, 'Cámara 26 ancha, válvula auto'),
  ('Cámaras', 'Camara Para Carretilla 3.50 X 8', null, null),
  ('Neumáticos', 'Neumatico Tres 26x2.10', '{"wheel_size":"26\"","tire_width_mm":"53.3"}', 'Neumático 26 MTB'),
  ('Neumáticos', 'Neumatico Cuatro 26x2.10', '{"wheel_size":"26\"","tire_width_mm":"53.3","price":"9990"}', 'Neumático 26 MTB económico'),
  ('Neumáticos', 'Neumatico Cinco 26x2.10', '{"price":"18000"}', 'Neumático 26 MTB'),
  ('Neumáticos', 'Neumático 29x2.25 barato', '{"price":"9990"}', 'Neumático 29 MTB'),
  ('Neumáticos', 'Neumático 26 x 1.5 liso', null, 'Neumático 26 urbano'),
  ('Neumáticos', 'NEUMATICO 700X25C', null, 'Neumático 700 de ruta'),
  ('Neumáticos', 'Neumático 700 x 35c', '{"wheel_size":"700c","tire_width_mm":"35"}', 'Neumático 700 urbano'),
  ('Cadenas', 'CADENA 1/2 X 3/32 116 E', '{"chain_speeds":"6|7|8"}', 'Cadena de 6 a 8 v'),
  ('Cadenas', 'CADENA 1/2 X 3/32 116 E 6VEL', null, 'Cadena de 6 a 8 v'),
  ('Cadenas', 'Cadena Uno 10 velocidades', null, 'Cadena de 10 v'),
  ('Cadenas', 'CADENA 1/2 X 1/8 114L', null, 'Cadena de 1 v'),
  ('Pastillas', 'Patin De Freno Mtb (con Tuerca) 50mm', null, 'Patines de freno V-brake'),
  ('Pastillas', 'Pastillas Freno Disco MS01B/DS01', '{"braking_surface":"Disco"}', 'Pastillas de disco B01'),
  ('Pastillas', 'Pastillas Freno Disco Par DS02S', '{"braking_surface":"Disco"}', 'Pastillas de disco DS02'),
  ('Ejes', 'EJE TRASERO PERFORADO 3/8X145MM', null, 'Eje trasero perforado'),
  ('Ejes', 'EJE TRASERO 3/8X190MM', null, 'Eje trasero macizo'),
  ('Ejes', 'Eje Pasante 12x142', null, null),
  ('Desviador Trasero', 'CAMBIO TOURNEY TZ 6V. P/APERNAR', null, 'Cambio trasero de 6 y 7 v, directo'),
  ('Desviador Trasero', 'CAMBIO ALTUS 7/8V. DIRECTO', null, 'Cambio trasero de 8 v'),
  ('Piñones', 'PIÑON FOR 7 SPEED 14-34T', null, 'Piñón de hilo de 7 v, grande'),
  ('Cassette', 'Piñon Cs 8V. (12-32)', '{"sprocket_count":"8"}', 'Cassette de 8 v'),
  ('Motor', 'MOTOR SELLADO 73x122.5MM', null, 'Motor cuadrado 73 × 122 mm'),
  ('Motor', 'Eje De Motor Sellado 68 X 124.5mm', null, 'Motor cuadrado 68 × 125 mm'),
  ('Fundas y piolas', 'CABLE FRENO MTB BARRIL 2,00 MTS', null, 'Piola de freno'),
  ('Fundas y piolas', 'CABLE CAMBIO LARGO 2.10 MTS', null, 'Piola de cambio'),
  ('Frenos', 'Piola Freno Bicicleta Rutera', null, 'Piola de freno de ruta'),
  ('Fundas y piolas', 'Hebilla Nylon Guía Cable', null, null),
  ('Cascos', 'Casco Uno talla M', null, null);
select is((select string_agg(c.familia || ' · ' || c.nombre || ' → ' || coalesce(x.label, 'nada') || ' (esperaba ' || coalesce(c.espera, 'nada') || ')', E'\n')
             from casos c left join lateral public.stock_need_internal(c.familia, c.nombre, c.ficha) x on true
            where x.label is distinct from c.espera), null, 'cada ficha cae en su necesidad');
select is((select count(distinct x.need_key)::integer from (values ('Cámara Uno 26x1.9/2.125 A/V'), ('CAMARA 26 X 1.50/2.20 V/AUTO')) v(n)
            cross join lateral public.stock_need_internal('Cámaras', v.n, null) x), 1, 'dos marcas que sirven para lo mismo son una sola necesidad');
select is((select string_agg(coalesce(x.label, '—'), ' | ' order by v.o) from (values
      (1, 'CABLE FRENO SOLO TRAS. M.T.B.1.60mm x 1.85mt'), (2, 'CABLE CAMBIO SOLO 1.90mt M.T.B.'),
      (3, 'JUEGO DE DIRECCION (SEMI-INTEGRADO) 1-1/8"'), (4, 'PIÑON ATORNILLADO DE 8 VELOCIDADES 13-34T'),
      (5, 'GUIA FRENO CURVA 90°')) v(o, d)
    left join lateral public.stock_need_internal(public.stock_need_text_family_internal(v.d), v.d, null) x on true),
  'Piola de freno | Piola de cambio | Juego de dirección semi integrado | Piñón de hilo de 8 v, grande | —',
  'una línea de un pedido que no tiene ficha se entiende por su texto');

-- 3. Un taller con un año de ventas. Primero la regla anterior, para comprobar el interruptor.
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e7e0000-0000-4000-8000-000000000001', 'Taller Estante', 'estante@example.invalid', 'America/Santiago', true),
  ('5e7e0000-0000-4000-8000-000000000002', 'Taller Vecino', 'vecino-estante@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id::uuid, 'authenticated', 'authenticated', v.mail, '', now(), '{}', '{}', now(), now()
  from (values ('5e7e0000-0000-4000-8000-000000000091', 'equipo-estante@example.invalid'),
               ('5e7e0000-0000-4000-8000-000000000092', 'duena-estante@example.invalid'),
               ('5e7e0000-0000-4000-8000-000000000093', 'vecino-estante@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id::text like '5e7e0000-0000-4000-8000-00000000009%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e7e0000-0000-4000-8000-000000000091', '5e7e0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5e7e0000-0000-4000-8000-000000000092', '5e7e0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5e7e0000-0000-4000-8000-000000000093', '5e7e0000-0000-4000-8000-000000000002', 'admin', '{}', true);
insert into public.product_categories (id, tenant_id, name, full_path, level) values
  ('5e7e0000-0000-4000-8000-000000000011', '5e7e0000-0000-4000-8000-000000000001', 'Cámaras', 'Componentes / Ruedas / Cámaras', 3),
  ('5e7e0000-0000-4000-8000-000000000012', '5e7e0000-0000-4000-8000-000000000001', 'Fundas y piolas', 'Componentes / Fundas y piolas', 2),
  ('5e7e0000-0000-4000-8000-000000000013', '5e7e0000-0000-4000-8000-000000000001', 'Ejes', 'Componentes / Ruedas / Mazas / Ejes', 4),
  ('5e7e0000-0000-4000-8000-000000000014', '5e7e0000-0000-4000-8000-000000000001', 'Servicios', 'Servicios', 1);
insert into public.suppliers (id, tenant_id, name) values
  ('5e7e0000-0000-4000-8000-000000000031', '5e7e0000-0000-4000-8000-000000000001', 'Distribuidora Norte'),
  ('5e7e0000-0000-4000-8000-000000000032', '5e7e0000-0000-4000-8000-000000000001', 'Distribuidora Sur');
insert into public.products (id, tenant_id, name, sku, category_id, inventory_qty, stock_quantity, price, cost, is_active, is_service, merged_into_product_id) values
  ('5e7e0000-0000-4000-8000-000000000101', '5e7e0000-0000-4000-8000-000000000001', 'Cámara Uno 29x1.75/2.40 A/V', 'A1', '5e7e0000-0000-4000-8000-000000000011', 1, 1, 7000, 2500, true, false, null),
  ('5e7e0000-0000-4000-8000-000000000102', '5e7e0000-0000-4000-8000-000000000001', 'Cámara Dos 29x1.90/2.35 V/Auto', 'A2', '5e7e0000-0000-4000-8000-000000000011', -2, -2, 7000, 2600, true, false, null),
  ('5e7e0000-0000-4000-8000-000000000103', '5e7e0000-0000-4000-8000-000000000001', 'Cámara Uno 29 repetida', 'A3', '5e7e0000-0000-4000-8000-000000000011', 0, 0, 7000, 2500, false, false, '5e7e0000-0000-4000-8000-000000000101'),
  ('5e7e0000-0000-4000-8000-000000000104', '5e7e0000-0000-4000-8000-000000000001', 'Cámara 26 X 1.50/2.20 V/AUTO', 'B1', '5e7e0000-0000-4000-8000-000000000011', 5, 5, 6000, 1900, true, false, null),
  ('5e7e0000-0000-4000-8000-000000000105', '5e7e0000-0000-4000-8000-000000000001', 'CABLE FRENO MTB BARRIL 2,00 MTS', 'C1', '5e7e0000-0000-4000-8000-000000000012', 40, 40, 600, 150, true, false, null),
  ('5e7e0000-0000-4000-8000-000000000106', '5e7e0000-0000-4000-8000-000000000001', 'EJE TRASERO PERFORADO 3/8X145MM', 'D1', '5e7e0000-0000-4000-8000-000000000013', 40, 40, 3000, 900, true, false, null),
  ('5e7e0000-0000-4000-8000-000000000107', '5e7e0000-0000-4000-8000-000000000001', 'Cambio de piola + regulación', 'S1', '5e7e0000-0000-4000-8000-000000000014', 0, 0, 6000, 0, true, true, null),
  ('5e7e0000-0000-4000-8000-000000000108', '5e7e0000-0000-4000-8000-000000000001', 'Cámara 20 X 1.50/2.20 V/AUTO', 'B2', '5e7e0000-0000-4000-8000-000000000011', 0, 0, 5000, 1500, true, false, null);
-- Doce meses, uno por mes del calendario (cada 30,4 días, el 30 de diciembre
-- caían en nueve): 4 cámaras 29 al mes, repartidas entre la buena, la otra marca y
-- la que se unió; 3 de 26; un cambio de piola al mes; un eje cada cuatro.
insert into public.sales_invoices (tenant_id, invoice_number, status, date, items)
select '5e7e0000-0000-4000-8000-000000000001', 'V-' || m, 'paid', now() - m * interval '1 month',
       jsonb_build_array(
         jsonb_build_object('product_id', '5e7e0000-0000-4000-8000-000000000101', 'quantity', 2),
         jsonb_build_object('product_id', '5e7e0000-0000-4000-8000-000000000102', 'quantity', 1),
         jsonb_build_object('product_id', '5e7e0000-0000-4000-8000-000000000103', 'quantity', '1'),
         jsonb_build_object('product_id', '5e7e0000-0000-4000-8000-000000000104', 'quantity', 3),
         jsonb_build_object('product_id', '5e7e0000-0000-4000-8000-000000000107', 'quantity', 1))
       || case when m % 4 = 0 then jsonb_build_array(jsonb_build_object('product_id', '5e7e0000-0000-4000-8000-000000000106', 'quantity', 1)) else '[]'::jsonb end
  from generate_series(0, 11) m;
insert into public.sales_invoices (tenant_id, invoice_number, status, date, items, voided_at) values
  ('5e7e0000-0000-4000-8000-000000000001', 'V-anulada', 'cancelled', now(), '[{"product_id":"5e7e0000-0000-4000-8000-000000000108","quantity":50}]', now()),
  ('5e7e0000-0000-4000-8000-000000000001', 'V-vieja', 'paid', now() - interval '2 years', '[{"product_id":"5e7e0000-0000-4000-8000-000000000108","quantity":50}]', null);
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, total, status, date, created_at, tax_treatment) values
  ('5e7e0000-0000-4000-8000-000000000041', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000031', 'C-1', 1, 'paid', now() - interval '40 days', now(), 'tax_included'),
  ('5e7e0000-0000-4000-8000-000000000042', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000032', 'C-2', 1, 'received', now() - interval '20 days', now(), 'tax_included');
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount) values
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000041', 1, '5e7e0000-0000-4000-8000-000000000101', 'Cámara Uno', 10, 2700, 27000),
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000042', 1, '5e7e0000-0000-4000-8000-000000000102', 'Cámara Dos', 10, 2900, 29000),
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000042', 2, '5e7e0000-0000-4000-8000-000000000104', 'Cámara 26', 10, 1900, 19000);
set local session_replication_role = origin;

insert into public.company_settings (tenant_id, key, value)
values ('5e7e0000-0000-4000-8000-000000000001','stock_forecast_mode','off');
select is(public.refresh_stock_needs_internal('5e7e0000-0000-4000-8000-000000000001'), 5, 'cinco necesidades de seis productos');
select results_eq($$select need_key, used_year::integer, used_months >= 10, rhythm, by_eye from public.stock_needs
                     where tenant_id = '5e7e0000-0000-4000-8000-000000000001' order by used_year desc, need_key$$,
  $$values ('camara:29:auto', 48, true, 'always', false), ('camara:26:auto', 36, true, 'always', false),
           ('piola:freno', 6, true, 'always', true), ('eje:trasero:perforado', 3, false, 'sometimes', false),
           ('camara:20:auto', 0, false, 'order', false)$$,
  'se suma por necesidad: la ficha unida, la otra marca y la piola que gastó el servicio; lo anulado y lo de hace dos años no');
select is((select count(*)::integer from public.stock_need_products where tenant_id = '5e7e0000-0000-4000-8000-000000000001'
             and product_id = '5e7e0000-0000-4000-8000-000000000103'), 0, 'la ficha unida no cubre nada por sí misma');

-- 4. Cómo está ahora.
create function pg_temp.ahora(p_key text) returns setof record language sql as $$
  select have, negatives, on_site::integer, coming::integer, state, suggest, topup
    from public.stock_needs_now_internal('5e7e0000-0000-4000-8000-000000000001') where need_key = p_key $$;
select results_eq($$select * from pg_temp.ahora('camara:29:auto') as t(have integer, neg integer, aqui integer, viene integer, estado text, pedir integer, paso integer)$$,
  $$values (1, 1, 0, 0, 'low', 7, 0)$$, 'queda una de cuatro al mes: se piden siete para dos meses; un stock negativo no resta');
select results_eq($$select * from pg_temp.ahora('camara:26:auto') as t(have integer, neg integer, aqui integer, viene integer, estado text, pedir integer, paso integer)$$,
  $$values (5, 0, 0, 0, 'ok', 0, 1)$$, 'quedan cinco de tres al mes: no falta, pero conviene sumar una si ya se pide');
select results_eq($$select * from pg_temp.ahora('eje:trasero:perforado') as t(have integer, neg integer, aqui integer, viene integer, estado text, pedir integer, paso integer)$$,
  $$values (40, 0, 0, 0, 'over', 0, 0)$$, 'cuarenta ejes para tres al año: sobra');
select results_eq($$select * from pg_temp.ahora('piola:freno') as t(have integer, neg integer, aqui integer, viene integer, estado text, pedir integer, paso integer)$$,
  $$values (40, 0, 0, 0, 'unseen', 0, 0)$$, 'de una piola el número del ERP no dice nada: falta mirarla');
select is((select buy->>'supplier' || ' · ' || (buy->>'cost') from public.stock_needs_now_internal('5e7e0000-0000-4000-8000-000000000001')
            where need_key = 'camara:29:auto'), 'Distribuidora Norte · 2700', 'se propone lo que más se vendió, con lo último que costó');

-- 5. Lo que viene, con ficha y sin ella.
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, total_amount, lines_state) values
  ('5e7e0000-0000-4000-8000-000000000051', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000031', 'portal', 'N-1', now() - interval '2 days', 10000, 'ok');
insert into public.supplier_order_lines (tenant_id, order_id, line_no, description, quantity, product_id) values
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000051', 1, 'Cámara Uno', 4, '5e7e0000-0000-4000-8000-000000000101'),
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000051', 2, 'CAMARA 29 X 1.75/2.35 V/AUTO 48mm', 3, null),
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000051', 3, 'CABLE FRENO M.T.B. 1.85mt', 20, null),
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000051', 4, 'GUIA FRENO CURVA', 9, null);
select results_eq($$select * from pg_temp.ahora('camara:29:auto') as t(have integer, neg integer, aqui integer, viene integer, estado text, pedir integer, paso integer)$$,
  $$values (1, 1, 0, 7, 'low', 0, 0)$$, 'con siete en camino queda poco pero no falta pedir');
select results_eq($$select product_id::text, coming::integer, on_site::integer from public.supplier_incoming_products_internal('5e7e0000-0000-4000-8000-000000000001')$$,
  $$values ('5e7e0000-0000-4000-8000-000000000101', 4, 0)$$, 'lo que viene por producto sigue contando sólo lo que tiene ficha');
insert into public.supplier_order_events (tenant_id, supplier_id, order_id, kind, occurred_at, source_type, source_id) values
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000031', '5e7e0000-0000-4000-8000-000000000051', 'delivered', now(), 'mail', 'prueba');
select results_eq($$select * from pg_temp.ahora('camara:29:auto') as t(have integer, neg integer, aqui integer, viene integer, estado text, pedir integer, paso integer)$$,
  $$values (1, 1, 7, 0, 'ok', 0, 0)$$, 'con la caja en el local ya no es que quede poco');
delete from public.supplier_orders where id = '5e7e0000-0000-4000-8000-000000000051';

-- 6. Lo que decide una persona.
create function pg_temp.soy(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user, true) $$;
select pg_temp.soy('5e7e0000-0000-4000-8000-000000000091');
select lives_ok($$select public.stock_need_decide_v1('eje:trasero:perforado', 'order')$$, 'el equipo puede decir que algo es a pedido');
select lives_ok($$select public.stock_need_decide_v1('camara:20:auto', null, 3, 'Para los niños del barrio')$$, 'o ponerle un mínimo');
select results_eq($$select need_key, rhythm, chosen, suggest from public.stock_needs_now_internal('5e7e0000-0000-4000-8000-000000000001')
                     where need_key in ('eje:trasero:perforado', 'camara:20:auto') order by 1$$,
  $$values ('camara:20:auto', 'order', true, 3), ('eje:trasero:perforado', 'order', true, 0)$$, 'y eso manda sobre el cálculo');
select public.refresh_stock_needs_internal('5e7e0000-0000-4000-8000-000000000001');
select is((select rhythm from public.stock_needs_now_internal('5e7e0000-0000-4000-8000-000000000001') where need_key = 'eje:trasero:perforado'),
  'order', 'recalcular no borra lo que decidió una persona');
select lives_ok($$select public.stock_need_decide_v1('eje:trasero:perforado')$$, 'sin nada, vuelve a lo calculado');
select is((select rhythm || ' ' || chosen from public.stock_needs_now_internal('5e7e0000-0000-4000-8000-000000000001') where need_key = 'eje:trasero:perforado'),
  'sometimes false', 'otra vez a veces');
select throws_ok($$select public.stock_need_decide_v1('no-existe', 'always')$$, '22023', 'stock_need_unknown', 'una necesidad que no existe no se guarda');

-- 6b. Lo que se pide por mensaje, o en un portal que no manda correo.
create function pg_temp.viene() returns text language sql as $$
  select coming::integer || ' ' || suggest from public.stock_needs_now_internal('5e7e0000-0000-4000-8000-000000000001') where need_key = 'camara:29:auto' $$;
select is(pg_temp.viene(), '0 7', 'faltan siete cámaras');
create temp table pedido as
  select public.stock_need_ask_v1('5e7e0000-0000-4000-8000-000000000031', '[{"product_id": "5e7e0000-0000-4000-8000-000000000101", "quantity": 7}]') as ids;
select is(pg_temp.viene(), '7 0', 'dicho que se pidieron, vienen y ya no faltan');
select is((select coming::integer from public.supplier_incoming_products_internal('5e7e0000-0000-4000-8000-000000000001')
            where product_id = '5e7e0000-0000-4000-8000-000000000101'), 7, 'y lo saben también el asistente y la ficha del producto');
select is((select (a.value->>'quantity') || ' · ' || (a.value->>'supplier') from jsonb_array_elements(public.stock_needs_v1()->'needs') n
             cross join lateral jsonb_array_elements(n.value->'asks') a where n.value->>'key' = 'camara:29:auto'),
  '7 · Distribuidora Norte', 'la pantalla dice cuántas y a quién');
select public.stock_need_ask_cancel_v1((select ids from pedido));
select is(pg_temp.viene(), '0 7', 'si al final no viene, vuelven a faltar');

set local session_replication_role = replica;
insert into public.conversations (id, tenant_id, type, channel, counterparty_type) values
  ('5e7e0000-0000-4000-8000-000000000061', '5e7e0000-0000-4000-8000-000000000001', 'support', 'whatsapp', 'supplier');
set local session_replication_role = origin;
select lives_ok($$select public.stock_need_ask_v1('5e7e0000-0000-4000-8000-000000000031',
  '[{"product_id": "5e7e0000-0000-4000-8000-000000000101", "quantity": 4}]', '5e7e0000-0000-4000-8000-000000000061')$$, 'el pedido queda escrito en el chat');
select is(pg_temp.viene(), '0 7', 'escrito y sin mandar no viene nada');
select public.stock_need_ask_v1('5e7e0000-0000-4000-8000-000000000031',
  '[{"product_id": "5e7e0000-0000-4000-8000-000000000101", "quantity": 6}]', '5e7e0000-0000-4000-8000-000000000061');
set local session_replication_role = replica;
insert into public.messages (tenant_id, conversation_id, content, type, message_direction, created_at) values
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000061', 'Hola, le escribo del taller. Cuando pueda me responde.', 'text', 'outbound', clock_timestamp());
set local session_replication_role = origin;
select is(pg_temp.viene(), '0 7', 'el saludo que WhatsApp manda primero no es el pedido');
set local session_replication_role = replica;
insert into public.messages (tenant_id, conversation_id, content, type, message_direction, created_at) values
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000061', 'Hola, ¿me reserva esto? • 6 × Cámara Uno', 'text', 'outbound', clock_timestamp());
set local session_replication_role = origin;
select is(pg_temp.viene(), '6 0', 'mandado, vienen seis: el borrador anterior no se suma');

-- El pedido de verdad manda apenas se lee.
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at, total_amount, lines_state) values
  ('5e7e0000-0000-4000-8000-000000000052', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000031', 'mail', 'N-2', now() - interval '3 hours', 10000, 'ok');
insert into public.supplier_order_lines (tenant_id, order_id, line_no, description, quantity, product_id) values
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000052', 1, 'Cadena', 1, '5e7e0000-0000-4000-8000-000000000104');
select is(pg_temp.viene(), '6 0', 'un pedido de antes con otra cosa no lo reemplaza');
update public.supplier_order_lines set product_id = '5e7e0000-0000-4000-8000-000000000101', quantity = 5 where order_id = '5e7e0000-0000-4000-8000-000000000052';
select is(pg_temp.viene(), '5 0', 'uno de hoy con lo mismo, sí: vienen las cinco que dice el correo, no once');
delete from public.supplier_orders where id = '5e7e0000-0000-4000-8000-000000000052';
select is(pg_temp.viene(), '6 0', 'sin ese pedido, vuelve lo anotado');
set local session_replication_role = replica;
update public.stock_need_asks set asked_at = now() - interval '22 days' where tenant_id = '5e7e0000-0000-4000-8000-000000000001';
update public.messages set created_at = now() - interval '21 days' where conversation_id = '5e7e0000-0000-4000-8000-000000000061';
set local session_replication_role = origin;
select is(pg_temp.viene(), '0 7', 'a las tres semanas sin noticias ya no se cuenta con eso');
set local session_replication_role = replica;
update public.stock_need_asks set asked_at = now() - interval '5 days' where tenant_id = '5e7e0000-0000-4000-8000-000000000001';
update public.messages set created_at = now() - interval '4 days' where conversation_id = '5e7e0000-0000-4000-8000-000000000061';
set local session_replication_role = origin;
select is(pg_temp.viene(), '6 0', 'a los cinco días, sí');
set local session_replication_role = replica;
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, date, status, tax_treatment) values
  ('5e7e0000-0000-4000-8000-000000000071', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000031', 'P-77', now() - interval '1 day', 'received', 'tax_included');
set local session_replication_role = origin;
select is(pg_temp.viene(), '0 7', 'con su factura ingresada manda el stock');
-- Sin chat (una compra afuera) se espera más, y otra factura no la cierra.
set local session_replication_role = replica;
update public.stock_need_asks set conversation_id = null, asked_at = now() - interval '35 days' where tenant_id = '5e7e0000-0000-4000-8000-000000000001' and cancelled_at is null;
update public.purchase_invoices set date = now() - interval '30 days' where id = '5e7e0000-0000-4000-8000-000000000071';
set local session_replication_role = origin;
select is(pg_temp.viene(), '6 0', 'lo pedido afuera sigue viniendo al mes, aunque llegue otra caja');
set local session_replication_role = replica;
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount) values
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000071', 1, '5e7e0000-0000-4000-8000-000000000102', 'Cámara Dos', 6, 2900, 17400);
set local session_replication_role = origin;
select is(pg_temp.viene(), '0 7', 'hasta que llega una que sirve para lo mismo');
select is((select string_agg((s.value->>'name') || ' ' || coalesce(s.value->>'chat', 'sin chat'), ', ' order by s.value->>'name')
             from jsonb_array_elements(public.stock_needs_v1()->'suppliers') s),
  'Distribuidora Norte sin chat, Distribuidora Sur sin chat', 'la pantalla sabe a quién se le compra y si tiene chat');
select throws_ok($$select public.stock_need_ask_v1('5e7e0000-0000-4000-8000-000000000031', '[{"product_id": "5e7e0000-0000-4000-8000-0000000009ff", "quantity": 1}]')$$,
  '22023', 'stock_need_unknown', 'un producto ajeno no se anota');
select throws_ok($$select public.stock_need_ask_v1('5e7e0000-0000-4000-8000-000000000031', '[{"product_id": "5e7e0000-0000-4000-8000-000000000101", "quantity": 0}]')$$,
  '23514', null, 'ni cero unidades');
set local session_replication_role = replica;
delete from public.stock_need_asks where tenant_id = '5e7e0000-0000-4000-8000-000000000001';
delete from public.purchase_invoice_lines where purchase_invoice_id = '5e7e0000-0000-4000-8000-000000000071';
delete from public.purchase_invoices where id = '5e7e0000-0000-4000-8000-000000000071';
set local session_replication_role = origin;

-- 7. Lo que se ve en el estante.
select lives_ok($$select public.stock_need_check_v1('piola:freno', 'low')$$, 'se anota lo que queda');
select is((select state || ' ' || suggest from public.stock_needs_now_internal('5e7e0000-0000-4000-8000-000000000001') where need_key = 'piola:freno'),
  'low 2', 'queda poco: se pide para tres meses');
-- Lo que viene por caja, set o rollo se pide por caja (20261229080000).
select is((select string_agg(public.stock_need_contents_internal(v.nombre, v.costo)::text, ' ' order by v.o) from (values
      (1, 'Terminal de funda 100pcs', 1603), (2, 'Set Parches 24U 32x50mm + Solución 20ml', 1416), (3, 'Pegamento, 12 Unidades, 20ml', 2841),
      (4, 'FUNDA CAMBIO 4MM SIS 50 MTS C/U', 13970), (5, 'SET 100pcs CABLE CAMBIO 2.10 MTS MINIMO SET 100pcs', 16535)) v(o, nombre, costo)),
  '100 24 12 50 100', 'el nombre dice cuántas trae');
select is((select string_agg(public.stock_need_contents_internal(v.nombre, v.costo)::text, ' ' order by v.o) from (values
      (1, 'Tope Terminal De Cable 500 Pcs', 20), (2, 'SET 100pcs CABLE CAMBIO LARGO 2.10 MTS', 158), (3, 'CABLE FRENO MTB BARRIL 2,00 MTS', 150),
      (4, 'CABLE DE FRENO MTB 2000MM', 149), (5, 'Piola 2200x1.1mm 1U', 3928), (6, null, 100), (7, 'Set Parches 24U', null)) v(o, nombre, costo)),
  '1 1 1 1 1 1 1', 'con el precio de a uno, el nombre sólo cuenta cómo la vende el proveedor');
create temp table antes_caja on commit drop as
  select p.name, p.cost, m.bought_on, m.bought_cost from public.products p join public.stock_need_products m on m.product_id = p.id
   where p.id = '5e7e0000-0000-4000-8000-000000000105';
set local session_replication_role = replica;
update public.products set name = 'SET 100pcs CABLE FRENO MTB BARRIL' where id = '5e7e0000-0000-4000-8000-000000000105';
update public.stock_need_products set bought_on = current_date - 30, bought_cost = 20000 where product_id = '5e7e0000-0000-4000-8000-000000000105';
update public.stock_needs set weekly_mean = 20 where tenant_id = '5e7e0000-0000-4000-8000-000000000001' and need_key = 'piola:freno';
set local session_replication_role = origin;
select is((select concat_ws(' ', state, suggest, buy->>'contents') from public.stock_needs_now_internal('5e7e0000-0000-4000-8000-000000000001') where need_key = 'piola:freno'),
  (select 'low ' || greatest(ceil(per_month * 3 / 100), 1) || ' 100' from public.stock_need_position_internal('5e7e0000-0000-4000-8000-000000000001') where need_key = 'piola:freno'),
  'tres meses de piolas son una caja o dos, no doscientas');
select ok((select suggest between 1 and 3 from public.stock_needs_now_internal('5e7e0000-0000-4000-8000-000000000001') where need_key = 'piola:freno'), 'y se pide en cajas');
set local session_replication_role = replica;
update public.products p set name = a.name from antes_caja a where p.id = '5e7e0000-0000-4000-8000-000000000105';
update public.stock_need_products m set bought_on = a.bought_on, bought_cost = a.bought_cost from antes_caja a where m.product_id = '5e7e0000-0000-4000-8000-000000000105';
update public.stock_needs set weekly_mean = 0.115 where tenant_id = '5e7e0000-0000-4000-8000-000000000001' and need_key = 'piola:freno';
set local session_replication_role = origin;
select throws_ok($$select public.stock_need_check_v1('camara:29:auto', 'low')$$, '22023', 'stock_need_unknown', 'una cámara se cuenta, no se mira');
select throws_ok($$select public.stock_need_check_v1('piola:freno', 'quizás')$$, '23514', null, 'sólo hay tres respuestas');
set local session_replication_role = replica;
update public.stock_need_checks set created_at = now() - interval '40 days' where tenant_id = '5e7e0000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
select is((select state || ' ' || suggest from public.stock_needs_now_internal('5e7e0000-0000-4000-8000-000000000001') where need_key = 'piola:freno'),
  'unseen 0', 'lo que se vio hace más de un mes ya no dice nada');

-- 8. «Hoy».
select is((select string_agg(regexp_replace(item_key, '\d{4}-W\d\d$', 'semana') || ' ' || kind || ' ' || audience || ' ' || (data->>'count'), ', ' order by kind)
             from public.agent_today_stock_internal('5e7e0000-0000-4000-8000-000000000001', null, now())),
  'stock:buy:5e7e0000-0000-4000-8000-000000000031:semana stock_buy shop 1, stock:check:semana stock_check shop 1, stock:short:semana stock_short shop 1',
  'mirar insumos, lo que se acaba y el pedido del proveedor al que le toca: todo para el taller, donde está quien compra');
create function pg_temp.pedir() returns text language sql as $$
  select grp || ' ' || rank from public.agent_today_stock_internal('5e7e0000-0000-4000-8000-000000000001', null, now()) where kind = 'stock_buy' $$;
select is(pg_temp.pedir(), 'calm 4', 'si de todo queda algo, pedir va con calma');
set local session_replication_role = replica;
update public.products set inventory_qty = 0, stock_quantity = 0 where id = '5e7e0000-0000-4000-8000-000000000101';
set local session_replication_role = origin;
select is(pg_temp.pedir(), 'first 2', 'lo que siempre se usa y ya no queda se pide primero');
set local session_replication_role = replica;
update public.products set inventory_qty = 1, stock_quantity = 1 where id = '5e7e0000-0000-4000-8000-000000000101';
set local session_replication_role = origin;
select is((select string_agg(i.value->>'kind', ',' order by i.value->>'kind') from jsonb_array_elements(public.agent_today_v1()->'items') i
            where i.value->>'kind' like 'stock%' and i.value->>'kind' <> 'stock_count'), 'stock_buy,stock_check,stock_short', 'sin dueño elegido, todo el equipo ve lo que falta pedir');
insert into public.company_settings (tenant_id, key, value) values
  ('5e7e0000-0000-4000-8000-000000000001', 'agent_today_owner', '5e7e0000-0000-4000-8000-000000000092');
select is((select string_agg(i.value->>'kind', ',' order by i.value->>'kind') from jsonb_array_elements(public.agent_today_v1()->'items') i
            where i.value->>'kind' like 'stock%' and i.value->>'kind' <> 'stock_count'), 'stock_buy,stock_check,stock_short', 'con dueña elegida, el taller igual ve la compra: compra quien está en el taller');
select public.stock_need_check_v1('piola:freno', 'plenty');
select is((select count(*)::integer from public.agent_today_stock_internal('5e7e0000-0000-4000-8000-000000000001', null, now())
            where kind = 'stock_check'), 0, 'mirado todo, no se pide de nuevo esta semana');
select is((select d.value->>'title' from jsonb_array_elements(public.agent_today_v1()->'done') d where d.value->>'kind' = 'stock_check'),
  'Insumos del estante', 'y en lo hecho sale con su nombre');
select is((select string_agg(k, ',' order by k) from unnest(array['questions', 'tasks_old', 'stock_check', 'stock_short', 'stock_buy', 'visit',
             'chat_reply', 'job_reply', 'job_workshop', 'order_enter', 'web_quote']) k
            where public.agent_today_title_internal(k, '{}'::jsonb) ~ '_|^[a-z]'), null, 'nada de lo hecho sale con su código');

-- 9. La pantalla.
select is((select count(*)::integer from jsonb_array_elements(public.stock_needs_v1()->'needs')), 5, 'la pantalla trae las cinco');
select is((select jsonb_array_length(n.value->'products') from jsonb_array_elements(public.stock_needs_v1()->'needs') n
            where n.value->>'key' = 'camara:29:auto'), 2, 'con los productos que sirven para lo mismo');

-- El asistente contesta con esta misma lista (20261216220000), en renglones.
create function pg_temp.dice(p_query text, p_scope text) returns text language sql as $$
  select string_agg(concat_ws(' | ', i->>'need', i->>'group', i->>'detail', i->>'orderUnits', i->>'orderNet', i->>'product', i->>'supplierName',
                              i->>'mustOrderCount', i->>'mustOrderNet'), E'\n' order by n)
    from jsonb_array_elements(public.assistant_list_stock_needs_v1(p_query, p_scope, 20)->'items') with ordinality t(i, n) $$;
select is(pg_temp.dice(null, 'to_order'),
$pedir$Cámara 20, válvula auto | falta pedir | no queda, sólo a pedido, el equipo puso un mínimo de 3 | 3 | 0 | 2 | 18900
Cámara 29, válvula auto | falta pedir | queda 1, se van 4 al mes, alcanza para una semana. Una ficha está bajo cero en el ERP: conviene contar el estante antes de pedir. Le toca pedido a Distribuidora Norte: la última compra fue hace 40 días y se le compra cada 30; su carro ya está armado | 7 | 18900 | Cámara Uno 29x1.75/2.40 A/V | Distribuidora Norte
Cámara 26, válvula auto | justo, para sumar de paso | quedan 5, se van 3 al mes, alcanza para 7 semanas | 1 | 1900 | Cámara 26 X 1.50/2.20 V/AUTO | Distribuidora Sur$pedir$,
  'lo que falta pedir, con el total en la primera');
select is(pg_temp.dice('cámaras 29', 'all'),
  'Cámara 29, válvula auto | falta pedir | queda 1, se van 4 al mes, alcanza para una semana. Una ficha está bajo cero en el ERP: conviene contar el estante antes de pedir. Fichas del grupo (cuántas hay, nota de calidad y último costo): Cámara Uno 29x1.75/2.40 A/V (1, 2700 en Distribuidora Norte); Cámara Dos 29x1.90/2.35 V/Auto (-2, 2900 en Distribuidora Sur) | 7 | 18900 | Cámara Uno 29x1.75/2.40 A/V | Distribuidora Norte | 1 | 18900',
  'se busca como se pregunta');
select is(pg_temp.dice('piolas de freno', 'all'), 'Piola de freno | bien | visto: harto, se van 0,5 al mes | 0 | 0 | 0 | 0',
  'una piola se mira, no se cuenta');
select is(pg_temp.dice(null, 'surplus'),
  'Eje trasero perforado | sobra | quedan 40, se van 0,3 al mes, alcanza para 11 años, se usa a veces | 0 | 0 | 0 | 0', 'lo que sobra');
select is(pg_temp.dice('casco', 'all'), null, 'lo que no es una necesidad no se inventa');
select throws_ok($$select public.assistant_list_stock_needs_v1(null, 'todo', 20)$$, '22023', null, 'sólo lo conocido');
select pg_temp.soy('5e7e0000-0000-4000-8000-000000000093');
select is(public.stock_needs_v1()->'needs', '[]'::jsonb, 'el taller de al lado no ve nada de esto');
select is(public.assistant_list_stock_needs_v1(null, 'all', 20)->>'status', 'verifiedEmpty', 'ni su asistente');
select throws_ok($$select public.stock_need_decide_v1('camara:29:auto', 'order')$$, '22023', 'stock_need_unknown', 'ni puede decidirlo');
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
select throws_ok($$select public.stock_needs_v1()$$, '42501', 'stock_needs_forbidden', 'sin sesión no hay pantalla');

-- 10. El repaso sólo trabaja si algo cambió.
select public.refresh_stock_needs_all_internal();
select is(public.refresh_stock_needs_all_internal(), 0, 'sin cambios no se recalcula');
set local session_replication_role = replica;
update public.products set updated_at = clock_timestamp() + interval '1 minute' where id = '5e7e0000-0000-4000-8000-000000000104';
set local session_replication_role = origin;
select is(public.refresh_stock_needs_all_internal(), 1, 'con un producto tocado, sólo ese taller');
set local session_replication_role = replica;
update public.products set is_active = false where id = '5e7e0000-0000-4000-8000-000000000108';
set local session_replication_role = origin;
select is(public.refresh_stock_needs_internal('5e7e0000-0000-4000-8000-000000000001'), 4, 'un producto archivado se lleva su necesidad si era el único');

-- Desde aquí se compra por el valor de la unidad que falta.
select pg_temp.soy('5e7e0000-0000-4000-8000-000000000091');
update public.company_settings set value = 'on' where key = 'stock_forecast_mode'
  and tenant_id = '5e7e0000-0000-4000-8000-000000000001';
-- Los números de aquí abajo son de la regla anterior, a la que vuelve este ajuste. La de ahora tiene su propia
-- prueba (first_what_returns_the_money.sql).
insert into public.company_settings (tenant_id, key, value) values ('5e7e0000-0000-4000-8000-000000000001', 'stock_need_rule', 'reach');
-- Con los plazos que decidió el equipo se hicieron las cuentas de abajo. Lo
-- que se mide cuando nadie decidió va aparte (20261228120000).
select public.stock_supplier_cycle_save_v1(supplier::uuid, 14, 7)
  from unnest(array['5e7e0000-0000-4000-8000-000000000031', '5e7e0000-0000-4000-8000-000000000032']) supplier;

-- 20261220120000. Colas independientes del código de compra. Para media 2
-- y varianza 6, r=1, P(D>=k)=(2/3)^k. En Poisson m=3, se resta P(0)+P(1).
select ok(abs((public.stock_demand_tails_internal(2,6,2,1))[1]-8.0/27) < 1e-10, 'varianza mayor: binomial negativa');
select ok(abs((public.stock_demand_tails_internal(3,3,1,1))[1]-(1-4*exp(-3.0))) < 1e-10, 'media igual a varianza: Poisson');
select ok((public.stock_demand_tails_internal(1000,1000,999,1))[1] between 0.50 and 0.51, 'la masa inicial muy pequeña no borra la distribución');
select ok(not exists (
  select from unnest(array['stock_supplier_cycles','stock_events']) t
    cross join unnest(array['anon','authenticated','service_role']) r
   where has_table_privilege(r, 'public.' || t, 'select,insert,update,delete')
), 'ni los plazos ni los eventos se consultan por tabla');

create function pg_temp.shop() returns uuid language sql immutable as $$
  select '5e7e0000-0000-4000-8000-000000000001'::uuid
$$;
create function pg_temp.today() returns date language sql stable as $$
  select (now() at time zone 'America/Santiago')::date
$$;
create function pg_temp.local_date(p_day date) returns timestamptz language sql immutable as $$
  select (p_day + time '23:30') at time zone 'America/Santiago'
$$;
create view pg_temp.listado as select * from public.stock_needs_now_internal(pg_temp.shop());
create view pg_temp.historia as select n.* from public.stock_needs n where tenant_id = pg_temp.shop();
select ok((public.stock_needs_v1()->>'forecast_enabled')::bool, 'el interruptor prende sin reiniciar la app');
select ok(not exists (select from jsonb_array_elements(public.stock_needs_v1()->'needs') n
  where n ? 'weeks' or not (n ? 'worth')), 'la lista trae el valor y deja las semanas para el detalle');
select ok((public.stock_need_detail_v1('camara:29:auto')->'weeks'-> -1->>'from')::date = pg_temp.today()-6,
          'la última semana incluye hoy en el reloj del taller');
select is(jsonb_array_length(public.stock_need_detail_v1('camara:29:auto')->'weeks'),56,'el gráfico va más allá del año de cálculo');

-- Una unidad semanal, precio neto dos veces el costo, una en el estante.
set local session_replication_role = replica;
delete from public.sales_invoices where tenant_id = pg_temp.shop();
delete from public.stock_need_choices where tenant_id = pg_temp.shop();
update public.products set created_at = now() - interval '2 years', track_stock = true where tenant_id = pg_temp.shop();
update public.products set price = 6426 where id = '5e7e0000-0000-4000-8000-000000000101';
update public.products set price = 4522 where id = '5e7e0000-0000-4000-8000-000000000104';
insert into public.sales_invoices (tenant_id,invoice_number,status,date,items)
select pg_temp.shop(), 'R-'||w, 'paid', pg_temp.local_date(pg_temp.today()-7*w),
  '[{"product_id":"5e7e0000-0000-4000-8000-000000000101","quantity":1},
    {"product_id":"5e7e0000-0000-4000-8000-000000000104","quantity":1}]'
from generate_series(0,51) w;
set local session_replication_role = origin;
select public.refresh_stock_needs_internal(pg_temp.shop());
select results_eq($$select weekly_mean,weekly_variance from historia where need_key='camara:29:auto'$$,
  $$values (1::numeric,1::numeric)$$, 'cincuenta y dos semanas, varianza nunca bajo la media');
select results_eq($$select need_key, per_month, round(worth,6), suggest, topup from listado where need_key like 'camara:%' order by need_key$$,
  $$values ('camara:26:auto',4.345,0.083918,0,1),('camara:29:auto',4.345,0.800852,5,0)$$,
  'con cinco se suma una de paso, con una se piden cinco. La séptima vale menos de 0,05');
select is((select every_days + lead_days from public.stock_need_position_internal(pg_temp.shop()) where need_key='camara:29:auto'),21,
  'con lo que decidió el equipo se cubren tres semanas');
select public.stock_supplier_cycle_save_v1('5e7e0000-0000-4000-8000-000000000031',14,28);
select is((select suggest from listado where need_key='camara:29:auto'),9,'con seis semanas se llega a diez sin rearmar la serie');
select is((public.stock_need_detail_v1('camara:29:auto')->>'lead_days')::int,28,'el detalle trae el plazo que decidió el equipo');
select is((select decided_by from public.stock_supplier_cycles where tenant_id = pg_temp.shop() and supplier_id = '5e7e0000-0000-4000-8000-000000000031'), auth.uid(),'quién decidió el plazo');
select throws_ok($$select public.stock_supplier_cycle_save_v1('5e7e0000-0000-4000-8000-000000000031',0,28)$$, '23514', null, 'el ciclo es positivo');
-- Sin decisión manda lo medido en las últimas compras (20261228120000).
create view pg_temp.plazo as select every_days, lead_days from public.stock_need_position_internal(pg_temp.shop()) where need_key = 'camara:29:auto';
create function pg_temp.compras(p_days integer[], p_llega integer default null) returns void language plpgsql as $$
begin
  set local session_replication_role = replica;
  delete from public.purchase_receipts where receipt_number like 'RM-%' and tenant_id = pg_temp.shop();
  delete from public.purchase_invoices where invoice_number like 'M-%' and tenant_id = pg_temp.shop();
  insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, total, status, date, created_at, tax_treatment)
  select ('5e7e0000-0000-4000-8000-0000000005' || lpad(n::text, 2, '0'))::uuid, pg_temp.shop(), '5e7e0000-0000-4000-8000-000000000031', 'M-' || n, 1, 'received',
         pg_temp.local_date(pg_temp.today() - d), now(), 'tax_included' from unnest(p_days) with ordinality v(d, n);
  if p_llega is not null then
    insert into public.purchase_receipts (tenant_id, purchase_invoice_id, receipt_number, status, received_at, idempotency_key, operation_id)
    select i.tenant_id, i.id, 'RM-' || i.invoice_number, 'posted', i.date + p_llega * interval '1 day', 'RM-' || i.invoice_number, gen_random_uuid()
      from public.purchase_invoices i where i.invoice_number like 'M-%' and i.tenant_id = pg_temp.shop();
  end if;
  set local session_replication_role = origin;
end $$;
delete from public.stock_supplier_cycles where tenant_id = pg_temp.shop();
select results_eq('table plazo', $$values (30, 7)$$, 'con una sola compra no se mide nada');
select pg_temp.compras(array[75, 110, 145], 13);
select results_eq('table plazo', $$values (35, 13)$$, 'cada cuánto se le compra y cuánto demora salen de sus compras');
select pg_temp.compras(array[41, 75, 76, 110, 145]);
select results_eq('table plazo', $$values (34, 7)$$, 'dos facturas de la misma semana son un pedido, y sin recepciones la demora es de siete');
select results_eq($$select need_key, round(worth,6), suggest, topup from listado where need_key like 'camara:%' order by need_key$$,
  $$values ('camara:26:auto',0.083918,4,0),('camara:29:auto',0.800852,9,0)$$,
  'se pide para las seis semanas hasta la compra siguiente, y ordena lo que se pierde en las próximas tres');
select pg_temp.compras(array[140, 240, 340]);
select is((select every_days from plazo), 45, 'nunca se cubre más de mes y medio');
select pg_temp.compras(array[48, 56, 64, 72]);
select is((select every_days from plazo), 14, 'ni menos de dos semanas');
select public.stock_supplier_cycle_save_v1('5e7e0000-0000-4000-8000-000000000031',20,3);
select results_eq('table plazo', $$values (20, 3)$$, 'lo que decide una persona manda sobre lo medido');
select is((select count(*)::integer from public.stock_supplier_rhythm_internal('5e7e0000-0000-4000-8000-000000000002')), 0, 'cada taller mide lo suyo');
select pg_temp.compras('{}');
select public.stock_supplier_cycle_save_v1('5e7e0000-0000-4000-8000-000000000032',14,7);
select public.stock_supplier_cycle_save_v1('5e7e0000-0000-4000-8000-000000000031',14,7);
select public.stock_need_decide_v1('camara:29:auto','sometimes',11);
select is((select suggest from listado where need_key='camara:29:auto'),10,'el mínimo es piso incluso si se usa sólo a veces');
select public.stock_need_decide_v1('camara:29:auto','order',11);
select is((select suggest + topup from listado where need_key='camara:29:auto'),10,'a pedido sólo se propone hasta el mínimo que puso una persona');
select public.stock_need_decide_v1('camara:29:auto','order');
select is((select suggest + topup from listado where need_key='camara:29:auto'),0,'a pedido y sin mínimo no se propone');
select public.stock_need_decide_v1('camara:29:auto');
set local session_replication_role = replica;
update public.products set price=0 where id='5e7e0000-0000-4000-8000-000000000101';
update public.products set price=6783 where id='5e7e0000-0000-4000-8000-000000000104';
select is((select round(worth,6) from listado where need_key='camara:29:auto'),1.601703,'sin precio se usa la mediana de la familia');
update public.products set price=0 where id='5e7e0000-0000-4000-8000-000000000104';
select is((select round(worth,6) from listado where need_key='camara:29:auto'),0.800852,'sin referencia se usa uno');
update public.products set price=1 where id='5e7e0000-0000-4000-8000-000000000101';
select is((select worth from listado where need_key='camara:29:auto'),0::numeric,'una pérdida conocida no se reemplaza por la mediana');
update public.products set price=6426 where id='5e7e0000-0000-4000-8000-000000000101';
update public.products set price=4522,track_stock=false where id='5e7e0000-0000-4000-8000-000000000104';
set local session_replication_role = origin;
select public.refresh_stock_needs_internal(pg_temp.shop());
select is((select state from listado where need_key='camara:26:auto'),'unseen','si ninguna ficha cuenta stock se pregunta por el estante');
select public.stock_need_check_v1('camara:26:auto','plenty');
select is((select state from listado where need_key='camara:26:auto'),'ok','el mismo control permite anotar lo visto');
update public.company_settings set value='off' where key='stock_forecast_mode' and tenant_id=pg_temp.shop();
select ok((select not by_eye and worth is null and per_month=4.3 from listado where need_key='camara:26:auto'),
  'apagar vuelve al cálculo anterior, incluso en productos sin seguimiento');
update public.company_settings set value='on' where key='stock_forecast_mode' and tenant_id=pg_temp.shop();

-- Con ambas fichas sin saldo desde hace más de un año sólo salen 26 ceros.
-- El ingreso que devuelve stock al estante corta la prueba del agotamiento.
set local session_replication_role = replica;
delete from public.sales_invoices where tenant_id=pg_temp.shop() and invoice_number not in ('R-0','R-51');
update public.products set track_stock=true where tenant_id=pg_temp.shop();
insert into public.stock_movements (tenant_id,product_id,quantity,stock_before,stock_after,date)
values (pg_temp.shop(),'5e7e0000-0000-4000-8000-000000000101',-1,1,0,now()-interval '2 years');
select public.refresh_stock_needs_internal(pg_temp.shop());
select is((select weekly_mean from historia where need_key='camara:29:auto'),2::numeric/52,'saldo desconocido de otra ficha: se conservan los ceros');
insert into public.stock_movements (tenant_id,product_id,quantity,stock_before,stock_after,date)
values (pg_temp.shop(),'5e7e0000-0000-4000-8000-000000000102',-1,1,0,now()-interval '2 years');
select public.refresh_stock_needs_internal(pg_temp.shop());
select is((select weekly_mean from historia where need_key='camara:29:auto'),2::numeric/26,'si toda la necesidad estuvo agotada se quita hasta la mitad');
insert into public.stock_movements (tenant_id,product_id,quantity,stock_before,stock_after,date)
values (pg_temp.shop(),'5e7e0000-0000-4000-8000-000000000102',1,0,1,pg_temp.local_date(pg_temp.today()-7*50-4));
select public.refresh_stock_needs_internal(pg_temp.shop());
select is((select weekly_mean from historia where need_key='camara:29:auto'),2::numeric/52,'si vuelve en mitad de la semana no sale esa semana');
delete from public.stock_movements where tenant_id=pg_temp.shop();
delete from public.sales_invoices where tenant_id=pg_temp.shop() and invoice_number='R-51';
select public.refresh_stock_needs_internal(pg_temp.shop());
select is((select weekly_mean from historia where need_key='camara:29:auto'),1::numeric/8,'si el ERP acaba de empezar hay ocho semanas como mínimo');
set local session_replication_role = origin;

update public.stock_needs set weekly_mean=120,weekly_variance=120 where tenant_id=pg_temp.shop() and need_key='camara:29:auto';
select public.stock_need_decide_v1('camara:29:auto','always');
select is((select suggest from listado where need_key='camara:29:auto'),60,'la proyección ordinaria nunca sugiere más de sesenta unidades nuevas');
select public.stock_need_decide_v1('camara:29:auto');

-- Un salto de doce repartido en cuatro boletas y otro de diez en una sola.
-- Los dos ocurren en la misma semana. La otra venta, de hace un año,
-- permite comprobar el límite de historia y la exclusión por fechas.
set local session_replication_role = replica;
delete from public.sales_invoices where tenant_id=pg_temp.shop();
insert into public.sales_invoices (tenant_id,invoice_number,status,date,items)
select pg_temp.shop(), 'E-'||i, 'paid', pg_temp.local_date(pg_temp.today()-343),
       jsonb_build_array(jsonb_build_object('product_id','5e7e0000-0000-4000-8000-000000000101','quantity',2),
                         jsonb_build_object('product_id','5e7e0000-0000-4000-8000-000000000102','quantity',1))
from generate_series(1,4) i;
insert into public.sales_invoices (tenant_id,invoice_number,status,date,items) values
  (pg_temp.shop(),'E-5','paid',pg_temp.local_date(pg_temp.today()-343),'[{"product_id":"5e7e0000-0000-4000-8000-000000000104","quantity":10}]'),
  (pg_temp.shop(),'E-6','paid',pg_temp.local_date(pg_temp.today()-370),'[]');
set local session_replication_role = origin;
select public.refresh_stock_needs_internal(pg_temp.shop());
select public.stock_need_decide_v1('camara:26:auto','always');
select results_eq($$select need_key,units,receipts from public.stock_event_candidates_internal(pg_temp.shop())$$,
  $$values ('camara:29:auto',12::numeric,4)$$,'dos líneas de una venta cuentan una vez, diez unidades en una boleta no son evento');
select is((public.stock_events_v1()#>>'{candidates,0,receipts}')::int,4,'el equipo ve la semana sin explicar');
select is((select weekly_mean from historia where need_key='camara:29:auto'),12::numeric/52,'sospechar no modifica el ritmo');
select is((select round(weekly_variance,6) from historia where need_key='camara:29:auto'),round(144::numeric/52,6),'varianza muestral con ceros');
create temp table fiesta as select (public.stock_event_save_v1('Vuelta de prueba',pg_temp.today()-343,
  pg_temp.today()-343,pg_temp.today()-342,true,'Calendario de prueba')->>'id')::uuid id;
select is((select weekly_mean from historia where need_key='camara:29:auto'),0::numeric,'sale la semana completa de cada extremo de la ventana');
select is((select count(*)::int from historia n cross join lateral jsonb_array_elements(n.week_history) w
  where need_key='camara:29:auto' and w ? 'event'),2,'dos semanas tocadas aunque el evento dure dos días');
select is((select (event_history->0->>'qualifies')::boolean from historia where need_key='camara:26:auto'),false,
  'ni un evento con nombre atribuye diez unidades en una sola boleta');
select is((select (event_history->0->>'receipts')::int from historia where need_key='camara:29:auto'),4,'boletas distintas en la ventana exacta');
select is(jsonb_array_length(public.stock_events_v1()->'candidates'),0,'el evento ya explica la semana');
-- El asistente lee por qué no se pide lo que se vendió en una fecha (20261220121000).
select ok(exists (select from jsonb_array_elements(public.assistant_list_stock_needs_v1('cámara 29','all',20)->'items') i
  where i->>'detail' like '%sólo se vende en Vuelta de prueba%'),'lo que se vende sólo en el evento lo dice');
set local session_replication_role = replica;
update public.stock_needs set weekly_mean=0.2,raw_weekly_mean=0.5 where tenant_id=pg_temp.shop() and need_key='camara:29:auto';
update public.products set stock_quantity=3,inventory_qty=3 where id in ('5e7e0000-0000-4000-8000-000000000101','5e7e0000-0000-4000-8000-000000000102');
select ok(exists (select from jsonb_array_elements(public.assistant_list_stock_needs_v1('cámara 29','all',20)->'items') i
  where i->>'detail' like 'quedan 6 entre 2 modelos%se van 0,87 al mes (2,17 contando Vuelta de prueba)%'),'el total entre modelos y el ritmo con y sin el evento');
update public.products set stock_quantity=1,inventory_qty=1 where id='5e7e0000-0000-4000-8000-000000000101';
update public.products set stock_quantity=-2,inventory_qty=-2 where id='5e7e0000-0000-4000-8000-000000000102';
set local session_replication_role = origin;
select public.refresh_stock_needs_internal(pg_temp.shop());
select ok((public.stock_need_detail_v1('camara:29:auto')->>'raw_per_month')::numeric > 0,
          'sigue visible el ritmo si se incluye el evento');
select results_eq($$select need_key,units,due from public.stock_event_orders_internal(pg_temp.shop())$$,
  $$values ('camara:29:auto',11,true)$$,'doce de más, queda una. No se replica el pico de la otra ficha');
select is((select suggest from listado where need_key='camara:29:auto'),11,'se anticipa a la próxima vuelta aunque el ritmo normal sea cero');
select is((public.stock_need_detail_v1('camara:29:auto')#>>'{events,0,units}')::int,11,'el detalle explica la misma cantidad');
select is(public.stock_event_gap_internal(10,14,1,5),7,'antes de la ventana se gastan dos y quedan tres de las cinco');
-- La excepción pertenece al año de la edición, aunque su venta cruce Año Nuevo.
create function pg_temp.next_day() returns date language sql stable as $$
  select (pg_temp.today()-343 + interval '1 year')::date
$$;
create temp table excepcion as select (public.stock_event_save_v1('Vuelta de prueba',pg_temp.next_day(),
  pg_temp.today()+28,pg_temp.today()+28,false,'Fecha de prueba')->>'id')::uuid id;
select is((select count(*)::int from public.stock_event_orders_internal(pg_temp.shop())),1,'la excepción por año reemplaza a la recurrente');
select is((select suggest from listado where need_key='camara:29:auto'),0,'si faltan exactamente catorce días para pedir, se espera');
select public.stock_event_save_v1('Vuelta de prueba',pg_temp.next_day(),pg_temp.today()+27,
  pg_temp.today()+27,false,'Corrección de prueba',(select id from excepcion));
select is((select suggest from listado where need_key='camara:29:auto'),11,'corregir un día adelanta el pedido al ciclo actual');
select public.stock_supplier_cycle_save_v1('5e7e0000-0000-4000-8000-000000000031',14,(pg_temp.next_day()-pg_temp.today())+1);
select is((select suggest from listado where need_key='camara:29:auto') || '/' ||
          (select count(*) from public.stock_event_orders_internal(pg_temp.shop())) || '/' ||
          jsonb_array_length(public.stock_need_detail_v1('camara:29:auto')->'events'),'0/0/0','lo que llegaría después del día no se pide por el evento');
select public.stock_supplier_cycle_save_v1('5e7e0000-0000-4000-8000-000000000031',14,7);
select public.stock_need_decide_v1('camara:29:auto','order');
select is((select suggest + topup from listado where need_key='camara:29:auto'),0,'ni el evento salta la elección a pedido');
select public.stock_need_decide_v1('camara:29:auto');
select pg_temp.soy('5e7e0000-0000-4000-8000-000000000093');
select is(public.stock_events_v1()->'events','[]'::jsonb,'otro taller no ve el calendario');
select throws_ok($$select public.stock_event_dismiss_v1((select id from fiesta))$$,'22023','stock_event_unknown','ni descarta eventos ajenos');
select throws_ok($$select public.stock_event_save_v1('Ajeno',current_date,current_date,current_date,false,'Prueba',(select id from fiesta))$$,
  '22023','stock_event_unknown','ni los cambia');
select throws_ok($$select public.stock_supplier_cycle_save_v1('5e7e0000-0000-4000-8000-000000000031',1,1)$$,
  '22023','stock_supplier_unknown','ni cambia plazos de otro taller');
select throws_ok($$select public.stock_need_detail_v1('camara:29:auto')$$,'22023','stock_need_unknown','ni ve sus fichas');
select pg_temp.soy('5e7e0000-0000-4000-8000-000000000091');
select public.stock_event_dismiss_v1((select id from excepcion));
select is((select suggest from listado where need_key='camara:29:auto'),0,'descartar la excepción anula esa edición');
select public.stock_event_dismiss_v1((select id from fiesta));
select is((select weekly_mean from historia where need_key='camara:29:auto'),12::numeric/52,'al descartar la serie vuelve el ritmo con esa semana');

select ok((public.assistant_list_stock_needs_v1(null,'all',1) #>> '{stockCalendar,unexplainedCount}')::int >= 1,
  'la semana sin explicar se entrega al asistente sin depender de la página');
select lives_ok($$select public.stock_event_save_v1('Vuelta de prueba',pg_temp.next_day(),pg_temp.next_day()-7,
  pg_temp.next_day()-1,false,'Calendario de prueba')$$,'las ventas pueden terminar antes del evento y se puede reponer una fecha descartada');
select public.stock_need_decide_v1('camara:29:auto','always',2);
select public.stock_need_decide_v1('camara:26:auto','always',6);
select is((select count(*)::int from listado where suggest > 0),2,'hay dos prioridades distintas que comparar en Hoy y en el asistente');

-- Una semana atípica da pie a preguntar. Ni la búsqueda ni el borrador
-- cambian las ventas que se usan como ritmo, sólo el sí del operador.
select pg_temp.soy('5e7e0000-0000-4000-8000-000000000091');
select is((select risk || '/' || policy_decision || '/' || max_result_count
  from assistant_runtime.assistant_tool_receipt_contract_internal_v1('prepare_stock_event')),
  'draft/approval_required/1', 'la propuesta del evento admite un solo recibo por llamada');
select is((select string_agg(r, ',') from unnest(array['anon','authenticated','service_role']) r
  where has_function_privilege(r, 'public.assistant_prepare_stock_event_v1(text,date,date,date,boolean,text,uuid,integer,text,text)', 'execute')),
  'authenticated','sólo la sesión de la persona puede preparar el evento');
create temp table event_ai(what text primary key, payload jsonb) on commit drop;
grant insert,select on event_ai to authenticated;
set local role authenticated;
insert into event_ai values ('who', public.assistant_get_authority_v1());
reset role;

insert into public.assistant_threads (
  id, tenant_id, actor_user_id, authority_role, authority_fingerprint
) values ('5e7e0000-0000-4000-8000-000000000801', '5e7e0000-0000-4000-8000-000000000001',
  '5e7e0000-0000-4000-8000-000000000091', 'admin',
  (select payload->>'authorityFingerprint' from event_ai where what = 'who'));
insert into public.assistant_runs (
  id, tenant_id, actor_user_id, thread_id, run_no, client_request_id,
  request_hash, model_role, status, authority_role, authority_fingerprint,
  turn_budget, provider_attempt_budget, tool_call_budget, max_output_tokens
) values ('5e7e0000-0000-4000-8000-000000000811', '5e7e0000-0000-4000-8000-000000000001',
  '5e7e0000-0000-4000-8000-000000000091', '5e7e0000-0000-4000-8000-000000000801', 1,
  '5e7e0000-0000-4000-8000-000000000821', repeat('1', 64), 'deep', 'running', 'admin',
  (select payload->>'authorityFingerprint' from event_ai where what = 'who'), 5, 12, 8, 2048);
insert into public.assistant_provider_attempts (
  id, tenant_id, actor_user_id, run_id, attempt_no, provider, model,
  model_role, status, finish_reason, provider_request_hash, response_hash,
  started_at, completed_at
) values ('5e7e0000-0000-4000-8000-000000000831', '5e7e0000-0000-4000-8000-000000000001',
  '5e7e0000-0000-4000-8000-000000000091', '5e7e0000-0000-4000-8000-000000000811', 1,
  'anthropic', 'claude-test', 'deep', 'succeeded', 'tool_calls',
  repeat('3', 64), repeat('4', 64), now(), now());

set local role authenticated;
insert into event_ai select draft, public.assistant_prepare_stock_event_v1(
  'Paseo de prueba', current_date + 4, current_date + 2, current_date + 4, false, 'Equipo del taller',
  '5e7e0000-0000-4000-8000-000000000811',1, repeat(code,64), repeat('d',64))
from (values ('draft','a'), ('retry','a'), ('discard','b')) t(draft,code);
select throws_ok($$select public.assistant_prepare_stock_event_v1(
  'Paseo de prueba', current_date + 4, current_date + 3, current_date + 2, false, 'Equipo del taller',
  '5e7e0000-0000-4000-8000-000000000811',1, repeat('c',64), repeat('d',64))$$, '22023', null,
  'el final de las ventas no puede preceder al inicio');
select throws_ok($$select public.assistant_apply_approval_v2(
  (select (payload #>> '{items,0,approvalId}')::uuid from event_ai where what = 'draft'),
  'approve', '5e7e0000-0000-4000-8000-000000000851')$$,'42501',null,'el modelo no puede aprobar durante la corrida');
reset role;
select is((select payload #> '{items,0}' from event_ai where what = 'draft'),
          (select payload #> '{items,0}' from event_ai where what = 'retry'),
  'el mismo intento prepara una sola tarjeta');
select ok(public.assistant_cards_valid_v1(jsonb_build_array(jsonb_build_object(
  'kind','stock_event_preview','destination','stock_needs','title',item->>'name','chips','[]'::jsonb,
  'approvalRef',jsonb_build_object('action',item->>'action','id',item->>'approvalId',
                                   'expiresAt',item->>'expiresAt','state',item->>'state')))),
  'la tarjeta del evento se puede guardar con su aprobación')
from (select payload #> '{items,0}' as item from event_ai where what = 'draft') draft;
update public.assistant_runs set status = 'succeeded', completed_at = now()
where id = '5e7e0000-0000-4000-8000-000000000811';
select pg_temp.soy('5e7e0000-0000-4000-8000-000000000093');
set local role authenticated;
select throws_ok($$select public.assistant_apply_approval_v2(
  (select (payload #>> '{items,0,approvalId}')::uuid from event_ai where what = 'draft'),
  'approve', '5e7e0000-0000-4000-8000-000000000851')$$, '42501', null,
  'otro taller no puede confirmar la propuesta');
reset role;
select pg_temp.soy('5e7e0000-0000-4000-8000-000000000091');
set local role authenticated;
select throws_ok($$select public.assistant_apply_approval_v2(
  (select (payload #>> '{items,0,approvalId}')::uuid from event_ai where what = 'draft'),
  null, '5e7e0000-0000-4000-8000-000000000851')$$, '22023', null,
  'no dar una respuesta nunca equivale a aceptar el evento');
select is(public.assistant_apply_approval_v2(
  (select (payload #>> '{items,0,approvalId}')::uuid from event_ai where what = 'discard'),
  'discard', '5e7e0000-0000-4000-8000-000000000852')->>'approvalState','discarded','descartar termina la propuesta');
reset role;
select is((select count(*)::int from public.stock_events where name = 'Paseo de prueba'), 0,
          'ni la propuesta ni su descarte anotan el evento');
set local role authenticated;
insert into event_ai select 'saved', public.assistant_apply_approval_v2(
  (select (payload #>> '{items,0,approvalId}')::uuid from event_ai where what = 'draft'),
  'approve', '5e7e0000-0000-4000-8000-000000000851');
select is(public.assistant_apply_approval_v2(
  (select (payload #>> '{items,0,approvalId}')::uuid from event_ai where what = 'draft'),
  'approve', '5e7e0000-0000-4000-8000-000000000851'), (select payload from event_ai where what = 'saved'),
  'reintentar la confirmación devuelve el mismo evento');
reset role;
select is((select payload #>> '{result,name}' from event_ai where what = 'saved'), 'Paseo de prueba',
          'el resultado confirmado contiene lo que se leyó de vuelta');
select is((select count(*)::int from public.stock_events where name = 'Paseo de prueba'
           and tenant_id = '5e7e0000-0000-4000-8000-000000000001'
           and decided_by = '5e7e0000-0000-4000-8000-000000000091'), 1, 'un evento a nombre del operador');
select is((select count(*)::int from public.assistant_tool_receipts
           where run_id = '5e7e0000-0000-4000-8000-000000000811' and tool_name = 'create_stock_event'
           and approval_used and read_back_verified), 1, 'una sola escritura comprobada');
select ok((public.assistant_list_stock_needs_v1('zzzzsinfilas', 'all', 1) #> '{stockCalendar,upcoming}')
          @> '[{"event":"Paseo de prueba"}]'::jsonb, 'el calendario también llega sin sugerencias');
select pg_temp.soy('5e7e0000-0000-4000-8000-000000000093');
select ok(not ((public.assistant_list_stock_needs_v1(null,'all',1) #> '{stockCalendar,upcoming}')
          @> '[{"event":"Paseo de prueba"}]'::jsonb), 'el calendario pertenece al taller');
select pg_temp.soy('5e7e0000-0000-4000-8000-000000000091');
with expected as (
  select jsonb_agg(jsonb_build_object('need', label, 'worth', worth)
          order by worth desc nulls last, (state = 'none') desc, per_month desc, label, need_key) rows
    from public.stock_needs_now_internal('5e7e0000-0000-4000-8000-000000000001') where suggest > 0
), actual as (
  select jsonb_agg(jsonb_build_object('need', i->'need', 'worth', i->'worth') order by ord) rows
    from jsonb_array_elements(public.assistant_list_stock_needs_v1(null,'to_order',20)->'items')
           with ordinality t(i,ord) where i->>'group' = 'falta pedir'
)
select is(actual.rows, expected.rows, 'el asistente muestra el valor y pide primero la unidad que más conviene')
from expected, actual;
-- Subía la cantidad «porque demora», y ya estaba contado (20261220123000).
select is((select count(*) from jsonb_array_elements(public.assistant_list_stock_needs_v1(null,'to_order',20)->'items') i
             join public.stock_need_position_internal(pg_temp.shop()) p on p.label = i->>'need'
            where not p.by_eye and i->>'detail' not like '%. Pedir ' || (i->>'orderUnits') || ' ya cuenta ' || p.every_days
                  || ' días hasta la compra siguiente y ' || p.lead_days || ' de demora%'), 0::bigint,
  'la cantidad dice que ya cuenta la compra siguiente y la demora de su proveedor');
-- Por qué más de lo que se va en ese tiempo (20261228130000).
select is((select string_agg(i->>'need', ', ') from jsonb_array_elements(public.assistant_list_stock_needs_v1(null,'to_order',20)->'items') i
             join public.stock_needs_now_internal(pg_temp.shop()) n on n.label = i->>'need'
             join public.stock_need_position_internal(pg_temp.shop()) p on p.need_key = n.need_key
            where not p.by_eye and round(p.m * (p.every_days + p.lead_days) / 7.0) > 1
              and n.have + n.coming + n.on_site + greatest(n.suggest, n.topup) > round(p.m * (p.every_days + p.lead_days) / 7.0)
              and i->>'detail' not like '%: en ese tiempo se van unas ' || round(p.m * (p.every_days + p.lead_days) / 7.0) || ', y lo demás es reserva%'), null,
  'y qué parte es reserva');
select ok((select bool_or(i->>'detail' like '%y lo demás es reserva%') from jsonb_array_elements(public.assistant_list_stock_needs_v1(null,'to_order',20)->'items') i), 'en algo que se pide');
select is((select count(*) from jsonb_array_elements(public.assistant_list_stock_needs_v1(null,'all',20)->'items') i
            where i->>'detail' like '%Fichas del grupo%'), 0::bigint, 'la lista entera no repite cada ficha');
select ok((select i->>'detail' ~ 'Fichas del grupo \(cuántas hay, nota de calidad y último costo\): [^;]+ \(-?[0-9]+(, [^;()]+)?\); [^;]+ \(-?[0-9]+(, [^;()]+)?\)$'
             from jsonb_array_elements(public.assistant_list_stock_needs_v1('cámara 29','all',20)->'items') i
            where i->>'need' = 'Cámara 29, válvula auto'), 'al buscar algo nombra las fichas que lo cubren, con lo que queda de cada una');
select ok((select i->>'detail' like '%. Una ficha está bajo cero en el ERP: conviene contar el estante antes de pedir.%'
             from jsonb_array_elements(public.assistant_list_stock_needs_v1('cámara 29','all',20)->'items') i
            where i->>'need' = 'Cámara 29, válvula auto'), 'con una ficha bajo cero propone contar antes de pedir (20261220141000)');
-- Sin IVA aparte lo dice en su renglón, y sólo de ese proveedor (20261228090000).
create function pg_temp.sin_iva() returns text language sql as $$
  select string_agg(distinct i->>'supplierName', ', ')
    from jsonb_array_elements(public.assistant_list_stock_needs_v1(null,'to_order',20)->'items') i
   where i->>'detail' like '%. Ese costo es lo que se paga: no lleva IVA aparte%' $$;
select is(pg_temp.sin_iva(), null, 'con IVA no se advierte nada');
savepoint sin_iva;
set local session_replication_role = replica;
update public.purchase_invoices set tax_treatment = 'no_tax'
 where tenant_id = '5e7e0000-0000-4000-8000-000000000001'
   and supplier_id = (select id from public.suppliers where tenant_id = '5e7e0000-0000-4000-8000-000000000001' and name = 'Distribuidora Norte');
set local session_replication_role = origin;
select is(pg_temp.sin_iva(), 'Distribuidora Norte', 'el asistente sabe que ese costo ya es lo que se paga');
rollback to sin_iva;
select is((select jsonb_agg(i->>'key' order by ord)
             from public.agent_today_stock_internal('5e7e0000-0000-4000-8000-000000000001',null,now()) t
            cross join lateral jsonb_array_elements(t.data->'needs') with ordinality x(i,ord) where t.kind = 'stock_buy'),
          (select jsonb_agg(need_key order by worth desc nulls last, (state = 'none') desc, per_month desc, label, need_key)
             from public.stock_needs_now_internal('5e7e0000-0000-4000-8000-000000000001') where suggest > 0),
          'Hoy sigue el mismo orden');

-- SQL va antes del gateway por la tabla de recibos. Ambas versiones
-- reciben la misma prioridad mientras conviven.
select set_config('request.headers','{}',true);
with old_gateway as (select public.assistant_list_stock_needs_v1(null,'all',20) result)
select ok(not (result ? 'stockCalendar') and jsonb_array_length(result->'items') > 0
          and not ((result #> '{items,0}') ? 'worth'), 'el gateway anterior recibe la forma que entiende')
  from old_gateway;
select set_config('request.headers','{"x-vinabike-stock-calendar":"1"}',true);
with new_gateway as (select public.assistant_list_stock_needs_v1(null,'all',20) result)
select ok(result ? 'stockCalendar' and (result #> '{items,0}') ? 'worth', 'el gateway nuevo recibe calendario y prioridad')
  from new_gateway;
-- «¿Qué le pido a X?» se contesta con el carro del equipo, no sumando lo que falta.
select set_config('request.headers','{"x-vinabike-stock-calendar":"1"}',true);
select ok(not ((public.assistant_list_stock_needs_v1(null,'all',20)->'stockCalendar') ? 'carts'),
          'el gateway que no conoce los carros no los recibe');
select set_config('request.headers','{"x-vinabike-stock-calendar":"2"}',true);
with r as (select public.assistant_list_stock_needs_v1(null,'to_order',1)->'stockCalendar' c),
     o as (select * from public.stock_orders_internal('5e7e0000-0000-4000-8000-000000000001'))
select ok((select count(*) from o) > 0 and (select (c->>'cartCount')::int from r) = (select count(*) from o)
          and not exists (select from o where not exists (
                select from r, jsonb_array_elements(c->'carts') x
                 where x->>'supplier' = o.supplier and (x->>'things')::int = o.things and (x->>'units')::int = o.units
                   and (x->>'total')::numeric is not distinct from o.payable and (x->>'soldOut')::int = o.gone)),
          'cada carro trae las cosas, las unidades y el total que se ven en Compras');
select ok(not has_function_privilege('authenticated','public.assistant_supplier_carts_internal(uuid)','execute')
          and not has_function_privilege('anon','public.assistant_supplier_carts_internal(uuid)','execute'),
          'los carros se leen por la lectura del propio taller');
select set_config('request.headers','',true);

-- Qué comparten ocho fichas, aunque algunas apenas tengan datos. La novena
-- ya se archivó y la décima es del vecino, con la misma clave de necesidad.
select ok(not exists (
  select from unnest(array['anon', 'authenticated', 'service_role']) r
   where has_function_privilege(r, 'public.stock_need_fit_internal(uuid,text)', 'execute')),
   'las fichas se leen por el detalle del propio taller');
create function pg_temp.fit_id(n integer) returns uuid language sql immutable as $$
  select ('5e7e0000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
set local session_replication_role = replica;
insert into public.spec_definitions (id, tenant_id, key, label, data_type, unit, is_compatibility_relevant, sort_order)
select pg_temp.fit_id(n), pg_temp.fit_id(1), k, l, kind, u, decisive, n
  from (values
    (601, 'fit_espesor', 'Espesor', 'number', 'mm', false),
    (602, 'fit_material', 'Material', 'multi_select', null, true),
    (603, 'fit_extra', 'Con pernos', 'boolean', null, false),
    (604, 'fit_empate', 'Terminación', 'text', null, false),
    (605, 'fit_poco', 'Largo', 'number', 'mm', true),
    (606, 'fit_filas', 'Montaje', 'json', null, false),
    (607, 'fit_fuente', 'Fuente', 'text', null, false),
    (608, 'fit_antiguo', 'Dato antiguo', 'text', null, true),
    (609, 'fit_corte', 'Corte', 'number', 'mm', true)
  ) defs(n, k, l, kind, u, decisive);
update public.spec_definitions set validation_rules =
  '{"rows_schema":{"columns":[{"key":"ancho","label":"Ancho","type":"number","unit":"mm"}]}}'
  where id = pg_temp.fit_id(606);
insert into public.spec_definition_values (id, tenant_id, spec_definition_id, code, label, sort_order)
select pg_temp.fit_id(n), pg_temp.fit_id(1), pg_temp.fit_id(602), code, label, n
  from (values (611, 'resina', 'Resina'), (612, 'metalica', 'metálica'),
               (613, 'unknown', 'Desconocido / sin confirmar')) v(n, code, label);
insert into public.spec_templates (id, tenant_id, key, name, technical_family, form_contract)
values (pg_temp.fit_id(600), pg_temp.fit_id(1), 'fit_prueba', 'Prueba de ajuste', 'tube',
  '{"roles":{"fit_antiguo":"legacy"},"semantic_roles":{"fit_espesor":"compatibility","fit_fuente":"evidence"}}');
insert into public.spec_template_fields (template_id, spec_definition_id, section_key, sort_order)
select pg_temp.fit_id(600), pg_temp.fit_id(n), 'measurement', n from generate_series(601, 609) n;
insert into public.product_categories (id, tenant_id, name, full_path, level)
values (pg_temp.fit_id(599), pg_temp.fit_id(2), 'Prueba de ajuste', 'Prueba de ajuste', 1);
insert into public.products (id, tenant_id, name, sku, category_id, spec_template_id,
                             inventory_qty, stock_quantity, price, cost, is_active, is_service, is_set)
select pg_temp.fit_id(500+n), pg_temp.fit_id(case when n=10 then 2 else 1 end),
       'Pieza ' || n, 'FIT-' || n, pg_temp.fit_id(case when n=10 then 599 else 11 end),
       case when n<>10 then pg_temp.fit_id(600) end, 1, 1, 100, 50, n<>9, false, false
  from generate_series(1, 10) n;
insert into public.stock_need_products (tenant_id, product_id, need_key)
select tenant_id, id, 'fit:prueba' from public.products
 where id between pg_temp.fit_id(501) and pg_temp.fit_id(510);

-- El orden en que se eligieron las opciones y el id local de cada fila
-- cambian entre fichas. El contenido es el mismo. «No» sí está escrito.
insert into public.spec_facts (id, tenant_id, subject_type, subject_id, spec_definition_id,
                               value_number, value_boolean, value_text, value_json)
select pg_temp.fit_id(700+10*n+k), pg_temp.fit_id(1), 'product', pg_temp.fit_id(500+n), pg_temp.fit_id(600+k),
       case when k=1 then case n when 1 then 1.80 when 2 then 1.8 when 3 then 1.80 else 2 end
            when k=5 then 12 when k=9 then case when n<=4 then 60 else 48.50 end end, case when k=3 then false end,
       case when k=4 then case when n<=4 then 'A' else 'B' end
            when k in (7,8) then 'Prueba' end,
       case when k=6 then jsonb_build_object('schema_version', 1, 'rows',
         jsonb_build_array(jsonb_build_object('id', 'r-'||n, 'values', jsonb_build_object('ancho', '28')))) end
  from generate_series(1,9) n cross join generate_series(1,9) k
 where (k in (1,2,3,6) and n<=4) or (k=1 and n=9) or (k=2 and n=7)
    or (k=4 and n between 3 and 6) or (k=5 and n<=3) or (k in (7,8) and n<=7) or (k=9 and n<=6);
insert into public.spec_fact_values (fact_id, value_id, position)
select pg_temp.fit_id(702+10*n), pg_temp.fit_id(v), pos
  from (values (1,611,0), (1,612,1), (2,612,0), (2,611,1), (3,611,0), (3,612,1),
               (4,611,0), (7,613,0)) opts(n,v,pos);
set local session_replication_role = origin;
create temp table ajuste_compra on commit drop as
  select public.stock_need_fit_internal(pg_temp.fit_id(1), 'fit:prueba') fit;
select is((select (fit->>'products')::int from ajuste_compra), 8, 'sólo fichas vigentes del taller');
select is((select fit#>'{facts,0}' from ajuste_compra),
  '{"key":"fit_espesor","label":"Espesor","value":"1,8","unit":"mm","matches":3,"written":4,"decisive":true}'::jsonb,
  'mitad escrita y tres de cuatro coinciden, con el rol que decide el ajuste en la plantilla');
select is((select fit#>'{facts,1}' from ajuste_compra),
  '{"key":"fit_material","label":"Material","value":"Resina o metálica","unit":null,"matches":3,"written":4,"decisive":true}'::jsonb,
  'un voto por conjunto de opciones y sin contar desconocidos ni confundir una opción con dos');
select is((select fit#>>'{facts,2,value}' from ajuste_compra), 'No', 'el falso explícito se conserva');
select is((select fit#>>'{facts,3,value}' from ajuste_compra), 'Ancho: 28 mm', 'la configuración se lee sin ids locales');
select is((select jsonb_array_length(fit->'facts') from ajuste_compra), 4,
  'ni el empate, ni tres fichas de ocho, ni la fuente ni los campos antiguos deciden la compra');
select is((select fit->'differs' from ajuste_compra),
  '[{"key":"fit_corte","label":"Corte","unit":"mm","readings":[{"value":"60","matches":4},{"value":"48,5","matches":2}]}]'::jsonb,
  'lo que decide y no coincide se dice con sus valores, sin lo que no decide ni lo que ya tiene mayoría');
-- El asistente lee la misma ficha en frases (20261220123000).
select is((select public.stock_need_fit_text_internal(fit) from ajuste_compra),
  'Medida que manda: espesor 1,8 mm; material Resina o metálica. También: con pernos No; montaje Ancho: 28 mm. No coinciden en corte: 60 mm (4), 48,5 mm (2)',
  'qué manda, qué comparten y en qué no coinciden');
select is(public.stock_need_fit_text_internal('{"products":2,"facts":[],"differs":[],"missing":[]}'), null, 'sin medidas no hay frase');
select ok(not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r
   where has_function_privilege(r, 'public.stock_need_fit_text_internal(jsonb)', 'execute')), 'la frase sólo la arma la base');
select is((select fit->'missing' from ajuste_compra), jsonb_build_array(
  jsonb_build_object('product_id',pg_temp.fit_id(507),'name','Pieza 7'),
  jsonb_build_object('product_id',pg_temp.fit_id(508),'name','Pieza 8')),
  'una ficha parcial conserva su dato aunque no haya consenso, las vacías y las desconocidas se identifican');
select is(public.stock_need_fit_internal(pg_temp.fit_id(2), 'fit:prueba'), jsonb_build_object(
  'products',1,'facts','[]'::jsonb,'differs','[]'::jsonb,'missing',jsonb_build_array(
    jsonb_build_object('product_id',pg_temp.fit_id(510),'name','Pieza 10'))),
  'la misma necesidad en otro taller sólo tiene su ficha vacía');
select is(public.stock_need_fit_internal(pg_temp.fit_id(1), 'fit:otra'),
          '{"products":0,"facts":[],"differs":[],"missing":[]}'::jsonb, 'sin productos no se presume ninguna medida');

select * from finish();
rollback;
