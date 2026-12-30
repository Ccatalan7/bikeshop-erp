-- La búsqueda automática en AliExpress tiene su propio tope (20261231239000).
begin;
select plan(33);

insert into public.tenants (id, shop_name) values
  ('9f239000-0000-4000-8000-000000000001', 'Con tope A'),
  ('9f239000-0000-4000-8000-000000000002', 'Con tope B');
insert into auth.users (id, email, instance_id, aud, role) values
  ('9f239000-0001-4000-8000-000000000001', 'tope-a@example.test', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated');
delete from public.user_profiles where user_id = '9f239000-0001-4000-8000-000000000001';
insert into public.user_profiles (user_id, tenant_id, role, is_active, permissions) values
  ('9f239000-0001-4000-8000-000000000001', '9f239000-0000-4000-8000-000000000001', 'admin', true, '{}'::jsonb);
insert into public.suppliers (id, tenant_id, name, website, is_active) values
  ('9f239000-0002-4000-8000-000000000001', '9f239000-0000-4000-8000-000000000001', 'AliExpress', 'https://www.aliexpress.com/', true);
create function pg_temp.t() returns uuid language sql immutable as $$ select '9f239000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.p(n integer) returns uuid language sql immutable as $$ select ('9f239000-0003-4000-8000-00000000000' || n)::uuid $$;
-- Ocho cosas por pedir, de la más cara a la más barata, y una que sólo pide un cliente.
insert into public.products (id, tenant_id, name, sku, price, cost, is_active, image_url, supplier_id)
select pg_temp.p(n), pg_temp.t(), 'Cosa ' || n, 'C-' || n, 90000, 10000 * (10 - n), true, 'https://ae01.alicdn.com/kf/cosa' || n || '.jpg', '9f239000-0002-4000-8000-000000000001'
  from generate_series(1, 9) n;
insert into public.stock_needs (tenant_id, need_key, label, family)
select pg_temp.t(), 'cosa:' || n, 'Cosa ' || n, 'Cosas' from generate_series(1, 8) n;
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year)
select pg_temp.t(), pg_temp.p(n), 'cosa:' || n, 12 from generate_series(1, 8) n;
insert into public.stock_cart_lines (tenant_id, line_key, revision, kind, supplier_id, need_key, product_id, quantity, actor_id)
select pg_temp.t(), 'n' || n, 1, 'need', '9f239000-0002-4000-8000-000000000001', 'cosa:' || n, pg_temp.p(n), 1, '9f239000-0001-4000-8000-000000000001'
  from generate_series(1, 8) n;
delete from public.aliexpress_sales;
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.t(), 'aliexpress_finds_mode', 'on'), (pg_temp.t(), 'aliexpress_prices_mode', 'on');
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select ok(public.store_aliexpress_connection(pg_temp.t(), '9f239000-0001-4000-8000-000000000001', null,
  'uso-1', now() + interval '30 days', 'renueva-1', now() + interval '60 days', 'compras@example.test', '1'), 'se conecta');

create function pg_temp.fila() returns text[] language sql as $$
  select coalesce(array_agg(value ->> 'need' order by ordinality), '{}') from jsonb_array_elements(public.aliexpress_search_list_internal(pg_temp.t())) with ordinality
$$;
create function pg_temp.caben() returns integer language sql as $$ select public.aliexpress_search_room_internal(pg_temp.t()) $$;
create function pg_temp.pide() returns integer language sql as $$
  select count(*)::integer from net.http_request_queue where url like '%/aliexpress-search' and body ->> 'tenant_id' = pg_temp.t()::text
$$;
create function pg_temp.gasta(p_cents numeric, p_task text default 'aliexpress_search', p_ago interval default '0', p_tenant uuid default pg_temp.t()) returns void language sql as $$
  insert into public.ai_usage_events (tenant_id, source, task, model, input_tokens, cache_read_tokens, cache_write_5m_tokens, cache_write_1h_tokens, output_tokens, cost_microusd, created_at)
  values (p_tenant, 'erp_tasks', p_task, 'claude-x', 1, 0, 0, 0, 1, (p_cents * 10000)::bigint, clock_timestamp() - p_ago)
