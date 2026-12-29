begin;
select no_plan();

-- Qué repuestos sirven para lo mismo (20261231200000): se separan por lo que calza, el ajuste devuelve la
-- agrupación anterior, lo nunca comprado se pide al proveedor de su ficha y el carro sigue a su producto.
-- Necesita la forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- 1. Lo nuevo es interno.
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['stock_need_internal(text, text, jsonb)', 'stock_need_before_internal(text, text, jsonb)', 'stock_need_mode_internal(uuid)',
                       'stock_lines_follow_product_internal(uuid)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')), null, 'agrupar es interno');

-- 2. Cada pieza con la que la reemplaza.
create temp table casos (o serial, familia text, nombre text, ficha jsonb, espera text) on commit drop;
insert into casos (familia, nombre, ficha, espera) values
  ('Neumáticos', 'Neumático Uno 24 x 1 3/8', '{"wheel_size":"24\""}', 'neumatico:24:delgado · Neumático 24 × 1 3/8'),
  ('Neumáticos', 'Neumático Uno 24 x 1.95', '{"wheel_size":"24\"","tire_width_mm":"49.5"}', 'neumatico:24 · Neumático 24'),
  ('Cadenas', 'Cadena 12 v T-Type Flattop', '{"chain_speeds":"12"}', 'cadena:12:t-type · Cadena de 12 v T-Type'),
  ('Cadenas', 'Cadena 12 velocidades', '{"chain_speeds":"12"}', 'cadena:12 · Cadena de 12 v'),
  ('Freewheel', 'Piñón Uno 7 v 14-28T', null, 'pinon:7 · Piñón de hilo de 7 v'),
  ('Cassette', 'Cassette 8v 11-34', '{"sprocket_count":"8","largest_cog_teeth":"34"}', 'cassette:8 · Cassette de 8 v'),
  ('Cassette', 'Cassette 8v 11-42T', '{"sprocket_count":"8","largest_cog_teeth":"42"}', 'cassette:8:grande · Cassette de 8 v, grande'),
  ('Cassette', 'Cassette 12v 10-51', '{"sprocket_count":"12","cassette_spline_standard":"Shimano Micro Spline"}', 'cassette:12:micro-spline · Cassette de 12 v Micro Spline'),
  ('Cassette', 'Cassette 12v 11-50 HG', '{"sprocket_count":"12","cassette_spline_standard":"Shimano HG"}', 'cassette:12 · Cassette de 12 v'),
  ('Cassette', 'Corona Uno One Up 10V 42T', '{"sprocket_count":"10"}', null),
  ('Desviador Trasero', 'Cambio Uno 6V p/apernar', null, 'cambio:6-7:directo · Cambio trasero de 6 y 7 v, directo'),
  ('Desviador Trasero', 'Cambio Dos 7v pata larga', null, 'cambio:6-7:directo · Cambio trasero de 6 y 7 v, directo'),
  ('Desviador Trasero', 'Cambio Tres 7v c/pata', null, 'cambio:6-7:pata · Cambio trasero de 6 y 7 v, con pata'),
  ('Desviador Trasero', 'Cambio Cuatro 7v p/apernar', '{"rear_derailleur_mount_type":"Con uña incluida"}', 'cambio:6-7:pata · Cambio trasero de 6 y 7 v, con pata'),
  ('Desviadores delanteros', 'Cambio delantero 31.8', '{"front_derailleur_tube_mm":"31.8","front_derailleur_cable_pull":"Desde abajo"}', 'cambio-delantero:31.8:abajo · Cambio delantero de 31,8 mm, tiro abajo'),
  ('Desviadores delanteros', 'Cambio delantero 31.8', '{"front_derailleur_tube_mm":"31.8","front_derailleur_cable_pull":"Doble"}', 'cambio-delantero:31.8 · Cambio delantero de 31,8 mm'),
  ('Desviadores delanteros', 'Cambio delantero 28.6 down pull', null, 'cambio-delantero:28.6:abajo · Cambio delantero de 28,6 mm, tiro abajo'),
  ('Desviadores delanteros', 'Cambio delantero sin medida', null, null),
  ('Shifters', 'Manillas Uno 3x7 set derecho', '{"shifter_position":"Derecho","shifter_indexed_positions":"7"}', 'manilla-cambio:7 · Manilla de cambio de 7 v'),
  ('Shifters', 'Mando izquierdo', null, 'manilla-cambio:izquierda · Manilla de cambio izquierda'),
  ('Pastillas', 'Patín cartridge', '{"braking_surface":"Llanta","rim_pad_stud_type":"Poste liso"}', 'patines:poste-liso · Patines de freno de poste liso'),
  ('Pastillas', 'Goma para cable de V-brake', null, null),
  ('Rotores', 'Disco 160', '{"rotor_diameter_mm_value":"160","price":"9990"}', 'disco:160 · Disco de 160 mm, económico'),
  ('Rotores', 'Disco 160', '{"rotor_diameter_mm_value":"160","price":"21990"}', 'disco:160:media · Disco de 160 mm, gama media'),
  ('Rotores', 'Disco 160 x 2.3 mm', '{"rotor_diameter_mm_value":"160","price":"9990"}', 'disco:160:2.3 · Disco de 160 mm, grosor 2,3'),
  ('Rotores', 'Disco 180', '{"rotor_diameter_mm_value":"180","price":"9990"}', 'disco:180 · Disco de 180 mm'),
  ('Rotores', 'Disco 180', '{"rotor_diameter_mm_value":"180","price":"29990"}', 'disco:180 · Disco de 180 mm'),
  ('Rotores', 'Disco 160', '{"rotor_diameter_mm_value":"160","rotor_mount_type":"Center Lock"}', 'disco:160:centerlock · Disco de 160 mm centerlock'),
  ('Herraduras', 'Herradura Uno', '{"rim_brake_family":"V-brake"}', 'herraduras · Herraduras V-brake'),
  ('Herraduras', 'Freno tiro lateral', null, 'herraduras:lateral · Herraduras de tiro lateral'),
  ('Herraduras', 'Freno U-brake BMX', null, 'herraduras:u-brake · Freno U-brake'),
  ('Herraduras', 'Resorte de herradura', null, null),
  ('Manillas', 'Manilla de freno', '{"lever_cable_pull":"Tiro corto (ruta)"}', 'manillas-freno:corto · Manillas de freno de ruta'),
  ('Manillas', 'Manilla de freno aluminio', null, 'manillas-freno · Manillas de freno'),
  ('Ejes', 'Eje delantero 5/16', null, 'eje:delantero:macizo:5-16 · Eje delantero macizo de 5/16'),
  ('Ejes', 'Eje delantero 3/8', null, 'eje:delantero:macizo · Eje delantero macizo'),
  ('Maza', 'Maza trasera hilo 36H disco', null, 'maza:trasera:hilo:36:disco · Maza trasera de hilo para disco, 36 hoyos'),
  ('Maza', 'Maza trasera con hilo 36H', null, 'maza:trasera:hilo:36 · Maza trasera de hilo sin disco, 36 hoyos'),
  ('Mazas', 'Maza trasera con hilo 36H', '{"hub_rotor_mount_present":"true"}', 'maza:trasera:hilo:36:disco · Maza trasera de hilo para disco, 36 hoyos'),
  ('Maza', 'Maza delantera 32H disco', null, 'maza:delantera:32:disco · Maza delantera para disco, 32 hoyos'),
  ('Maza', 'Maza trasera cassette 32H Boost', null, 'maza:trasera:cassette:32:12x148 · Maza trasera de cassette 12 × 148, 32 hoyos'),
  ('Motor', 'Motor sellado', '{"spindle_interface":"Cuadradillo","spindle_length_mm":"103","bb_shell_width_mm":"68"}', 'motor:68:103 · Motor cuadrado 68 × 103 mm'),
  ('Motor', 'Motor sellado', '{"spindle_interface":"Cuadradillo","spindle_length_mm":"110.5","bb_shell_width_mm":"68"}', 'motor:68:110 · Motor cuadrado 68 × 110 mm'),
  ('Juego de dirección', 'Dirección semi integrada 44', '{"headset_standard":"Semi integrado","headset_lower_shis":"ZS44/30"}', 'direccion:semi · Juego de dirección semi integrado'),
  ('Juego de dirección', 'Dirección semi integrada 44/56', null, 'direccion:semi:56 · Juego de dirección semi integrado 44/56'),
  ('Volante', 'Volante 42/34/24', null, 'volante:3 · Volante de 3 platos'),
  ('Volante', 'Volante con motor', '{"included_chainring_count":"1","crankset_construction":"Dos piezas (eje incorporado)"}', 'volante:integrado · Volante integrado'),
  ('Biela izquierda', 'Biela izquierda para eje integrado', null, 'biela-izquierda:integrada · Biela izquierda para eje integrado'),
  ('Terminales y topes', 'Terminal de funda 100pcs', null, 'tope-funda · Tope de funda'),
  ('Terminales y topes', 'Terminal de piola', null, 'terminal-piola · Terminal de piola'),
  ('Válvula Tubeless', 'Núcleo de válvula', null, 'obus-valvula · Obús de válvula'),
  ('Pedales', 'Pedal plástico 1/2', null, 'pedales:1-2 · Pedales de 1/2 pulgada'),
  ('Pedales', 'Pedal de aluminio', '{"price":"9990"}', 'pedales:aluminio · Pedales de aluminio'),
  ('Puños', 'Puños de niño', null, 'punos:nino · Puños de niño'),
  ('Lubricantes', 'Desengrasante 500 ml', null, null),
  ('Bombines', 'Bombín Uno', '{"pump_kind":"De pie"}', 'bombin:pie · Bombín de pie'),
  ('Bombines', 'Bombín Uno', '{"pump_kind":"De mano"}', 'bombin · Bombín de mano'),
  ('Candados', 'Candado U-Lock', null, 'candado:u · Candado en U'),
  ('Candados', 'Candado espiral', null, 'candado · Candado de cable');
