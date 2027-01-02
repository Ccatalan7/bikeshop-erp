-- Datos de prueba. Nada sale de esta transacción.
begin;
select no_plan();

create function pg_temp.i(n integer) returns uuid language sql immutable as $$
  select ('9f270114-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;
create function pg_temp.como(p_role text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object('role', p_role, 'tenant_id', pg_temp.i(1))::text, true);
end $$;

set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.i(1), 'Taller Prado', 'prado@example.invalid', 'America/Santiago', true),
  (pg_temp.i(2), 'Taller del Sur', 'sur@example.invalid', 'America/Santiago', true);
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  (pg_temp.i(21), pg_temp.i(1), 'AliExpress', 'https://es.aliexpress.com', true);
insert into public.product_brands (id, tenant_id, name, is_active) values
  (pg_temp.i(11), pg_temp.i(1), 'Frenox', true);
insert into public.products (id, tenant_id, name, sku, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, brand_id) values
  (pg_temp.i(31), pg_temp.i(1), 'Pastillas Frenox', 'PF-1', 0, 0, 8000, 1500, true, false, pg_temp.i(21), pg_temp.i(11));
insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, rhythm, weekly_mean, weekly_variance, raw_weekly_mean) values
  (pg_temp.i(1), 'pastillas:z1', 'Pastillas Z1', 'Frenos', false, 62, 16, 12, 'always', 1.2, 1.2, 1.2);
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id) values
  (pg_temp.i(1), pg_temp.i(31), 'pastillas:z1', 55, current_date - 90, 1500, pg_temp.i(21));
insert into public.aliexpress_finds (tenant_id, product_id, item_id, sku_id, verdict, units, reviews, sold, seen, confirmed, confirmed_at) values
  (pg_temp.i(1), pg_temp.i(31), '100', '11', 'same', 10, 74, 108, 'a', true, now());
insert into public.purchase_options (tenant_id, need_key, item_id, sku_id, fits, units, brand, product_id, grade, reviews, sold, seen, material) values
  (pg_temp.i(1), 'pastillas:z1', '100', '11', 'yes', 10, 'Frenox', pg_temp.i(31), 3.5, 74, 108, 'a', 'resina'),
  (pg_temp.i(1), 'pastillas:z1', '200', '21', 'yes', 10, 'Frenox', pg_temp.i(31), 3.5, 74, 108, 'a', 'resina');
insert into public.aliexpress_quotes (tenant_id, item_id, sku_id, packs, state, currency, price, price_has_tax, shipping,
  shipping_has_tax, stock, rating, sold, store, store_id, reviews, described, days_min, days_max, read_at, variant, title, choice) values
  (pg_temp.i(1), '100', '11', 1, 'ok', 'CLP', 15700, false, 0, true, 60, 4.9, '108', 'Cerro Azul', 'az', 74, 4.8, 2, 4, now(), '10Pairs resina', 'Pastillas Z1 metálicas', true),
  (pg_temp.i(1), '200', '21', 1, 'ok', 'CLP', 15700, false, 0, true, 60, 4.9, '108', 'Cerro Rojo', 'ro', 74, 4.8, 2, 4, now(), '10Pairs resina', 'Pastillas Z1 metálicas', false);
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.i(1), 'stock_forecast_mode', 'on'), (pg_temp.i(1), 'aliexpress_prices_mode', 'on'), (pg_temp.i(1), 'aliexpress_finds_mode', 'on'),
  (pg_temp.i(1), 'aliexpress_finds_count', 'on'), (pg_temp.i(1), 'purchase_concepts_mode', 'shadow');
insert into public.aliexpress_reads (tenant_id, asked_at) values (pg_temp.i(1), now());

-- La cotización de hoy y la propuesta posterior al pago tienen otros precios.
insert into public.aliexpress_plans (tenant_id, id, made_at, checked_at, plan) values
  (pg_temp.i(1), pg_temp.i(41), '2026-09-28 18:00+00', '2026-09-28 18:00+00', '{"picks":[]}'),
  (pg_temp.i(1), pg_temp.i(42), '2026-09-28 19:00+00', '2026-09-28 19:00+00',
   '{"picks":[{"need":"pastillas:z1","option":"100:11","packs":1},
              {"need":"pastillas:z2","option":"200:21","packs":1},
              {"need":"pastillas:z3","option":"300:31","packs":1}],
     "quotes":[{"need":"pastillas:z1","option":"100:11","packs":1,"quoted":11900,"usual":13090},
               {"need":"pastillas:z2","option":"200:21","packs":1,"quoted":9520,"usual":11900},
               {"need":"pastillas:z3","option":"300:31","packs":1,"quoted":7140,"usual":11900},
               {"need":"pastillas:z3","option":"300:32","packs":1,"quoted":11900,"usual":11900}]}'),
  (pg_temp.i(1), pg_temp.i(43), '2026-09-28 19:00:16+00', '2026-09-28 19:00:16+00', '{"picks":[]}');

