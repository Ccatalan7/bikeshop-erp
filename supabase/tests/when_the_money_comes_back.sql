-- Todo inventado. Mismo concepto, distinto taller.
begin;
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$
  select ('aa270102-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$$;

select ok(not exists (
  select from pg_proc p cross join unnest(array['anon','authenticated','service_role']) r
   where p.pronamespace = 'public'::regnamespace and p.proname in (
     'stock_payback_internal','stock_sale_price_internal','stock_orders_internal','purchase_brief_internal')
     and has_function_privilege(r, p.oid, 'execute')), 'la cuenta interna no se expone');

set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active)
select pg_temp.k(t), 'Taller ' || t, 'taller' || t || '@example.invalid', 'America/Santiago', true from generate_series(1,2) t;
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.k(t+10), 'authenticated', 'authenticated', 'prueba' || t || '@example.invalid', '', now(), '{}', '{}', now(), now() from generate_series(1,2) t;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active)
select pg_temp.k(t+10), pg_temp.k(t), 'admin', '{}', true from generate_series(1,2) t;
insert into public.suppliers (id, tenant_id, name, website, is_active)
select pg_temp.k(t+20), pg_temp.k(t), 'AliExpress', 'https://es.aliexpress.com', true from generate_series(1,2) t;
insert into public.company_settings (tenant_id, key, value) values (pg_temp.k(1), 'aliexpress_prices_mode', 'on');
insert into public.company_settings (tenant_id, key, value)
select pg_temp.k(t), 'stock_forecast_mode', 'off' from generate_series(1,2) t;
insert into public.products (id, tenant_id, name, sku, price, cost, inventory_qty, stock_quantity, is_active, is_service, supplier_id)
select pg_temp.k(t+30), pg_temp.k(t), 'Pieza', 'PLZ-' || t, 1190, 500, 0, 0, true, false, pg_temp.k(t+20) from generate_series(1,2) t;
insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, rhythm, weekly_mean, weekly_variance, raw_weekly_mean)
select pg_temp.k(t), 'pieza', 'Pieza', 'Prueba', false, 12*t, 3*t, 12, 'order', 1, 1, 1 from generate_series(1,2) t;
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, bought_on, bought_cost, supplier_id)
select pg_temp.k(t), pg_temp.k(t+30), 'pieza', 12*t, current_date-7, 500, pg_temp.k(t+20) from generate_series(1,2) t;
insert into public.stock_need_choices (tenant_id, need_key, rhythm, min_units)
select pg_temp.k(t), 'pieza', 'order', 1 from generate_series(1,2) t;
-- Calendario común por país, fuera de las campañas corrientes.
insert into public.aliexpress_sales (starts_on, ends_on, name, state, off, coupons)
values ('2199-01-02', '2199-01-04', 'Prueba', 'seen', 0.1, '[{"code":"PAR","over":4000,"off":800}]');
set local session_replication_role = origin;

-- La misma entrada que entrega stock_needs_now_internal a Hoy.
create function pg_temp.line(k text, monthly numeric, have int default 0, coming int default 0, here int default 0,
                             price numeric default 1190, cost numeric default 500) returns jsonb language sql as $$
  select jsonb_build_object('need_key', k, 'label', k, 'by_eye', false, 'suggest', 1, 'per_month', monthly,
    'have', have, 'coming', coming, 'on_site', here, 'buy', jsonb_build_object('supplier_id', pg_temp.k(21), 'price', price, 'cost', cost))
$$;
create function pg_temp.cart(variadic items jsonb[]) returns jsonb language sql as $$
  select to_jsonb(o) from public.stock_orders_internal(pg_temp.k(1), to_jsonb(items), '2199-01-03 12:00+00') o where o.supplier_id = pg_temp.k(21)
