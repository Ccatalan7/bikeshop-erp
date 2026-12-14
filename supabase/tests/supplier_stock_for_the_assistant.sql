-- El stock del proveedor, para el asistente (20261213030000 a 20261213080000).
begin;

select no_plan();

select has_table('public', 'supplier_store_sources', 'how each supplier store is read');
select has_table('public', 'supplier_store_readings', 'each store reading');
select ok((select bool_and(class.relrowsecurity)
  from pg_class class
  join pg_namespace namespace on namespace.oid = class.relnamespace
  where namespace.nspname = 'public'
    and class.relname in ('supplier_store_sources', 'supplier_store_readings')),
  'both tables have RLS');
select ok(not exists (
  select 1
  from unnest(array['public.supplier_store_sources', 'public.supplier_store_readings']) table_name
  cross join unnest(array['anon', 'authenticated']) role_name
  cross join unnest(array['INSERT', 'UPDATE', 'DELETE']) privilege
  where has_table_privilege(role_name, table_name, privilege)),
  'nobody writes a reading by hand');
select ok(has_function_privilege('authenticated',
  'public.assistant_supplier_stock_v1(text,text[],integer)', 'EXECUTE')
  and has_function_privilege('authenticated',
  'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid,text,text)', 'EXECUTE'),
  'the assistant door is open to a signed-in caller');
select ok(not has_function_privilege('anon',
  'public.assistant_supplier_stock_v1(text,text[],integer)', 'EXECUTE')
  and not has_function_privilege('anon',
  'public.assistant_record_supplier_store_reading_v1(uuid,text,text,text,jsonb,text,uuid,text,text,uuid,text,text)', 'EXECUTE'),
  'the public key reaches nothing');
select ok(not has_function_privilege('authenticated',
  'public.supplier_stock_query_tokens_internal_v1(text)', 'EXECUTE'),
  'the helpers stay internal');

select is(public.supplier_stock_query_tokens_internal_v1('Motor  SELLADO de 118 mm'),
  array['motor', 'sellado', '118'],
  'units and articles do not have to be in the name');
select is(public.supplier_stock_query_tokens_internal_v1('neumático 27,5'),
  array['neumatico', '27.5'],
  'accents go and a decimal comma reads as a point');
select is(public.supplier_stock_query_key_internal_v1('  Cadena   11V '),
  'cadena 11v', 'the same search written twice is one key');

insert into public.tenants(id, shop_name, owner_email) values
('a1910000-0000-4000-8000-000000000001', 'Stock A', 'owner-a@example.invalid'),
('a1910000-0000-4000-8000-000000000002', 'Stock B', 'owner-b@example.invalid');
insert into auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
('a1910000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
 'buyer-a@example.invalid', '', now(), '{}', '{}', now(), now()),
('a1910000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
 'cash-a@example.invalid', '', now(), '{}', '{}', now(), now()),