select is((select string_agg(c.familia || ' · ' || c.nombre || ' → ' || coalesce(x.need_key || ' · ' || x.label, 'nada') || ' (esperaba ' || coalesce(c.espera, 'nada') || ')', E'\n' order by c.o)
             from casos c left join lateral public.stock_need_internal(c.familia, c.nombre, c.ficha) x on true
            where x.need_key || ' · ' || x.label is distinct from c.espera), null, 'cada pieza cae con las que la reemplazan');

-- 3. Con el ajuste, como antes.
select is((select string_agg(distinct x.need_key, ', ' order by x.need_key)
             from casos c cross join lateral public.stock_need_internal(c.familia, c.nombre, coalesce(c.ficha, '{}') || '{"groups":"before"}') x
            where c.familia in ('Herraduras', 'Manillas', 'Desviadores delanteros', 'Bombines', 'Candados')),
  'bombin, cambio-delantero, candado, herraduras, manillas-freno', 'antes iban en un solo grupo');
select is((select count(*)::integer from casos c
             left join lateral public.stock_need_internal(c.familia, c.nombre, coalesce(c.ficha, '{}') || '{"groups":"before"}') x on true
             left join lateral public.stock_need_before_internal(c.familia, c.nombre, c.ficha) b on true
            where (x.need_key, x.label) is distinct from (b.need_key, b.label)), 0, 'y es la misma función de antes');

