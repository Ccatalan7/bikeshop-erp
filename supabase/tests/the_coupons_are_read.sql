-- Los cupones de AliExpress se leen solos (20261229210000, 20261229220000).
--   * Se pregunta seguido cuando está por empezar una campaña y una vez al día si no.
--   * Lo que dice la página lo juzga la base: códigos, montos y fechas creíbles.
--   * Con los códigos se sabe cuál alcanza y cuánto baja ese carro.
-- Todo inventado, con rollback.
begin;
select no_plan();
create function pg_temp.k(n integer) returns uuid language sql immutable as $$ select ('0dc00000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.hoy() returns date language sql stable as $$ select (clock_timestamp() at time zone 'America/Santiago')::date $$;
create function pg_temp.soy(p_role text, n integer default null) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_strip_nulls(jsonb_build_object('role', p_role, 'sub', pg_temp.k(n)))::text, true) $$;
create temp table salio (body jsonb);
create or replace function net.http_post(url text, body jsonb default '{}'::jsonb, params jsonb default '{}'::jsonb, headers jsonb default '{}'::jsonb, timeout_milliseconds integer default 5000)
returns bigint language plpgsql as $$ begin
  if url like '%/functions/v1/aliexpress-coupons' then insert into pg_temp.salio values (body); end if; return 1; end $$;
delete from public.aliexpress_sales;
delete from public.aliexpress_connections;

-- 1. Quién puede -------------------------------------------------------------------

select ok(not exists (select from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
   where p.pronamespace = 'public'::regnamespace and has_function_privilege(r, p.oid, 'execute')
     and p.proname in ('ask_aliexpress_coupons_internal', 'aliexpress_coupons_clean_internal', 'aliexpress_coupon_for_internal', 'aliexpress_sale_json_internal', 'aliexpress_sale_counted_internal'))
  and not exists (select from pg_proc p cross join unnest(array['anon', 'authenticated']) r
   where p.pronamespace = 'public'::regnamespace and has_function_privilege(r, p.oid, 'execute') and p.proname in ('redeem_aliexpress_coupons', 'store_aliexpress_coupons'))
  and not exists (select from unnest(array['anon', 'authenticated', 'service_role']) r where has_table_privilege(r, 'public.aliexpress_coupon_reads', 'select,insert,update,delete')),
  'sólo el servidor guarda lo leído, y con un boleto');
select pg_temp.soy('authenticated', 1);
select throws_ok($$ select public.store_aliexpress_coupons('x', '[]') $$, '42501', null, 'una persona no guarda cupones');
select throws_ok($$ select public.redeem_aliexpress_coupons(pg_temp.k(1), 'x') $$, '42501', null, 'ni canjea boletos');

-- 2. Cuándo se pregunta ---------------------------------------------------------------

select is(public.ask_aliexpress_coupons_internal(), false, 'si nadie compra en AliExpress con su cuenta, no se lee nada');
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values (pg_temp.k(1), 'Taller inventado', 'cupones@example.invalid', 'America/Santiago', true);
insert into public.aliexpress_connections (tenant_id, access_secret_id, refresh_secret_id, access_until, refresh_until, connected_at, renewed_at)
values (pg_temp.k(1), pg_temp.k(8), pg_temp.k(9), now() + interval '30 days', now() + interval '60 days', now(), now());
set local session_replication_role = origin;
select is(public.ask_aliexpress_coupons_internal(), true, 'con una cuenta conectada, sí');
select is(public.ask_aliexpress_coupons_internal(), false, 'una vez');
select is(public.ask_aliexpress_coupons_internal(now() + interval '4 hours'), false, 'sin campaña cerca, al día siguiente');
select is(public.ask_aliexpress_coupons_internal(now() + interval '21 hours'), true, 'y ahí sí');
create function pg_temp.campana(p_from integer, p_to integer, p_state text default 'expected', p_coupons jsonb default '[]') returns void language sql as $$
  insert into public.aliexpress_sales (starts_on, ends_on, name, state, off, coupons) values (pg_temp.hoy() + p_from, pg_temp.hoy() + p_to, 'Inventada ' || p_from, p_state, 0.1, p_coupons) $$;