-- La hora de pago incluye el desfase y el nombre de la zona. El despacho va aparte.
insert into public.aliexpress_orders (tenant_id, order_id, status, created_text, paid_text, currency, store, store_id, lines, packages, noted_at)
select pg_temp.i(1), x.orden, 'FINISH', '2026-09-29 03:00:08', '2026-09-28T12:00:15.980-07:00[America/Los_Angeles]', 'CLP',
       x.tienda, x.codigo, x.linea::jsonb, x.paquete::jsonb, now()
from (values
  ('900000010001', 'Cerro Azul', 'az',
   '[{"item_id":"100","sku_id":"11","packs":1,"variant":"10Pairs resina","title":"Pastillas Z1 metálicas","price":10000,"discount":2800,"sale":7200,"tax":1368,"shipping":500,"paid":9068}]',
   '[{"number":"az1","carrier":"AliExpress Selection Standard","last":{"at":"2026-10-07T19:00:15.980Z","text":"Delivered"},"items":[{"item_id":"100","packs":1,"variant":"10Pairs resina"}]}]'),
  ('900000020001', 'Cerro Rojo', 'ro',
   '[{"item_id":"200","sku_id":"21","packs":1,"price":10000,"discount":1000,"sale":9000,"tax":1710,"shipping":500,"paid":11210}]',
   '[{"number":"ro1","carrier":"Correo Sur","last":{"at":"2026-10-21T19:00:15.980Z","text":"Delivered"},"items":[{"item_id":"200","packs":1}]}]'),
  ('900000030001', 'Cerro Alto', 'al',
   '[{"item_id":"300","sku_id":"32","packs":1,"price":10000,"discount":1000,"sale":9000,"tax":1710,"shipping":0,"paid":10710}]',
   '[{"number":"al1","carrier":"AliExpress Selection Standard","last":{"at":"2026-10-09T19:00:15.980Z","text":"Delivered"},"items":[{"item_id":"300","packs":1}]}]'),
  ('900000040001', 'Cerro Bajo', 'ba',
   '[{"item_id":"400","sku_id":"41","packs":1,"price":10000,"discount":1000,"sale":9000,"tax":1710,"shipping":0,"paid":10710}]',
   '[{"number":"ba1","carrier":"AliExpress Selection Standard","last":{"at":"2026-10-10T19:00:15.980Z","text":"En tránsito"},"items":[{"item_id":"400","packs":1}]}]')
) x(orden, tienda, codigo, linea, paquete);
insert into public.aliexpress_orders (tenant_id, order_id, status, created_text, paid_text, currency, store, store_id, lines, packages, noted_at) values
  (pg_temp.i(1), '900000050001', 'PLACE_ORDER_SUCCESS', '2026-09-29 03:00:08', null, 'CLP', 'Cerro Rojo', 'ro',
   '[{"item_id":"500","sku_id":"51","packs":1,"price":10000,"discount":0}]', '[]', now());
set local session_replication_role = origin;
select pg_temp.como('service_role');

-- Se prueba la unión, sin suponer el formato interno de items ni otros campos obligatorios de bodega.
create temporary table facturas (id uuid, tenant_id uuid, status text, date date, items jsonb, supplier_id uuid default pg_temp.i(21), invoice_number text);
create temporary table cajas (id uuid, tenant_id uuid, purchase_invoice_id uuid, received_at timestamptz, voided_at timestamptz,
  status text not null check (status in ('posted','voided')));
create temporary table piezas (tenant_id uuid, receipt_id uuid, product_id uuid, expected_quantity numeric,
  accepted_quantity numeric, damaged_quantity numeric, rejected_quantity numeric, shortage_quantity numeric, previously_received_quantity numeric not null,
  check (accepted_quantity + damaged_quantity + rejected_quantity + shortage_quantity <= expected_quantity - previously_received_quantity));
create function pg_temp.pedidos(items jsonb) returns setof text language sql immutable as $$
  select e #>> '{}' from jsonb_array_elements(items) e where jsonb_typeof(e) = 'string'
$$;
do $$
declare
  cuerpo text := pg_get_functiondef('public.purchase_receipts_internal(uuid)'::regprocedure);
begin
  cuerpo := replace(cuerpo, 'public.purchase_invoices ', 'pg_temp.facturas ');
  cuerpo := replace(cuerpo, 'public.purchase_receipts ', 'pg_temp.cajas ');
  cuerpo := replace(cuerpo, 'public.purchase_receipt_lines ', 'pg_temp.piezas ');
  execute replace(cuerpo, 'public.aliexpress_invoice_numbers_internal(', 'pg_temp.pedidos(');
end $$;

create temporary table antes as
  select item_id, data from public.purchase_buyable_internal(pg_temp.i(1), 'pastillas:z1');
select is((select data -> 'arrived' from antes where item_id = '100'), '0'::jsonb,
  'FINISH solo no prueba que llegó todo');
select is((select data -> 'days' from antes where item_id = '100'), '[2,4]'::jsonb,
  'con dos entregas Choice se conserva la promesa');

