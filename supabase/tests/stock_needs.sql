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
  ('Desviador Trasero', 'CAMBIO TOURNEY TZ 6V. P/APERNAR', null, 'Cambio trasero de 6 y 7 v, con pata'),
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

-- 3. Un taller con un año de ventas.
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
-- Doce meses: 4 cámaras 29 al mes, repartidas entre la buena, la otra marca y
-- la que se unió; 3 de 26; un cambio de piola al mes; un eje cada cuatro.
insert into public.sales_invoices (tenant_id, invoice_number, status, date, items)
select '5e7e0000-0000-4000-8000-000000000001', 'V-' || m, 'paid', now() - m * interval '30.4 days',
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
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, total, status, date, created_at) values
  ('5e7e0000-0000-4000-8000-000000000041', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000031', 'C-1', 1, 'paid', now() - interval '40 days', now()),
  ('5e7e0000-0000-4000-8000-000000000042', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000032', 'C-2', 1, 'received', now() - interval '20 days', now());
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount) values
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000041', 1, '5e7e0000-0000-4000-8000-000000000101', 'Cámara Uno', 10, 2700, 27000),
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000042', 1, '5e7e0000-0000-4000-8000-000000000102', 'Cámara Dos', 10, 2900, 29000),
  ('5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000042', 2, '5e7e0000-0000-4000-8000-000000000104', 'Cámara 26', 10, 1900, 19000);
set local session_replication_role = origin;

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
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, date, status) values
  ('5e7e0000-0000-4000-8000-000000000071', '5e7e0000-0000-4000-8000-000000000001', '5e7e0000-0000-4000-8000-000000000031', 'P-77', now() - interval '1 day', 'received');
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
select throws_ok($$select public.stock_need_check_v1('camara:29:auto', 'low')$$, '22023', 'stock_need_unknown', 'una cámara se cuenta, no se mira');
select throws_ok($$select public.stock_need_check_v1('piola:freno', 'quizás')$$, '23514', null, 'sólo hay tres respuestas');
set local session_replication_role = replica;
update public.stock_need_checks set created_at = now() - interval '40 days' where tenant_id = '5e7e0000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
select is((select state || ' ' || suggest from public.stock_needs_now_internal('5e7e0000-0000-4000-8000-000000000001') where need_key = 'piola:freno'),
  'unseen 0', 'lo que se vio hace más de un mes ya no dice nada');

-- 8. «Hoy».
select is((select string_agg(item_key || ' ' || kind || ' ' || audience || ' ' || (data->>'count'), ', ' order by kind)
             from public.agent_today_stock_internal('5e7e0000-0000-4000-8000-000000000001', null, '2026-12-16 14:00+00')),
  'stock:buy:2026-12-16 stock_buy shop 2, stock:check:2026-W51 stock_check shop 1, stock:short:2026-W51 stock_short shop 1',
  'mirar insumos, lo que se acaba y pedir: todo para el taller, donde está quien compra');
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
$pedir$Cámara 20, válvula auto | falta pedir | no queda, sólo a pedido | 3 | 0 | 2 | 18900
Cámara 29, válvula auto | falta pedir | queda 1, se van 4 al mes, alcanza para una semana | 7 | 18900 | Cámara Uno 29x1.75/2.40 A/V | Distribuidora Norte
Cámara 26, válvula auto | justo, para sumar de paso | quedan 5, se van 3 al mes, alcanza para 7 semanas | 1 | 1900 | Cámara 26 X 1.50/2.20 V/AUTO | Distribuidora Sur$pedir$,
  'lo que falta pedir, con el total en la primera');
select is(pg_temp.dice('cámaras 29', 'all'),
  'Cámara 29, válvula auto | falta pedir | queda 1, se van 4 al mes, alcanza para una semana | 7 | 18900 | Cámara Uno 29x1.75/2.40 A/V | Distribuidora Norte | 1 | 18900',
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

select * from finish();
rollback;
