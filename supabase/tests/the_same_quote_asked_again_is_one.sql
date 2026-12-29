-- La misma cotización pedida otra vez es una sola (20261230120000).
begin;
select plan(27);

insert into public.tenants (id, shop_name) values ('9f230120-0000-4000-8000-000000000001', 'Taller que cotiza');
insert into auth.users (id, email, instance_id, aud, role) values
  ('9f230120-0001-4000-8000-000000000001', 'rosa@example.invalid', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated'),
  ('9f230120-0001-4000-8000-000000000002', 'luis@example.invalid', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
delete from public.user_profiles where user_id in ('9f230120-0001-4000-8000-000000000001', '9f230120-0001-4000-8000-000000000002');
insert into public.customers (id, tenant_id, auth_user_id, name, email, phone, is_active) values
  ('9f230120-0002-4000-8000-000000000001', '9f230120-0000-4000-8000-000000000001', '9f230120-0001-4000-8000-000000000001', 'Rosa Prueba', 'rosa@example.invalid', '56912345678', true),
  ('9f230120-0002-4000-8000-000000000002', '9f230120-0000-4000-8000-000000000001', '9f230120-0001-4000-8000-000000000002', 'Luis Prueba', 'luis@example.invalid', null, true);
insert into public.products (id, tenant_id, name, sku, price, tax_rate, product_type, is_service, is_active, is_published, show_on_website) values
  ('9f230120-0003-4000-8000-000000000001', '9f230120-0000-4000-8000-000000000001', 'Maza Epsilon 32H', 'M-1', 59500, 19, 'product', false, true, true, true),
  ('9f230120-0003-4000-8000-000000000002', '9f230120-0000-4000-8000-000000000001', 'Volante Epsilon', 'V-1', 40000, 19, 'product', false, true, true, true);
update public.products set inventory_qty = 9, stock_quantity = 9 where tenant_id = '9f230120-0000-4000-8000-000000000001';

create function pg_temp.soy(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'sub', p_user)::text, true),
         set_config('request.jwt.claim.sub', p_user, true);
  select null::void
$$;
create function pg_temp.pide(p_items jsonb, p_note text default null, p_key text default null, p_whatsapp boolean default false) returns jsonb language sql as $$
  select public.request_public_customer_quote_v1('9f230120-0000-4000-8000-000000000001', jsonb_build_object(
    'request_idempotency_key', coalesce(p_key, gen_random_uuid()::text), 'notify_email', true, 'notify_whatsapp', p_whatsapp,
    'customer_notes', p_note, 'items', p_items))
$$;
create temporary table recibo (paso text primary key, r jsonb) on commit drop;
grant all on recibo to authenticated;
create function pg_temp.cual(p_paso text) returns uuid language sql as $$ select (r ->> 'quote_id')::uuid from recibo where paso = p_paso $$;
create function pg_temp.dice(p_paso text) returns text language sql security definer as $$
  select quote.customer_notes from public.customer_quotes quote where quote.id = pg_temp.cual(p_paso) $$;

select ok(not has_function_privilege('authenticated', 'public.customer_quote_waiting_same_internal(uuid,uuid,jsonb)', 'execute')
      and not has_function_privilege('anon', 'public.customer_quote_waiting_same_internal(uuid,uuid,jsonb)', 'execute'), 'la busca sólo el servidor');

-- Rosa pide una maza y al minuto se acuerda de algo ----------------------------------------
set local role authenticated;
select pg_temp.soy('9f230120-0001-4000-8000-000000000001');
insert into recibo select 'primera', pg_temp.pide('[{"product_id":"9f230120-0003-4000-8000-000000000001","quantity":1}]', 'La necesito Micro Spline.');
insert into recibo select 'segunda', pg_temp.pide('[{"product_id":"9f230120-0003-4000-8000-000000000001","quantity":1}]', 'Es para despacho al sur. ¿Cuánto demora?', '7c1c2a3b-4d5e-4f60-8a71-000000000001', true);
reset role;
select is(pg_temp.cual('segunda'), pg_temp.cual('primera'), 'es la misma cotización');
select is((select r ->> 'joined' from recibo where paso = 'primera'), null, 'la primera es nueva');
select is((select r ->> 'joined' from recibo where paso = 'segunda'), 'comment', 'la segunda agregó un comentario');
select is(pg_temp.dice('primera'), E'La necesito Micro Spline.\n\nEs para despacho al sur. ¿Cuánto demora?', 'quedan los dos, en orden');
select is((select count(*) from public.customer_quotes where tenant_id = '9f230120-0000-4000-8000-000000000001'), 1::bigint, 'una fila, y una en «Hoy»');
select is((select notify_whatsapp from public.customer_quotes where id = pg_temp.cual('primera')), true, 'vale el último aviso que eligió');
select is((select string_agg(event_type || ':' || actor_kind, ',' order by id) from public.customer_quote_events where quote_id = pg_temp.cual('primera') and event_type in ('requested', 'note')),
          'requested:customer,note:customer', 'la historia lo cuenta');
select is((select count(*) from public.customer_quote_messages where quote_id = pg_temp.cual('primera') and kind = 'received'), 1::bigint, 'el correo de recibido sale una vez');
select is((select string_agg(title, ',' order by created_at, title) from public.erp_notifications where tenant_id = '9f230120-0000-4000-8000-000000000001' and type = 'customer_quote_requested'),
          'Cotización nueva,Cotización: agregó un comentario', 'el equipo se entera del comentario');
select is((select count(*) from public.customer_quote_lines where quote_id = pg_temp.cual('primera')), 1::bigint, 'las líneas no se repiten');
select ok((public.get_public_customer_quote_v1((select r ->> 'access_token' from recibo where paso = 'segunda')) #>> '{quote,number}') = (select r ->> 'quote_number' from recibo where paso = 'primera'), 'su enlace nuevo abre la de siempre');

-- Repetir no agrega nada ---------------------------------------------------------------------
set local role authenticated;
insert into recibo select 'corte', pg_temp.pide('[{"product_id":"9f230120-0003-4000-8000-000000000001","quantity":1}]', 'Es para despacho al sur. ¿Cuánto demora?', '7c1c2a3b-4d5e-4f60-8a71-000000000001', true);
insert into recibo select 'muda', pg_temp.pide('[{"product_id":"9f230120-0003-4000-8000-000000000001","quantity":1}]');
reset role;
select is((select r ->> 'joined' from recibo where paso = 'corte'), 'same', 'un reintento tras un corte no lo escribe dos veces');
select is((select r ->> 'joined' from recibo where paso = 'muda'), 'same', 'sin comentario, es la que ya estaba');
select is(pg_temp.dice('primera'), E'La necesito Micro Spline.\n\nEs para despacho al sur. ¿Cuánto demora?', 'dice lo mismo que antes');
select is((select count(*) from public.customer_quote_events where quote_id = pg_temp.cual('primera') and event_type = 'note'), 1::bigint, 'y la historia también');

-- Lo que sí es otra ----------------------------------------------------------------------------
set local role authenticated;
insert into recibo select 'dos', pg_temp.pide('[{"product_id":"9f230120-0003-4000-8000-000000000001","quantity":2}]');
insert into recibo select 'mas', pg_temp.pide('[{"product_id":"9f230120-0003-4000-8000-000000000001","quantity":1},{"product_id":"9f230120-0003-4000-8000-000000000002","quantity":1}]');
insert into recibo select 'partida', pg_temp.pide('[{"product_id":"9f230120-0003-4000-8000-000000000001","quantity":1},{"product_id":"9f230120-0003-4000-8000-000000000001","quantity":1}]');
insert into recibo select 'larga', pg_temp.pide('[{"product_id":"9f230120-0003-4000-8000-000000000001","quantity":1}]', repeat('a', 1990));
select pg_temp.soy('9f230120-0001-4000-8000-000000000002');
insert into recibo select 'luis', pg_temp.pide('[{"product_id":"9f230120-0003-4000-8000-000000000001","quantity":1}]');
reset role;
select isnt(pg_temp.cual('dos'), pg_temp.cual('primera'), 'otra cantidad');
select isnt(pg_temp.cual('mas'), pg_temp.cual('primera'), 'otro producto además');
select is(pg_temp.cual('partida'), pg_temp.cual('dos'), 'el mismo producto en dos renglones se suma, como al guardarla');
select isnt(pg_temp.cual('larga'), pg_temp.cual('primera'), 'un comentario que no cabe abre otra: no se pierde');
select is(length(pg_temp.dice('larga')), 1990, 'y queda entero');
select isnt(pg_temp.cual('luis'), pg_temp.cual('primera'), 'otra persona');

-- Contestada o vieja, lo de ahora es otra pregunta -----------------------------------------------
update public.customer_quotes set requested_at = now() - interval '9 days' where id = pg_temp.cual('luis');
set local role authenticated;
insert into recibo select 'luis_semana', pg_temp.pide('[{"product_id":"9f230120-0003-4000-8000-000000000001","quantity":1}]');
reset role;
select isnt(pg_temp.cual('luis_semana'), pg_temp.cual('luis'), 'una de hace nueve días no se junta');
update public.customer_quotes set offered_at = now() where id = pg_temp.cual('luis_semana');
set local role authenticated;
insert into recibo select 'luis_contestada', pg_temp.pide('[{"product_id":"9f230120-0003-4000-8000-000000000001","quantity":1}]', '¿Y en negro?');
reset role;
select isnt(pg_temp.cual('luis_contestada'), pg_temp.cual('luis_semana'), 'con una oferta mandada, es otra');
select is(pg_temp.dice('luis_semana'), null, 'y a la contestada no se le agrega nada');
update public.customer_quotes set status = 'cancelled', cancelled_at = now() where id = pg_temp.cual('luis_contestada');
set local role authenticated;
insert into recibo select 'luis_anulada', pg_temp.pide('[{"product_id":"9f230120-0003-4000-8000-000000000001","quantity":1}]');
reset role;
select isnt(pg_temp.cual('luis_anulada'), pg_temp.cual('luis_contestada'), 'anulada, también');
select is((select count(*) from public.customer_quotes where tenant_id = '9f230120-0000-4000-8000-000000000001'), 8::bigint, 'ocho en total');

select * from finish();
rollback;