insert into facturas (id,tenant_id,status,date,items) values
  (pg_temp.i(51), pg_temp.i(1), 'paid', '2026-09-28', '["900000010001"]'),
  (pg_temp.i(52), pg_temp.i(1), 'paid', '2026-09-28', '["900000020001"]'),
  (pg_temp.i(53), pg_temp.i(2), 'paid', '2026-09-28', '["900000030001"]');
insert into cajas values
  (pg_temp.i(61), pg_temp.i(1), pg_temp.i(51), '2026-10-08', null, 'posted'),
  (pg_temp.i(62), pg_temp.i(1), pg_temp.i(52), '2026-10-22', null, 'posted'),
  (pg_temp.i(63), pg_temp.i(2), pg_temp.i(53), '2026-10-10', null, 'posted'),
  (pg_temp.i(64), pg_temp.i(1), pg_temp.i(52), '2026-10-21', '2026-10-22', 'voided');
insert into piezas values
  (pg_temp.i(1), pg_temp.i(61), pg_temp.i(31), 10, 7, 1, 1, 1, 0),
  (pg_temp.i(1), pg_temp.i(62), pg_temp.i(31), 10, 4, 0, 0, 0, 0),
  (pg_temp.i(2), pg_temp.i(63), pg_temp.i(31), 10, 0, 0, 0, 10, 0),
  (pg_temp.i(1), pg_temp.i(64), pg_temp.i(31), 10, 0, 0, 0, 10, 0);
select is((select complete from public.purchase_results_internal(pg_temp.i(1)) where option_id = '200:21'),
  null::boolean, 'con cuatro de diez y una recepción anulada aún no se sabe');
insert into cajas values (pg_temp.i(65), pg_temp.i(1), pg_temp.i(52), '2026-10-23', null, 'posted');
insert into piezas values (pg_temp.i(1), pg_temp.i(65), pg_temp.i(31), 10, 6, 0, 0, 0, 4);

create temporary table pagadas as select * from public.purchase_results_internal(pg_temp.i(1));
select is((select count(*) from pagadas), 4::bigint, 'cuenta cada línea pagada una vez');
select is((select count(*) from pagadas where plan_id = pg_temp.i(42)), 4::bigint,
  'usa el último plan anterior al pago, con el desfase de la hora de pago');
select is((select jsonb_build_array(coupon, quoted, paid) from pagadas where option_id = '100:11'), '[0.10,11900,9520]'::jsonb,
  'más barato por la rebaja propia, sin atribuirle el cupón ni el envío');
select is((select jsonb_build_array(quoted, paid) from pagadas where option_id = '200:21'), '[9520,11900]'::jsonb,
  'más caro que la cotización guardada');
select is((select jsonb_agg(decision order by order_id) from pagadas), '["proposed","proposed","other","outside"]'::jsonb,
  'distingue la variante propuesta, otra de la ficha y una de afuera');
select is((select jsonb_build_array(proposed, proposed_quoted, quoted) from pagadas where option_id = '300:32'), '["300:31",7140,11900]'::jsonb,
  'compara la otra variante con su propio precio');
select is((select jsonb_build_array(complete, shortage, damaged, rejected) from pagadas where option_id = '100:11'),
  '[false,1,1,1]'::jsonb, 'faltó una, otra llegó dañada y se rechazó una tercera');
select is((select complete from pagadas where option_id = '200:21'), true, 'cuatro y seis completan las diez compradas aunque ambas recepciones esperaban diez');
select is((select complete from pagadas where option_id = '300:32'), null::boolean, 'la caja del otro taller no cuenta');
select is((select jsonb_agg(days order by order_id) from pagadas), '[9,23,11,null]'::jsonb,
  'se mide hasta la entrega real, sin confundir la última noticia con la entrega');

-- Las facturas de antes no anotaban todos los números: el pedido leído por la API dice a qué compra pertenece.
set local session_replication_role = replica;
insert into public.supplier_orders (id, tenant_id, supplier_id, origin, order_ref, ordered_at) values
  (pg_temp.i(81), pg_temp.i(1), pg_temp.i(21), 'mail', 'AE-Z1', '2026-09-28'),
  (pg_temp.i(82), pg_temp.i(2), pg_temp.i(21), 'mail', 'AE-Z1', '2026-09-28');
update public.aliexpress_orders set supplier_order_id = pg_temp.i(81)
 where tenant_id = pg_temp.i(1) and order_id in ('900000030001', '900000040001');
set local session_replication_role = origin;
insert into facturas (id, tenant_id, status, date, items, invoice_number) values
  (pg_temp.i(54), pg_temp.i(1), 'paid', '2026-09-28',
   jsonb_build_array(jsonb_build_object('product_id', pg_temp.i(33), 'quantity', 2), jsonb_build_object('product_id', pg_temp.i(34), 'quantity', 3)), 'AE-Z1');
