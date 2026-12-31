begin;
select no_plan();
set local client_min_messages = error;

-- Las fotos que le faltan a la tienda las saca quien está en el local (20261231610000). Necesita la forma de
-- producción: scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('f0700000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.a() returns uuid language sql immutable as $$ select pg_temp.id(1) $$;
create function pg_temp.be(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true) $$;
create function pg_temp.at(p_file text, p_copy text default 'main', p_shop uuid default pg_temp.a()) returns text language sql immutable as
$$ select 'https://ejemplo.invalid/storage/v1/object/public/vinabike-assets/inventory/products/' || p_copy || '/' || p_shop || '/' || p_file $$;
select pg_temp.be(null);
set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Foto', 'foto@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-foto@example.invalid', 'America/Santiago', true);
insert into public.website_settings (tenant_id, key, value) values
  (pg_temp.id(1), 'product_visibility_require_image', 'true'), (pg_temp.id(2), 'product_visibility_require_image', 'true');
insert into public.employees (id, tenant_id, first_name, last_name, status) values
  (pg_temp.id(41), pg_temp.a(), 'Del', 'Mesón', 'active'), (pg_temp.id(42), pg_temp.a(), 'Del', 'Taller', 'active');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-foto@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(91, 96) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.id(91), pg_temp.a(), 'cashier', '{}', true, pg_temp.id(41)),
  (pg_temp.id(92), pg_temp.a(), 'admin', '{}', true, null),
  (pg_temp.id(93), pg_temp.a(), 'mechanic', '{}', true, pg_temp.id(42)),
  (pg_temp.id(94), pg_temp.id(2), 'admin', '{}', true, null),
  (pg_temp.id(95), pg_temp.a(), 'admin', '{}', true, null);
insert into public.company_settings (tenant_id, key, value) values (pg_temp.a(), 'agent_today_owner', pg_temp.id(92)::text);
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status)
select pg_temp.a(), pg_temp.id(e), now() - interval '3 days', now() - interval '3 days' + interval '8 hours', 'completed' from unnest(array[41, 42]) e;
insert into public.product_categories (id, tenant_id, name, full_path, level, is_active, show_on_website) values
  (pg_temp.id(31), pg_temp.a(), 'Cámaras', 'Componentes / Ruedas / Cámaras', 2, true, true),
  (pg_temp.id(32), pg_temp.a(), 'Volantes', 'Componentes / Transmisión / Volantes', 2, true, true);
insert into public.products (id, tenant_id, category_id, name, sku, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock, is_set,
                             is_active, is_published, show_on_website, inventory_qty, stock_quantity, image_url, website_image_url, updated_at)
select pg_temp.id(100 + x.n), x.shop, x.shelf, x.name, 'FOTO-' || x.n, x.price, x.cost, 19, 'product', 'inventory', false, true, false,
       true, x.web, x.web, x.stock, x.stock, x.photo, x.site, now() - interval '1 year'
  from (values
    (1, pg_temp.a(), pg_temp.id(31), 'Cámara que se vende', 5500, 2000, true, 3, null, null),
    (2, pg_temp.a(), pg_temp.id(32), E'Volante de prueba\n  C/U', 36000, 10000, true, 1, null, null),
    (3, pg_temp.a(), pg_temp.id(32), 'Disco caro', 90000, 30000, true, 1, null, null),
    (4, pg_temp.a(), pg_temp.id(32), 'Campanilla', 5000, 1000, true, 4, '  ', null),
    (5, pg_temp.a(), pg_temp.id(32), 'Con foto', 90000, 1000, true, 4, 'https://ejemplo.invalid/5.jpg', null),
    (6, pg_temp.a(), pg_temp.id(32), 'Agotado', 90000, 1000, true, 0, null, null),
    -- En otro estante: fuera de la web y sin contar ya es algo que «Contar la bodega» mira.
    (7, pg_temp.a(), pg_temp.id(31), 'Fuera de la web', 90000, 1000, false, 4, null, null),
    (8, pg_temp.a(), pg_temp.id(32), 'Bajo su costo', 4000, 5000, true, 4, null, null),
    (9, pg_temp.a(), pg_temp.id(32), 'Con foto del sitio', 90000, 1000, true, 4, null, 'https://ejemplo.invalid/9.jpg'),
    (10, pg_temp.id(2), null, 'Del vecino', 90000, 1000, true, 4, null, null)
  ) as x(n, shop, shelf, name, price, cost, web, stock, photo, site);