-- 4. Un taller.
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('9a0e0000-0000-4000-8000-000000000001', 'Taller Calce', 'calce@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('9a0e0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'equipo-calce@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = '9a0e0000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('9a0e0000-0000-4000-8000-000000000091', '9a0e0000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.product_categories (id, tenant_id, name, full_path, level) values
  ('9a0e0000-0000-4000-8000-000000000011', '9a0e0000-0000-4000-8000-000000000001', 'Herraduras', 'Componentes / Frenos / Herraduras', 3),
  ('9a0e0000-0000-4000-8000-000000000012', '9a0e0000-0000-4000-8000-000000000001', 'Terminales y topes', 'Componentes / Terminales y topes', 2),
  ('9a0e0000-0000-4000-8000-000000000013', '9a0e0000-0000-4000-8000-000000000001', 'Rotores', 'Componentes / Frenos / Rotores', 3),
  ('9a0e0000-0000-4000-8000-000000000014', '9a0e0000-0000-4000-8000-000000000001', 'Servicios', 'Servicios', 1),
  ('9a0e0000-0000-4000-8000-000000000015', '9a0e0000-0000-4000-8000-000000000001', 'Bombines', 'Accesorios / Bombines', 2);
insert into public.suppliers (id, tenant_id, name, is_active) values
  ('9a0e0000-0000-4000-8000-000000000031', '9a0e0000-0000-4000-8000-000000000001', 'Distribuidora Frenos', true),
  ('9a0e0000-0000-4000-8000-000000000032', '9a0e0000-0000-4000-8000-000000000001', 'Distribuidora Cerrada', false);
insert into public.products (id, tenant_id, name, sku, category_id, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, created_at) values
  ('9a0e0000-0000-4000-8000-000000000101', '9a0e0000-0000-4000-8000-000000000001', 'Herradura V-brake Uno', 'M1', '9a0e0000-0000-4000-8000-000000000011', 0, 0, 20000, 8000, true, false, '9a0e0000-0000-4000-8000-000000000031', now() - interval '2 years'),
  ('9a0e0000-0000-4000-8000-000000000102', '9a0e0000-0000-4000-8000-000000000001', 'Freno de tiro lateral Dos', 'M2', '9a0e0000-0000-4000-8000-000000000011', 6, 6, 12000, 5000, true, false, null, now() - interval '2 years'),
  ('9a0e0000-0000-4000-8000-000000000103', '9a0e0000-0000-4000-8000-000000000001', 'Terminal de funda 100pcs', 'T1', '9a0e0000-0000-4000-8000-000000000012', 0, 0, 100, 1500, true, false, '9a0e0000-0000-4000-8000-000000000031', now() - interval '2 years'),
  ('9a0e0000-0000-4000-8000-000000000104', '9a0e0000-0000-4000-8000-000000000001', 'Terminal de piola', 'T2', '9a0e0000-0000-4000-8000-000000000012', 9, 9, 100, 20, true, false, '9a0e0000-0000-4000-8000-000000000031', now() - interval '2 years'),
  ('9a0e0000-0000-4000-8000-000000000105', '9a0e0000-0000-4000-8000-000000000001', 'Disco 160 simple', 'D1', '9a0e0000-0000-4000-8000-000000000013', 3, 3, 9990, 4000, true, false, null, now() - interval '2 years'),
  ('9a0e0000-0000-4000-8000-000000000106', '9a0e0000-0000-4000-8000-000000000001', 'Disco 160 bueno', 'D2', '9a0e0000-0000-4000-8000-000000000013', 0, 0, 21990, 9000, true, false, '9a0e0000-0000-4000-8000-000000000032', now() - interval '2 years'),
  ('9a0e0000-0000-4000-8000-000000000107', '9a0e0000-0000-4000-8000-000000000001', 'Bomba de suspensión 300 psi', 'M3', '9a0e0000-0000-4000-8000-000000000015', 0, 0, 12000, 5000, true, false, null, now() - interval '2 years'),
  ('9a0e0000-0000-4000-8000-000000000108', '9a0e0000-0000-4000-8000-000000000001', 'Fundas y piolas de cambios', 'S1', '9a0e0000-0000-4000-8000-000000000014', 0, 0, 15000, 0, true, true, null, now() - interval '2 years');
insert into public.sales_invoices (tenant_id, invoice_number, status, date, items)
select '9a0e0000-0000-4000-8000-000000000001', 'K-' || m, 'paid', now() - m * interval '30.4 days' - interval '1 day',
       jsonb_build_array(jsonb_build_object('product_id', '9a0e0000-0000-4000-8000-000000000101', 'quantity', 1),
                         jsonb_build_object('product_id', '9a0e0000-0000-4000-8000-000000000106', 'quantity', 1),
                         jsonb_build_object('product_id', '9a0e0000-0000-4000-8000-000000000105', 'quantity', 1),
                         jsonb_build_object('product_id', '9a0e0000-0000-4000-8000-000000000108', 'quantity', 1))
  from generate_series(0, 11) m;
set local session_replication_role = origin;
insert into public.company_settings (tenant_id, key, value) values ('9a0e0000-0000-4000-8000-000000000001', 'stock_need_groups', 'before');

create function pg_temp.ahora(p_key text) returns text language sql as $$
  select concat_ws(' ', have, state, suggest > 0, coalesce(buy->>'supplier', 'sin proveedor'))
    from public.stock_needs_now_internal('9a0e0000-0000-4000-8000-000000000001') where need_key = p_key $$;
create function pg_temp.soy(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p_user, true) $$;

-- 5. Como antes: quedan seis frenos, y ninguno es el que se vende.
select public.refresh_stock_needs_internal('9a0e0000-0000-4000-8000-000000000001');
select is(pg_temp.ahora('herraduras'), '6 ok f Distribuidora Frenos', 'antes: hay seis y no falta ninguno');
select is((select string_agg(need_key, ', ' order by need_key) from public.stock_needs where tenant_id = '9a0e0000-0000-4000-8000-000000000001'),
  'bombin, disco:160, herraduras, terminal-piola', 'cuatro grupos');
-- En el carro ya va una caja de topes, puesta por alguien, y se le pidió un freno de tiro lateral al proveedor.
set local session_replication_role = replica;
insert into public.stock_cart_lines (tenant_id, line_key, revision, kind, supplier_id, need_key, product_id, quantity, actor_id) values
  ('9a0e0000-0000-4000-8000-000000000001', 'need:terminal-piola', 3, 'need', '9a0e0000-0000-4000-8000-000000000031', 'terminal-piola', '9a0e0000-0000-4000-8000-000000000103', 2, '9a0e0000-0000-4000-8000-000000000091');
insert into public.stock_need_asks (tenant_id, supplier_id, product_id, need_key, quantity) values
  ('9a0e0000-0000-4000-8000-000000000001', '9a0e0000-0000-4000-8000-000000000031', '9a0e0000-0000-4000-8000-000000000102', 'herraduras', 1);
set local session_replication_role = origin;

-- 6. Encendida.
update public.company_settings set value = 'fit' where tenant_id = '9a0e0000-0000-4000-8000-000000000001' and key = 'stock_need_groups';
select public.refresh_stock_needs_internal('9a0e0000-0000-4000-8000-000000000001');
select is(pg_temp.ahora('herraduras'), '0 none t Distribuidora Frenos', 'la V-brake no está y se pide, a quien dice su ficha');
select is(pg_temp.ahora('herraduras:lateral'), '6 over f sin proveedor', 'de tiro lateral siguen quedando seis');
select is(pg_temp.ahora('disco:160:media'), '0 none t sin proveedor', 'un proveedor cerrado no se propone');
select is((select need_key || ' ' || coming::integer from public.stock_needs_now_internal('9a0e0000-0000-4000-8000-000000000001') where coming > 0),
  'herraduras:lateral 1', 'lo que ya se pidió cuenta para la que es');
select is((select line_key || ' · ' || need_key || ' · ' || kind || ' · ' || quantity || ' · ' || revision || ' · ' || (actor_id is not null)
             from public.stock_cart_lines where tenant_id = '9a0e0000-0000-4000-8000-000000000001' and not superseded),
  'need:tope-funda · tope-funda · need · 2 · 4 · true', 'la caja de topes sigue en el carro, en su grupo y con su autor');
select is((select used_year::integer || ' ' || (select used_year::integer from public.stock_needs where need_key = 'terminal-piola' and tenant_id = n.tenant_id)
             from public.stock_needs n where need_key = 'tope-funda' and tenant_id = '9a0e0000-0000-4000-8000-000000000001'),
  '48 12', 'cada cambio de fundas gasta topes y una punta');

-- 7. Lo comprado va antes que lo de la ficha.
set local session_replication_role = replica;
insert into public.suppliers (id, tenant_id, name) values ('9a0e0000-0000-4000-8000-000000000033', '9a0e0000-0000-4000-8000-000000000001', 'Distribuidora Real');
insert into public.products (id, tenant_id, name, sku, category_id, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, created_at) values
  ('9a0e0000-0000-4000-8000-000000000109', '9a0e0000-0000-4000-8000-000000000001', 'Herradura V-brake Roja', 'M4', '9a0e0000-0000-4000-8000-000000000011', 0, 0, 20000, 8000, true, false, '9a0e0000-0000-4000-8000-000000000031', now() - interval '2 years');
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, total, status, date, created_at, tax_treatment) values
  ('9a0e0000-0000-4000-8000-000000000041', '9a0e0000-0000-4000-8000-000000000001', '9a0e0000-0000-4000-8000-000000000033', 'R-1', 1, 'received', now() - interval '40 days', now(), 'tax_included');
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount) values
  ('9a0e0000-0000-4000-8000-000000000001', '9a0e0000-0000-4000-8000-000000000041', 1, '9a0e0000-0000-4000-8000-000000000109', 'Herradura roja', 1, 7000, 7000);
