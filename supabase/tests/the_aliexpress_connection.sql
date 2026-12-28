-- La conexión oficial con AliExpress (20261228070000).
begin;
select plan(33);

insert into public.tenants (id, shop_name) values
  ('9f228070-0000-4000-8000-000000000001', 'Conexión A'),
  ('9f228070-0000-4000-8000-000000000002', 'Conexión B');
insert into auth.users (id, email, instance_id, aud, role) values
  ('9f228070-0001-4000-8000-000000000001', 'conecta-a@example.test', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated'),
  ('9f228070-0001-4000-8000-000000000002', 'mira-a@example.test', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
delete from public.user_profiles where user_id in ('9f228070-0001-4000-8000-000000000001', '9f228070-0001-4000-8000-000000000002');
insert into public.user_profiles (user_id, tenant_id, role, is_active, permissions) values
  ('9f228070-0001-4000-8000-000000000001', '9f228070-0000-4000-8000-000000000001', 'admin', true, '{}'::jsonb),
  ('9f228070-0001-4000-8000-000000000002', '9f228070-0000-4000-8000-000000000001', 'mechanic', true, '{}'::jsonb);

-- El aviso abre su carro, donde se conecta (20261228090000).
insert into public.suppliers (id, tenant_id, name, website) values
  ('9f228070-0003-4000-8000-000000000001', '9f228070-0000-4000-8000-000000000001', 'AliExpress', 'https://es.aliexpress.com');

create temporary table paso (state text) on commit drop;
grant all on paso to authenticated, service_role;

-- Quién conecta.
set local role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"9f228070-0001-4000-8000-000000000002"}', true);
select throws_ok($$select public.start_aliexpress_connection_v1()$$, '42501', 'aliexpress_not_allowed', 'quien no cambia ajustes no conecta la cuenta');
select is(public.aliexpress_connection_v1() ->> 'state', 'none', 'el equipo ve que no hay conexión');
select is((public.aliexpress_connection_v1() ->> 'can_connect')::boolean, false, 'y que no es quien la conecta');
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"9f228070-0001-4000-8000-000000000001"}', true);
insert into paso select public.start_aliexpress_connection_v1();
select ok((select state ~ '^ae_[0-9a-f]{64}$' from paso), 'quien administra recibe un permiso de un solo uso');
select is(public.aliexpress_connection_v1() ->> 'state', 'none', 'pedirlo no es estar conectado');
select throws_ok($$select * from public.aliexpress_connections$$, '42501', null, 'nadie mira la tabla');
select throws_ok($$select public.redeem_aliexpress_state('x')$$, '42501', null, 'ni canjea el permiso');
select throws_ok($$select public.get_aliexpress_access_token('9f228070-0000-4000-8000-000000000001')$$, '42501', null, 'ni pide la llave');
reset role;

-- La vuelta.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is(public.redeem_aliexpress_state('ae_otro'), null, 'un permiso cualquiera no vale');
select is(public.redeem_aliexpress_state((select state from paso)),
  '{"tenant_id":"9f228070-0000-4000-8000-000000000001","actor":"9f228070-0001-4000-8000-000000000001"}'::jsonb,
  'el suyo dice de qué taller y quién');
select is(public.redeem_aliexpress_state((select state from paso)), null, 'una sola vez');
update public.aliexpress_connections set state_hash = encode(extensions.digest('ae_tarde', 'sha256'), 'hex'), state_until = now() - interval '1 second'
 where tenant_id = '9f228070-0000-4000-8000-000000000001';
select is(public.redeem_aliexpress_state('ae_tarde'), null, 'pasados los quince minutos tampoco');

select throws_ok($$select public.store_aliexpress_connection('9f228070-0000-4000-8000-000000000001', null, null, 'a', now(), '', now(), null, null)$$,
  '22023', 'aliexpress_tokens_missing', 'media conexión no se guarda');
select ok(public.store_aliexpress_connection('9f228070-0000-4000-8000-000000000001', '9f228070-0001-4000-8000-000000000001', null,
  'uso-1', now() + interval '30 days', 'renueva-1', now() + interval '60 days', 'compras@example.test', '123'), 'con las dos llaves queda conectada');
select is(public.get_aliexpress_access_token('9f228070-0000-4000-8000-000000000001'), 'uso-1', 'el servidor lee la de uso');
select is(public.get_aliexpress_access_token('9f228070-0000-4000-8000-000000000002'), null, 'otro taller no tiene');
select is((select count(*)::integer from public.aliexpress_connections
  where to_jsonb(aliexpress_connections)::text ~ 'uso-1|renueva-1'), 0, 'la tabla no tiene las llaves');

