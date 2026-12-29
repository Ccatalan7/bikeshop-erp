begin;
select no_plan();

-- Primero lo que devuelve la plata antes, con una vara que se mueve con la que hay (20261231202000). Necesita la
-- forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['stock_need_rule_internal(uuid)', 'stock_need_bar_internal(uuid, timestamptz)', 'stock_needs_now_internal(uuid)',
       'stock_need_pays_internal(double precision, double precision, double precision, double precision, integer, integer)']) f
    cross join unnest(array['anon', 'authenticated', 'service_role']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')), null, 'todo esto es interno');

-- 1. Lo que devuelve al mes cada peso. Una venta a la semana, siete semanas, se gana lo mismo que cuesta.
create function pg_temp.pays(p_position integer default 0, p_pack integer default 1, p_variance float8 default 1) returns float8[] language sql as
  $$ select public.stock_need_pays_internal(1, p_variance, 7, 1, p_position, p_pack) $$;
create function pg_temp.t(p_k integer) returns float8 language sql as $$ select (public.stock_demand_tails_internal(7, 7, 0, 80))[p_k] $$;
create function pg_temp.sum_t(p_k integer) returns float8 language sql as $$ select sum(pg_temp.t(k)) from generate_series(1, p_k) k $$;
select is(round((pg_temp.pays())[1]::numeric, 6), 4.345, 'la primera unidad: lo que se gana por peso, por lo que se vende al mes');
select is(round((pg_temp.pays())[9]::numeric, 9), round((4.345 * pg_temp.t(9) / pg_temp.sum_t(9))::numeric, 9), 'la novena: su probabilidad, partida por el tiempo que estaría parada');
select ok((select bool_and(v < before) from (select v, lag(v) over (order by k) as before from unnest(pg_temp.pays()) with ordinality u(v, k) where k <= 20) x where before is not null), 'cada una devuelve menos que la anterior');
select is(round((pg_temp.pays(3))[1]::numeric, 9), round((pg_temp.pays())[4]::numeric, 9), 'con tres en el estante, la próxima es la cuarta');
select is((select array_agg(round(v::numeric, 6)) from unnest((pg_temp.pays(0, 4))[1:4]) v),
  array_fill(round((4.345 * pg_temp.sum_t(4) / (select sum(pg_temp.sum_t(k)) from generate_series(1, 4) k))::numeric, 6), array[4]), 'un paquete de cuatro vale entero');
select is(array_length(pg_temp.pays(0, 100), 1), 100, 'un paquete más grande que la mirada también se mira entero');
select is(array_length(pg_temp.pays(0, 25), 1), 50, 'y no se cuentan pedazos de paquete');
select ok((pg_temp.pays(0, 1, 3))[1] = (pg_temp.pays())[1] and (pg_temp.pays(0, 1, 3))[14] > (pg_temp.pays())[14], 'una venta más pareja o más suelta parte igual y se separa en la reserva');
select is((select max(v) from unnest(public.stock_need_pays_internal(0, 0, 7, 1, 0, 1)) v), 0::float8, 'lo que no se vende no devuelve nada');
select is((select max(v) from unnest(public.stock_need_pays_internal(1, 1, 7, 0, 0, 1)) v), 0::float8, 'ni lo que no deja ganancia');

-- 2. Un taller con de todo: rápido y barato, lento y caro, lo que vendió en dos meses del año, lo que dejó de venderse
-- y lo que el equipo dejó a pedido.
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('0d1a0000-0000-4000-8000-000000000001', 'Taller Plata', 'plata@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('0d1a0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'equipo-plata@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id = '0d1a0000-0000-4000-8000-000000000091';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('0d1a0000-0000-4000-8000-000000000091', '0d1a0000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.product_categories (id, tenant_id, name, full_path, level) values
  ('0d1a0000-0000-4000-8000-000000000011', '0d1a0000-0000-4000-8000-000000000001', 'Cámaras', 'Componentes / Ruedas / Cámaras', 3),
  ('0d1a0000-0000-4000-8000-000000000012', '0d1a0000-0000-4000-8000-000000000001', 'Ejes', 'Componentes / Ruedas / Ejes', 3),
  ('0d1a0000-0000-4000-8000-000000000013', '0d1a0000-0000-4000-8000-000000000001', 'Motor', 'Componentes / Transmisión / Motor', 3),
  ('0d1a0000-0000-4000-8000-000000000014', '0d1a0000-0000-4000-8000-000000000001', 'Cadenas', 'Componentes / Transmisión / Cadenas', 3),
  ('0d1a0000-0000-4000-8000-000000000015', '0d1a0000-0000-4000-8000-000000000001', 'Cascos', 'Accesorios / Cascos', 2);
insert into public.suppliers (id, tenant_id, name, is_active) values
  ('0d1a0000-0000-4000-8000-000000000031', '0d1a0000-0000-4000-8000-000000000001', 'Distribuidora Inventada', true);
insert into public.stock_supplier_cycles (tenant_id, supplier_id, every_days, lead_days) values
  ('0d1a0000-0000-4000-8000-000000000001', '0d1a0000-0000-4000-8000-000000000031', 45, 7);
insert into public.products (id, tenant_id, name, sku, category_id, inventory_qty, stock_quantity, price, cost, is_active, is_service, supplier_id, track_stock, created_at) values
  ('0d1a0000-0000-4000-8000-000000000101', '0d1a0000-0000-4000-8000-000000000001', 'Cámara Rápida 29x1.9 FV48', 'P1', '0d1a0000-0000-4000-8000-000000000011', 0, 0, 7000, 2500, true, false, '0d1a0000-0000-4000-8000-000000000031', true, now() - interval '2 years'),
  ('0d1a0000-0000-4000-8000-000000000102', '0d1a0000-0000-4000-8000-000000000001', 'MOTOR SELLADO 73x122.5MM', 'P2', '0d1a0000-0000-4000-8000-000000000013', 0, 0, 68000, 36000, true, false, '0d1a0000-0000-4000-8000-000000000031', true, now() - interval '2 years'),
  ('0d1a0000-0000-4000-8000-000000000103', '0d1a0000-0000-4000-8000-000000000001', 'Cadena Uno 10 velocidades', 'P3', '0d1a0000-0000-4000-8000-000000000014', 0, 0, 30000, 11000, true, false, '0d1a0000-0000-4000-8000-000000000031', true, now() - interval '2 years'),
  ('0d1a0000-0000-4000-8000-000000000104', '0d1a0000-0000-4000-8000-000000000001', 'Eje trasero perforado 3/8', 'P4', '0d1a0000-0000-4000-8000-000000000012', 0, 0, 5000, 1500, true, false, '0d1a0000-0000-4000-8000-000000000031', true, now() - interval '2 years'),
  ('0d1a0000-0000-4000-8000-000000000105', '0d1a0000-0000-4000-8000-000000000001', 'CAMARA 26 X 1.50/2.20 V/AUTO', 'P5', '0d1a0000-0000-4000-8000-000000000011', 0, 0, 6000, 2000, true, false, '0d1a0000-0000-4000-8000-000000000031', true, now() - interval '2 years'),
  ('0d1a0000-0000-4000-8000-000000000106', '0d1a0000-0000-4000-8000-000000000001', 'Casco talla M', 'P6', '0d1a0000-0000-4000-8000-000000000015', 0, 0, 30000, 10000, true, false, '0d1a0000-0000-4000-8000-000000000031', true, now() - interval '2 years');
insert into public.sales_invoices (tenant_id, invoice_number, status, date, items)
select '0d1a0000-0000-4000-8000-000000000001', 'P-' || v.code || '-' || v.w, 'paid', now() - v.w * interval '7 days' - interval '1 day',
       jsonb_build_array(jsonb_build_object('product_id', '0d1a0000-0000-4000-8000-000000000' || v.code, 'quantity', 1))
  from (select '101' as code, w from generate_series(0, 51) w
        union all select '105', w from generate_series(0, 51) w
        union all select '102', w from unnest(array[5, 22, 40]) w
        union all select '103', w from unnest(array[3, 30]) w
        union all select '104', w from generate_series(33, 44) w) v;
insert into public.purchase_invoices (id, tenant_id, supplier_id, invoice_number, total, status, date, created_at, tax_treatment) values
  ('0d1a0000-0000-4000-8000-000000000041', '0d1a0000-0000-4000-8000-000000000001', '0d1a0000-0000-4000-8000-000000000031', 'PL-1', 47600, 'received', now() - interval '60 days', now(), 'tax_included');
insert into public.purchase_invoice_lines (tenant_id, purchase_invoice_id, line_number, product_id, description, quantity, unit_cost, net_amount) values
  ('0d1a0000-0000-4000-8000-000000000001', '0d1a0000-0000-4000-8000-000000000041', 1, '0d1a0000-0000-4000-8000-000000000101', 'Cámara', 12, 2500, 30000),
  ('0d1a0000-0000-4000-8000-000000000001', '0d1a0000-0000-4000-8000-000000000041', 2, '0d1a0000-0000-4000-8000-000000000106', 'Casco', 1, 10000, 10000);
set local session_replication_role = origin;

-- El presupuesto del mes tiene su propia prueba (what_is_left_to_buy.sql). Aquí se fija: cuánto queda y cuánto viene.
create or replace function public.purchase_month_internal(p_tenant_id uuid, p_now timestamptz default now()) returns jsonb language sql stable as $$
  select nullif(current_setting('prueba.mes', true), '')::jsonb $$;
create function pg_temp.mes(p_left integer, p_next integer) returns void language plpgsql as $$
begin
  perform set_config('prueba.mes', case when p_left is null then '{}' else jsonb_build_object('left', p_left, 'next',
    jsonb_build_object('month', (date_trunc('month', now() at time zone 'America/Santiago') + interval '1 month')::date, 'budget', p_next))::text end, true);
  perform public.refresh_stock_needs_internal('0d1a0000-0000-4000-8000-000000000001');
end $$;
create view pg_temp.lista as
  select case need_key when 'camara:29:francesa' then 'rápida' when 'camara:26:auto' then 'a pedido' when 'cadena:10' then 'dos meses' else case when label like 'Motor%' then 'lenta y cara' else 'callada' end end as que, n.*
    from public.stock_needs_now_internal('0d1a0000-0000-4000-8000-000000000001') n where need_key not like 'casco%';
create view pg_temp.corrida as select bar, money from public.stock_need_runs where tenant_id = '0d1a0000-0000-4000-8000-000000000001';
create function pg_temp.pide() returns text language sql as $$
  select string_agg(que || ' ' || case when waits then 'espera ' || topup else suggest::text end, ', ' order by worth desc, que) from pg_temp.lista where suggest > 0 or topup > 0 $$;
insert into public.stock_need_choices (tenant_id, need_key, rhythm) values ('0d1a0000-0000-4000-8000-000000000001', 'camara:26:auto', 'order');

-- 3. Con holgura manda el piso.
select pg_temp.mes(2000000, 1000000);
select results_eq('select bar from pg_temp.corrida', 'values (0.04)', 'todo lo que vale la pena cabe: la vara es el piso');
select is((select money from pg_temp.corrida), (select round(0.75 * (2000000 + 1000000.0 * greatest(45 - (m.nxt - m.hoy), 0) / ((m.nxt + interval '1 month')::date - m.nxt)))
    from (select (date_trunc('month', now() at time zone 'America/Santiago') + interval '1 month')::date as nxt, (now() at time zone 'America/Santiago')::date as hoy) m),
  'la plata de 45 días: lo que queda y la parte del mes que viene, menos lo que se va en otras cosas');
select is((select string_agg(que, ' > ' order by worth desc) from pg_temp.lista where worth > 0), 'rápida > callada > dos meses > lenta y cara', 'primero lo que devuelve la plata antes');
select is((select string_agg(que, ', ' order by que) from pg_temp.lista l join public.products p on p.id = (l.buy->>'product_id')::uuid
            where l.worth > 0 and round(l.worth, 4) <> round((p.price / 1.19 / 2 - p.cost / 2) / p.cost * l.per_month * case when que = 'callada' then 1 else 2 end, 4)), null,
  'sin nada en el estante, la primera devuelve su ganancia por peso por lo que se vende al mes, y la callada la mitad');
select results_eq($$select que, rhythm, suggest from pg_temp.lista where que in ('dos meses', 'lenta y cara') order by que$$, $$values ('dos meses', 'sometimes', 1), ('lenta y cara', 'sometimes', 1)$$,
  'lo sano que vendió en dos meses del año se propone, y de lo lento y caro, una');
select is((select concat_ws(' ', rhythm, suggest, topup, worth) from pg_temp.lista where que = 'a pedido'), 'order 0 0 0', 'lo que el equipo dejó a pedido no se propone nunca');
select is((select count(*)::integer from pg_temp.lista where waits), 0, 'con holgura nada espera');
create temp table holgado as select * from pg_temp.lista;

-- 4. Apretado: menos de cada cosa, y lo lento y caro espera su turno.
select pg_temp.mes(40000, 0);
select ok((select bar > 0.04 from pg_temp.corrida), 'la vara sube');
select is((select money from pg_temp.corrida), 30000::numeric, 'del mes que sigue no viene nada');
select ok((select sum(suggest * (buy->>'cost')::numeric * 1.19) <= 30000 from pg_temp.lista), 'lo que se pide cabe en la plata');
select is((select concat_ws(' ', suggest, topup, waits) from pg_temp.lista where que = 'lenta y cara'), '0 1 t', 'lo lento y caro espera, con cuántas');
select ok((select n.suggest between 1 and h.suggest - 1 from pg_temp.lista n join holgado h using (que) where que = 'rápida'), 'de la rápida, menos reserva');
select is((select string_agg(que, ' > ' order by worth desc) from pg_temp.lista where worth > 0), 'rápida > callada > dos meses > lenta y cara', 'el orden no cambia con la plata');
select is((select count(*)::integer from pg_temp.lista n cross join pg_temp.corrida r
            where n.waits and n.worth >= r.bar or n.suggest > 0 and n.worth < r.bar), 0, 'se pide lo que alcanza la vara y espera lo que no');

-- 5. Sin plata no se propone nada, salvo el mínimo que puso una persona.
select pg_temp.mes(-5000, 0);
select is((select concat_ws(' ', sum(suggest), count(*) filter (where waits)) from pg_temp.lista), '0 4', 'se pasó el mes: todo espera');
update public.stock_need_choices set min_units = 2 where tenant_id = '0d1a0000-0000-4000-8000-000000000001' and need_key = 'camara:26:auto';
insert into public.stock_need_choices (tenant_id, need_key, min_units) values ('0d1a0000-0000-4000-8000-000000000001', 'camara:29:francesa', 3);
select is(pg_temp.pide(), 'rápida 3, callada espera ' || (select topup from pg_temp.lista where que = 'callada') || ', dos meses espera 1, lenta y cara espera 1, a pedido 2', 'los mínimos se completan igual');
delete from public.stock_need_choices where tenant_id = '0d1a0000-0000-4000-8000-000000000001' and need_key = 'camara:29:francesa';
update public.stock_need_choices set min_units = null where tenant_id = '0d1a0000-0000-4000-8000-000000000001';
-- Si no se sabe el presupuesto, no se inventa una escasez.
select pg_temp.mes(null, null);
select results_eq('select bar, money from pg_temp.corrida', 'values (0.04, null::numeric)', 'sin presupuesto manda el piso');

-- 6. Lo callado: a las 30 semanas cuenta la mitad. Si no había con qué vender, esas semanas no cuentan.
select ok((select quiet_weeks between 31 and 33 from public.stock_needs where tenant_id = '0d1a0000-0000-4000-8000-000000000001' and need_key = (select need_key from pg_temp.lista where que = 'callada')), 'más de treinta semanas sin venderse');
create temp table callada as select worth, per_month from pg_temp.lista where que = 'callada';
set local session_replication_role = replica;
insert into public.stock_movements (tenant_id, product_id, quantity, stock_before, stock_after, date) values
  ('0d1a0000-0000-4000-8000-000000000001', '0d1a0000-0000-4000-8000-000000000104', -1, 1, 0, now() - interval '84 days');
set local session_replication_role = origin;
select public.refresh_stock_needs_internal('0d1a0000-0000-4000-8000-000000000001');
select ok((select quiet_weeks between 18 and 23 from public.stock_needs where tenant_id = '0d1a0000-0000-4000-8000-000000000001' and need_key = (select need_key from pg_temp.lista where que = 'callada')), 'las semanas agotada no son silencio');
select ok((select l.worth > c.worth * 1.9 and l.per_month >= c.per_month from pg_temp.lista l, callada c where l.que = 'callada'), 'y vuelve a contar entera');

-- 7. Lo que lee la app, y el pedido.
create function pg_temp.app() returns jsonb language sql as $$ select public.stock_needs_v1() $$;
select set_config('request.jwt.claims', jsonb_build_object('sub', '0d1a0000-0000-4000-8000-000000000091', 'role', 'authenticated')::text, true),
       set_config('request.jwt.claim.sub', '0d1a0000-0000-4000-8000-000000000091', true);
select is(pg_temp.app()->>'tight_money', null, 'con holgura no hay nada que explicar');
select pg_temp.mes(40000, 0);
select is(pg_temp.app()->>'tight_money', '30000', 'apretado, con cuánta se contó');
select is((select string_agg(n->>'label', ', ' order by n->>'label') from jsonb_array_elements(pg_temp.app()->'needs') n where (n->>'waits')::boolean), (select string_agg(label, ', ' order by label) from pg_temp.lista where waits), 'y qué espera');
select is((select loses from public.stock_orders_internal('0d1a0000-0000-4000-8000-000000000001')), (select round(sum(loses * (buy->>'cost')::numeric)) from pg_temp.lista where suggest > 0),
  'lo que se arriesga por esperar se mide en dos semanas, no con la prioridad');
select ok((select bool_and(abs(loses - (public.stock_demand_tails_internal((s.weekly_mean * 3)::float8, (s.weekly_variance * 3)::float8, 0, 1))[1]::numeric * (p.price / 1.19 / p.cost - 1)) < 0.0001)
    from pg_temp.lista l join public.stock_needs s on s.tenant_id = '0d1a0000-0000-4000-8000-000000000001' and s.need_key = l.need_key
    join public.products p on p.id = (l.buy->>'product_id')::uuid where l.worth > 0), 'dos semanas más la demora');

-- 8. El ajuste vuelve a la regla anterior: no mira la plata ni lo que vendió en dos meses.
insert into public.company_settings (tenant_id, key, value) values ('0d1a0000-0000-4000-8000-000000000001', 'stock_need_rule', 'reach');
select is((select concat_ws(' ', count(*) filter (where waits), bool_and(worth = loses), max(suggest) filter (where que = 'dos meses'), min(suggest) filter (where que = 'lenta y cara') > 0,
    max(rhythm) filter (where que = 'dos meses')) from pg_temp.lista), '0 t 0 t order', 'la anterior, tal cual');
select is(pg_temp.app()->>'tight_money', null, 'y la app no explica nada');
delete from public.company_settings where tenant_id = '0d1a0000-0000-4000-8000-000000000001' and key = 'stock_need_rule';
select ok((select bool_or(waits) from pg_temp.lista), 'al sacarlo vuelve la nueva');

select * from finish();
rollback;