delete from public.stock_need_asks where tenant_id = '9a0e0000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
select public.refresh_stock_needs_internal('9a0e0000-0000-4000-8000-000000000001');
select is(pg_temp.ahora('herraduras'), '0 none t Distribuidora Real', 'manda a quién se le compró');

-- 8. La lista que ve el equipo.
select pg_temp.soy('9a0e0000-0000-4000-8000-000000000091');
create function pg_temp.lista() returns text language sql as $$
  select string_agg(n.value->>'key', ', ' order by n.value->>'key') from jsonb_array_elements(public.stock_needs_v1()->'needs') n $$;
select is(pg_temp.lista(), 'disco:160, disco:160:media, herraduras, herraduras:lateral, terminal-piola, tope-funda',
  'un grupo sin venta, stock ni compra no se muestra');
select lives_ok($$select public.stock_need_decide_v1('bombin:suspension', 'sometimes', 1)$$, 'si alguien le pone un mínimo');
select ok(pg_temp.lista() like '%bombin:suspension%', 'vuelve a la lista');
select is((select p.value->>'supplier' from jsonb_array_elements(public.stock_needs_v1()->'needs') n cross join lateral jsonb_array_elements(n.value->'products') p
            where p.value->>'id' = '9a0e0000-0000-4000-8000-000000000101'), 'Distribuidora Frenos', 'el que nunca se compró dice a quién pedirlo');
