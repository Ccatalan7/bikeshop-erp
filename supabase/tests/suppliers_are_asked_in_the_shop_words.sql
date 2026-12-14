-- A los proveedores se les pregunta con las palabras del taller
-- (20261214200000, R-89).
begin;
select no_plan();

select ok((select bool_and(not has_function_privilege(role_name, door, 'EXECUTE'))
  from unnest(array['anon', 'authenticated']) role_name
  cross join unnest(array[
    'private.supplier_word_stem_v1(text)',
    'private.supplier_query_words_v1(text)',
    'private.supplier_query_other_names_v1(uuid,text)',
    'private.supplier_feed_stock_v1(uuid,text[],uuid[],integer)'
  ]) door), 'the helpers stay internal');

insert into public.tenants(id, shop_name, owner_email) values
('a2142000-0000-4000-8000-000000000001', 'Palabras A', 'owner-a@example.invalid'),
('a2142000-0000-4000-8000-000000000002', 'Palabras B', 'owner-b@example.invalid');
insert into auth.users(id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
('a2142000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
 'palabras-a@example.invalid', '', now(), '{}', '{}', now(), now());
insert into public.user_profiles(user_id, tenant_id, role, permissions) values
('a2142000-0000-4000-8000-000000000011', 'a2142000-0000-4000-8000-000000000001', 'admin', '{}');

-- El vocabulario de la prueba, del taller A. El compartido no está en la copia.
delete from public.catalog_search_terms where tenant_id is null;
insert into public.catalog_search_terms(tenant_id, concept, kind, terms, broader, phrases) values
('a2142000-0000-4000-8000-000000000001', 'cassette', 'part',
 array['pinon', 'pinones', 'cassette', 'cassettes', 'sprocket'], array['transmision'], array['rueda libre']),
('a2142000-0000-4000-8000-000000000001', 'disco', 'part',
 array['rotor', 'rotores', 'disco', 'discos'], array['freno'], array['disco de freno']),
('a2142000-0000-4000-8000-000000000001', 'liquido_freno', 'part',
 array['dot'], array['freno'], array['liquido de freno', 'liquido de frenos', 'aceite mineral']),
('a2142000-0000-4000-8000-000000000001', 'ruta', 'attribute',
 array['ruta', 'carretera'], '{}', '{}');

-- Cómo se llaman las cosas en el catálogo del taller.
insert into public.products(tenant_id, name, sku, price, cost, product_type, is_service, track_stock)
select 'a2142000-0000-4000-8000-000000000001', name, 'PAL-' || ordinal, 1000, 500, 'product', false, true
from unnest(array[
  'PIÑON CASSETTE 8V 11-32', 'Piñón atornillado 7v', 'Piñones 9v 11-34', 'PIÑÓN CASSETTE 11V',
  'PIÑON 6V', 'Cassette 10v',
  'Disco freno 160', 'DISCO 180 6 PERNOS', 'Disco ventilado 203', 'Rotor 160 centerlock',
  'Rotor 180', 'ROTOR 203',
  'Aceite mineral 100ml', 'ACEITE MINERAL 1000ML', 'Aceite Mineral Azul',
  'Líquido de freno DOT 5.1', 'Liquido frenos DOT 4', 'LÍQUIDO DE FRENO 120ML',
  'Sprocket BMX'
]) with ordinality as listed(name, ordinal);

create function pg_temp.names(p_query text, p_tenant uuid default 'a2142000-0000-4000-8000-000000000001')
returns text[] language sql as
$$ select private.supplier_query_other_names_v1(p_tenant, p_query) $$;

select is(pg_temp.names('cassette 11v'), array['piñon 11v'],
  'a cassette is also asked as the catalog writes it, with its eñe');
select is(pg_temp.names('Piñón 8V'), array['cassette 8v'],
  'and the other way round');
select is(pg_temp.names('rotor 160 centerlock'), array['disco 160 centerlock'],
  'what comes after the part stays as asked');
select is(pg_temp.names('shimano cassettes 11v'), array['shimano piñon 11v'],
  'and what comes before too; a plural is the same word');
select is(pg_temp.names('líquido frenos mineral'), array['aceite mineral'],
  'a name of two words, without saying mineral twice');
select is(pg_temp.names('sprocket 16'), array['piñon 16', 'cassette 16'],
  'at most two names, the most used first');
select ok(not 'sprocket 11v' = any(pg_temp.names('cassette 11v')),
  'a name the shop hardly uses only wastes time');
select is(pg_temp.names('bicicleta de ruta'), '{}'::text[],
  'an attribute is not a part');
select is(pg_temp.names('casco'), '{}'::text[], 'a part without other names has none');
select is(pg_temp.names(''), '{}'::text[], 'nothing asked, nothing to rename');
select is(pg_temp.names('cassette 11v', 'a2142000-0000-4000-8000-000000000002'), '{}'::text[],
  'another taller keeps its own words');

-- El archivo del proveedor escribe «Piñón» y nunca «cassette».
insert into public.suppliers(id, tenant_id, name, website, is_active) values
('a2142000-0000-4000-8000-000000000101', 'a2142000-0000-4000-8000-000000000001',
 'Mayorista Con Archivo', 'https://archivo.example.invalid/', true),
('a2142000-0000-4000-8000-000000000102', 'a2142000-0000-4000-8000-000000000001',
 'Tienda Lejana', 'https://lejana.example.invalid/', true);
insert into public.supplier_catalog_feeds(id, tenant_id, supplier_id, format,
  endpoint_template, account_discount_percent, last_ok_at, last_status) values
('a2142000-0000-4000-8000-000000000201', 'a2142000-0000-4000-8000-000000000001',
 'a2142000-0000-4000-8000-000000000101', 'mkr_csv_v1',
 'https://archivo.example.invalid/catalog?t={token}', 0, now(), 'ok');
insert into public.supplier_catalog_feed_items(tenant_id, feed_id, supplier_id,
  supplier_sku, name, brand, stock, price_net, is_listed) values
('a2142000-0000-4000-8000-000000000001', 'a2142000-0000-4000-8000-000000000201',
 'a2142000-0000-4000-8000-000000000101', 'P11', 'Piñón SRAM PG1130 11V 11-42T', 'SRAM', 3, 53744, true),
('a2142000-0000-4000-8000-000000000001', 'a2142000-0000-4000-8000-000000000201',
 'a2142000-0000-4000-8000-000000000101', 'P12', 'Piñón SRAM PG1230 12V 11-50T', 'SRAM', 5, 73744, true),
('a2142000-0000-4000-8000-000000000001', 'a2142000-0000-4000-8000-000000000201',
 'a2142000-0000-4000-8000-000000000101', 'PA1', 'Pastilla orgánica DB8', 'SRAM', 9, 8490, true);

select set_config('request.jwt.claims', jsonb_build_object('sub',
  'a2142000-0000-4000-8000-000000000011', 'role', 'authenticated')::text, true);
select set_config('request.jwt.claim.sub', 'a2142000-0000-4000-8000-000000000011', true);
set local role authenticated;
create temp table cassette as
select public.assistant_supplier_stock_v1('cassette 11v', array['Mayorista Con Archivo'], 8) as payload;
select is((select payload -> 'otherNames' from cassette), '["piñon 11v"]'::jsonb,
  'the gateway gets the other names, for the stores and the app');
select is((select jsonb_array_length(payload -> 'items') from cassette), 1,
  'the file has it by its other name, so its store is not read too');
select is((select concat_ws(':', payload #>> '{items,0,totalMatches}',
    payload #>> '{items,0,offers,0,sku}', payload #>> '{items,0,searchedAs}') from cassette),
  '1:P11:piñon 11v', 'and says with which name it was found');
select is((select payload #> '{items,0,searchedAs}' from (
    select public.assistant_supplier_stock_v1('piñon 11v', array['Mayorista Con Archivo'], 8) as payload) b),
  null, 'found by its own name, there is nothing to say');
select is((select payload #>> '{items,0,offers,0,sku}' from (
    select public.assistant_supplier_stock_v1('pastillas', array['Mayorista Con Archivo'], 8) as payload) b),
  'PA1', 'a plural finds the singular');

-- El equipo que lee por otro recibe los mismos nombres.
create temp table asked as
select public.assistant_request_supplier_read_v1(
  'a2142000-0000-4000-8000-000000000102', 'cassette 11v', null) as payload;
select is((select public.assistant_supplier_read_request_v1(
    (payload ->> 'requestId')::uuid, false) #> '{request,otherNames}' from asked),
  '["piñon 11v"]'::jsonb, 'and so does the device that reads for another');
reset role;

select * from finish();
rollback;