$$;
create function pg_temp.months(item jsonb) returns numeric language sql as $$
  select (pg_temp.cart(item) #>> '{needs,0,payback_months}')::numeric
$$;
select is(pg_temp.months(pg_temp.line('a', 4)), 0.25, 'rápida: basta la primera venta, no media pieza');
select is(pg_temp.months(pg_temp.line('b', 0.125)), 8::numeric, 'lenta: ocho meses desde la llegada');
select is(pg_temp.months(pg_temp.line('c', 2, 3)), 2::numeric, 'sale primero lo de la bodega');
select is(pg_temp.months(pg_temp.line('d', 2, 0, 2, 1)), 2::numeric, 'lo en camino y lo recibido sin ingresar van delante');
select is(pg_temp.months(pg_temp.line('e', 0)), null::numeric, 'sin ritmo');
select is(pg_temp.months(pg_temp.line('f', 1, price => null)), null::numeric, 'sin precio de venta');
select is(pg_temp.months(pg_temp.line('g', 1, cost => 0)), null::numeric, 'sin costo');
select is(pg_temp.months(pg_temp.line('h', 1, cost => 1100)), null::numeric, 'ni vendiendo todo se recupera');
select is(pg_temp.months(jsonb_set(pg_temp.line('i', 4), '{by_eye}', 'true')), null::numeric, 'sin conteo fiable');
select is(pg_temp.months(jsonb_set(pg_temp.line('j', 4, 2, 4), '{suggest}', '4')), 2::numeric, 'cuatro nuevas, dos ventas después de las seis anteriores');
select is(pg_temp.months(pg_temp.line('k', 1, cost => 1000)), 1::numeric, 'al costo se recupera lo pagado aunque no deje ganancia');
select is(pg_temp.cart(pg_temp.line('a', 4),pg_temp.line('b', 0)) #>> '{needs,0,order_months}', null::text, 'no se anuncia un pedido a medias');

create function pg_temp.pack(k text, monthly numeric) returns jsonb language sql as $$
  select jsonb_set(pg_temp.line(k, monthly), '{buy,ali}', '{"state":"ok","units":4,"pack_cost":1600,"list_cost":1800,"shipping_cost":400}')
$$;
select is(pg_temp.months(pg_temp.pack('a', 1)), 3::numeric, 'paquete entero, un despacho: 2200 exigen tres ventas');
select is(pg_temp.months(jsonb_set(pg_temp.pack('a', 1), '{buy,ali,pack_in_doubt}', 'true')), null::numeric, 'si se duda del paquete se omite el plazo');
select is(pg_temp.cart(pg_temp.pack('a', 1), pg_temp.pack('a', 1)) #>> '{needs,0,order_months}', null::text, 'no duplica el ritmo por dos filas');
-- Dos paquetes. A cada uno le tocan 400 de cupón. La cuarta venta de a cubre el pedido entero.
with cart as (select pg_temp.cart(pg_temp.pack('a', 4),pg_temp.pack('b', 0.5)) as o)
select is(jsonb_build_array(o -> 'listed', o -> 'payable', o #> '{coupon,code}', o #> '{needs,0,payback_months}',
                           o #> '{needs,1,payback_months}', o #> '{needs,0,order_months}'),
          '[5236,4284,"PAR",0.5,4,1]'::jsonb, 'el cupón se reparte una vez y el plazo del carro no promedia plazos') from cart;
select is((pg_temp.cart(pg_temp.pack('a', 1)) #>> '{needs,0,margin_per_peso}')::numeric,
          (4000-2200)::numeric / 2200, 'ganancia neta de todo el paquete por peso');

-- Un terminal de piola va dentro del trabajo y no se cobra: su costo lo devuelven las demás.
select is((pg_temp.cart(pg_temp.line('a', 4, cost => 950), pg_temp.line('b', 4, price => null, cost => 100)) #>> '{needs,0,order_months}')::numeric, null::numeric,
  'una sola venta de a no alcanza a cubrir también el terminal, y de a viene una');
select is((pg_temp.cart(jsonb_set(pg_temp.line('a', 4, cost => 950), '{suggest}', '2'), pg_temp.line('b', 4, price => null, cost => 100)) #>> '{needs,0,order_months}')::numeric, 0.5,
  'con dos de a, la segunda venta paga el pedido entero');
-- Se trae otra marca que el taller también vende: vale su precio, no el de la que se repone.
set local session_replication_role = replica;
insert into public.products (id, tenant_id, name, sku, price, cost, inventory_qty, stock_quantity, is_active, is_service)
values (pg_temp.k(41), pg_temp.k(1), 'Pieza de otra marca', 'PLZ-OTRA', 2380, 900, 0, 0, true, false), (pg_temp.k(42), pg_temp.k(2), 'La de otro taller', 'PLZ-AJENA', 99000, 900, 0, 0, true, false);
set local session_replication_role = origin;
select is(public.stock_sale_price_internal(pg_temp.k(1), jsonb_build_object('price', 1190, 'ali', jsonb_build_object('other', jsonb_build_object('product_id', pg_temp.k(41))))), 2380::numeric, 'el precio de la marca que se trae');
select is(public.stock_sale_price_internal(pg_temp.k(1), jsonb_build_object('price', 1190, 'ali', jsonb_build_object('other', jsonb_build_object('product_id', pg_temp.k(42))))), 1190::numeric, 'nunca el de otro taller');
select is(public.stock_sale_price_internal(pg_temp.k(1), '{"price":1190,"ali":{"other":{"title":"Nueva"}}}'), 1190::numeric, 'si es nueva para el taller, el de la que se repone');

create function pg_temp.app(t int) returns jsonb language plpgsql as $$
begin
  perform set_config('request.jwt.claims', jsonb_build_object('role','authenticated','sub',pg_temp.k(t+10))::text, true);
  perform set_config('request.jwt.claim.sub', pg_temp.k(t+10)::text, true);
  return public.stock_needs_v1() -> 'payback';
end $$;
select is((pg_temp.app(1) -> pg_temp.k(21)::text #> '{lines,pieza}'), '[1,1]'::jsonb, 'el carro lee el ritmo de la necesidad');
select is((public.stock_needs_v1() #>> '{needs,0,payback_months}')::numeric, 1::numeric, 'el pronóstico recibe el mismo plazo');
select is((public.purchase_brief_internal(pg_temp.k(1)) #>> '{needs,0,payback_months}')::numeric, 1::numeric, 'el comprador recibe el mismo plazo');
select is(pg_temp.app(2) -> pg_temp.k(21)::text, null::jsonb, 'no entra el pedido del otro taller');
select is((pg_temp.app(2) -> pg_temp.k(22)::text ->> 'months')::numeric, 0.5, 'misma clave, su propio ritmo');
with proposal as (select '{"picks":[],"left":[{"need":"pieza","kind":"not_worth"}],"totals":{"pay":0}}'::jsonb as plan)
select isnt(public.purchase_picks_basis_internal(pg_temp.k(1), 'prueba', plan, 0, false),
            public.purchase_picks_basis_internal(pg_temp.k(1), 'prueba', plan, 900, true),
            'con más saldo vuelve a competir lo que quedó fuera') from proposal;

-- Al restar la reposición del total debe quedar íntegra la parte fija.
set local session_replication_role = replica;
insert into public.purchase_invoices (id, tenant_id, invoice_number, supplier_id, supplier_name, date, status, subtotal, total, tax_treatment, items)
values (pg_temp.k(51),pg_temp.k(1),'PR-1',pg_temp.k(21),'AliExpress',current_date,'paid',500,500,'no_tax','[]');
insert into public.company_settings (tenant_id,key,value) values
  (pg_temp.k(1),'aliexpress_finds_mode','on'), (pg_temp.k(1),'aliexpress_finds_count','on');
insert into public.aliexpress_finds (tenant_id,product_id,item_id,sku_id,verdict,units,reviews,sold,seen,confirmed,confirmed_at)
values (pg_temp.k(1),pg_temp.k(31),'123456','55555','same',1,200,600,'a',true,now());
insert into public.aliexpress_quotes (tenant_id,item_id,sku_id,packs,state,currency,price,price_has_tax,shipping,shipping_has_tax,stock,rating,sold,read_at)
values (pg_temp.k(1),'123456','55555',1,'ok','CLP',500,true,0,true,20,4.8,'600',now());
insert into public.stock_cart_lines (tenant_id,line_key,revision,kind,supplier_id,quantity,listing)
values (pg_temp.k(1),'prueba',1,'listing',pg_temp.k(21),1,
        '{"item_id":"654321","variant_key":"sku:99999","currency":"CLP","pack_size":1,"price":900,"shipping":100,"title":"Elegida"}');
set local session_replication_role = origin;
-- El comprador corre solo, sin la cuenta de nadie.
select set_config('request.jwt.claims', '', true), set_config('request.jwt.claim.sub', '', true);
select is((select (n #>> '{options,0,price}')::numeric
             from jsonb_array_elements(public.purchase_brief_internal(pg_temp.k(1)) -> 'needs') n where n ->> 'need' = 'fijo'),
          1000::numeric, 'sin IVA aparte, la reposición no se come parte de lo elegido a mano');
select * from finish();
rollback;
