-- 20261211233000 (y 20261211234500): apagar «Vender en la web» con stock guarda por qué
-- (stock_wrong | not_for_web), y «Stock mal contado» corrige el conteo con el
-- ajuste canónico (con su asiento) en vez de ocultar. Un conteo se aplica sólo
-- sobre el stock que la persona vio: el mismo envío dos veces no cuenta dos
-- veces. «Ocultos con stock» lee desde cuándo, por qué, Google y la última
-- venta.
--
-- Las afirmaciones van en una función de la sesión que se llama una vez:
-- en el ensayo contra producción la migración va en el marcador de abajo.
begin;

select no_plan();

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- Fixtures sin disparadores.
set local session_replication_role = replica;

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('c4710000-0000-4000-8000-000000000001', 'Taller que cuenta',
   'cuenta@example.invalid', 'America/Santiago', true),
  ('c4710000-0000-4000-8000-000000000002', 'Otro taller',
   'otro-cuenta@example.invalid', 'America/Santiago', true);

insert into public.products (
  id, tenant_id, name, website_name, sku, price, cost, tax_rate, product_type,
  is_service, purchase_treatment, track_stock, inventory_qty, stock_quantity,
  is_active, is_published, show_on_website, updated_at
) values
  -- A la venta, con 3: lo que el compañero cree mal contado.
  ('c4710000-0000-4000-8000-000000000101', 'c4710000-0000-4000-8000-000000000001',
   'HORQUILLA XCT', 'Horquilla XCT', 'C471-CNT-1', 89990, 50000, 19, 'product', false,
   'inventory', true, 3, 3, true, true, true, now() - interval '30 days'),
  -- A la venta, con 2.
  ('c4710000-0000-4000-8000-000000000102', 'c4710000-0000-4000-8000-000000000001',
   'LLANTA 29', 'Llanta 29', 'C471-CNT-2', 40000, 20000, 19, 'product', false,
   'inventory', true, 2, 2, true, true, true, now() - interval '30 days'),
  -- Ya oculto (antes del 2026-12-11: sin fecha exacta), con 1.
  ('c4710000-0000-4000-8000-000000000103', 'c4710000-0000-4000-8000-000000000001',
   'PEDALES', 'Pedales', 'C471-CNT-3', 40000, 15000, 19, 'product', false,
   'inventory', true, 1, 1, true, false, false, '2026-11-21 14:00:00+00'),
  -- Un servicio: no lleva stock.
  ('c4710000-0000-4000-8000-000000000104', 'c4710000-0000-4000-8000-000000000001',
   'Mantención', null, 'C471-CNT-4', 24990, 0, 19, 'service', true,
   'inventory', false, 0, 0, true, true, true, now() - interval '30 days'),
  -- Del otro taller.
  ('c4710000-0000-4000-8000-000000000201', 'c4710000-0000-4000-8000-000000000002',
   'AJENO', 'Ajeno', 'C471-CNT-9', 10000, 5000, 19, 'product', false,
   'inventory', true, 4, 4, true, true, true, now() - interval '30 days');

-- Google mostró la ficha de C471-CNT-2 (las mayúsculas de la URL no
-- importan) y la del otro taller no cuenta. El SKU es único en toda la base.
insert into public.web_presence_search_terms (tenant_id, day, kind, term, clicks, impressions, position) values
  ('c4710000-0000-4000-8000-000000000001', current_date - 2, 'page',
   'https://example.test/productos/llanta-29/c471-cnt-2', 1, 7, 9.5),
  ('c4710000-0000-4000-8000-000000000001', current_date - 30, 'page',
   'https://example.test/productos/llanta-29/c471-cnt-2', 5, 50, 9.5),
  ('c4710000-0000-4000-8000-000000000002', current_date - 2, 'page',
   'https://example.test/productos/llanta-29/C471-CNT-2', 9, 90, 9.5);

-- C471-CNT-3 se vendió el 4 de junio; una venta anulada después no cuenta.
insert into public.sales_invoices (id, tenant_id, invoice_number, status, items, created_at) values
  ('c4710000-0000-4000-8000-000000000301', 'c4710000-0000-4000-8000-000000000001',
   'CNT-FV-1', 'paid',
   jsonb_build_array(jsonb_build_object('product_id', 'c4710000-0000-4000-8000-000000000103', 'quantity', 1)),
   '2026-06-04 15:00:00+00'),
  ('c4710000-0000-4000-8000-000000000302', 'c4710000-0000-4000-8000-000000000001',
   'CNT-FV-2', 'cancelled',
   jsonb_build_array(jsonb_build_object('product_id', 'c4710000-0000-4000-8000-000000000103', 'quantity', 1)),
   '2026-09-01 15:00:00+00');

