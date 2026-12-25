-- La conexión de Instagram y Messenger se renueva sola (20261225130000).
begin;
select plan(16);
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
insert into public.tenants (id, shop_name) values ('9f225130-0000-4000-8000-000000000001', 'Llave A');
insert into public.meta_channels (id, tenant_id, provider, external_account_id, display_name, is_active, token_expires_at) values
  ('9f225130-0001-4000-8000-000000000001', '9f225130-0000-4000-8000-000000000001', 'instagram', 'ig-llave', 'Instagram', true, now() + interval '10 days'),
  ('9f225130-0001-4000-8000-000000000002', '9f225130-0000-4000-8000-000000000001', 'facebook_messenger', 'fb-llave', 'Página', true, now() + interval '40 days');

-- Conectada antes de que se guardara la llave del negocio: sólo se avisa.
select public.renew_meta_connections();
select ok((select body like 'Vence el %' and route = '/settings/meta' and read_at is null from public.erp_notifications where tenant_id = '9f225130-0000-4000-8000-000000000001' and type = 'meta_connection_expires'), 'a quince días avisa que hay que conectar de nuevo');
select is((select count(*)::integer from net.http_request_queue where body ->> 'tenant_id' = '9f225130-0000-4000-8000-000000000001'), 0, 'y no pide renovar lo que no tiene');
update public.erp_notifications set read_at = now() where tenant_id = '9f225130-0000-4000-8000-000000000001';
select public.renew_meta_connections();
select ok((select read_at is not null from public.erp_notifications where tenant_id = '9f225130-0000-4000-8000-000000000001' and type = 'meta_connection_expires'), 'no lo repite cada día');

-- Conectada otra vez: los canales y después la llave.
update public.erp_notifications set read_at = null where tenant_id = '9f225130-0000-4000-8000-000000000001';
update public.meta_channels set token_expires_at = now() + interval '60 days' where tenant_id = '9f225130-0000-4000-8000-000000000001';
select public.store_meta_business_credential('9f225130-0000-4000-8000-000000000001', 'llave-1', now() + interval '60 days');
select ok((select read_at is not null from public.erp_notifications where tenant_id = '9f225130-0000-4000-8000-000000000001' and type = 'meta_connection_expires'), 'al conectar, el aviso se da por visto');
select public.renew_meta_connections();
select ok((select ticket_hash is null from public.meta_business_connections where tenant_id = '9f225130-0000-4000-8000-000000000001'), 'recién conectada no se renueva');

-- A 45 días de vencer se pide, con un boleto que sirve una vez.
update public.meta_business_connections set expires_at = now() + interval '44 days' where tenant_id = '9f225130-0000-4000-8000-000000000001';
select public.renew_meta_connections();
select ok((select ticket_hash is not null and ticket_until > now() from public.meta_business_connections where tenant_id = '9f225130-0000-4000-8000-000000000001'), 'a 45 días de vencer se renueva');
select is((select count(*)::integer from net.http_request_queue where body ->> 'tenant_id' = '9f225130-0000-4000-8000-000000000001'), 1, 'con un solo pedido');
update public.meta_business_connections set ticket_hash = encode(extensions.digest('boleto', 'sha256'), 'hex') where tenant_id = '9f225130-0000-4000-8000-000000000001';
select is(public.redeem_meta_renewal('9f225130-0000-4000-8000-000000000001', 'otro'), null, 'un boleto cualquiera no vale');
select is(public.redeem_meta_renewal('9f225130-0000-4000-8000-000000000001', 'boleto'), 'llave-1', 'el suyo entrega la llave');
select is(public.redeem_meta_renewal('9f225130-0000-4000-8000-000000000001', 'boleto'), null, 'una sola vez');

select public.note_meta_renewal_failure('9f225130-0000-4000-8000-000000000001', 'graph_http_400');
select is((select last_error from public.meta_business_connections where tenant_id = '9f225130-0000-4000-8000-000000000001'), 'graph_http_400', 'queda anotado por qué no se pudo');
select public.store_meta_business_credential('9f225130-0000-4000-8000-000000000001', 'llave-2', now() + interval '60 days');
select ok((select last_error is null and expires_at > now() + interval '59 days'
    and (select decrypted_secret from vault.decrypted_secrets where id = vault_secret_id) = 'llave-2'
  from public.meta_business_connections where tenant_id = '9f225130-0000-4000-8000-000000000001'), 'renovada, la nueva ocupa su lugar');

-- Ya vencida, Meta no la renueva.
update public.meta_business_connections set expires_at = now() - interval '1 day', ticket_hash = null where tenant_id = '9f225130-0000-4000-8000-000000000001';
select public.renew_meta_connections();
select ok((select ticket_hash is null from public.meta_business_connections where tenant_id = '9f225130-0000-4000-8000-000000000001'), 'una vencida no se pide');

select set_config('request.jwt.claims', '{"role":"authenticated"}', true);
select throws_ok($$select public.redeem_meta_renewal('9f225130-0000-4000-8000-000000000001', 'x')$$, '42501', null, 'una persona no la pide');
select throws_ok($$select public.store_meta_business_credential('9f225130-0000-4000-8000-000000000001', 'x', null)$$, '42501', null, 'ni guarda una llave');
set local role authenticated;
select throws_ok($$select * from public.meta_business_connections$$, '42501', null, 'ni mira la conexión');
reset role;
select * from finish();
rollback;
