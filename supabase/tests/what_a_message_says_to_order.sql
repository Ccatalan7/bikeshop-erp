begin;
select no_plan();
set local client_min_messages = error;

-- «Hay que pedirle dos cámaras» queda en «Por pedir» de ese trabajo (20261231048000). Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('5a5a0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Pedido', 'duenio-pedido@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Otro Taller', 'otro-pedido@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-pedido@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(11, 14) n;
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(11, 14) n);
insert into public.employees (id, tenant_id, first_name, last_name, status, hire_date)
select pg_temp.id(100 + n), pg_temp.id(case when n = 14 then 2 else 1 end), (array['Aurora', 'Benito', 'Camila', 'Dario'])[n - 10], 'Inventada', 'active', current_date - 200
  from generate_series(11, 14) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true, pg_temp.id(111)),
  (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(112)),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(113)),
  (pg_temp.id(14), pg_temp.id(2), 'admin', '{}', true, pg_temp.id(114));
-- 21: Aurora y Benito. 23: los tres, de grupo.
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, status, is_group, created_by, title) values
  (pg_temp.id(21), pg_temp.id(1), 'internal', 'internal', 'internal', 'active', false, pg_temp.id(11), null),
  (pg_temp.id(23), pg_temp.id(1), 'internal', 'internal', 'internal', 'active', true, pg_temp.id(11), 'Equipo');
insert into public.conversation_participants (conversation_id, user_id, tenant_id, role)
select pg_temp.id(chat), pg_temp.id(who), pg_temp.id(1), 'member'
  from (values (21, 11), (21, 12), (23, 11), (23, 12), (23, 13)) v(chat, who);
insert into public.customers (id, tenant_id, name) values (pg_temp.id(51), pg_temp.id(1), 'Elena Inventada');
insert into public.bikes (id, tenant_id, customer_id, brand, color) values (pg_temp.id(52), pg_temp.id(1), pg_temp.id(51), 'Crown', 'Verde');
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, status, arrival_date) values
  (pg_temp.id(54), pg_temp.id(1), pg_temp.id(51), pg_temp.id(52), 'PG-90001', 'pendiente', now()),
  (pg_temp.id(55), pg_temp.id(1), pg_temp.id(51), pg_temp.id(52), 'PG-90002', 'pendiente', now());
insert into public.products (id, tenant_id, name, sku, price, cost, stock_quantity, is_active, image_url)
values (pg_temp.id(61), pg_temp.id(1), 'Cámara aro 20 inventada', 'INV-20', 3000, 1000, 0, true, 'https://example.invalid/camara.jpg');

create function pg_temp.says(p_n integer, p_from integer, p_chat integer, p_text text, p_metadata jsonb default '{}') returns void language sql as $$
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata)
  values (pg_temp.id(p_n), pg_temp.id(p_chat), pg_temp.id(p_from), pg_temp.id(1), p_text, 'text', p_metadata) $$;
create function pg_temp.as_person(p_who integer, p_sql text) returns jsonb language plpgsql as $$
declare answer jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', pg_temp.id(p_who), 'role', 'authenticated')::text, true),
          set_config('request.jwt.claim.sub', pg_temp.id(p_who)::text, true);
  set local role authenticated;
  execute p_sql into answer;
  reset role;
  perform set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
  return answer;
exception when others then
  reset role;
  raise;
end $$;
create function pg_temp.notes(p_who integer, p_message integer, p_job integer, p_name text, p_product integer default null, p_quantity numeric default 1)
returns jsonb language sql as $$
  select pg_temp.as_person(p_who, format('select public.team_need_v1(%L, %L, %L, %L, %s)', pg_temp.id(p_message), pg_temp.id(p_job), p_name,
    case when p_product is not null then pg_temp.id(p_product) end, p_quantity)) $$;
create function pg_temp.about(p_who integer, p_message integer, p_about jsonb) returns jsonb language sql as $$
  select pg_temp.as_person(p_who, format('select public.team_about_v1(%L, %L)', pg_temp.id(p_message), p_about)) $$;
create function pg_temp.chat(p_who integer) returns jsonb language sql as $$
  select pg_temp.as_person(p_who, format('select public.team_chat_v1(%L)', pg_temp.id(21))) $$;
create function pg_temp.needs(p_who integer) returns text language sql as $$
  select string_agg(concat_ws(' ', right(n ->> 'message_id', 2), n ->> 'quantity', n ->> 'name', n ->> 'step', case when n ? 'mine' then 'mío' end), ', ')
    from jsonb_array_elements(pg_temp.chat(p_who) -> 'needs') n $$;

select pg_temp.says(31, 11, 21, '¿Quedó lista? Hay que pedirle dos cámaras.');

-- Apagado no anota nada.
select is(pg_temp.notes(12, 31, 54, 'Cámara aro 20', 61, 2), '{"mode": "off"}', 'apagado');
select is(pg_temp.about(11, 31, jsonb_build_object('kind', 'workshopJob', 'id', pg_temp.id(54), 'label', 'Crown verde')), '{"mode": "off"}', 'apagado');
select is((select count(*) from public.supply_needs where tenant_id = pg_temp.id(1)), 0::bigint, 'y nada queda anotado');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'team_chat_mode', 'on'), (pg_temp.id(2), 'team_chat_mode', 'on');