insert into public.stock_movements (tenant_id, product_id, quantity, type, movement_type, date, created_at, reference) values
  (pg_temp.a(), pg_temp.id(101), -16, 'OUT', 'sale', now(), now() - interval '20 days', 'prueba'),
  (pg_temp.a(), pg_temp.id(102), -2, 'OUT', 'sales_invoice', now(), now() - interval '20 days', 'prueba'),
  -- Hace más de un año, o una cuenta de bodega: no son ventas de ahora.
  (pg_temp.a(), pg_temp.id(104), -90, 'OUT', 'sale', now(), now() - interval '400 days', 'prueba'),
  (pg_temp.a(), pg_temp.id(104), -90, 'OUT', 'count_loss', now(), now() - interval '20 days', 'prueba');
set local session_replication_role = origin;

create function pg_temp.lista(p_shop uuid default pg_temp.a()) returns text language sql as $$
  select string_agg(w.name, ' > ' order by w.n) from public.store_photos_waiting_internal(p_shop, now()) w $$;
create function pg_temp.hoy(p_user integer, p_at timestamptz default now(), p_shop uuid default pg_temp.a()) returns text language sql as $$
  select coalesce((t->'photos'->>'left') || ' de ' || (t->'photos'->>'waiting'), t::text) from public.store_photos_today_internal(p_shop, pg_temp.id(p_user), p_at) t $$;
create function pg_temp.pagina(p_user integer, p_more boolean default false) returns jsonb language plpgsql as $$
begin
  perform pg_temp.be(pg_temp.id(p_user));
  return public.store_photos_v1(p_more);
end $$;
create function pg_temp.nombres(p_list jsonb) returns text language sql as $$
  select string_agg(row->>'name', ' > ' order by n) from jsonb_array_elements(p_list) with ordinality r(row, n) $$;
create function pg_temp.pone(p_user integer, p_product integer, p_file text, p_replaces text default null) returns jsonb language plpgsql as $$
begin
  perform pg_temp.be(pg_temp.id(p_user));
  return public.store_photo_save_v1(pg_temp.id(p_product), pg_temp.at(p_file), pg_temp.at(p_file, 'optimized'), '{"ah": "1"}', p_replaces);
end $$;
create function pg_temp.no_esta(p_user integer, p_product integer, p_missing boolean default true) returns jsonb language plpgsql as $$
begin
  perform pg_temp.be(pg_temp.id(p_user));
  return public.store_photo_missing_v1(pg_temp.id(p_product), p_missing);
end $$;

-- 1. Cuáles.
select is(pg_temp.lista(), 'Cámara que se vende > Volante de prueba C/U > Disco caro > Campanilla',
  'lo que sólo le falta la foto: primero lo que se vende, después lo que más vale');
select is(pg_temp.lista(pg_temp.id(2)), 'Del vecino', 'cada taller, lo suyo');

-- 2. De a pocas, en «Hoy».
select is(pg_temp.hoy(91), '{}', 'sin interruptor, «Hoy» no dice nada');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.a(), 'store_photos_daily', 'tres');
select is(pg_temp.hoy(91), '{}', 'un valor que no es un número es apagado');
update public.company_settings set value = '0' where tenant_id = pg_temp.a() and key = 'store_photos_daily';
select is(pg_temp.hoy(91), '{}', 'cero, también');
update public.company_settings set value = '40' where tenant_id = pg_temp.a() and key = 'store_photos_daily';
select is(public.store_photos_daily_internal(pg_temp.a()), 10, 'nunca más de diez');
update public.company_settings set value = ' 3 ' where tenant_id = pg_temp.a() and key = 'store_photos_daily';
select is(pg_temp.hoy(91), '3 de 4', 'tres por día a quien atiende');
select is(pg_temp.hoy(93), '3 de 4', 'y a quien está en el taller');
select is(pg_temp.hoy(92), '{}', 'a quien manda y no está, no');
select is(pg_temp.hoy(95), '{}', 'a quien nunca marcó, tampoco');
select is(pg_temp.hoy(94), '{}', 'a alguien de otro taller, nunca');
select pg_temp.be(pg_temp.id(91));
select is(public.agent_today_v1()->'photos', '{"left": 3, "waiting": 4}'::jsonb, '«Hoy» lo trae aparte de la lista');
select is((select count(*)::integer from jsonb_array_elements(public.agent_today_v1()->'items') i where i.value::text like '%foto%'), 0, 'no es una fila: no pesa ni se reparte');
select pg_temp.be(pg_temp.id(92));
select ok(not public.agent_today_v1() ? 'photos', 'a quien manda no se las pide');

-- 3. La página.
select is(pg_temp.nombres(pg_temp.pagina(91)->'items'), 'Cámara que se vende > Volante de prueba C/U > Disco caro', 'muestra las tres que tocan');
select is(pg_temp.pagina(91)#>'{items,0}', jsonb_build_object('id', pg_temp.id(101), 'name', 'Cámara que se vende', 'sku', 'FOTO-1', 'stock', 3, 'price', 5500),
  'con lo que ayuda a encontrarla');
