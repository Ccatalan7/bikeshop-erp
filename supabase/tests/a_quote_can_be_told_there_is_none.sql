-- A una cotización se le puede contestar que no hay (20261230050000).
begin;
select plan(33);

insert into public.tenants (id, shop_name) values
  ('9f230050-0000-4000-8000-000000000001', 'Taller sin stock'),
  ('9f230050-0000-4000-8000-000000000002', 'Otro taller');
insert into auth.users (id, email, instance_id, aud, role) values
  ('9f230050-0001-4000-8000-000000000001', 'equipo@example.test', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated'),
  ('9f230050-0001-4000-8000-000000000002', 'otro@example.test', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated'),
  ('9f230050-0001-4000-8000-000000000003', 'rosa@example.invalid', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
delete from public.user_profiles where user_id in ('9f230050-0001-4000-8000-000000000001', '9f230050-0001-4000-8000-000000000002', '9f230050-0001-4000-8000-000000000003');
insert into public.user_profiles (user_id, tenant_id, role, is_active, permissions) values
  ('9f230050-0001-4000-8000-000000000001', '9f230050-0000-4000-8000-000000000001', 'admin', true, '{}'::jsonb),
  ('9f230050-0001-4000-8000-000000000002', '9f230050-0000-4000-8000-000000000002', 'admin', true, '{}'::jsonb);
insert into public.customers (id, tenant_id, auth_user_id, name, email, phone, is_active) values
  ('9f230050-0002-4000-8000-000000000001', '9f230050-0000-4000-8000-000000000001', '9f230050-0001-4000-8000-000000000003', 'Rosa Prueba', 'rosa@example.invalid', '56912345678', true);
insert into public.products (id, tenant_id, name, sku, price, tax_rate, is_active) values
  ('9f230050-0003-4000-8000-000000000001', '9f230050-0000-4000-8000-000000000001', 'Maza Epsilon 32H', 'M-1', 59500, 19, true),
  ('9f230050-0003-4000-8000-000000000002', '9f230050-0000-4000-8000-000000000001', 'Volante Epsilon', 'V-1', 40000, 19, true);

create function pg_temp.pide(p_quote uuid, p_number text, p_products uuid[], p_whatsapp boolean) returns void language plpgsql as $$
begin
  insert into public.customer_quotes (id, tenant_id, quote_number, status, source, customer_id, customer_name, customer_email, customer_phone, notify_email, notify_whatsapp, request_idempotency_key)
  values (p_quote, '9f230050-0000-4000-8000-000000000001', p_number, 'confirming', 'web', '9f230050-0002-4000-8000-000000000001', 'Rosa Prueba', 'rosa@example.invalid', '56912345678', true, p_whatsapp, gen_random_uuid()::text);
  insert into public.customer_quote_lines (tenant_id, quote_id, line_no, product_id, product_sku, product_name, quantity, stock_at_request, kind_at_request, unit_price_reference)
  select product.tenant_id, p_quote, asked.ordinality::smallint, product.id, product.sku, product.name, 1, 0, 'to_confirm', product.price
    from unnest(p_products) with ordinality asked(id, ordinality) join public.products product on product.id = asked.id;
  perform public.customer_quote_prepare_offer_internal(p_quote, 'system', null, null, null);
end;
$$;
create function pg_temp.linea(p_quote uuid, p_no integer) returns uuid language sql as $$
  select line.id from public.customer_quote_offer_lines line join public.customer_quote_offers offer on offer.id = line.offer_id
   where offer.quote_id = p_quote and offer.status = 'draft' and line.line_no = p_no
$$;
create function pg_temp.soy(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('role', 'authenticated', 'sub', p_user)::text end, true)
$$;
create function pg_temp.contesta(p_quote uuid, p_key uuid, p_note text default null) returns jsonb language sql as $$
  select public.customer_quote_answer_none_v1('9f230050-0000-4000-8000-000000000001', p_quote, p_key, p_note)
$$;

select pg_temp.pide('9f230050-0004-4000-8000-000000000001', 'COT-S-1', array['9f230050-0003-4000-8000-000000000001', '9f230050-0003-4000-8000-000000000002']::uuid[], false);
select pg_temp.pide('9f230050-0004-4000-8000-000000000002', 'COT-S-2', array['9f230050-0003-4000-8000-000000000001']::uuid[], true);

-- Quién y cuándo ------------------------------------------------------------------------
select ok(not has_function_privilege('anon', 'public.customer_quote_answer_none_v1(uuid,uuid,uuid,text)', 'execute')
      and not has_function_privilege('service_role', 'public.customer_quote_answer_none_v1(uuid,uuid,uuid,text)', 'execute')
      and has_function_privilege('authenticated', 'public.customer_quote_answer_none_v1(uuid,uuid,uuid,text)', 'execute')
      and not has_function_privilege('authenticated', 'public.customer_quote_answered_none_internal(uuid)', 'execute'), 'la contesta el equipo');
set local role authenticated;
select pg_temp.soy('9f230050-0001-4000-8000-000000000003');
select throws_ok($$select pg_temp.contesta('9f230050-0004-4000-8000-000000000001', gen_random_uuid())$$, '42501', null, 'un cliente no');
select pg_temp.soy('9f230050-0001-4000-8000-000000000002');
select throws_ok($$select pg_temp.contesta('9f230050-0004-4000-8000-000000000001', gen_random_uuid())$$, '42501', null, 'otro taller tampoco');
select pg_temp.soy('9f230050-0001-4000-8000-000000000001');
select throws_ok($$select pg_temp.contesta('9f230050-0004-4000-8000-000000000001', null)$$, '22023', null, 'sin su llave no');
select throws_ok($$select pg_temp.contesta('9f230050-0004-4000-8000-000000000001', gen_random_uuid())$$, '55000', 'quote_lines_pending', 'con algo por revisar todavía no');
reset role;
create temporary table lineas on commit drop as
  select pg_temp.linea('9f230050-0004-4000-8000-000000000001', 1) as maza, pg_temp.linea('9f230050-0004-4000-8000-000000000001', 2) as volante,
         pg_temp.linea('9f230050-0004-4000-8000-000000000002', 1) as sola;
grant select on lineas to authenticated;
set local role authenticated;
select ok(public.customer_quote_confirm_line_v1('9f230050-0000-4000-8000-000000000001', (select maza from lineas),
  '{"availability":"unavailable","customer_note":"No llegó más este modelo","staff_note":"cuesta 48000 en otra tienda"}') is not null, 'de la maza no hay');
select ok(public.customer_quote_confirm_line_v1('9f230050-0000-4000-8000-000000000001', (select volante from lineas), '{"availability":"on_order","lead_days_min":3,"lead_days_max":5}') is not null, 'el volante sí');
select throws_ok($$select pg_temp.contesta('9f230050-0004-4000-8000-000000000001', gen_random_uuid())$$, '55000', 'quote_offer_has_lines', 'si algo se puede ofrecer, va la oferta');
select ok(public.customer_quote_confirm_line_v1('9f230050-0000-4000-8000-000000000001', (select volante from lineas), '{"availability":"unavailable"}') is not null, 'al final tampoco');
select throws_ok($$select public.customer_quote_send_offer_v1('9f230050-0000-4000-8000-000000000001', '9f230050-0004-4000-8000-000000000001', gen_random_uuid(), null)$$, '55000', 'quote_offer_empty',
  'una oferta vacía sigue sin poder mandarse');

-- La respuesta --------------------------------------------------------------------------
create temporary table dicho on commit drop as
  select pg_temp.contesta('9f230050-0004-4000-8000-000000000001', '9f230050-0005-4000-8000-000000000001', '  Tenemos una parecida con otro núcleo.  ') as r;
select is((select r ->> 'replay' from dicho), 'false', 'se contesta');
select is((select r #>> '{quote,status}' from dicho), 'cancelled', 'la cotización queda cerrada, como la leen todas las versiones');
select is((select r #>> '{quote,closed_reason}' from dicho), 'Sin disponibilidad · avisado al cliente', 'y dice por qué');
select is(pg_temp.contesta('9f230050-0004-4000-8000-000000000001', '9f230050-0005-4000-8000-000000000001') ->> 'replay', 'true', 'el mismo toque dos veces es uno');
select throws_ok($$select pg_temp.contesta('9f230050-0004-4000-8000-000000000001', gen_random_uuid())$$, '55000', 'quote_not_confirming', 'cerrada no se contesta de nuevo');
reset role;
select results_eq($$select status, total::integer, notes_to_customer from public.customer_quote_offers where quote_id = '9f230050-0004-4000-8000-000000000001'$$,
  $$values ('sent', 0, 'Tenemos una parecida con otro núcleo.')$$, 'lo dicho queda guardado, sin monto');
select throws_ok($$update public.customer_quote_offers set notes_to_customer = 'otra cosa' where quote_id = '9f230050-0004-4000-8000-000000000001'$$, '42501', null, 'y no se cambia después');

-- Cómo le llega ---------------------------------------------------------------------------
select results_eq($$select kind, channel, state, recipient from public.customer_quote_messages where quote_id = '9f230050-0004-4000-8000-000000000001'$$,
  $$values ('unavailable', 'email', 'pending', 'rosa@example.invalid')$$, 'un correo, porque eligió correo');
create temporary table correo on commit drop as
  select public.customer_quote_email_payload_internal(m.id) as p from public.customer_quote_messages m where m.quote_id = '9f230050-0004-4000-8000-000000000001';
select is((select p ->> 'kind' from correo), 'unavailable', 'de este tipo');
select is((select p #>> '{offer,lines,0,availability}' || ' · ' || (p #>> '{offer,lines,0,note}') from correo), 'unavailable · No llegó más este modelo', 'con lo que se dijo de cada producto');
select is((select p #>> '{offer,notes}' from correo), 'Tenemos una parecida con otro núcleo.', 'y la nota general');
select ok((select p::text not like '%48000%' from correo), 'sin la nota interna');

-- Lo que ve en su página --------------------------------------------------------------------
create temporary table pagina on commit drop as select public.customer_quote_public_projection_internal('9f230050-0004-4000-8000-000000000001') as p;
select is((select p #>> '{quote,closedAs}' from pagina), 'unavailable', 'su página sabe que no es una anulación');
select is((select jsonb_array_length(p #> '{offer,lines}') from pagina), 2, 'y muestra los dos productos');
select ok((select p::text not like '%48000%' and p::text not like '%avisado al cliente%' from pagina), 'nada interno');
select pg_temp.soy('9f230050-0001-4000-8000-000000000003');
set local role authenticated;
select is((select value ->> 'closedAs' from jsonb_array_elements(public.list_my_customer_quotes_v1('9f230050-0000-4000-8000-000000000001')) where value ->> 'number' = 'COT-S-1'), 'unavailable', 'en su cuenta también');
reset role;

-- Por WhatsApp la manda una persona ------------------------------------------------------------
set local role authenticated;
select pg_temp.soy('9f230050-0001-4000-8000-000000000001');
select ok(public.customer_quote_confirm_line_v1('9f230050-0000-4000-8000-000000000001', (select sola from lineas), '{"availability":"unavailable"}') is not null, 'la otra, también sin stock');
select ok(pg_temp.contesta('9f230050-0004-4000-8000-000000000002', gen_random_uuid()) is not null, 'sin nota también se puede');
reset role;
select results_eq($$select channel, state from public.customer_quote_messages where quote_id = '9f230050-0004-4000-8000-000000000002' order by channel$$,
  $$values ('email', 'pending'), ('whatsapp', 'needs_staff')$$, 'por los dos medios que eligió');
select is((select title from public.erp_notifications where tenant_id = '9f230050-0000-4000-8000-000000000001' and type = 'customer_quote_whatsapp_pending'), 'Avisar por WhatsApp que no está disponible',
  'y el equipo se entera de que falta mandarlo');

-- Una anulación de siempre no se confunde --------------------------------------------------------
select pg_temp.pide('9f230050-0004-4000-8000-000000000003', 'COT-S-3', array['9f230050-0003-4000-8000-000000000001']::uuid[], false);
set local role authenticated;
select ok(public.customer_quote_cancel_v1('9f230050-0000-4000-8000-000000000001', '9f230050-0004-4000-8000-000000000003', gen_random_uuid(), 'La pidió dos veces') is not null, 'se anula una repetida');
reset role;
select is(public.customer_quote_public_projection_internal('9f230050-0004-4000-8000-000000000003') #>> '{quote,closedAs}', null, 'esa es una anulación');
select is((select count(*)::integer from public.customer_quote_messages where quote_id = '9f230050-0004-4000-8000-000000000003'), 0, 'y sigue sin escribirle al cliente');

select * from finish();
rollback;
