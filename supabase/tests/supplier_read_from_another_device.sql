-- El sitio que no abre desde el equipo de quien pregunta lo lee otro equipo
-- de la misma tienda (20261214070000).
begin;
select no_plan();

-- Lo que la base mandaría a las apps abiertas: en `realtime.messages` donde
-- está el `realtime.send` de verdad (o el doble de la copia), y en una tabla
-- propia donde no hay ninguno.
do $setup$
begin
  if to_regprocedure('realtime.send(jsonb,text,text,boolean)') is null then
    create schema if not exists realtime;
    create table realtime.messages (
      payload jsonb, event text, topic text, private boolean
    );
    create function realtime.send(payload jsonb, event text, topic text, private boolean default true)
    returns void language sql as
    $send$ insert into realtime.messages values ($1, $2, $3, $4) $send$;
  else
    begin
      execute format(
        'create table realtime.%I partition of realtime.messages for values from (%L) to (%L)',
        'messages_supplier_read_test_' || pg_backend_pid()::text,
        date_trunc('day', current_timestamp),
        date_trunc('day', current_timestamp) + interval '1 day');
    exception when others then
      null; -- el día ya está abierto, o la copia no usa particiones
    end;
  end if;
end;
$setup$;
create temp view sent as
  select message.payload, message.topic
  from realtime.messages message
  where message.topic like 'table-changes:a2140000-%';

select has_table('public', 'supplier_store_read_requests', 'a read asked of another device');
select ok((select class.relrowsecurity from pg_class class
  where class.oid = 'public.supplier_store_read_requests'::regclass), 'with RLS');
select ok(not exists (
  select 1 from unnest(array['anon', 'authenticated']) role_name
  cross join unnest(array['INSERT', 'UPDATE', 'DELETE']) privilege
  where has_table_privilege(role_name, 'public.supplier_store_read_requests', privilege)),
  'nobody writes a request by hand');
select ok((select bool_and(
    has_function_privilege('authenticated', door, 'EXECUTE')
    and not has_function_privilege('anon', door, 'EXECUTE'))
  from unnest(array[
    'public.assistant_request_supplier_read_v1(uuid,text,uuid)',
    'public.assistant_supplier_read_request_v1(uuid,boolean)',
    'public.assistant_supplier_browser_readings_v1(uuid)',
    'public.assistant_note_unreadable_supplier_page_v1(uuid,jsonb)'
  ]) door), 'the doors are for signed-in callers only');
select ok(not has_function_privilege('authenticated',
  'public.supplier_account_state_internal_v1(uuid,uuid)', 'EXECUTE'),
  'the account helper stays internal');

insert into public.tenants(id, shop_name, owner_email) values
('a2140000-0000-4000-8000-000000000001', 'Lejos A', 'owner-a@example.invalid'),
('a2140000-0000-4000-8000-000000000002', 'Lejos B', 'owner-b@example.invalid');
insert into auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
('a2140000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
 'asker@example.invalid', '', now(), '{}', '{}', now(), now()),
('a2140000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
 'shop@example.invalid', '', now(), '{}', '{}', now(), now()),
('a2140000-0000-4000-8000-000000000013', 'authenticated', 'authenticated',
 'cash@example.invalid', '', now(), '{}', '{}', now(), now()),