select is(pg_temp.pagina(91)->'waiting', '4'::jsonb, 'y cuántas quedan');
select is(pg_temp.pagina(91)->'shop', 'false'::jsonb, 'las del local no se le ofrecen al equipo');
select is(pg_temp.pagina(92)->'shop', 'true'::jsonb, 'a quien manda, sí');
select is(pg_temp.nombres(pg_temp.pagina(94)->'items'), 'Del vecino', 'otro taller ve lo suyo, aunque no tenga el interruptor');

-- 4. Puesta.
select is(pg_temp.pone(91, 101, 'a1.jpg'), jsonb_build_object('id', pg_temp.id(101), 'saved', true, 'state', 'venta', 'image', pg_temp.at('a1.jpg', 'optimized')),
  'queda puesta y ya se vende');
select results_eq($$select image_url, image_url_optimized, image_fingerprint, updated_at > now() - interval '1 minute' from public.products where id = pg_temp.id(101)$$,
  $$select pg_temp.at('a1.jpg'), pg_temp.at('a1.jpg', 'optimized'), '{"ah": "1"}'::jsonb, true$$, 'con su copia liviana y su huella, y los demás equipos se enteran');
select results_eq($$select outcome, image_url, taken_by from public.store_photo_takes where product_id = pg_temp.id(101)$$,
  $$select 'photo'::text, pg_temp.at('a1.jpg'), pg_temp.id(91)$$, 'queda quién la sacó');
select is(pg_temp.hoy(91), '2 de 3', 'quedan dos por hoy');
select is(pg_temp.pone(91, 101, 'a1.jpg')->'saved', 'true'::jsonb, 'el mismo envío dos veces no falla');
select is((select count(*)::integer from public.store_photo_takes where product_id = pg_temp.id(101)), 1, 'ni cuenta dos veces');
select is(pg_temp.pone(93, 101, 'b1.jpg'), jsonb_build_object('id', pg_temp.id(101), 'saved', false, 'image', pg_temp.at('a1.jpg', 'optimized')),
  'otra persona con la lista vieja no la pisa, y ve la que quedó');
select is(pg_temp.pone(93, 101, 'b1.jpg', pg_temp.at('otra.jpg'))->'saved', 'false'::jsonb, 'ni diciendo que reemplaza una que ya no está');
select is(pg_temp.pone(93, 101, 'b2.jpg', pg_temp.at('a1.jpg', 'optimized'))->'saved', 'true'::jsonb, 'repetir la que está viendo, sí');
select results_eq($$select t.image_url, t.taken_by, p.image_url from public.store_photo_takes t join public.products p on p.id = t.product_id where t.product_id = pg_temp.id(101)$$,
  $$select pg_temp.at('b2.jpg'), pg_temp.id(93), pg_temp.at('b2.jpg')$$, 'y sigue siendo una');
select is(pg_temp.pone(91, 105, 'c1.jpg', 'https://ejemplo.invalid/5.jpg')->'saved', 'false'::jsonb, 'la foto que ya tenía no se cambia por aquí');
select is(pg_temp.pone(91, 109, 'c1.jpg')->'saved', 'false'::jsonb, 'tampoco la del sitio');
update public.store_photo_takes set taken_at = now() - interval '2 days' where product_id = pg_temp.id(101);
select is(pg_temp.pone(91, 101, 'b3.jpg', pg_temp.at('b2.jpg'))->'saved', 'false'::jsonb, 'la de otro día se cambia en su ficha');
update public.store_photo_takes set taken_at = now() where product_id = pg_temp.id(101);
select throws_ok($$select pg_temp.pone(91, 110, 'c1.jpg')$$, '22023', 'store_photo_no_product', 'el producto de otro taller no existe');
select pg_temp.be(pg_temp.id(91));
select throws_ok(format($$select public.store_photo_save_v1(pg_temp.id(103), %L)$$, address), '22023', 'store_photo_bad_address', 'no entra: ' || coalesce(what, ''))
  from (values (pg_temp.at('x.jpg', 'main', pg_temp.id(2)), 'la carpeta de otro taller'), ('https://otra.invalid/x.jpg', 'otra dirección'), (null, 'ninguna'),
               (pg_temp.at('../../x.jpg'), 'una ruta que se sale'), (pg_temp.at('x.jpg?token=1'), 'una dirección con algo más')) v(address, what);
select throws_ok($$select public.store_photo_save_v1(pg_temp.id(103), pg_temp.at('x.jpg'), 'https://otra.invalid/x.jpg')$$, '22023', 'store_photo_bad_address', 'la copia liviana, igual');