insert into auth.users (
  id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('c4710000-0000-4000-8000-000000000090', 'authenticated', 'authenticated',
   'cuenta-admin@example.invalid', '', now(), '{}'::jsonb,
   jsonb_build_object('tenant_id', 'c4710000-0000-4000-8000-000000000001'), now(), now()),
  ('c4710000-0000-4000-8000-000000000091', 'authenticated', 'authenticated',
   'cuenta-mecanico@example.invalid', '', now(), '{}'::jsonb,
   jsonb_build_object('tenant_id', 'c4710000-0000-4000-8000-000000000001'), now(), now());

insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c4710000-0000-4000-8000-000000000090', 'c4710000-0000-4000-8000-000000000001', 'admin', '{}'::jsonb, true),
  ('c4710000-0000-4000-8000-000000000091', 'c4710000-0000-4000-8000-000000000001', 'mechanic', '{}'::jsonb, true);

set local session_replication_role = origin;

create function pg_temp.catalog_hide_with_reason_and_count_tap()
returns setof text
language plpgsql
as $tap$
declare
  t constant uuid := 'c4710000-0000-4000-8000-000000000001';
  other constant uuid := 'c4710000-0000-4000-8000-000000000002';
  p1 constant uuid := 'c4710000-0000-4000-8000-000000000101';
  p2 constant uuid := 'c4710000-0000-4000-8000-000000000102';
  p3 constant uuid := 'c4710000-0000-4000-8000-000000000103';
  p4 constant uuid := 'c4710000-0000-4000-8000-000000000104';
  foreign_product constant uuid := 'c4710000-0000-4000-8000-000000000201';
  r jsonb;
  details jsonb;
begin
  return next ok(not has_function_privilege('anon', 'public.catalog_set_web_sale_v2(uuid,uuid[],boolean,text)', 'execute')
              and not has_function_privilege('anon', 'public.catalog_correct_stock_v1(uuid,jsonb,boolean)', 'execute')
              and not has_function_privilege('anon', 'public.catalog_hidden_details_v1(uuid)', 'execute'),
                 'nada de esto se abre al público');

  perform set_config('request.jwt.claims', jsonb_build_object(
    'sub', 'c4710000-0000-4000-8000-000000000090', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', 'c4710000-0000-4000-8000-000000000090', true);
  execute 'set local role authenticated';

  -- Ocultar con motivo.
  r := public.catalog_set_web_sale_v2(t, array[p1], false, 'stock_wrong');
  return next is((r ->> 'changed')::integer, 1, 'apagar con motivo apaga');
  return next ok((select not is_published and not show_on_website
                         and web_hidden_reason = 'stock_wrong'
                         and web_hidden_at is not null
                    from public.products where id = p1),
                 'y guarda por qué y desde cuándo, en la misma escritura');

  return next throws_ok(
    format('select public.catalog_set_web_sale_v2(%L, array[%L]::uuid[], false, %L)', t, p2, 'porque sí'),
    '22023', 'catalog_web_hidden_reason_invalid', 'un motivo que no existe no se guarda');

  r := public.catalog_set_web_sale_v2(t, array[p1, p3], false, 'not_for_web');
  return next is(r ->> 'changed', '0', 'a lo ya oculto no lo vuelve a ocultar');
  return next is(r ->> 'reasoned', '2', 'pero sí le cambia el motivo');
  return next is((select array_agg(web_hidden_reason order by sku) from public.products where id in (p1, p3)),
                 array['not_for_web', 'not_for_web'], 'los dos quedan «No se vende en la web»');
  return next ok((select web_hidden_at is null from public.products where id = p3),
                 'y el que se ocultó antes sigue sin fecha exacta');

  -- La v1 de las apps ya instaladas: igual que antes, sin motivo.
  r := public.catalog_set_web_sale_v1(t, array[p2], false);
  return next ok(not (r ? 'reasoned') and (r ->> 'changed')::integer = 1,
                 'la v1 responde lo mismo que antes');
  return next ok((select web_hidden_reason is null and web_hidden_at is not null
                    from public.products where id = p2),
                 'y oculta sin motivo, con su fecha');

  -- Volver a vender borra el motivo.
  r := public.catalog_set_web_sale_v2(t, array[p1], true, null);
  return next is((r ->> 'changed')::integer, 1, 'encender vuelve a vender');
  return next ok((select is_published and show_on_website and web_hidden_reason is null and web_hidden_at is null
                    from public.products where id = p1),
                 'y deja el producto sin motivo ni fecha');

  -- «Stock mal contado»: el conteo en vez de ocultar.
  r := public.catalog_correct_stock_v1(t,
         jsonb_build_array(jsonb_build_object('product_id', p1, 'seen', 3, 'count', 0)));
  return next is(r ->> 'adjusted', '1', 'un conteo de 0 sobre 3 ajusta');
  return next is(r ->> 'units_out', '3', 'saca 3 unidades');
  return next ok((select inventory_qty = 0 and stock_quantity = 0 and is_published and show_on_website
                    from public.products where id = p1),
                 'deja el stock en 0 y el producto sigue a la venta (agotado, en Google)');
  return next ok((select count(*) = 1 from public.stock_adjustments
                   where product_id = p1 and adjustment_origin = 'catalog_web'
                     and adjustment_type = 'count_loss' and quantity = -3
                     and stock_before = 3 and stock_after = 0),
                 'con un ajuste por conteo del catálogo');
  return next ok((select count(*) = 1 from public.journal_entries
                   where tenant_id = t
                     and description like 'Regularización por conteo [Catálogo de la tienda]%'),
                 'y su asiento, que dice de dónde vino');

  r := public.catalog_correct_stock_v1(t,
         jsonb_build_array(jsonb_build_object('product_id', p1, 'seen', 3, 'count', 0)));
  return next is(r ->> 'adjusted', '0', 'el mismo envío dos veces no cuenta dos veces');
  return next is(r -> 'moved', jsonb_build_array(p1), 'lo reporta como un stock que cambió');
  return next is((select count(*)::integer from public.stock_adjustments where product_id = p1), 1,
                 'y no hay un segundo ajuste');

  r := public.catalog_correct_stock_v1(t,
         jsonb_build_array(jsonb_build_object('product_id', p2, 'seen', 2, 'count', 5)));
  return next ok(r ->> 'units_in' = '3'
                 and (select adjustment_type = 'count_gain' and quantity = 3
                        from public.stock_adjustments where product_id = p2),
                 'contar más de lo que dice el sistema entra como hallazgo de conteo');
  return next ok((select not is_published from public.products where id = p2),
                 'sin «mostrar», el conteo no toca la venta web');

  -- Desde «Ocultos con stock»: corregir y mostrar.
  r := public.catalog_correct_stock_v1(t,
         jsonb_build_array(jsonb_build_object('product_id', p3, 'seen', 1, 'count', 1)), true);
  return next ok(r ->> 'unchanged' = '1' and r ->> 'adjusted' = '0' and r ->> 'shown' = '1',
                 'un conteo igual al sistema no ajusta, y «mostrar» lo vuelve a vender');
  return next ok((select is_published and show_on_website and web_hidden_reason is null
                    from public.products where id = p3),
                 'sin motivo pendiente');

  r := public.catalog_correct_stock_v1(t,
         jsonb_build_array(jsonb_build_object('product_id', p4, 'seen', 0, 'count', 0)));
  return next is(r -> 'not_counted', jsonb_build_array(p4), 'un servicio no se cuenta');

  return next throws_ok(
    format('select public.catalog_correct_stock_v1(%L, %L::jsonb)', t,
           jsonb_build_array(jsonb_build_object('product_id', p2, 'seen', 5, 'count', -1))),
    '22023', 'catalog_count_invalid', 'un conteo negativo no se acepta');
  return next throws_ok(
    format('select public.catalog_correct_stock_v1(%L, %L::jsonb)', t, '[]'),
    '22023', 'catalog_count_missing', 'sin líneas no hay conteo');

  -- Aislamiento entre talleres.
  return next throws_ok(
    format('select public.catalog_correct_stock_v1(%L, %L::jsonb)', t,
           jsonb_build_array(jsonb_build_object('product_id', foreign_product, 'seen', 4, 'count', 0))),
    'P0002', 'catalog_product_not_found', 'no cuenta un producto de otro taller');
  return next throws_ok(
    format('select public.catalog_correct_stock_v1(%L, %L::jsonb)', other,
           jsonb_build_array(jsonb_build_object('product_id', foreign_product, 'seen', 4, 'count', 0))),
    '42501', 'catalog_tenant_forbidden', 'ni en nombre del otro taller');
  execute 'reset role';
  return next is((select inventory_qty from public.products where id = foreign_product), 4,
                 'y el producto ajeno sigue igual');
  execute 'set local role authenticated';

  -- «Ocultos con stock».
  r := public.catalog_set_web_sale_v2(t, array[p1], false, 'stock_wrong');
  details := public.catalog_hidden_details_v1(t);
  return next ok((select (row ->> 'hidden_since_exact')::boolean and row ->> 'reason' = 'stock_wrong'
                    from jsonb_array_elements(details) row where row ->> 'id' = p1::text),
                 'la vista lee el motivo y la fecha exacta');
  return next ok((select (row ->> 'google_impressions_21d')::integer = 7
                         and (row ->> 'google_clicks_21d')::integer = 1
                    from jsonb_array_elements(details) row where row ->> 'id' = p2::text),
                 'Google de 21 días, sin lo más viejo ni lo del otro taller');
  return next ok(not exists (select 1 from jsonb_array_elements(details) row where row ->> 'id' = p3::text),
                 'lo que volvió a la venta no está');
  return next ok(not exists (select 1 from jsonb_array_elements(details) row where row ->> 'id' = foreign_product::text),
                 'ni lo del otro taller');

  execute 'reset role';
  perform set_config('app.skip_stock_adjustment_trigger', 'true', true);
  update public.products
     set is_published = false, show_on_website = false, updated_at = '2026-11-21 14:00:00+00'
   where id = p3;
  perform set_config('app.skip_stock_adjustment_trigger', '', true);
  execute 'set local role authenticated';
  details := public.catalog_hidden_details_v1(t);
  return next ok((select row ->> 'last_sale_at' is not null
                         and (row ->> 'last_sale_at')::timestamptz = '2026-06-04 15:00:00+00'::timestamptz
                    from jsonb_array_elements(details) row where row ->> 'id' = p3::text),
                 'la última venta es la pagada, no la anulada');

  -- Un mecánico cuenta, pero no cambia la venta web.
  perform set_config('request.jwt.claims', jsonb_build_object(
    'sub', 'c4710000-0000-4000-8000-000000000091', 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', 'c4710000-0000-4000-8000-000000000091', true);
  return next throws_ok(
    format('select public.catalog_set_web_sale_v2(%L, array[%L]::uuid[], false, %L)', t, p2, 'stock_wrong'),
    '42501', 'catalog_edit_forbidden', 'un mecánico no apaga la venta web');
  return next throws_ok(
    format('select public.catalog_correct_stock_v1(%L, %L::jsonb, true)', t,
           jsonb_build_array(jsonb_build_object('product_id', p2, 'seen', 5, 'count', 5))),
    '42501', 'catalog_edit_forbidden', 'ni la enciende al contar');
  r := public.catalog_correct_stock_v1(t,
         jsonb_build_array(jsonb_build_object('product_id', p2, 'seen', 5, 'count', 4)));
  return next is(r ->> 'adjusted', '1', 'pero sí corrige un conteo, como en la ficha del producto');

  -- La ficha del producto oculta al guardar y anota el motivo después
  -- (20261211234500): cualquiera del taller, sin cambiar la venta web.
  return next ok(public.catalog_note_hidden_reason_v1(t, p2, 'not_for_web'),
                 'un mecánico anota por qué quedó oculto');
  return next ok((select web_hidden_reason = 'not_for_web' and not is_published
                    from public.products where id = p2),
                 'y el producto sigue oculto, con su motivo');
  return next ok(not public.catalog_note_hidden_reason_v1(t, p4, 'stock_wrong'),
                 'a lo que está a la venta no le anota nada');
  return next ok((select web_hidden_reason is null and is_published from public.products where id = p4),
                 'ni lo oculta');
  return next throws_ok(
    format('select public.catalog_note_hidden_reason_v1(%L, %L, %L)', t, p2, 'otro'),
    '22023', 'catalog_web_hidden_reason_invalid', 'un motivo que no existe no se anota');
  return next throws_ok(
    format('select public.catalog_note_hidden_reason_v1(%L, %L, %L)', other, foreign_product, 'not_for_web'),
    '42501', 'catalog_tenant_forbidden', 'ni en el otro taller');

  execute 'reset role';
end;
$tap$;

-- @migration: en el ensayo contra producción, la migración va aquí.

select * from pg_temp.catalog_hide_with_reason_and_count_tap();

select * from finish();
rollback;