$$;

-- 1. Sin nada anotado del mes, manda sólo el tope del día.
select is(pg_temp.caben(), 6, 'sin gasto cabe una vuelta entera');
select is(pg_temp.fila(), array['cosa:1', 'cosa:2', 'cosa:3', 'cosa:4', 'cosa:5', 'cosa:6'], 'de a seis, primero lo que más pesa');
select pg_temp.gasta(38);
select is(pg_temp.caben(), 3, 'con 38 centavos gastados caben tres más');
select is(pg_temp.fila(), array['cosa:1', 'cosa:2', 'cosa:3'], 'las que más pesan');
select pg_temp.gasta(8);
select is(pg_temp.caben(), 1, 'con lo que sobra cabe una');
select pg_temp.gasta(4);
select is(pg_temp.caben(), 0, 'a los 50 centavos, ninguna');
select is(pg_temp.fila(), '{}'::text[], 'y la lista queda vacía');
select ok(not public.ask_aliexpress_search_internal(pg_temp.t()), 'no se pide nada');
select is(pg_temp.pide(), 0, 'ni sale una llamada');

-- 2. Qué cuenta.
update public.ai_usage_events set created_at = created_at - interval '1 day' where tenant_id = pg_temp.t();
select is(pg_temp.caben(), 6, 'lo de ayer es de ayer');
select pg_temp.gasta(90, null), pg_temp.gasta(90, 'mail_sync');
select is(pg_temp.caben(), 6, 'lo que gastan otras tareas no le quita su parte');
select pg_temp.gasta(90, 'aliexpress_search', '0', '9f239000-0000-4000-8000-000000000002');
select is(pg_temp.caben(), 6, 'ni lo de otro taller');
select throws_ok($$select pg_temp.gasta(1, 'Con Espacios')$$, '23514', null, 'una tarea se escribe siempre igual');

-- 3. El tope se cambia sin publicar.
insert into public.company_settings (tenant_id, key, value) values (pg_temp.t(), 'aliexpress_search_daily_usd', '0.10');
select is(pg_temp.caben(), 2, 'con diez centavos al día, dos');
update public.company_settings set value = '0' where tenant_id = pg_temp.t() and key = 'aliexpress_search_daily_usd';
select is(pg_temp.caben(), 0, 'con cero no se busca');
update public.company_settings set value = '9999' where tenant_id = pg_temp.t() and key = 'aliexpress_search_daily_usd';
select is(pg_temp.caben(), 6, 'con mucho, igual de a seis');
update public.company_settings set value = 'harto' where tenant_id = pg_temp.t() and key = 'aliexpress_search_daily_usd';
select is(pg_temp.caben(), 6, 'lo que no es un número no vale');
delete from public.company_settings where tenant_id = pg_temp.t() and key = 'aliexpress_search_daily_usd';