-- 5. No está.
create function pg_temp.dudosos(p_group integer) returns integer language sql as $$
  select coalesce(max(g.doubtful), 0) from public.stock_count_groups_internal(pg_temp.a(), now()) g where g.group_key = 'category:' || pg_temp.id(p_group) $$;
select is(pg_temp.dudosos(32), 0, 'antes no había nada raro que contar ahí');
select is(pg_temp.no_esta(91, 102), jsonb_build_object('id', pg_temp.id(102), 'missing', true), 'no apareció');
select is(pg_temp.no_esta(93, 102)->'missing', 'true'::jsonb, 'dos veces es una');
select is((select count(*)::integer from public.store_photo_takes where product_id = pg_temp.id(102) and undone_at is null), 1, 'una sola marca');
select is(pg_temp.lista(), 'Disco caro > Campanilla', 'sale de la lista');
select is(pg_temp.hoy(91), '1 de 2', 'y cuenta como una de las de hoy');
select is(pg_temp.dudosos(32), 1, 'pasa a «Contar la bodega»');
select is(pg_temp.no_esta(91, 102, false)->'missing', 'false'::jsonb, 'se puede deshacer');
select is(pg_temp.lista(), 'Volante de prueba C/U > Disco caro > Campanilla', 'y vuelve');
select is(pg_temp.dudosos(32), 0, 'sin quedar en duda');
select pg_temp.no_esta(91, 102);
select is(pg_temp.nombres(pg_temp.pagina(91)->'items'), 'Disco caro', 'queda una por hoy');
select is((select string_agg((t->>'name') || ' ' || (t->>'outcome') || coalesce(' ' || (t->>'state'), ''), ' > ' order by n)
             from jsonb_array_elements(pg_temp.pagina(91)->'taken') with ordinality r(t, n)),
  'Cámara que se vende photo venta > Volante de prueba C/U missing', 'la página dice qué pasó con las de hoy');
select is(pg_temp.pone(91, 102, 'd1.jpg')->'saved', 'true'::jsonb, 'si aparece después, se saca igual');
select is((select string_agg(outcome, ',') from public.store_photo_takes where product_id = pg_temp.id(102) and undone_at is null), 'photo', 'y deja de estar perdida');
select pg_temp.no_esta(91, 103);
select is(pg_temp.hoy(91), '{}', 'hechas las tres, hoy no pide más');
select is(pg_temp.pagina(91)->'items', '[]'::jsonb, 'la página tampoco');
select is(pg_temp.nombres(pg_temp.pagina(91, true)->'items'), 'Campanilla', 'a menos que alguien quiera seguir');
select is(pg_temp.hoy(91, now() + interval '1 day'), '1 de 1', 'mañana, otra vez');
insert into public.stock_counts (tenant_id, product_id, group_key, seen, counted, operation_key, counted_at)
values (pg_temp.a(), pg_temp.id(103), 'category:' || pg_temp.id(32), 1, 1, 'foto-conteo', clock_timestamp());
select is(pg_temp.lista(), 'Disco caro > Campanilla', 'contada después, está: se vuelve a pedir');
select is(pg_temp.dudosos(32), 0, 'y ya no hay nada que buscar');

-- 6. Quién puede.
select pg_temp.be(pg_temp.id(96));
select throws_ok('select public.store_photos_v1()', '42501', 'store_photos_forbidden', 'una cuenta que no es del taller no entra');
select throws_ok($$select public.store_photo_save_v1(pg_temp.id(104), pg_temp.at('x.jpg'))$$, '42501', 'store_photos_forbidden', 'ni pone fotos');
select throws_ok($$select public.store_photo_missing_v1(pg_temp.id(104))$$, '42501', 'store_photos_forbidden', 'ni dice que no está');
select throws_ok($$select pg_temp.no_esta(91, 110)$$, '22023', 'store_photo_no_product', 'lo de otro taller no se marca');
select ok(not has_function_privilege('anon', f, 'execute'), 'sin sesión no se llama ' || f)
  from unnest(array['public.store_photos_v1(boolean)', 'public.store_photo_save_v1(uuid, text, text, jsonb, text)', 'public.store_photo_missing_v1(uuid, boolean)']) f;
select ok(not has_function_privilege('authenticated', f, 'execute'), 'desde la app no se llama ' || f)
  from unnest(array['public.store_photos_today_internal(uuid, uuid, timestamptz)', 'public.store_photos_waiting_internal(uuid, timestamptz)',
                    'public.store_photos_daily_internal(uuid)', 'public.store_photos_since_internal(uuid, timestamptz)']) f;
select ok(not has_table_privilege('authenticated', 'public.store_photo_takes', 'select'), 'quién sacó cada una se lee por la página');

select * from finish();
rollback;