insert into cajas values (pg_temp.i(66), pg_temp.i(1), pg_temp.i(54), '2026-10-11', null, 'posted');
insert into piezas values (pg_temp.i(1), pg_temp.i(66), pg_temp.i(33), 2, 2, 0, 0, 0, 0);
select is((select jsonb_agg(complete order by order_id) from public.purchase_results_internal(pg_temp.i(1)) where order_id in ('900000030001','900000040001')),
  '[null,null]'::jsonb, 'si falta ingresar una línea de la factura todavía no se sabe');
insert into piezas values (pg_temp.i(1), pg_temp.i(66), pg_temp.i(34), 3, 2, 0, 0, 1, 0);
select is((select jsonb_agg(complete order by order_id) from public.purchase_results_internal(pg_temp.i(1)) where order_id in ('900000030001','900000040001')),
  '[null,null]'::jsonb, 'si faltó algo y no se sabe en qué pedido venía, no se culpa a ninguno');
update piezas set accepted_quantity = 3, shortage_quantity = 0 where product_id = pg_temp.i(34);
select is((select jsonb_agg(jsonb_build_array(complete, shortage, damaged, rejected) order by order_id)
             from public.purchase_results_internal(pg_temp.i(1)) where order_id in ('900000030001','900000040001')),
  '[[true,0,0,0],[true,0,0,0]]'::jsonb, 'si llegó todo lo de la factura, llegaron todos sus pedidos');
delete from piezas where receipt_id = pg_temp.i(66);
delete from cajas where id = pg_temp.i(66);
delete from facturas where id = pg_temp.i(54);

set local session_replication_role = replica;
update public.aliexpress_orders set packages = jsonb_set(packages, '{0,last,text}', '"Delivered"')
 where tenant_id = pg_temp.i(1) and order_id = '900000040001';
set local session_replication_role = origin;
create temporary table despues as
  select item_id, data from public.purchase_buyable_internal(pg_temp.i(1), 'pastillas:z1');
select is((select jsonb_build_array(data -> 'arrived', data -> 'incomplete') from despues where item_id = '100'),
  '[0,1]'::jsonb, 'la tienda con una falla no gana una entrega buena');
select is((select data -> 'arrived' from despues where item_id = '200'), '1'::jsonb, 'una compra completa sí cuenta');
select ok((select (d.data ->> 'worry')::numeric > (a.data ->> 'worry')::numeric
             from despues d join antes a using (item_id) where d.item_id = '100'), 'una falla sube el riesgo de la misma tienda');
select is((select data -> 'days' from despues where item_id = '100'), '[9,12]'::jsonb, 'tres entregas Choice mandan sobre la promesa');
select is((select data -> 'days' from despues where item_id = '200'), '[2,4]'::jsonb, 'un despacho común no hereda los días de Choice');

create temporary table meses as select * from public.purchase_monthly_internal(pg_temp.i(1));
select is((select jsonb_build_array(lines, compared, round(mae), round(wape, 2), proposed_share, saved)
             from meses where month = date '2026-09-01'), '[4,3,1587,0.14,0.5,3570]'::jsonb,
  'los errores opuestos no se anulan y el ahorro sólo suma líneas comparables');
select is((select jsonb_build_array(received, shortage, damaged, rejected, unusable)
             from meses where month = date '2026-09-01'), '[2,1,1,1,3]'::jsonb,
  'cada problema va al mes del pago, aunque se reciba después');
select is((select count(*) from public.purchase_results_internal(pg_temp.i(2))), 0::bigint, 'otro taller no ve resultados');
select is((select count(*) from public.purchase_monthly_internal(pg_temp.i(2))), 0::bigint, 'tampoco ve el informe');

-- Sólo se juzgan campañas pasadas.
set local session_replication_role = replica;
delete from public.aliexpress_sales where country = 'CL';
insert into public.aliexpress_sales (country, starts_on, ends_on, name, state, off, coupons, source, seen_at) values
  ('CL', current_date + 4, current_date + 5, 'Rueda nueva', 'expected', 0.08, '[]', 'https://example.invalid/rueda', now());
select is(public.purchase_campaign_weight_internal(current_date), 0.5::numeric, 'sin historia se parte de la mitad');
insert into public.aliexpress_sales (country, starts_on, ends_on, name, state, off, coupons, source, seen_at) values
  ('CL', current_date - 15, current_date - 14, 'Rayos', 'expected', 0.08, '[]', 'https://example.invalid/rayos', now());
select is(round(public.purchase_campaign_weight_internal(current_date), 2), 0.33::numeric,
  'una campaña pasada sin confirmar baja la confianza');