('a1910000-0000-4000-8000-000000000013', 'authenticated', 'authenticated',
 'buyer-b@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles(user_id, tenant_id, role, permissions) values
('a1910000-0000-4000-8000-000000000011', 'a1910000-0000-4000-8000-000000000001', 'admin', '{}'),
('a1910000-0000-4000-8000-000000000012', 'a1910000-0000-4000-8000-000000000001', 'cashier', '{}'),
('a1910000-0000-4000-8000-000000000013', 'a1910000-0000-4000-8000-000000000002', 'admin', '{}');

insert into public.suppliers(id, tenant_id, name, website, is_active) values
('a1910000-0000-4000-8000-000000000101', 'a1910000-0000-4000-8000-000000000001',
 'Mayorista Feed', 'https://feed.example.invalid/', true),
('a1910000-0000-4000-8000-000000000102', 'a1910000-0000-4000-8000-000000000001',
 'Tienda Pública', 'https://tienda.example.invalid/', true),
('a1910000-0000-4000-8000-000000000103', 'a1910000-0000-4000-8000-000000000002',
 'Mayorista Feed', 'https://feed.example.invalid/', true),
('a1910000-0000-4000-8000-000000000104', 'a1910000-0000-4000-8000-000000000001',
 'Tienda En Mantención', 'https://mantencion.example.invalid/', true);

insert into public.supplier_catalog_feeds(id, tenant_id, supplier_id, format,
  endpoint_template, account_discount_percent, last_ok_at, last_status) values
('a1910000-0000-4000-8000-000000000201', 'a1910000-0000-4000-8000-000000000001',
 'a1910000-0000-4000-8000-000000000101', 'mkr_csv_v1',
 'https://feed.example.invalid/catalog?t={token}', 5, now() - interval '12 minutes', 'ok'),
('a1910000-0000-4000-8000-000000000202', 'a1910000-0000-4000-8000-000000000002',
 'a1910000-0000-4000-8000-000000000103', 'mkr_csv_v1',
 'https://feed.example.invalid/catalog?t={token}', 0, now(), 'ok');

insert into public.supplier_catalog_feed_items(tenant_id, feed_id, supplier_id,
  supplier_sku, name, brand, stock, price_net, is_listed) values
('a1910000-0000-4000-8000-000000000001', 'a1910000-0000-4000-8000-000000000201',
 'a1910000-0000-4000-8000-000000000101', 'E215', 'Eje de Motor SELLADO VP , 68/118mm',
 'VP Components', 1226, 7549, true),
('a1910000-0000-4000-8000-000000000001', 'a1910000-0000-4000-8000-000000000201',
 'a1910000-0000-4000-8000-000000000101', 'E113', 'Eje de Motor SELLADO VP , 68/113',
 'VP Components', 158, 7549, true),
('a1910000-0000-4000-8000-000000000001', 'a1910000-0000-4000-8000-000000000201',
 'a1910000-0000-4000-8000-000000000101', 'E999', 'Eje de Motor SELLADO VP , 73/118mm',
 'VP Components', 0, 7900, true),
('a1910000-0000-4000-8000-000000000001', 'a1910000-0000-4000-8000-000000000201',
 'a1910000-0000-4000-8000-000000000101', 'OLD1', 'Eje de Motor SELLADO viejo 118',
 'VP Components', 40, 5000, false),
('a1910000-0000-4000-8000-000000000002', 'a1910000-0000-4000-8000-000000000202',
 'a1910000-0000-4000-8000-000000000103', 'B118', 'Motor SELLADO de otro taller 118',
 'Otra', 5, 1000, true);

-- La que pregunta sin permiso de compras.
select set_config('request.jwt.claims', jsonb_build_object('sub',
  'a1910000-0000-4000-8000-000000000012', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a1910000-0000-4000-8000-000000000012', true);
set local role authenticated;
select throws_ok($$select public.assistant_supplier_stock_v1('motor sellado 118', null, 8)$$,
  '42501', null, 'without purchases authority there is no supplier stock');
reset role;

-- Quien compra en el taller A.
select set_config('request.jwt.claims', jsonb_build_object('sub',
  'a1910000-0000-4000-8000-000000000011', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a1910000-0000-4000-8000-000000000011', true);
set local role authenticated;

create temp table stock_answer as
select public.assistant_supplier_stock_v1('motor sellado 118', null, 8) as payload;
select is((select payload ->> 'status' from stock_answer), 'success', 'the door answers');
select is((select jsonb_array_length(payload -> 'items') from stock_answer), 1,
  'only the feed of this taller answers');
select is((select payload #>> '{items,0,source}' from stock_answer), 'feed',
  'the feed is read from the database');
select is((select (payload #>> '{items,0,totalMatches}')::integer from stock_answer), 2,
  'every word must be in the name: 118 matches 68/118 and 73/118, not 68/113');
select is((select payload #>> '{items,0,offers,0,sku}' from stock_answer), 'E215',
  'what has stock comes first');
select is((select (payload #>> '{items,0,offers,0,stock}')::integer from stock_answer), 1226,
  'the exact stock travels');
select is((select (payload #>> '{items,0,accountDiscountPercent}')::numeric from stock_answer), 5::numeric,
  'the account discount travels with the feed');
select ok((select not (payload::text like '%B118%') and not (payload::text like '%OLD1%')
  from stock_answer), 'another taller and delisted rows never show');

select throws_ok($$select public.assistant_supplier_stock_v1(' ', null, 8)$$,
  '22023', null, 'an empty search is refused');
select throws_ok($$select public.assistant_supplier_stock_v1('cadena', array['a','b','c','d','e','f'], 8)$$,
  '22023', null, 'six suppliers at once is refused');

create temp table named_answer as
select public.assistant_supplier_stock_v1('cadena 11v', array['tienda publica'], 8) as payload;
select is((select jsonb_array_length(payload -> 'items') from named_answer), 1,
  'a named supplier limits the answer to it');
select is((select payload #>> '{items,0,source}' from named_answer), 'store',
  'a supplier without feed is read by its store');
select is((select payload #>> '{items,0,website}' from named_answer), 'https://tienda.example.invalid/',
  'with its website');
select ok((select payload #> '{items,0,recentReading}' = 'null'::jsonb from named_answer),
  'nothing read yet');

select is(public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'Cadena 11V', 'woocommerce_store_api', 'ok',
  '[{"name":"Cadena KMC 11v","inStock":true,"quantity":25,"price":19990}]'::jsonb,
  'https://tienda.example.invalid', null) ->> 'recorded', 'true', 'a reading is recorded');
select is((select (public.assistant_supplier_stock_v1('cadena   11V', array['Tienda Pública'], 8)
  #>> '{items,0,recentReading,status}')), 'ok', 'the same search reuses the fresh reading');
select is((select method from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000102'), 'woocommerce_store_api',
  'how to read it is remembered');

select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 12v', 'woocommerce_store_api', 'unreachable',
  '[]'::jsonb, 'https://tienda.example.invalid', null);
select is((select method || ':' || consecutive_failures from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000102'), 'woocommerce_store_api:1',
  'a network failure adds a failure and keeps the method');
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 12v', 'erp_browser', 'login_required',
  '[]'::jsonb, 'https://tienda.example.invalid', null);
select is((select method || ':' || consecutive_failures from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000102'), 'erp_browser:0',
  'a login wall is a detection, not a failure');

-- 20261213050000. Una tienda que no contestó una vez no queda como detectada:
-- la base dice qué falló y cuándo, y el gateway la vuelve a intentar. El
-- 2026-12-13 una tienda en mantención quedó una semana como «sin catálogo».
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000104', 'motor sellado 118', 'none', 'unreachable',
  '[]'::jsonb, 'https://mantencion.example.invalid', null);
create temp table down_answer as
select public.assistant_supplier_stock_v1('cadena 9v', array['tienda en mantencion'], 8) as payload;
select is((select concat_ws(':', payload #>> '{items,0,method}',
    payload #>> '{items,0,lastStatus}', payload #>> '{items,0,consecutiveFailures}')
  from down_answer), 'none:unreachable:1',
  'a store that did not answer says so, with its count');
select ok((select (payload #>> '{items,0,lastFailureAt}')::timestamptz
    > clock_timestamp() - interval '1 minute' from down_answer),
  'and when it last failed');

-- Volver a confirmar lo detectado renueva su semana; una falla de red no.
reset role;
update public.supplier_store_sources
set detected_at = clock_timestamp() - interval '8 days'
where supplier_id = 'a1910000-0000-4000-8000-000000000102';
set local role authenticated;
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 12v', 'erp_browser', 'unreachable',
  '[]'::jsonb, 'https://tienda.example.invalid', null);
select ok((select detected_at < clock_timestamp() - interval '7 days'
    and method = 'erp_browser' and consecutive_failures = 1
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000102'),
  'a network failure does not renew what was detected');
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 12v', 'erp_browser', 'login_required',
  '[]'::jsonb, 'https://tienda.example.invalid', null);
select ok((select detected_at > clock_timestamp() - interval '1 minute'
    and consecutive_failures = 0
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000102'),
  'confirming the login wall again renews its week');

select throws_ok($$select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena', 'erp_browser', 'ok', '[]'::jsonb,
  'https://tienda.example.invalid', null)$$,
  '22023', null, 'only a public connection can answer ok from the server');
select throws_ok($$select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000103', 'cadena', 'woocommerce_store_api', 'ok', '[]'::jsonb,
  'https://feed.example.invalid', null)$$,
  '42501', null, 'a supplier of another taller is refused');

-- 20261213060000. El navegador del ERP lee lo que el servidor no alcanza, y
-- lo anota con el id del pedido que le hizo el gateway.
select throws_ok($$select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 12v', 'erp_browser', 'ok',
  '[{"name":"Cadena 12v"}]'::jsonb, 'https://tienda.example.invalid', null,
  'erp_browser', null, 'a1910000-0000-4000-8000-0000000000f1')$$,
  '22023', null, 'a browser reading that read something says how it read');
select throws_ok($$select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 12v', 'erp_browser', 'no_public_catalog',
  '[]'::jsonb, 'https://tienda.example.invalid', null,
  'erp_browser', null, 'a1910000-0000-4000-8000-0000000000f1')$$,
  '22023', null, 'the browser never concludes that a store has no public catalog');
select throws_ok($$select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 12v', 'woocommerce_store_api', 'ok',
  '[{"name":"Cadena 12v"}]'::jsonb, 'https://tienda.example.invalid', null,
  'erp_browser', 'woocommerce_store_api', 'a1910000-0000-4000-8000-0000000000f1')$$,
  '22023', null, 'what the browser read is filed as read by the browser');
select throws_ok($$select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 12v', 'woocommerce_store_api', 'ok',
  '[{"name":"Cadena 12v"}]'::jsonb, 'https://tienda.example.invalid', null,
  'server', null, 'a1910000-0000-4000-8000-0000000000f1')$$,
  '22023', null, 'a server reading answers no browser request');

select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 12v', 'erp_browser', 'login_required',
  '[]'::jsonb, 'https://tienda.example.invalid', null,
  'erp_browser', null, 'a1910000-0000-4000-8000-0000000000f1');
select is((select concat_ws(':', method, browser_last_failure_status,
    browser_consecutive_failures, consecutive_failures)
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000102'),
  'erp_browser:login_required:0:0',
  'a portal that answers asking to sign in is not a failure to answer');
select is((select public.assistant_supplier_browser_readings_v1(
    'a1910000-0000-4000-8000-0000000000f1') #>> '{items,0,status}'),
  'login_required', 'the gateway finds the reading by its request');
select is((select jsonb_array_length(public.assistant_supplier_browser_readings_v1(
    'a1910000-0000-4000-8000-0000000000f9') -> 'items')), 0,
  'a request nobody answered yet has no readings');

-- 20261214173000. El navegador descansa por lo que no cambia solo: cuentan las
-- lecturas seguidas que no se entendieron o frenó una protección, y cualquier
-- otra las corta. Un sitio que no contestó vuelve en cualquier momento.
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 7v', 'erp_browser', 'unreadable',
  '[]'::jsonb, 'https://tienda.example.invalid', null,
  'erp_browser', null, 'a1910000-0000-4000-8000-0000000000e1');
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 7v', 'erp_browser', 'blocked',
  '[]'::jsonb, 'https://tienda.example.invalid', null,
  'erp_browser', null, 'a1910000-0000-4000-8000-0000000000e2');
select is((select concat_ws(':', browser_last_failure_status, browser_consecutive_failures,
    consecutive_failures)
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000102'),
  'blocked:2:0',
  'two browser readings in a row that cannot be read count as two, apart from the server');
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 7v', 'erp_browser', 'unreachable',
  '[]'::jsonb, 'https://tienda.example.invalid', null,
  'erp_browser', null, 'a1910000-0000-4000-8000-0000000000e4');
select is((select concat_ws(':', browser_last_failure_status, browser_consecutive_failures)
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000102'),
  'unreachable:0',
  'a site that did not answer is asked again next time');
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 7v', 'erp_browser', 'login_required',
  '[]'::jsonb, 'https://tienda.example.invalid', null,
  'erp_browser', null, 'a1910000-0000-4000-8000-0000000000e3');
select is((select concat_ws(':', browser_last_failure_status, browser_consecutive_failures)
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000102'),
  'login_required:0',
  'and a portal that answers asking to sign in ends the run');

select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000104', 'Motor sellado 118', 'erp_browser', 'ok',
  '[{"name":"Motor sellado 68x118","price":8990,"inStock":true}]'::jsonb,
  'https://mantencion.example.invalid', null,
  'erp_browser', 'page_cards', 'a1910000-0000-4000-8000-0000000000f2');
select is((select concat_ws(':', method, browser_method, browser_consecutive_failures,
    last_failure_status, consecutive_failures)
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000104'),
  'erp_browser:page_cards:0:unreachable:1',
  'a store the browser read is read by the browser from then on');
select ok((select browser_last_ok_at > clock_timestamp() - interval '1 minute'
    and detected_at > clock_timestamp() - interval '1 minute'
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000104'),
  'and each good reading renews the week without server knocks');
create temp table browser_answer as
select public.assistant_supplier_stock_v1('motor  SELLADO 118', array['tienda en mantencion'], 8) as payload;
select is((select concat_ws(':', payload #>> '{items,0,method}',
    payload #>> '{items,0,browserMethod}',
    payload #>> '{items,0,recentReading,readBy}',
    payload #>> '{items,0,recentReading,browserMethod}',
    payload #>> '{items,0,recentReading,status}')
  from browser_answer), 'erp_browser:page_cards:erp_browser:page_cards:ok',
  'the door hands back what the browser read, and how');

-- Lo leído sirve 15 minutos; lo que falló, 2.
reset role;
update public.supplier_store_readings
set checked_at = checked_at - interval '3 minutes'
where supplier_id in ('a1910000-0000-4000-8000-000000000102',
                      'a1910000-0000-4000-8000-000000000104');
set local role authenticated;
select ok((select public.assistant_supplier_stock_v1('cadena 12v', array['Tienda Pública'], 8)
    #> '{items,0,recentReading}' = 'null'::jsonb),
  'a failure is not handed back three minutes later');
select is((select public.assistant_supplier_stock_v1('motor sellado 118', array['tienda en mantencion'], 8)
    #>> '{items,0,recentReading,status}'), 'ok',
  'a good reading still is');

select is(public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 10v', 'prestashop_search', 'ok',
  '[{"name":"Cadena 10v"}]'::jsonb, 'https://tienda.example.invalid', null) ->> 'recorded',
  'true', 'PrestaShop is a public connection too');
reset role;

-- La cuenta del taller: el precio dice de quién es (20261213070000). El
-- taller A tiene cuenta en «Tienda En Mantención» y no en «Tienda Pública».
set local session_replication_role = replica;
insert into public.supplier_credentials (
  tenant_id, supplier_id, credential_kind, credential_key, origin_url, label,
  vault_secret_id, updated_at
) values (
  'a1910000-0000-4000-8000-000000000001', 'a1910000-0000-4000-8000-000000000104',
  'portal_password', 'default', 'https://mantencion.example.invalid', 'Portal',
  'a1910000-0000-4000-8000-0000000000c1', clock_timestamp() - interval '1 day'
);
set local session_replication_role = origin;
select set_config('request.jwt.claims', jsonb_build_object('sub',
  'a1910000-0000-4000-8000-000000000011', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a1910000-0000-4000-8000-000000000011', true);
set local role authenticated;

create temp table account_answer as
select item
from jsonb_array_elements(public.assistant_supplier_stock_v1(
  'cadena 9v', array['tienda en mantencion', 'tienda publica'], 8) -> 'items') item;
select is((select item ->> 'hasAccount' from account_answer
  where item ->> 'supplierName' = 'Tienda En Mantención'), 'true',
  'the door says the taller has an account with that supplier');
select is((select item ->> 'hasAccount' from account_answer
  where item ->> 'supplierName' = 'Tienda Pública'), 'false',
  'and that it has none where there is none');
select is((select item ->> 'accountSignInMayBeTried' from account_answer
  where item ->> 'supplierName' = 'Tienda En Mantención'), 'true',
  'a sign-in may be tried while none has failed');
select ok((select not (item ? 'username') and not (item ? 'originUrl')
    and not (item::text like '%Portal%')
  from account_answer where item ->> 'supplierName' = 'Tienda En Mantención'),
  'only the fact travels: no user, origin or label');

select is(public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000104', 'cadena 9v', 'erp_browser', 'ok',
  '[{"name":"Cadena 9v","price":9990}]'::jsonb,
  'https://mantencion.example.invalid', null,
  'erp_browser', 'page_cards', 'a1910000-0000-4000-8000-0000000000f3',
  'signed_out') ->> 'recorded', 'true',
  'a browser reading says it read without the account session');
select is((select concat_ws(':', account_session, (account_sign_in_failed_at is null)::text)
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000104'), 'signed_out:true',
  'the supplier remembers the last session');
select is((select public.assistant_supplier_stock_v1('cadena 9v', array['tienda en mantencion'], 8)
    #>> '{items,0,recentReading,accountSession}'), 'signed_out',
  'the reading is handed back with its session');
select is((select public.assistant_supplier_browser_readings_v1(
    'a1910000-0000-4000-8000-0000000000f3') #>> '{items,0,accountSession}'), 'signed_out',
  'and so is the one the gateway collects');

-- Lo leído sin la sesión son precios públicos: dura 2 minutos, no 15.
reset role;
update public.supplier_store_readings
set checked_at = checked_at - interval '3 minutes'
where supplier_id = 'a1910000-0000-4000-8000-000000000104' and query_key = 'cadena 9v';
set local role authenticated;
select ok((select public.assistant_supplier_stock_v1('cadena 9v', array['tienda en mantencion'], 8)
    #> '{items,0,recentReading}' = 'null'::jsonb),
  'public prices are not handed back three minutes later');

-- Un ingreso que falló no se repite en cada pregunta.
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000104', 'cadena 9v', 'erp_browser', 'ok',
  '[{"name":"Cadena 9v","price":9990}]'::jsonb,
  'https://mantencion.example.invalid', null,
  'erp_browser', 'page_cards', 'a1910000-0000-4000-8000-0000000000f4',
  'sign_in_failed');
select is((select public.assistant_supplier_stock_v1('cadena 9v', array['tienda en mantencion'], 8)
    #>> '{items,0,accountSignInMayBeTried}'), 'false',
  'a failed sign-in is not tried again right away');
select ok((select public.assistant_supplier_stock_v1('cadena 9v', array['tienda en mantencion'], 8)
    #>> '{items,0,accountSignInFailedAt}') is not null,
  'and the door says when it failed');
reset role;
set local session_replication_role = replica;
update public.supplier_credentials
set updated_at = clock_timestamp() + interval '1 second'
where supplier_id = 'a1910000-0000-4000-8000-000000000104';
set local session_replication_role = origin;
set local role authenticated;
select is((select public.assistant_supplier_stock_v1('cadena 9v', array['tienda en mantencion'], 8)
    #>> '{items,0,accountSignInMayBeTried}'), 'true',
  'until the key on the supplier sheet changes');
reset role;
set local session_replication_role = replica;
update public.supplier_credentials
set updated_at = clock_timestamp() - interval '1 day'
where supplier_id = 'a1910000-0000-4000-8000-000000000104';
set local session_replication_role = origin;
update public.supplier_store_sources
set account_sign_in_failed_at = clock_timestamp() - interval '7 hours'
where supplier_id = 'a1910000-0000-4000-8000-000000000104';
set local role authenticated;
select is((select public.assistant_supplier_stock_v1('cadena 9v', array['tienda en mantencion'], 8)
    #>> '{items,0,accountSignInMayBeTried}'), 'true',
  'or six hours go by');

select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000104', 'cadena 9v', 'erp_browser', 'ok',
  '[{"name":"Cadena 9v","price":7990}]'::jsonb,
  'https://mantencion.example.invalid', null,
  'erp_browser', 'page_cards', 'a1910000-0000-4000-8000-0000000000f5',
  'signed_in');
select ok((select account_session = 'signed_in' and account_sign_in_failed_at is null
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000104'),
  'a reading with the account session clears the failure');
-- Tres minutos después: la lectura del ingreso que falló ya no vale, y la
-- hecha con la cuenta sí.
reset role;
update public.supplier_store_readings
set checked_at = checked_at - interval '3 minutes'
where supplier_id = 'a1910000-0000-4000-8000-000000000104'
  and query_key = 'cadena 9v';
set local role authenticated;
select is((select public.assistant_supplier_stock_v1('cadena 9v', array['tienda en mantencion'], 8)
    #>> '{items,0,recentReading,accountSession}'), 'signed_in',
  'prices read with the account are still handed back three minutes later');

-- Una app anterior no dice con qué sesión leyó: no borra lo que se sabía.
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000104', 'cadena 8v', 'erp_browser', 'ok',
  '[{"name":"Cadena 8v","price":6990}]'::jsonb,
  'https://mantencion.example.invalid', null,
  'erp_browser', 'page_cards', 'a1910000-0000-4000-8000-0000000000f6');
select is((select account_session from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000104'), 'signed_in',
  'a reading from an older app does not erase what was known');
select ok((select public.assistant_supplier_stock_v1('cadena 8v', array['tienda en mantencion'], 8)
    #> '{items,0,recentReading,accountSession}' = 'null'::jsonb),
  'and its own session stays unknown');

select throws_ok($$select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 9v', 'woocommerce_store_api', 'ok',
  '[]'::jsonb, 'https://tienda.example.invalid', null, 'server', null, null,
  'signed_in')$$, '22023', null, 'the server never claims an account session');
select throws_ok($$select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000104', 'cadena 9v', 'erp_browser', 'ok',
  '[]'::jsonb, 'https://mantencion.example.invalid', null, 'erp_browser',
  'page_cards', 'a1910000-0000-4000-8000-0000000000f7', 'half_signed')$$,
  '22023', null, 'only the three known sessions are accepted');
reset role;

-- Lo medido de cada proveedor (20261213104700, 20261213112000): «se cotiza»
-- o «es un mercado» y cómo se lee su sitio con la cuenta del taller.
insert into public.suppliers(id, tenant_id, name, website, is_active) values
('a1910000-0000-4000-8000-000000000105', 'a1910000-0000-4000-8000-000000000001',
 'Distribuidor Cotiza', 'https://cotiza.example.invalid/', true),
('a1910000-0000-4000-8000-000000000106', 'a1910000-0000-4000-8000-000000000001',
 'Mercado Grande', 'https://mercado.example.invalid/', true);
insert into public.supplier_store_sources(tenant_id, supplier_id, method, origin,
  detected_at, catalog_note, catalog_note_at) values
('a1910000-0000-4000-8000-000000000001', 'a1910000-0000-4000-8000-000000000105', 'none',
 'https://cotiza.example.invalid', clock_timestamp(), 'quote_only',
 clock_timestamp() - interval '40 days'),
('a1910000-0000-4000-8000-000000000001', 'a1910000-0000-4000-8000-000000000106', 'none',
 'https://mercado.example.invalid', clock_timestamp(), 'marketplace',
 clock_timestamp() - interval '40 days');
select throws_ok($$update public.supplier_store_sources set catalog_note = 'closed'
  where supplier_id = 'a1910000-0000-4000-8000-000000000105'$$, '23514', null,
  'only the two measured notes exist');
select throws_ok($$update public.supplier_store_sources set catalog_note_at = null
  where supplier_id = 'a1910000-0000-4000-8000-000000000105'$$, '23514', null,
  'a note says when it was measured');

insert into public.supplier_portal_probes(tenant_id, supplier_id, search_url_template,
  store_reading) values
('a1910000-0000-4000-8000-000000000001', 'a1910000-0000-4000-8000-000000000105',
 'https://cotiza.example.invalid/buscar/{code}',
 '{"site":"https://mayorista.example.invalid","session":{"local_storage_key":"token"},"account_price_basis":"net"}');
select is((select store_reading #>> '{session,local_storage_key}'
  from public.supplier_portal_probes
  where supplier_id = 'a1910000-0000-4000-8000-000000000105'), 'token',
  'what was measured of a site is kept as data');
select throws_ok($$update public.supplier_portal_probes
  set store_reading = '{"account_price_basis":"with_vat"}'
  where supplier_id = 'a1910000-0000-4000-8000-000000000105'$$, '23514', null,
  'the price basis is net or gross');
select throws_ok($$update public.supplier_portal_probes
  set store_reading = '{"session":{"local_storage_key":"bad key"}}'
  where supplier_id = 'a1910000-0000-4000-8000-000000000105'$$, '23514', null,
  'a storage key is a plain name');
select throws_ok($$update public.supplier_portal_probes
  set store_reading = '{"site":"https://mayorista.example.invalid/mi-cuenta","account_price_basis":"net"}'
  where supplier_id = 'a1910000-0000-4000-8000-000000000105'$$, '23514', null,
  'the site is only the site');
select throws_ok($$update public.supplier_portal_probes
  set store_reading = '{"script":"x"}'
  where supplier_id = 'a1910000-0000-4000-8000-000000000105'$$, '23514', null,
  'nothing else rides with what was measured');

set local session_replication_role = replica;
insert into public.supplier_credentials (
  tenant_id, supplier_id, credential_kind, credential_key, origin_url, label,
  vault_secret_id, updated_at
) values (
  'a1910000-0000-4000-8000-000000000001', 'a1910000-0000-4000-8000-000000000105',
  'portal_password', 'default', 'https://mayorista.example.invalid', 'Mayorista',
  'a1910000-0000-4000-8000-0000000000c2', clock_timestamp() - interval '1 day'
);
set local session_replication_role = origin;
set local role authenticated;

create temp table noted_answer as
select item
from jsonb_array_elements(public.assistant_supplier_stock_v1(
  'neumatico 29', array['Distribuidor Cotiza', 'Mercado Grande', 'Tienda Pública'], 8)
  -> 'items') item;
select is((select item ->> 'catalogNote' from noted_answer
    where item ->> 'supplierName' = 'Distribuidor Cotiza'), 'quote_only',
  'the stock answer carries the measured note');
select ok((select (item ->> 'catalogNoteAt')::timestamptz < clock_timestamp() - interval '30 days'
    from noted_answer where item ->> 'supplierName' = 'Distribuidor Cotiza'),
  'with when it was measured');
select ok((select item ->> 'hasAccount' = 'true' and not item ? 'accountSite'
    from noted_answer where item ->> 'supplierName' = 'Distribuidor Cotiza'),
  'the site of the taller account stays in its boundary: the app looks it up');
select ok((select item -> 'catalogNote' = 'null'::jsonb
    from noted_answer where item ->> 'supplierName' = 'Tienda Pública'),
  'a supplier without a note has none');

select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000105', 'neumatico 29', 'erp_browser', 'no_matches',
  '[]'::jsonb, 'https://mayorista.example.invalid', null,
  'erp_browser', 'page_cards', 'a1910000-0000-4000-8000-0000000000f8', 'signed_in');
select ok((select catalog_note = 'quote_only'
    and catalog_note_at > clock_timestamp() - interval '1 minute'
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000105'),
  'an answer without prices confirms «quotes only» and renews it');
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000105', 'neumatico 29', 'erp_browser', 'ok',
  '[{"name":"Neumatico 29x2.25","price":24990}]'::jsonb,
  'https://mayorista.example.invalid', null,
  'erp_browser', 'page_cards', 'a1910000-0000-4000-8000-0000000000f9', 'signed_in');
select ok((select catalog_note is null and catalog_note_at is null
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000105'),
  'published prices end «quotes only»');
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000106', 'camara 29', 'woocommerce_store_api', 'ok',
  '[{"name":"Camara 29","price":1990}]'::jsonb, 'https://mercado.example.invalid', null);
select ok((select catalog_note = 'marketplace'
    and catalog_note_at > clock_timestamp() - interval '1 minute'
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000106'),
  'a marketplace stays one even when it can be read');
select ok((select catalog_note is null and catalog_note_at is null
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000102'),
  'a reading never invents a note');
reset role;

-- Sin nombres, entran todos los proveedores con cuenta que nos venden
-- productos (20261213190000): «todas las opciones» revisó tres y dejó fuera
-- a RBX y Comercial Ciclo. Una cuenta sin compras de productos (la luz, el
-- agua, el SII) no entra.
insert into public.suppliers(id, tenant_id, name, website, is_active) values
('a1910000-0000-4000-8000-000000000107', 'a1910000-0000-4000-8000-000000000001',
 'Mayorista Con Cuenta', 'https://mayorista-cuenta.example.invalid/', true);
set local session_replication_role = replica;
insert into public.supplier_credentials (
  tenant_id, supplier_id, credential_kind, credential_key, origin_url, label,
  vault_secret_id, updated_at
) values (
  'a1910000-0000-4000-8000-000000000001', 'a1910000-0000-4000-8000-000000000107',
  'portal_password', 'default', 'https://mayorista-cuenta.example.invalid', 'Portal',
  'a1910000-0000-4000-8000-0000000000c3', clock_timestamp() - interval '1 day'
);
insert into public.purchase_invoices (
  id, tenant_id, supplier_id, supplier_name, invoice_number, date, status, tax_treatment
) values (
  'a1910000-0000-4000-8000-0000000000d1', 'a1910000-0000-4000-8000-000000000001',
  'a1910000-0000-4000-8000-000000000107', 'Mayorista Con Cuenta', 'MCC-1',
  date '2026-11-01', 'received', 'no_tax'
);
insert into public.purchase_invoice_lines (
  id, tenant_id, purchase_invoice_id, line_number, product_id, description,
  quantity, net_amount, line_kind, line_nature, classification_status, currency_code
) values (
  'a1910000-0000-4000-8000-0000000000d2', 'a1910000-0000-4000-8000-000000000001',
  'a1910000-0000-4000-8000-0000000000d1', 1, 'a1910000-0000-4000-8000-0000000000d3',
  'Rayo inoxidable', 10, 3000, 'item', 'inventory', 'classified', 'CLP'
);
set local session_replication_role = origin;
set local role authenticated;
create temp table every_account_answer as
select item
from jsonb_array_elements(
  public.assistant_supplier_stock_v1('pieza rara 77', null, 8) -> 'items'
) item;
select ok(exists (select 1 from every_account_answer
    where item ->> 'supplierName' = 'Mayorista Con Cuenta'),
  'with no names, a supplier with an account that sells us products is checked');
select ok(not exists (select 1 from every_account_answer
    where item ->> 'supplierName' in ('Tienda En Mantención', 'Distribuidor Cotiza')),
  'an account without product purchases is not, like the power company');
select ok((select count(*) from every_account_answer) <= 10,
  'never more than the receipt allows');
reset role;

-- El archivo no es todo el catálogo (20261213200000). Un número calza sólo
-- como número: el código SRM00290 de un pistón no es una «cámara 29». Y si
-- el archivo no trae lo buscado, la tienda del proveedor también se lee.
insert into public.supplier_catalog_feed_items(tenant_id, feed_id, supplier_id,
  supplier_sku, name, brand, stock, price_net, is_listed) values
('a1910000-0000-4000-8000-000000000001', 'a1910000-0000-4000-8000-000000000201',
 'a1910000-0000-4000-8000-000000000101', 'SRM00290',
 'Pistón Rockshox Cámara Aire SDLX Flight Attendant', 'RockShox', 0, 25539, true),
('a1910000-0000-4000-8000-000000000001', 'a1910000-0000-4000-8000-000000000201',
 'a1910000-0000-4000-8000-000000000101', 'C29', 'Cámara 29x1.95-2.10 A/V 48mm',
 'Vuelta', 50, 2726, true);
select is(public.supplier_stock_token_in_internal_v1('29', 'piston srm00290'), false,
  'a number inside a code is not that number');
select is(public.supplier_stock_token_in_internal_v1('29', 'camara 29x1.95-2.10'), true,
  'a number written as a number is');
select is(public.supplier_stock_token_in_internal_v1('2.1', 'camara 29x1.95-2.10'), true,
  '2.1 is the same measure as 2.10');
select ok(not has_function_privilege('authenticated',
  'public.supplier_stock_token_in_internal_v1(text,text)', 'EXECUTE'),
  'the comparison stays internal');
set local role authenticated;
create temp table feed_has_it as
select item
from jsonb_array_elements(
  public.assistant_supplier_stock_v1('camara 29', array['Mayorista Feed'], 8) -> 'items'
) item;
select is((select (item ->> 'totalMatches')::integer from feed_has_it
    where item ->> 'source' = 'feed'), 1,
  'the file finds the tube and not the piston');
select ok(not exists (select 1 from feed_has_it where item ->> 'source' = 'store'),
  'when the file has it, the file is the answer');
create temp table feed_lacks_it as
select item
from jsonb_array_elements(
  public.assistant_supplier_stock_v1('camara 27.5', array['Mayorista Feed'], 8) -> 'items'
) item;
select is((select (item ->> 'totalMatches')::integer from feed_lacks_it
    where item ->> 'source' = 'feed'), 0,
  'the file has no 27.5 tube');
select is((select item ->> 'supplierName' from feed_lacks_it
    where item ->> 'source' = 'store'), 'Mayorista Feed',
  'so the same supplier is also read by its store');
reset role;

-- 20261214170000. Un «no tiene» vale según qué lector lo dijo: la app anterior
-- no sabe comprobarlo y la lectura tiene que decirlo.
set local role authenticated;
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000104', 'camara 29', 'erp_browser', 'no_matches',
  '[]'::jsonb, 'https://mantencion.example.invalid', null,
  'erp_browser', 'page_cards', 'a1910000-0000-4000-8000-0000000000a1', 'signed_in');
select ok((select (item ? 'readerVersion') and item ->> 'readerVersion' is null
  from jsonb_array_elements(public.assistant_supplier_browser_readings_v1(
    'a1910000-0000-4000-8000-0000000000a1') -> 'items') item),
  'an app installed before this keeps recording, without its version');
reset role;
update public.supplier_store_readings set checked_at = clock_timestamp() - interval '3 minutes'
where request_id = 'a1910000-0000-4000-8000-0000000000a1';
set local role authenticated;
select ok((select payload #> '{items,0,recentReading}' = 'null'::jsonb
  from (select public.assistant_supplier_stock_v1('camara 29', array['tienda en mantencion'], 8) payload) b),
  'and its «it has none» is not reused: the next question reads again');
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000104', 'camara 29', 'erp_browser', 'no_matches',
  '[]'::jsonb, 'https://mantencion.example.invalid', null,
  'erp_browser', 'page_cards', 'a1910000-0000-4000-8000-0000000000a2', 'signed_in', '1.3.0');
reset role;
update public.supplier_store_readings set checked_at = clock_timestamp() - interval '3 minutes'
where request_id = 'a1910000-0000-4000-8000-0000000000a2';
set local role authenticated;
select is((select payload #>> '{items,0,recentReading,readerVersion}'
  from (select public.assistant_supplier_stock_v1('camara 29', array['tienda en mantencion'], 8) payload) b),
  '1.3.0', 'a reader that says its version is reused, with the version');
select is((select public.assistant_supplier_browser_readings_v1(
    'a1910000-0000-4000-8000-0000000000a2') #>> '{items,0,readerVersion}'),
  '1.3.0', 'and the gateway gets it with the reading');
select throws_ok($$select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000104', 'camara 29', 'erp_browser', 'no_matches',
  '[]'::jsonb, 'https://mantencion.example.invalid', null,
  'erp_browser', 'page_cards', 'a1910000-0000-4000-8000-0000000000a3', 'signed_in', 'nueva')$$,
  '22023', null, 'a version is three numbers');
select throws_ok($$select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'camara 29', 'woocommerce_store_api', 'no_matches',
  '[]'::jsonb, 'https://tienda.example.invalid', null,
  'server', null, null, null, '1.3.0')$$,
  '22023', null, 'the server has no reader version to say');

-- Un sitio caído no es uno que no abre desde este equipo.
select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000104', 'cadena 10v', 'erp_browser', 'site_down',
  '[]'::jsonb, 'https://mantencion.example.invalid', null,
  'erp_browser', null, 'a1910000-0000-4000-8000-0000000000a4', null, '1.3.0');
select is((select concat_ws(':', method, browser_last_failure_status, browser_consecutive_failures)
  from public.supplier_store_sources
  where supplier_id = 'a1910000-0000-4000-8000-000000000104'),
  'erp_browser:site_down:0',
  'a site that answers with its own error says so, does not rest, and how it is read stays');
select throws_ok($$select public.assistant_record_supplier_store_reading_v1(
  'a1910000-0000-4000-8000-000000000102', 'cadena 10v', 'none', 'site_down',
  '[]'::jsonb, 'https://tienda.example.invalid', null)$$,
  '22023', null, 'only the browser, which opened the page, says a site is down');
reset role;

-- El otro taller no ve las lecturas del primero.
select set_config('request.jwt.claims', jsonb_build_object('sub',
  'a1910000-0000-4000-8000-000000000013', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a1910000-0000-4000-8000-000000000013', true);
set local role authenticated;
select is((select count(*)::integer from public.supplier_store_readings), 0,
  'readings stay in their taller');
select is((select jsonb_array_length(public.assistant_supplier_browser_readings_v1(
    'a1910000-0000-4000-8000-0000000000f1') -> 'items')), 0,
  'and so does what the browser read for a request');
select is((select payload #>> '{items,0,offers,0,sku}'
  from (select public.assistant_supplier_stock_v1('motor sellado 118', null, 8) payload) b),
  'B118', 'each taller reads its own feed');
reset role;

-- Sin su fila en la lista de recibos, el turno que usa la herramienta muere
-- al anotar el recibo (2026-12-13, 20261213040000).
select results_eq(
  $$select risk, policy_decision, max_result_count
    from assistant_runtime.assistant_tool_receipt_contract_internal_v1('check_supplier_stock')$$,
  $$values ('read'::text, 'allowed'::text, 10)$$,
  'the receipt contract knows check_supplier_stock');

select * from finish();
rollback;