update public.aliexpress_coupon_reads set asked_at = now() - interval '3 hours';
savepoint cerca;
select pg_temp.campana(1, 7);
select is(public.ask_aliexpress_coupons_internal(), true, 'si mañana empieza una, cada tres horas');
rollback to savepoint cerca;
select pg_temp.campana(-1, 5, 'seen');
select is(public.ask_aliexpress_coupons_internal(), false, 'con sus códigos ya vistos, una vez al día');
rollback to savepoint cerca;
select pg_temp.campana(2, 8);
select is(public.ask_aliexpress_coupons_internal(), false, 'y pasado mañana todavía no apura');
rollback to savepoint cerca;

-- 3. El boleto ----------------------------------------------------------------------------

delete from salio; update public.aliexpress_coupon_reads set asked_at = null, digest = 'de ayer';
select is(public.ask_aliexpress_coupons_internal(), true, 'se manda con un boleto');
select pg_temp.soy('service_role');
create temp table boleto on commit drop as select body ->> 'ticket' as ticket, (body ->> 'tenant_id')::uuid as tenant from salio;
select is((select tenant from boleto), pg_temp.k(1), 'a nombre de quien compra');
select is((select public.redeem_aliexpress_coupons(pg_temp.k(2), ticket) from boleto), null, 'no sirve a nombre de otro');
select is((select public.redeem_aliexpress_coupons(tenant, ticket) from boleto), jsonb_build_object('today', pg_temp.hoy(), 'digest', 'de ayer'), 'trae el día y qué se había leído');
select is((select public.redeem_aliexpress_coupons(tenant, ticket) from boleto), null, 'y sirve una vez');

-- 4. Qué se guarda ----------------------------------------------------------------------------

create function pg_temp.guarda(p_ends integer, p_coupons jsonb, p_starts integer default null, p_name text default 'Choice Day') returns integer language sql as $$
  select public.store_aliexpress_coupons('huella', jsonb_build_array(jsonb_build_object('name', p_name, 'starts_on', pg_temp.hoy() + p_starts, 'ends_on', pg_temp.hoy() + p_ends, 'coupons', p_coupons))) $$;
create function pg_temp.dos() returns jsonb language sql immutable as $$ select '[{"code":"INV20","over":160000,"off":20000},{"code":"inv13 ","over":98000,"off":13000}]'::jsonb $$;
create function pg_temp.hay() returns text language sql as $$
  select string_agg(concat_ws(' ', s.name, s.starts_on - pg_temp.hoy(), s.ends_on - pg_temp.hoy(), s.state, jsonb_array_length(s.coupons)), ' | ' order by s.starts_on) from public.aliexpress_sales s $$;
savepoint guardar;
select pg_temp.campana(2, 8);
select is(pg_temp.guarda(8, pg_temp.dos()), 1, 'sus códigos ya rigen: la esperada pasa a vista');
select is(pg_temp.hay(), 'Inventada 2 0 8 seen 2', 'y empieza hoy, antes de lo esperado');
select is((select s.coupons from public.aliexpress_sales s), '[{"code":"INV13","over":98000,"off":13000},{"code":"INV20","over":160000,"off":20000}]'::jsonb, 'del más chico al más grande');
select is((select s.off from public.aliexpress_sales s), 0.100, 'lo que baja un pedido mediano: $13.000 de $130.000');
select is(pg_temp.guarda(6, pg_temp.dos()), 1, 'la próxima lectura corrige la misma');
select is(pg_temp.hay(), 'Inventada 2 0 6 seen 2', 'sin repetirla');
rollback to savepoint guardar;
select pg_temp.campana(4, 10), pg_temp.campana(12, 18), pg_temp.campana(30, 36);
select is(pg_temp.guarda(2, pg_temp.dos(), -1, ' Una   que nadie esperaba '), 1, 'una que no estaba en el calendario');
select is(pg_temp.hay(), 'Una que nadie esperaba -1 2 seen 2 | Inventada 4 4 10 expected 0 | Inventada 12 12 18 expected 0 | Inventada 30 30 36 expected 0', 'entra sin tocar las demás');
select is(pg_temp.guarda(14, pg_temp.dos()), 1, 'si dura hasta encima de otras');
select is(pg_temp.hay(), 'Una que nadie esperaba -1 14 seen 2 | Inventada 12 15 18 expected 0 | Inventada 30 30 36 expected 0', 'la que quedó adentro se va y la otra empieza después');
rollback to savepoint guardar;
select is(array[pg_temp.guarda(-1, pg_temp.dos()), pg_temp.guarda(41, pg_temp.dos()), pg_temp.guarda(5, '[{"code":"INV20","over":160000,"off":20000}]'),
                pg_temp.guarda(5, '[{"code":"INV20","over":160000,"off":80000},{"code":"INV13","over":98000,"off":13000}]'),
                pg_temp.guarda(5, '[{"code":"1 2","over":160000,"off":20000},{"code":"INV13","over":98000,"off":13000}]'),
                pg_temp.guarda(5, '[{"code":"INV01","over":100,"off":10},{"code":"INV13","over":98000,"off":13000}]'), pg_temp.guarda(5, 'null')],
  array[0, 0, 0, 0, 0, 0, 0], 'terminada, eterna, con un solo código o con montos que no son: no se guarda');