select ok((select bool_or(s.value->>'name' = 'Distribuidora Frenos') from jsonb_array_elements(public.stock_needs_v1()->'suppliers') s), 'y su proveedor viene con su chat');

-- 9. Dos líneas que caen en el mismo grupo: la segunda queda como ficha elegida.
set local session_replication_role = replica;
delete from public.stock_cart_lines where tenant_id = '9a0e0000-0000-4000-8000-000000000001';
insert into public.stock_cart_lines (tenant_id, line_key, revision, kind, supplier_id, need_key, product_id, quantity, actor_id) values
  ('9a0e0000-0000-4000-8000-000000000001', 'need:disco:160', 1, 'need', '9a0e0000-0000-4000-8000-000000000031', 'disco:160', '9a0e0000-0000-4000-8000-000000000105', 4, '9a0e0000-0000-4000-8000-000000000091'),
  ('9a0e0000-0000-4000-8000-000000000001', 'need:disco:160:media', 1, 'need', '9a0e0000-0000-4000-8000-000000000033', 'disco:160:media', '9a0e0000-0000-4000-8000-000000000106', 2, '9a0e0000-0000-4000-8000-000000000091');
set local session_replication_role = origin;
update public.company_settings set value = 'before' where tenant_id = '9a0e0000-0000-4000-8000-000000000001' and key = 'stock_need_groups';
select public.refresh_stock_needs_internal('9a0e0000-0000-4000-8000-000000000001');
select is((select string_agg(line_key || ' ' || need_key || ' ' || quantity, ', ' order by line_key) from public.stock_cart_lines
            where tenant_id = '9a0e0000-0000-4000-8000-000000000001' and not superseded),
  'need:disco:160 disco:160 4, product:9a0e0000-0000-4000-8000-000000000033:9a0e0000-0000-4000-8000-000000000106 disco:160 2',
  'al volver atrás no se pierde ninguna');
select is(pg_temp.ahora('herraduras'), '6 ok f Distribuidora Real', 'y la lista vuelve a decir lo de antes');

-- 10. El papel del cliente dice qué es, no su gama.
update public.company_settings set value = 'fit' where tenant_id = '9a0e0000-0000-4000-8000-000000000001' and key = 'stock_need_groups';
select public.refresh_stock_needs_internal('9a0e0000-0000-4000-8000-000000000001');
select is((select name from public.job_line_paper_name_internal('9a0e0000-0000-4000-8000-000000000001', 'product', '9a0e0000-0000-4000-8000-000000000105', 'Disco 160 simple', null)),
  'Disco de 160 mm', 'sin «económico»');

select * from finish();
rollback;