-- 4. Lo que queda del mes. Lo gastado por cualquier tarea cuenta aquí: van 180 centavos de hoy.
insert into public.ai_credit_settings (tenant_id, monthly_credit_microusd, credit_day, configured_at, workspace_cap_microusd)
values (pg_temp.t(), 200000000, 1, clock_timestamp() - interval '90 days', 6790000);
select is((private.ai_credit_standing(pg_temp.t()) #>> '{workspaceCap,remainingMicrousd}')::bigint < 5000000, true, 'quedan menos de US$5');
select is(pg_temp.caben(), 0, 'se salta sola');
select is(pg_temp.fila(), '{}'::text[], 'sin nada que buscar');
update public.ai_credit_settings set workspace_cap_microusd = 150000000 where tenant_id = pg_temp.t();
select is(pg_temp.caben(), 6, 'con el mes holgado, busca');
update public.ai_credit_settings set monthly_credit_microusd = 6000000 where tenant_id = pg_temp.t();
select is(pg_temp.caben(), 0, 'lo mismo si lo que se acaba es el crédito');
update public.ai_credit_settings set monthly_credit_microusd = 200000000 where tenant_id = pg_temp.t();

-- 5. Vuelta tras vuelta, hasta donde alcanza.
create temporary table corrida (r uuid) on commit drop;
create function pg_temp.vuelta(p_cents numeric) returns text[] language plpgsql as $$
declare
  v_things jsonb;
  v_thing jsonb;
begin
  update public.aliexpress_reads set search_ticket_hash = encode(extensions.digest('boleto', 'sha256'), 'hex'), search_ticket_until = clock_timestamp() + interval '5 minutes'
   where tenant_id = pg_temp.t();
  v_things := public.redeem_aliexpress_search(pg_temp.t(), 'boleto');
  for v_thing in select value from jsonb_array_elements(v_things -> 'things') loop
    perform pg_temp.gasta(p_cents);
    perform public.save_aliexpress_search(pg_temp.t(), (v_things ->> 'run')::uuid, (v_thing ->> 'product_id')::uuid, 5, '[]', '[]', 'claude-x', null, false);
  end loop;
  perform public.save_aliexpress_search(pg_temp.t(), (v_things ->> 'run')::uuid, null, 0, '[]', '[]', 'claude-x', null, true);
  return array(select value ->> 'need' from jsonb_array_elements(v_things -> 'things'));
end $$;
select ok(public.ask_aliexpress_search_internal(pg_temp.t()), 'se pide la primera');
select is(cardinality(pg_temp.vuelta(8)), 6, 'seis, a 8 centavos cada una');
select is(pg_temp.pide(), 2, 'pide la que sigue, porque quedan 2 centavos');
select is(pg_temp.vuelta(8), array['cosa:7'], 'con lo que queda va una');
select is(pg_temp.pide(), 2, 'y ahí para, aunque falte otra');
update public.ai_usage_events set created_at = created_at - interval '1 day' where tenant_id = pg_temp.t();
select is(pg_temp.fila(), array['cosa:8'], 'mañana sigue con la que faltó');

-- 6. Lo que un cliente pidió cotizar no espera.
select pg_temp.gasta(60);
insert into public.customers (id, tenant_id, name, email, is_active) values
  ('9f239000-0004-4000-8000-000000000001', pg_temp.t(), 'Rosa Prueba', 'rosa@example.invalid', true);
insert into public.customer_quotes (id, tenant_id, quote_number, status, source, customer_id, customer_name, customer_email, notify_email, notify_whatsapp, request_idempotency_key)
values ('9f239000-0006-4000-8000-000000000001', pg_temp.t(), 'COT-T1', 'confirming', 'web', '9f239000-0004-4000-8000-000000000001', 'Rosa Prueba', 'rosa@example.invalid', true, false, gen_random_uuid()::text);
insert into public.customer_quote_lines (tenant_id, quote_id, line_no, product_id, product_sku, product_name, quantity, stock_at_request, kind_at_request, unit_price_reference)
values (pg_temp.t(), '9f239000-0006-4000-8000-000000000001', 1, pg_temp.p(9), 'C-9', 'Cosa 9', 1, 0, 'to_confirm', 90000);
select isnt(public.customer_quote_prepare_offer_internal('9f239000-0006-4000-8000-000000000001', 'system', null, null, null), null, 'un cliente pide cotizar');
select is(pg_temp.caben(), 0, 'sin cupo');
select is((select array_agg(value ->> 'name') from jsonb_array_elements(public.aliexpress_search_list_internal(pg_temp.t()))), array['Cosa 9'], 'se busca igual, y sólo eso');

select ok(not has_function_privilege('authenticated', 'public.aliexpress_search_room_internal(uuid)', 'execute'), 'nadie la llama desde la app');

select * from finish();
rollback;