select is(pg_temp.hay(), null, 'y no queda nada');
select is((select r.digest from public.aliexpress_coupon_reads r), 'huella', 'pero no se vuelve a preguntar por la misma página');
select is(public.store_aliexpress_coupons(null, null, 'page_not_read'), 0, 'si la página no abrió');
select is((select r.error || ' ' || r.digest from public.aliexpress_coupon_reads r), 'page_not_read huella', 'se anota, y se vuelve a intentar');

-- 5. Cuál alcanza -----------------------------------------------------------------------------------

select is(array[public.aliexpress_coupon_for_internal(pg_temp.dos(), 97999) ->> 'code', public.aliexpress_coupon_for_internal(pg_temp.dos(), 98000) ->> 'off', public.aliexpress_coupon_for_internal(pg_temp.dos(), 500000) ->> 'code'],
  array[null, '13000', 'INV20'], 'el que más baja de los que alcanzan');
select pg_temp.campana(-1, 5, 'seen', '[{"code":"INV13","over":98000,"off":13000}]');
select is(public.aliexpress_sale_json_internal(pg_temp.hoy()) - 'starts_on' - 'ends_on', '{"name":"Inventada -1","open":true,"off":0.1,"coupons":[{"code":"INV13","over":98000,"off":13000}]}'::jsonb, 'así la leen las pantallas');
select is(public.aliexpress_sale_json_internal(pg_temp.hoy() + 6), null, 'pasada la última, nada');
select is((select w.body from public.stock_order_notice_internal('AliExpress', 1, 1000, '[{"label":"Maza","suggest":1}]', 1, '{"open":true,"starts_on":"2027-01-01","ends_on":"2027-01-07","coupon":{"code":"INV13","over":98000,"off":13000}}') w),
  '1 cosa en el carro: Maza ×1. Última compra hace 1 día. Cupón INV13, −$13.000, hasta el 7 de enero.', 'el aviso dice cuál');
-- El carro muestra la campaña que ya está contada en su total (20261229220000).
create function pg_temp.carro() returns text language sql as $$
  select concat_ws(' ', public.aliexpress_connection_v1() #>> '{sale,name}', 'cuenta ' || public.aliexpress_discount_internal(pg_temp.k(1))) $$;
delete from public.aliexpress_sales;
select pg_temp.soy('authenticated', 3);
create or replace function public.stock_team_tenant_internal() returns uuid language sql stable as $$ select '0dc00000-0000-4000-8000-000000000001'::uuid $$;
savepoint lejos;
select pg_temp.campana(22, 28);
select is(pg_temp.carro(), 'cuenta 0.000', 'una que falta para tres semanas no se resta ni se muestra');
rollback to savepoint lejos;
select pg_temp.campana(21, 28);
select is(pg_temp.carro(), 'Inventada 21 cuenta 0.100', 'desde ahí, las dos cosas');
rollback to savepoint lejos;
select pg_temp.campana(-1, 5, 'seen', pg_temp.dos());
select is(pg_temp.carro() || (public.aliexpress_connection_v1() #>> '{sale,coupons,0,code}'), 'Inventada -1 cuenta 0.100INV20', 'abierta, con sus códigos');
select is((select count(*)::integer from public.workshop_backup_policy_issues_internal()), 0, 'y el respaldo no la echa de menos');

select * from finish();
rollback;
