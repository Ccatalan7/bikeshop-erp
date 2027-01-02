-- Quién recibe lo que se pide en AliExpress (20270101220000). Datos inventados.
begin;
select plan(13);

insert into public.tenants (id, shop_name) values
  ('9f010122-0000-4000-8000-000000000001', 'Recibe A'),
  ('9f010122-0000-4000-8000-000000000002', 'Sin conexión');
insert into public.aliexpress_connections (tenant_id) values ('9f010122-0000-4000-8000-000000000001');

select is(public.chilean_tax_id_internal('11.111.111-1'), '11111111-1', 'el RUT queda sin puntos');
select is(public.chilean_tax_id_internal('10.000.013-k'), '10000013-K', 'con su K en mayúscula');
select is(public.chilean_tax_id_internal('11.111.111-2'), null, 'un dígito verificador que no calza no sirve');
select is(public.chilean_tax_id_internal('123'), null, 'ni uno a medias');

select ok(public.save_aliexpress_receiver_internal('9f010122-0000-4000-8000-000000000001', ' Persona   Inventada ', '11.111.111-1', '+56 9 1234 5678'), 'se guarda');
select throws_ok($$select public.save_aliexpress_receiver_internal('9f010122-0000-4000-8000-000000000001', 'Persona', '11111111-1', '912345678')$$, '22023', 'receiver_name_needs_two_words', 'pide el apellido');
select throws_ok($$select public.save_aliexpress_receiver_internal('9f010122-0000-4000-8000-000000000001', 'Persona Inventada', '11111111-2', '912345678')$$, '22023', 'receiver_tax_id_not_valid', 'y un RUT que calce');
select throws_ok($$select public.save_aliexpress_receiver_internal('9f010122-0000-4000-8000-000000000001', 'Persona Inventada', '11111111-1', '322345678')$$, '22023', 'receiver_phone_not_valid', 'y un celular');
select throws_ok($$select public.save_aliexpress_receiver_internal('9f010122-0000-4000-8000-000000000002', 'Persona Inventada', '11111111-1', '912345678')$$, '22023', 'aliexpress_not_connected', 'sin cuenta conectada no hay a quién entregar');

select set_config('request.jwt.claims', '{"role":"authenticated"}', true);
select throws_ok($$select public.get_aliexpress_receiver('9f010122-0000-4000-8000-000000000001')$$, '42501', 'aliexpress_requires_service_role', 'una persona no lo lee');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is(public.get_aliexpress_receiver('9f010122-0000-4000-8000-000000000001'),
  '{"name": "Persona Inventada", "tax_id": "11111111-1", "phone": "912345678"}'::jsonb, 'el servidor lo lee limpio');
select is(public.get_aliexpress_receiver('9f010122-0000-4000-8000-000000000002'), null, 'y el de otro taller no existe');
select is((select count(*)::integer from vault.secrets where name = 'aliexpress_receiver:9f010122-0000-4000-8000-000000000001'), 1, 'hay uno solo');

select * from finish();
rollback;