select is(round((public.purchase_brief_internal(pg_temp.i(1), current_date + time '12:00') #>> '{next,weight}')::numeric, 2),
  0.33::numeric, 'la próxima fecha lleva el peso que calculó la base');
update public.aliexpress_sales set state = 'seen' where country = 'CL' and starts_on = current_date - 15;
select is(round(public.purchase_campaign_weight_internal(current_date), 2), 0.67::numeric,
  'si se confirmó la campaña, cuenta una vez a favor');
insert into public.aliexpress_sales (country, starts_on, ends_on, name, state, off, coupons, source, seen_at) values
  ('CL', current_date - 9, current_date - 8, 'Manubrios', 'expected', 0.08, '[]', 'https://example.invalid/manubrios', now());
select is(public.purchase_campaign_weight_internal(current_date), 0.5::numeric, 'una vista y una fallida pesan lo mismo');
set local session_replication_role = origin;

-- Se conserva la prueba que recibió el comprador. No hace falta un boleto de red.
insert into public.purchase_lessons (tenant_id, id, need_key, rule, says, source) values
  (pg_temp.i(1), pg_temp.i(71), 'pastillas:z1', 'says', 'La caja viene completa', 'team'),
  (pg_temp.i(2), pg_temp.i(72), 'pastillas:z1', 'says', 'Sin pernos', 'claude');

create function pg_temp.guarda(cambios jsonb, vistos jsonb default '[]', revisado boolean default true) returns boolean
language plpgsql as $$
declare
  corrida uuid := gen_random_uuid();
  b jsonb := public.purchase_brief_internal(pg_temp.i(1));
begin
  update public.aliexpress_reads set plan_run_id = corrida,
    plan_memory = coalesce(plan_memory, '{"seen":{}}'::jsonb) || jsonb_build_object('run', jsonb_build_object(
      'memory', b -> 'memory', 'results', b -> 'results',
      'options', '[{"need":"pastillas:z1","id":"100:11","units":10,"brand":"Frenox","material":"resina","title":"Pastillas Z1 metálicas","variant":"10Pairs resina"}]'::jsonb,
      'searches', '[{"need":"pastillas:z1","words":"Z1 brake pads"}]'::jsonb))
   where tenant_id = pg_temp.i(1);
  return public.save_purchase_plan(pg_temp.i(1), corrida, jsonb_build_object(
    'picks', '[]'::jsonb, 'left', '[]'::jsonb, 'offers', '[]'::jsonb, 'reviewed', revisado,
    'learned', cambios, 'alerts', '[]'::jsonb, 'seen', vistos), 'prueba', case when not revisado then 'out_of_time' end);
end $$;

create function pg_temp.cambio(accion text, texto text, leccion uuid default null,
  motivo text default '', prueba jsonb default '{"options":["100:11"],"results":[],"searches":[]}', ficha text default 'pastillas:z1')
returns jsonb language sql as $$
  select jsonb_build_object('action', accion, 'need', ficha, 'id', coalesce(leccion::text, ''), 'says', texto, 'reason', motivo, 'proof', prueba)
$$;
create function pg_temp.nuevas() returns bigint language sql as $$
  select count(*) from public.purchase_lessons
   where tenant_id = pg_temp.i(1) and source = 'claude' and retired_at is null
$$;
create temporary table pendiente as select id from public.purchase_results_internal(pg_temp.i(1)) where option_id = '100:11';
create function pg_temp.llega() returns boolean language sql as $$
  select exists (select 1 from jsonb_array_elements(public.purchase_brief_internal(pg_temp.i(1)) -> 'results') x
                  where x ->> 'id' = (select id from pendiente))
$$;

select ok(pg_temp.llega(), 'se muestra la compra pendiente de revisión');
select ok(public.purchase_brief_internal(pg_temp.i(1)) -> 'memory' @>
  jsonb_build_array(jsonb_build_object('id', pg_temp.i(71), 'source', 'team')), 'la regla del equipo conserva autor e id');
select ok(not (public.purchase_brief_internal(pg_temp.i(1)) -> 'memory' @>
  jsonb_build_array(jsonb_build_object('id', pg_temp.i(72)))), 'las lecciones de otro taller no van a la revisión');

select ok(pg_temp.guarda(jsonb_build_array(pg_temp.cambio('add', 'La variante indica resina')),
  (select jsonb_build_array(id) from pendiente), false), 'una revisión fallida conserva el plan de respaldo');
select is(pg_temp.nuevas(), 0::bigint, 'un respaldo no enseña');
select ok(pg_temp.llega(), 'una falla no da por leído el resultado');

select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.cambio('add', 'Sin pernos', prueba => '{"options":[],"results":[],"searches":[]}'),
  pg_temp.cambio('add', 'El paquete trae 110 pares'),
  pg_temp.cambio('add', 'Sin tornillos', prueba => '{"options":["999:99"],"results":[],"searches":[]}'))),
  'el plan se guarda aunque no valgan las lecciones');
select is(pg_temp.nuevas(), 0::bigint, 'no pasan una lección sin prueba, una cifra inventada ni una opción ausente');
select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.cambio('add', 'Buscar por forma', prueba => '{"options":[],"results":[],"searches":["shape"]}'),
  pg_temp.cambio('add', 'Revisar el embalaje', prueba => '{"options":[],"results":["no-existe"],"searches":[]}'),
  pg_temp.cambio('retire', '', pg_temp.i(72), 'Cambió el empaque'))), 'se descartan pruebas ajenas a esta corrida');