-- Benito lo anota desde el mensaje de Aurora.
select is(pg_temp.chat(12) -> 'needs', '[]'::jsonb, 'todavía nada');
select is(pg_temp.notes(12, 31, 54, 'Cámara aro 20', 61, 2) ->> 'mode', 'on', 'queda anotado');
select is(pg_temp.needs(12), '31 2 Cámara aro 20 inventada missing mío', 'con el nombre del catálogo, por pedir');
select is(pg_temp.needs(11), '31 2 Cámara aro 20 inventada missing', 'los dos lo ven');
select is(pg_temp.chat(11) #>> '{needs,0,by}', pg_temp.id(12)::text, 'y se sabe quién lo anotó');
select is(pg_temp.chat(11) #>> '{needs,0,photo}', 'https://example.invalid/camara.jpg', 'con su foto');
select is((select row(need.mechanic_job_id, trim_scale(need.quantity), need.created_by, need.origin_kind)::text from public.supply_needs need where need.tenant_id = pg_temp.id(1)),
  row(pg_temp.id(54), 2::numeric, pg_temp.id(12), 'mechanic_job')::text, 'es un repuesto de ese trabajo, como cualquiera');
select is((select count(*) from jsonb_array_elements(pg_temp.as_person(12, format('select public.job_parts_v1(array[%L]::uuid[])', pg_temp.id(54))) #> '{jobs,0,parts}')), 1::bigint,
  'y sale en los repuestos del trabajo');

-- Una sola vez.
select pg_temp.notes(12, 31, 54, 'Cámara aro 20', 61, 2);
select pg_temp.notes(11, 31, 54, 'Cámara aro 20', 61, 2);
select is((select count(*) from public.supply_needs where tenant_id = pg_temp.id(1)), 1::bigint, 'dos toques, o los dos, es uno');
select pg_temp.notes(11, 31, 54, 'Parche  chico');
select pg_temp.notes(12, 31, 54, 'parche chico');
select is(pg_temp.needs(11), '31 2 Cámara aro 20 inventada missing, 31 1 Parche chico missing mío', 'lo que no está en el catálogo, con sus palabras');

-- Avanza con el trabajo.
create function pg_temp.decides(p_who integer, p_name text, p_action text, p_details jsonb default '{}') returns jsonb language sql as $$
  select pg_temp.as_person(p_who, format('select public.job_part_decide_v1(%L, %L, %L)',
    (select need.id from public.supply_needs need where need.tenant_id = pg_temp.id(1) and need.original_description = p_name and need.supply_state <> 'cancelled'), p_action, p_details)) $$;
select pg_temp.decides(11, 'Cámara aro 20', 'ordered', jsonb_build_object('expected_on', (current_date + 3)::text));
select is(pg_temp.chat(12) #>> '{needs,0,step}', 'ordered', 'ya se pidió');
select is(pg_temp.chat(12) #>> '{needs,0,on}', (current_date + 3)::text, 'y para cuándo');
select pg_temp.decides(11, 'Cámara aro 20', 'here');
select is(pg_temp.chat(12) #>> '{needs,0,step}', 'here', 'ya está aquí');
select pg_temp.decides(12, 'Parche chico', 'drop');
select is(pg_temp.needs(11), '31 2 Cámara aro 20 inventada here', 'lo que ya no hace falta no se muestra');
select pg_temp.notes(12, 31, 54, 'Parche chico');
select is(pg_temp.needs(11), '31 2 Cámara aro 20 inventada here, 31 1 Parche chico missing', 'y se puede volver a anotar');

-- Sólo entre los dos.
select throws_ok($$ select pg_temp.notes(13, 31, 54, 'Cámara', 61) $$, '42501', null, 'quien no está en el chat no');
select throws_ok($$ select pg_temp.notes(14, 31, 54, 'Cámara', 61) $$, '42501', null, 'otro taller tampoco');
select pg_temp.says(32, 11, 23, 'Hay que pedir parches');
select throws_ok($$ select pg_temp.notes(12, 32, 54, 'Parche') $$, '42501', null, 'en el de grupo no');
select throws_ok($$ select pg_temp.notes(12, 31, 99, 'Parche') $$, 'P0002', null, 'de un trabajo que existe');
select is((select count(*) from public.team_message_needs), 3::bigint, 'y nada más quedó');
select throws_ok($$ select pg_temp.as_person(12, 'select to_jsonb(count(*)) from public.team_message_needs') $$, '42501', null, 'la tabla no se lee directo');

-- De qué habla una foto o una nota de voz.
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata)
values (pg_temp.id(41), pg_temp.id(21), pg_temp.id(11), pg_temp.id(1), 'foto.jpg', 'image', '{"caption": "¿Sirve ésta?"}');
select is(pg_temp.about(11, 41, jsonb_build_object('kind', 'workshopJob', 'id', pg_temp.id(54), 'label', 'Crown verde')), '{"mode": "on"}', 'se le pone');
select is((select q ->> 'words' from jsonb_array_elements(pg_temp.chat(12) -> 'questions') q where q ->> 'id' = pg_temp.id(41)::text), 'Crown verde · ¿Sirve ésta?', 'y se nombra');
select is((select metadata ->> 'caption' from public.messages where id = pg_temp.id(41)), '¿Sirve ésta?', 'sin perder lo suyo');
select throws_ok($$ select pg_temp.about(12, 41, jsonb_build_object('kind', 'workshopJob', 'id', pg_temp.id(54), 'label', 'Otra')) $$, '42501', null, 'sólo quien la envió');
select throws_ok($$ select pg_temp.about(11, 41, '{"kind": "banco", "id": "x", "label": "x"}') $$, '22023', null, 'sólo lo que se puede citar');
select throws_ok($$ select pg_temp.about(11, 41, jsonb_build_object('kind', 'workshopJob', 'id', pg_temp.id(54))) $$, '22023', null, 'con su nombre');

select * from finish();
rollback;