('a2140000-0000-4000-8000-000000000014', 'authenticated', 'authenticated',
 'other@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles(user_id, tenant_id, role, permissions) values
('a2140000-0000-4000-8000-000000000011', 'a2140000-0000-4000-8000-000000000001', 'admin', '{}'),
('a2140000-0000-4000-8000-000000000012', 'a2140000-0000-4000-8000-000000000001', 'admin', '{}'),
('a2140000-0000-4000-8000-000000000013', 'a2140000-0000-4000-8000-000000000001', 'cashier', '{}'),
('a2140000-0000-4000-8000-000000000014', 'a2140000-0000-4000-8000-000000000002', 'admin', '{}');
insert into public.suppliers(id, tenant_id, name, website, is_active) values
('a2140000-0000-4000-8000-000000000101', 'a2140000-0000-4000-8000-000000000001',
 'Sólo Desde Chile', 'https://solochile.example.invalid/', true),
('a2140000-0000-4000-8000-000000000102', 'a2140000-0000-4000-8000-000000000001',
 'Otra Tienda', 'https://otra.example.invalid/', true),
('a2140000-0000-4000-8000-000000000103', 'a2140000-0000-4000-8000-000000000001',
 'Sin Sitio', null, true),
('a2140000-0000-4000-8000-000000000104', 'a2140000-0000-4000-8000-000000000002',
 'De La Otra Tienda', 'https://ajena.example.invalid/', true);
set local session_replication_role = replica;
insert into public.supplier_credentials (
  tenant_id, supplier_id, credential_kind, credential_key, origin_url, label,
  vault_secret_id, updated_at
) values (
  'a2140000-0000-4000-8000-000000000001', 'a2140000-0000-4000-8000-000000000101',
  'portal_password', 'default', 'https://solochile.example.invalid', 'Portal',
  'a2140000-0000-4000-8000-0000000000c1', clock_timestamp() - interval '1 day'
);
set local session_replication_role = origin;

create function pg_temp.act_as(p_user text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', p_user, true);
end;
$$;
create temp table asked(label text primary key, id uuid);
grant select, insert on asked to authenticated;

-- ── Pedirlo ────────────────────────────────────────────────────────────────
select pg_temp.act_as('a2140000-0000-4000-8000-000000000013');
set local role authenticated;
select throws_ok($$select public.assistant_request_supplier_read_v1(
  'a2140000-0000-4000-8000-000000000101', 'camara 29')$$,
  '42501', null, 'whoever cannot see purchases asks for nothing');
select throws_ok($$select public.assistant_supplier_read_request_v1(null, false)$$,
  '42501', null, 'and sees no request either');
reset role;

select pg_temp.act_as('a2140000-0000-4000-8000-000000000011');
set local role authenticated;
select throws_ok($$select public.assistant_request_supplier_read_v1(
  'a2140000-0000-4000-8000-000000000101', ' c ')$$,
  '22023', null, 'a search has at least two letters');
select throws_ok($$select public.assistant_request_supplier_read_v1(
  'a2140000-0000-4000-8000-000000000103', 'camara 29')$$,
  '42501', null, 'without a website there is nothing to open');
select throws_ok($$select public.assistant_request_supplier_read_v1(
  'a2140000-0000-4000-8000-000000000104', 'camara 29')$$,
  '42501', null, 'the supplier of another shop does not exist here');
insert into asked select 'first', (public.assistant_request_supplier_read_v1(
  'a2140000-0000-4000-8000-000000000101', '  camara 29 ') ->> 'requestId')::uuid;
select ok((select id is not null from asked where label = 'first'), 'the request has an id');
select is((select public.assistant_supplier_browser_readings_v1(id) - 'authorityTenantId'
  from asked where label = 'first'),
  '{"items": [], "claimed": false}'::jsonb,
  'until a device takes it, the gateway knows nobody has');
reset role;
select is((select query || ':' || requested_by from public.supplier_store_read_requests),
  'camara 29:a2140000-0000-4000-8000-000000000011',
  'the request says what and who asks');
select is((select jsonb_agg(jsonb_build_object('topic', topic, 'table', payload ->> 'table',
      'operation', payload ->> 'operation', 'rows', payload -> 'rows'))
    from sent where payload ->> 'table' = 'supplier_store_read_requests'),
  (select jsonb_build_array(jsonb_build_object(
      'topic', 'table-changes:a2140000-0000-4000-8000-000000000001',
      'table', 'supplier_store_read_requests', 'operation', 'insert',
      'rows', jsonb_build_array(jsonb_build_object('id', id))))
    from asked where label = 'first'),
  'the open apps of that shop hear only its id');

-- ── Verlo y tomarlo ────────────────────────────────────────────────────────
select pg_temp.act_as('a2140000-0000-4000-8000-000000000014');
set local role authenticated;
select is((select public.assistant_supplier_read_request_v1(id, false) -> 'request'
  from asked where label = 'first'), 'null'::jsonb, 'another shop does not see it');
select is((select public.assistant_supplier_read_request_v1(id, true) -> 'request'
  from asked where label = 'first'), 'null'::jsonb, 'nor takes it');
select is(public.assistant_supplier_read_request_v1(null, false) -> 'request',
  'null'::jsonb, 'nor finds it by asking what is open');
reset role;

select pg_temp.act_as('a2140000-0000-4000-8000-000000000012');
set local role authenticated;
select is((select (public.assistant_supplier_read_request_v1(id, false) -> 'request') - 'requestId'
  from asked where label = 'first'),
  jsonb_build_object(
    'supplierId', 'a2140000-0000-4000-8000-000000000101',
    'supplierName', 'Sólo Desde Chile',
    'website', 'https://solochile.example.invalid/',
    'browserMethod', null,
    'query', 'camara 29',
    'otherNames', '[]'::jsonb,
    'hasAccount', true,
    'accountSignInMayBeTried', true),
  'the device of the shop sees what to read, and no address it did not know');
select is(public.assistant_supplier_read_request_v1(null, false) #>> '{request,requestId}',
  (select id::text from asked where label = 'first'),
  'a device that comes back from a cut finds the open one');
select throws_ok($$select public.assistant_supplier_read_request_v1(null, true)$$,
  '22023', null, 'only a named request is taken');
-- La misma regla de la cuenta que la puerta del asistente.
select is(
  (select jsonb_build_object('hasAccount', request -> 'hasAccount',
      'accountSignInMayBeTried', request -> 'accountSignInMayBeTried')
    from (select public.assistant_supplier_read_request_v1(id, false) -> 'request' request
      from asked where label = 'first') seen),
  (select jsonb_build_object('hasAccount', item -> 'hasAccount',
      'accountSignInMayBeTried', item -> 'accountSignInMayBeTried')
    from jsonb_array_elements(public.assistant_supplier_stock_v1(
      'camara 29', array['solo desde chile'], 8) -> 'items') item),
  'both doors say the same of the account');
select is((select public.assistant_supplier_read_request_v1(id, true) #>> '{request,supplierName}'
  from asked where label = 'first'), 'Sólo Desde Chile', 'the first device to take it has it');
select is((select public.assistant_supplier_read_request_v1(id, true) -> 'request'
  from asked where label = 'first'), 'null'::jsonb, 'a second one does not');
select is((select public.assistant_supplier_read_request_v1(id, false) -> 'request'
  from asked where label = 'first'), 'null'::jsonb, 'and it is no longer open');
reset role;

-- ── La lectura vuelve a quien preguntó ─────────────────────────────────────
select pg_temp.act_as('a2140000-0000-4000-8000-000000000011');
set local role authenticated;
select is((select public.assistant_supplier_browser_readings_v1(id) ->> 'claimed'
  from asked where label = 'first'), 'true', 'the gateway knows someone is reading it');
-- El equipo propio no alcanzó el sitio; su falla no es la respuesta del otro.
select public.assistant_record_supplier_store_reading_v1(
  'a2140000-0000-4000-8000-000000000101', 'camara 29', 'erp_browser', 'unreachable',
  '[]'::jsonb, 'https://solochile.example.invalid', null, 'erp_browser', null,
  (select id from asked where label = 'first'), null);
select is((select jsonb_array_length(public.assistant_supplier_browser_readings_v1(id) -> 'items')
  from asked where label = 'first'), 0,
  'only the reading of the device that took it counts');
reset role;

select pg_temp.act_as('a2140000-0000-4000-8000-000000000012');
set local role authenticated;
select public.assistant_record_supplier_store_reading_v1(
  'a2140000-0000-4000-8000-000000000102', 'camara 29', 'erp_browser', 'ok',
  '[{"name":"Cámara de otra tienda","price":1}]'::jsonb, 'https://otra.example.invalid', null,
  'erp_browser', 'page_cards', (select id from asked where label = 'first'), null);
select public.assistant_record_supplier_store_reading_v1(
  'a2140000-0000-4000-8000-000000000101', 'camara 29', 'erp_browser', 'ok',
  '[{"name":"Cámara 29x2.10","price":2345}]'::jsonb, 'https://solochile.example.invalid', null,
  'erp_browser', 'page_cards', (select id from asked where label = 'first'), 'signed_in');
reset role;

select pg_temp.act_as('a2140000-0000-4000-8000-000000000011');
set local role authenticated;
select is((select jsonb_agg(jsonb_build_object('supplier', item ->> 'entityId',
      'status', item ->> 'status', 'session', item ->> 'accountSession',
      'price', item #> '{offers,0,price}'))
    from asked cross join lateral jsonb_array_elements(
      public.assistant_supplier_browser_readings_v1(asked.id) -> 'items') item
    where asked.label = 'first'),
  '[{"supplier":"a2140000-0000-4000-8000-000000000101","status":"ok",
     "session":"signed_in","price":2345}]'::jsonb,
  'the asker gets that supplier read by the other device, with its session');
select is((select public.assistant_supplier_stock_v1('camara 29', array['solo desde chile'], 8)
    #>> '{items,0,recentReading,status}'), 'ok',
  'and the next question reuses it');
reset role;
select is((select concat_ws(':', method, browser_consecutive_failures)
  from public.supplier_store_sources
  where supplier_id = 'a2140000-0000-4000-8000-000000000101'), 'erp_browser:0',
  'a reading from the other device clears the silence of the first');

select pg_temp.act_as('a2140000-0000-4000-8000-000000000014');
set local role authenticated;
select is((select public.assistant_supplier_browser_readings_v1(id) - 'authorityTenantId'
  from asked where label = 'first'), '{"items": []}'::jsonb,
  'another shop gets nothing, not even that it exists');
reset role;

-- ── Vence, y tiene freno ───────────────────────────────────────────────────
select pg_temp.act_as('a2140000-0000-4000-8000-000000000011');
set local role authenticated;
insert into asked select 'late', (public.assistant_request_supplier_read_v1(
  'a2140000-0000-4000-8000-000000000101', 'camara 26') ->> 'requestId')::uuid;
reset role;
update public.supplier_store_read_requests set claim_until = clock_timestamp() - interval '1 second'
where id = (select id from asked where label = 'late');
select pg_temp.act_as('a2140000-0000-4000-8000-000000000012');
set local role authenticated;
select is((select public.assistant_supplier_read_request_v1(id, false) -> 'request'
  from asked where label = 'late'), 'null'::jsonb, 'a request nobody took in time is over');
select is((select public.assistant_supplier_read_request_v1(id, true) -> 'request'
  from asked where label = 'late'), 'null'::jsonb, 'and can no longer be taken');
reset role;

insert into public.supplier_store_read_requests (
  tenant_id, supplier_id, query, requested_by, created_at, claim_until)
select 'a2140000-0000-4000-8000-000000000001', 'a2140000-0000-4000-8000-000000000101',
  'vieja', 'a2140000-0000-4000-8000-000000000011',
  clock_timestamp() - interval '2 days', clock_timestamp() - interval '2 days';
insert into public.supplier_store_read_requests (
  tenant_id, supplier_id, query, requested_by, claim_until)
select 'a2140000-0000-4000-8000-000000000001', 'a2140000-0000-4000-8000-000000000101',
  'camara ' || n, 'a2140000-0000-4000-8000-000000000011', clock_timestamp()
from generate_series(1, 37) n;
select pg_temp.act_as('a2140000-0000-4000-8000-000000000011');
set local role authenticated;
select ok((public.assistant_request_supplier_read_v1(
  'a2140000-0000-4000-8000-000000000101', 'camara 24') ->> 'requestId') is not null,
  'the fortieth in ten minutes still goes');
select is(public.assistant_request_supplier_read_v1(
  'a2140000-0000-4000-8000-000000000101', 'camara 20') -> 'requestId', 'null'::jsonb,
  'the next one does not: each opens a browser somewhere');
reset role;
select is((select count(*)::integer from public.supplier_store_read_requests where query = 'vieja'),
  0, 'yesterday''s requests are gone');

-- ── La muestra de una página que no se entendió ────────────────────────────
select pg_temp.act_as('a2140000-0000-4000-8000-000000000012');
set local role authenticated;
select is(public.assistant_note_unreadable_supplier_page_v1(
  'a2140000-0000-4000-8000-000000000101', '{"path":"/Buscar","html":"<div>"}'::jsonb)
  ->> 'recorded', 'true', 'the last page nobody understood is kept');
select is(public.assistant_note_unreadable_supplier_page_v1(
  'a2140000-0000-4000-8000-000000000104', '{"path":"/"}'::jsonb) ->> 'recorded', 'false',
  'never for the supplier of another shop');
select throws_ok($$select public.assistant_note_unreadable_supplier_page_v1(
  'a2140000-0000-4000-8000-000000000101', '[]'::jsonb)$$, '22023', null, 'it is an object');
select throws_ok($$select public.assistant_note_unreadable_supplier_page_v1(
  'a2140000-0000-4000-8000-000000000101',
  jsonb_build_object('html', repeat('x', 17000)))$$, '22023', null, 'and a small one');
reset role;
select is((select unreadable_page ->> 'path' from public.supplier_store_sources
  where supplier_id = 'a2140000-0000-4000-8000-000000000101'), '/Buscar', 'one per supplier');

select * from finish();
rollback;