select is(pg_temp.nuevas(), 0::bigint, 'no basta inventar una búsqueda o un resultado');
select ok((select retired_at is null from public.purchase_lessons where id = pg_temp.i(72) and tenant_id = pg_temp.i(2)),
  'no se puede retirar una lección de otro taller');

select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.cambio('retire', '', pg_temp.i(71), 'Llegó una caja incompleta',
    jsonb_build_object('options', '[]'::jsonb, 'results', (select jsonb_build_array(id) from pendiente), 'searches', '[]'::jsonb)))),
  'se recibe una objeción a lo que dijo el equipo');
select ok((select retired_at is null and says = 'La caja viene completa' from public.purchase_lessons
            where tenant_id = pg_temp.i(1) and id = pg_temp.i(71)), 'se conserva lo que dijo el equipo');
select ok((select plan -> 'alerts' @> jsonb_build_array(jsonb_build_object('id', pg_temp.i(71)))
             from public.aliexpress_plans where tenant_id = pg_temp.i(1) and model = 'prueba' order by made_at desc limit 1),
  'el resultado contradictorio queda aparte para decidirlo');

select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.cambio('add', 'La variante 10Pairs es de resina aunque el título diga metálicas'),
  pg_temp.cambio('add', 'Buscar Z1 brake pads para encontrar la forma correcta',
    prueba => '{"options":[],"results":[],"searches":["Z1 brake pads"]}'),
  pg_temp.cambio('add', 'Revisar el empaque por daños antes de reponer',
    prueba => jsonb_build_object('options', '[]'::jsonb, 'results', (select jsonb_build_array(id) from pendiente), 'searches', '[]'::jsonb)),
  pg_temp.cambio('add', 'Comparar las fotos del reverso')), (select jsonb_build_array(id) from pendiente)),
  'se admiten la variante, la búsqueda hecha y el resultado real');
select is(pg_temp.nuevas(), 3::bigint, 'a lo más tres cambios por compra');
select ok(not pg_temp.llega(), 'un resultado ya leído no se repite');
select is((select count(*) from jsonb_array_elements(public.purchase_brief_internal(pg_temp.i(1)) -> 'results')),
  3::bigint, 'los demás siguen pendientes');

-- Un cambio de la caja es evidencia nueva aunque se trate del mismo pedido.
update piezas set accepted_quantity = 6, shortage_quantity = 2 where tenant_id = pg_temp.i(1) and receipt_id = pg_temp.i(61);
select ok(exists (select 1 from jsonb_array_elements(public.purchase_brief_internal(pg_temp.i(1)) -> 'results') x
                   where x ->> 'order_id' = '900000010001' and x ->> 'id' <> (select id from pendiente)),
  'se vuelve a leer la recepción corregida');

create temporary table original as
  select id, says from public.purchase_lessons where tenant_id = pg_temp.i(1) and says like 'La variante 10Pairs%';
select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.cambio('replace', 'En 10Pairs manda el material de la variante', (select id from original), 'Se aclaró la variante'))),
  'se puede precisar una lección de Claude');
select ok((select l.retired_at is not null and l.basis #>> '{retirement,reason}' = 'Se aclaró la variante'
             from public.purchase_lessons l join original using (id) where l.tenant_id = pg_temp.i(1)),
  'reemplazar conserva la anterior y su motivo');
select is(pg_temp.nuevas(), 3::bigint, 'un reemplazo no aumenta las lecciones activas');

create temporary table cambio as
  select id, says from public.purchase_lessons where tenant_id = pg_temp.i(1) and says = 'En 10Pairs manda el material de la variante';
select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.cambio('retire', '', (select id from cambio), 'La publicación ya distingue el material'))),
  'se acepta un retiro con prueba');
select ok((select l.retired_at is not null and l.basis #>> '{retirement,reason}' = 'La publicación ya distingue el material'
             from public.purchase_lessons l join cambio using (id) where l.tenant_id = pg_temp.i(1)),
  'la retirada conserva el motivo');
select ok(pg_temp.guarda(jsonb_build_array(pg_temp.cambio('add', (select says from cambio)))), 'se intenta repetir la retirada');
select is(pg_temp.nuevas(), 2::bigint, 'la retirada no vuelve a vivir');
select ok(not exists (select 1 from jsonb_array_elements(public.purchase_brief_internal(pg_temp.i(1)) -> 'memory') x
                       where x ->> 'id' in (select id::text from cambio union all select id::text from original)),
  'las retiradas no vuelven a la revisión');

-- La búsqueda sólo es prueba del boleto que la hizo.
update public.aliexpress_reads set plan_ticket_hash = encode(extensions.digest('prueba'::text,'sha256'),'hex'),
       plan_ticket_until = clock_timestamp() + interval '1 minute'
 where tenant_id = pg_temp.i(1);