-- La renovación.
select is(public.renew_aliexpress_connections(), 0, 'recién conectada no se renueva');
update public.aliexpress_connections set renewed_at = now() - interval '16 days', access_until = now() + interval '14 days', refresh_until = now() + interval '44 days'
 where tenant_id = '9f228070-0000-4000-8000-000000000001';
select is(public.renew_aliexpress_connections(), 1, 'a mitad de plazo se pide');
select is((select count(*)::integer from net.http_request_queue where body ->> 'tenant_id' = '9f228070-0000-4000-8000-000000000001'
  and body ->> 'action' = 'renew'), 1, 'con un pedido');
update public.aliexpress_connections set ticket_hash = encode(extensions.digest('boleto', 'sha256'), 'hex')
 where tenant_id = '9f228070-0000-4000-8000-000000000001';
select is(public.redeem_aliexpress_renewal('9f228070-0000-4000-8000-000000000001', 'otro'), null, 'un boleto cualquiera no vale');
create temporary table renueva on commit drop as
  select public.redeem_aliexpress_renewal('9f228070-0000-4000-8000-000000000001', 'boleto') as r;
select is((select r ->> 'refresh_token' from renueva), 'renueva-1', 'el suyo entrega la llave que renueva');
select is(public.redeem_aliexpress_renewal('9f228070-0000-4000-8000-000000000001', 'boleto'), null, 'una sola vez');
select ok(public.store_aliexpress_connection('9f228070-0000-4000-8000-000000000001', null, (select (r ->> 'renewal_id')::uuid from renueva),
  'uso-2', now() + interval '30 days', 'renueva-2', now() + interval '44 days', null, null), 'lo renovado ocupa su lugar');
select ok((select account = 'compras@example.test' and connected_by = '9f228070-0001-4000-8000-000000000001' and last_error is null
  from public.aliexpress_connections where tenant_id = '9f228070-0000-4000-8000-000000000001'), 'y no cambia quién conectó ni la cuenta');

-- Una renovación lenta no pisa a quien autorizó de nuevo.
select ok(not public.store_aliexpress_connection('9f228070-0000-4000-8000-000000000001', null, (select (r ->> 'renewal_id')::uuid from renueva),
  'vieja', now() + interval '30 days', 'vieja', now() + interval '44 days', null, null), 'una respuesta atrasada se descarta');
select is(public.get_aliexpress_access_token('9f228070-0000-4000-8000-000000000001'), 'uso-2', 'y queda la más nueva');

-- Si AliExpress no renueva.
update public.aliexpress_connections set renewal_id = '9f228070-0002-4000-8000-000000000001' where tenant_id = '9f228070-0000-4000-8000-000000000001';
select public.note_aliexpress_failure('9f228070-0000-4000-8000-000000000001', '9f228070-0002-4000-8000-000000000001', 'token_refresh_IllegalRefreshToken');
select is((select last_error from public.aliexpress_connections where tenant_id = '9f228070-0000-4000-8000-000000000001'),
  'token_refresh_IllegalRefreshToken', 'queda anotado por qué');

-- Diez días antes de que haya que autorizar otra vez.
update public.aliexpress_connections set refresh_until = now() + interval '9 days' where tenant_id = '9f228070-0000-4000-8000-000000000001';
select public.renew_aliexpress_connections();
select ok((select body like 'Vence el %' and route = '/purchases/cart/9f228070-0003-4000-8000-000000000001' and read_at is null from public.erp_notifications
  where tenant_id = '9f228070-0000-4000-8000-000000000001' and type = 'aliexpress_connection_expires'), 'avisa en la campana');
update public.erp_notifications set read_at = now() where tenant_id = '9f228070-0000-4000-8000-000000000001';
select public.renew_aliexpress_connections();
select ok((select read_at is not null from public.erp_notifications
  where tenant_id = '9f228070-0000-4000-8000-000000000001' and type = 'aliexpress_connection_expires'), 'una sola vez por vencimiento');
update public.aliexpress_connections set renewed_at = now() - interval '61 days', access_until = now() - interval '1 day', refresh_until = now() - interval '1 day'
 where tenant_id = '9f228070-0000-4000-8000-000000000001';
select is(public.renew_aliexpress_connections(), 0, 'vencida no se pide');
select is(public.get_aliexpress_access_token('9f228070-0000-4000-8000-000000000001'), null, 'ni se usa');

set local role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"9f228070-0001-4000-8000-000000000002"}', true);
select is(public.aliexpress_connection_v1() ->> 'state', 'ended', 'y el equipo ve que terminó');
reset role;

select * from finish();
rollback;