create temporary table boleto as select public.redeem_purchase_plan(pg_temp.i(1), 'prueba') as data;
select ok((select data -> 'brief' ? 'results' from boleto), 'el encargo real entrega los resultados');
select is(public.redeem_purchase_plan(pg_temp.i(1), 'prueba'), null::jsonb, 'el boleto no sirve dos veces');
select is(public.keep_purchase_options(pg_temp.i(1), (select (data ->> 'run')::uuid from boleto), 'pastillas:z1',
  '{"words":"Z1 pad shape","options":[]}', '[]', 'm'), '[]'::jsonb, 'se registra hasta una búsqueda sin hallazgos');
select ok(public.save_purchase_plan(pg_temp.i(1), (select (data ->> 'run')::uuid from boleto),
  jsonb_build_object('reviewed',true,'picks','[]'::jsonb,'seen','[]'::jsonb,'learned',jsonb_build_array(
    pg_temp.cambio('add','Para Z1 probar otros términos de búsqueda',
                   prueba => '{"options":[],"results":[],"searches":["Z1 pad shape"]}'))), 'm', null),
  'el cierre ocupa la frase que quedó en el boleto');
select ok(exists (select 1 from public.purchase_lessons where tenant_id = pg_temp.i(1) and source = 'claude'
                    and basis #>> '{evidence,0,words}' = 'Z1 pad shape'),
  'la lección guarda la prueba, aunque no haya un artículo nuevo');
select ok((select not (plan_memory ? 'run') from public.aliexpress_reads where tenant_id = pg_temp.i(1)),
  'al cerrar se descarta el detalle transitorio');
select ok(pg_temp.guarda(jsonb_build_array(pg_temp.cambio('add','Para Z1 probar una frase distinta',
                   prueba => '{"options":[],"results":[],"searches":["Z1 pad shape"]}'))),
  'otra corrida intenta reutilizar la búsqueda anterior');
select is(pg_temp.nuevas(),3::bigint,'no se puede citar la búsqueda de otra corrida');

-- El cupo de una ficha no ocupa el de las generales.
insert into public.purchase_lessons (tenant_id, need_key, rule, says, source)
select pg_temp.i(1), 'pastillas:z1', 'says', 'Observar el encaje ' || n, 'claude' from generate_series(1, 2) n
union all
select pg_temp.i(1), null, 'says', 'Contrastar el empaque ' || n, 'claude' from generate_series(1, 12) n;
select ok(pg_temp.guarda(jsonb_build_array(
  pg_temp.cambio('add', 'Comprobar la mezcla de la pastilla'),
  pg_temp.cambio('add', 'La variante aclara el contenido del paquete', ficha => null))), 'se aplica el límite de cada grupo');
select is((select jsonb_build_array(count(*) filter (where need_key = 'pastillas:z1'), count(*) filter (where need_key is null))
             from public.purchase_lessons where tenant_id = pg_temp.i(1) and source = 'claude' and retired_at is null),
  '[5,12]'::jsonb, 'cinco por ficha y doce generales, sin contar lo del equipo');

-- Dos canastas en un mismo minuto no comparten cupón.
set local session_replication_role = replica;
insert into public.aliexpress_orders (tenant_id, order_id, status, created_text, paid_text, currency, store, store_id, lines, packages, noted_at) values
  (pg_temp.i(1),'900000060002','FINISH','2026-09-29 03:00:40','2026-09-28T19:01:00Z','CLP','Lago Verde','lv',
   '[{"item_id":"700","sku_id":"71","packs":1,"price":5000,"discount":1000,"shipping":0,"paid":4760}]',
   '[{"number":"x1","first":{"at":"2026-09-29T00:00:00Z","text":"Collected by carrier"}}]',now());
set local session_replication_role = origin;
select is((select jsonb_build_array(charged, coupon, paid) from public.purchase_results_internal(pg_temp.i(1))
           where order_id = '900000060002'), '[4760,null,null]'::jsonb,
  'si la rebaja no se puede separar queda el cargo, sin inventar el precio sin cupón');
select is((select count(*) from public.aliexpress_paid_internal(pg_temp.i(1))),4::bigint,
  'la línea de otro carro no altera la estimación de rebajas');

-- Con precios bien separados, la cuarta sólo importa si fue elegida.
set local session_replication_role = replica;
insert into public.purchase_options (tenant_id,need_key,item_id,sku_id,fits,units,brand,product_id,grade,reviews,sold,seen)
select pg_temp.i(1),'pastillas:z1',x.item,'61','yes',10,'Frenox',pg_temp.i(31),3.5,74,108,'b'
  from (values ('601'),('602')) x(item);
insert into public.aliexpress_quotes (tenant_id,item_id,sku_id,packs,state,currency,price,price_has_tax,shipping,
                                      shipping_has_tax,stock,rating,sold,store,store_id,reviews,described,read_at)
select pg_temp.i(1),x.item,'61',1,'ok','CLP',x.precio,false,0,true,60,4.9,'108','Cerro Azul','az',74,4.8,now()
  from (values ('601',24000),('602',40000)) x(item,precio);

create function pg_temp.huella() returns text language sql as $$
  select public.purchase_basis_internal(pg_temp.i(1), current_date, '{}'::jsonb)
$$;
create function pg_temp.elegida(presupuesto numeric, actual boolean) returns text language sql as $$
  select public.purchase_picks_basis_internal(pg_temp.i(1), 'base',
    '{"picks":[{"need":"pastillas:z1","option":"602:61","price":47600}],"totals":{"pay":47600}}', presupuesto, actual)
$$;
create temporary table huellas as select pg_temp.huella() as tres, pg_temp.elegida(47600,false) as guardada;
select is(pg_temp.elegida(60000,true), (select guardada from huellas),
  'el precio del paquete lleva IVA y el saldo extra no vuelve a pedir el plan');
select isnt(pg_temp.elegida(47599,true), (select guardada from huellas), 'se detecta que el carro ya no alcanza');
update public.aliexpress_quotes set price = 40001 where tenant_id = pg_temp.i(1) and item_id = '602';
select is(pg_temp.elegida(47600,true), (select guardada from huellas), 'un peso en el mismo tramo no cambia la decisión');
update public.aliexpress_quotes set price = 45000 where tenant_id = pg_temp.i(1) and item_id = '602';
select is(pg_temp.huella(), (select tres from huellas), 'una cuarta opción común queda fuera de la huella');
select isnt(pg_temp.elegida(47600,true), (select guardada from huellas), 'el alza de la cuarta sí importa si fue elegida');
update public.aliexpress_quotes set price = 29000 where tenant_id = pg_temp.i(1) and item_id = '601';
select isnt(pg_temp.huella(), (select tres from huellas), 'una variación de la tercera opción segura pide revisar el plan');
update huellas set tres = pg_temp.huella();
update public.aliexpress_sales set coupons = '[{"code":"PRADO","over":10000,"off":1000}]'
 where country = 'CL' and starts_on = current_date + 4;
select isnt(pg_temp.huella(), (select tres from huellas), 'un cupón nuevo cuenta aunque no cambie la fecha');

-- La lectura parcial no alarga la vigencia de la completa.
create temporary table completa as select to_jsonb(q) as data from public.aliexpress_quotes q
 where q.tenant_id = pg_temp.i(1) and q.item_id = '100' and q.sku_id = '11';
create function pg_temp.cotiza(paquetes integer, envio numeric) returns void language sql as $$
  select public.keep_aliexpress_quotes_internal(pg_temp.i(1),jsonb_build_array(
    (select data from completa) || jsonb_build_object('packs',paquetes,'shipping',envio,'price',18000,'variant','otra caja')))
$$;
select pg_temp.cotiza(2,null);
select is((select to_jsonb(q) from public.aliexpress_quotes q where q.tenant_id = pg_temp.i(1) and q.item_id = '100'),
  (select data from completa), 'sin despacho para otra cantidad se conserva toda la lectura reciente');
select pg_temp.cotiza(1,null);
select is((select jsonb_build_array(packs,price,shipping) from public.aliexpress_quotes
            where tenant_id = pg_temp.i(1) and item_id = '100'), '[1,18000,0]'::jsonb, 'para el mismo paquete se conserva el flete');
select pg_temp.cotiza(2,1200);
select is((select jsonb_build_array(packs,price,shipping) from public.aliexpress_quotes
            where tenant_id = pg_temp.i(1) and item_id = '100'), '[2,18000,1200]'::jsonb, 'una cotización completa sí reemplaza la anterior');
update public.aliexpress_quotes set read_at = now() - interval '21 hours' where tenant_id = pg_temp.i(1) and item_id = '100';
select pg_temp.cotiza(3,null);
select is((select jsonb_build_array(packs,shipping) from public.aliexpress_quotes
            where tenant_id = pg_temp.i(1) and item_id = '100'), '[3,null]'::jsonb, 'pasadas veinte horas se admite la lectura parcial');
set local session_replication_role = origin;

select is(public.save_purchase_plan(pg_temp.i(1), pg_temp.i(99), '{"picks":[]}', null, null), false,
  'una corrida ajena no guarda nada');
select ok(has_function_privilege('service_role','public.redeem_purchase_plan(uuid,text)','execute')
      and has_function_privilege('service_role','public.keep_purchase_options(uuid,uuid,text,jsonb,jsonb,text)','execute')
      and has_function_privilege('service_role','public.save_purchase_plan(uuid,uuid,jsonb,text,text)','execute'),
  'el servidor puede recibir el encargo, buscar y cerrar la revisión');
select pg_temp.como('authenticated');
select throws_ok($$select public.save_purchase_plan(pg_temp.i(1), pg_temp.i(99), '{}', null, null)$$,
  '42501', null, 'sólo el servidor registra la revisión');
select ok(not has_function_privilege('authenticated', 'public.purchase_results_internal(uuid)', 'execute')
      and not has_function_privilege('anon', 'public.purchase_monthly_internal(uuid)', 'execute'),
  'no se puede consultar otro taller desde el cliente');

select * from finish();
rollback;
