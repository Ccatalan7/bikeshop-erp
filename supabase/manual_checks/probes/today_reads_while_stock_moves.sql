-- Dos personas mueven stock mientras otra lee «Hoy» (R-333).
--
-- Deja datos confirmados, porque las otras conexiones tienen que verlos: no va en supabase/tests. Corre en una copia que se bota:
--   scripts/db/test_production_shape.sh --offline supabase/manual_checks/probes/today_reads_while_stock_moves.sql
-- (con `--apply <migración>` por lo que todavía no está en producción). Abre dos conexiones más con `dblink`.
--
-- Qué demuestra: «Hoy» no espera a nadie ni hace esperar, muestra sólo lo confirmado, cada lectura es una sola foto (lo que dice que
-- hay es lo que dicen las fichas en ese instante) y ningún movimiento se pierde ni se traba.
--
-- Para comparar dos formas de calcular en el mismo instante: las funciones viejas en un esquema `antes`, con las mismas firmas, antes
-- de correrla. Si está, cada lectura exige que las dos contesten igual. Así se probó 20261231330000: 190 lecturas, 0 diferencias.
begin;
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('e3330000-0000-4000-8000-000000000001', 'Taller Carrera', 'carrera@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('e3330000-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated', 'carrera-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array['91', '92', '93']) n;
delete from public.user_profiles where user_id::text like 'e3330000-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('e3330000-0000-4000-8000-000000000091', 'e3330000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('e3330000-0000-4000-8000-000000000092', 'e3330000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('e3330000-0000-4000-8000-000000000093', 'e3330000-0000-4000-8000-000000000001', 'admin', '{}', true);
insert into public.product_categories (id, tenant_id, name, full_path, level) values
  ('e3330000-0000-4000-8000-0000000000c1', 'e3330000-0000-4000-8000-000000000001', 'Cámaras', 'Componentes / Ruedas / Cámaras', 3);
insert into public.suppliers (id, tenant_id, name, is_active) values
  ('e3330000-0000-4000-8000-0000000000a1', 'e3330000-0000-4000-8000-000000000001', 'Proveedor Carrera', true);
select set_config('app.skip_stock_adjustment_trigger', 'true', true);
insert into public.products (id, tenant_id, category_id, name, sku, price, cost, tax_rate, product_type, purchase_treatment, is_service, track_stock,
  is_set, is_active, is_published, show_on_website, inventory_qty, stock_quantity, supplier_id)
select ('e3330000-0000-4000-8000-0000000001' || lpad(n::text, 2, '0'))::uuid, 'e3330000-0000-4000-8000-000000000001', 'e3330000-0000-4000-8000-0000000000c1',
       'Cosa ' || n, 'CA-' || n, 9000, 3000, 19, 'product', 'inventory', false, true, false, true, true, true, 5, 5, 'e3330000-0000-4000-8000-0000000000a1'
  from generate_series(1, 12) n;
insert into public.stock_needs (tenant_id, need_key, label, family, by_eye, used_year, used_quarter, used_months, rhythm)
select 'e3330000-0000-4000-8000-000000000001', 'cosa:' || n, 'Cosa ' || n, 'Cosas', false, 96, 24, 12, 'always' from generate_series(1, 6) n;
insert into public.stock_need_products (tenant_id, product_id, need_key, sold_year, supplier_id)
select 'e3330000-0000-4000-8000-000000000001', ('e3330000-0000-4000-8000-0000000001' || lpad(n::text, 2, '0'))::uuid, 'cosa:' || (1 + (n - 1) % 6), 40,
       'e3330000-0000-4000-8000-0000000000a1' from generate_series(1, 12) n;
insert into public.company_settings (tenant_id, key, value) values ('e3330000-0000-4000-8000-000000000001', 'stock_forecast_mode', 'off')
on conflict (tenant_id, key) do update set value = excluded.value;
commit;

create extension if not exists dblink;
create temp table quien (n text, id uuid);
insert into quien values ('t', 'e3330000-0000-4000-8000-000000000001'), ('a', 'e3330000-0000-4000-8000-000000000091'), ('b', 'e3330000-0000-4000-8000-000000000092'), ('r', 'e3330000-0000-4000-8000-000000000093');
create function pg_temp.id(p text) returns uuid language sql stable as $$ select id from quien where n = p $$;
create function pg_temp.p(p integer) returns uuid language sql immutable as $$ select ('e3330000-0000-4000-8000-0000000001' || lpad(p::text, 2, '0'))::uuid $$;
select public.dblink_connect(c, format('hostaddr=%s port=%s dbname=%s user=%s password=%s', inet_server_addr(), inet_server_port(), current_database(), current_user, 'postgres'))
  from unnest(array['a', 'b', 'r']) c;
select count(*) from quien q cross join lateral public.dblink(q.n, format('select set_config(''request.jwt.claims'', %L, false) || set_config(''request.jwt.claim.sub'', %L, false)',
  jsonb_build_object('sub', q.id, 'role', 'authenticated')::text, q.id::text)) x(t text) where q.n in ('a', 'b', 'r');
select set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.id('r'), 'role', 'authenticated')::text, false), set_config('request.jwt.claim.sub', pg_temp.id('r')::text, false);

-- Una lectura: lo que dice «Hoy» que hay de la cosa 1 y de la 2, lo que dicen las fichas, y si la vieja contesta igual. Todo en una
-- consulta: es la misma foto.
create function pg_temp.lee() returns table(dice text, hay text, igual boolean, huella text, ms numeric, calza boolean) language plpgsql as $$
declare
  t0 timestamptz := clock_timestamp();
  v_hoy timestamptz := now();
  -- Cada cosa que «Hoy» dice que falta, con lo que dicen sus fichas.
  v_calza text := 'not exists (select 1 from jsonb_array_elements(nueva.r) f, jsonb_array_elements(f->''data''->''needs'') need where f->>''kind'' = ''stock_short''
    and (need.value->>''have'')::numeric is distinct from (select sum(greatest(p.stock_quantity, 0)) from public.stock_need_products m join public.products p on p.id = m.product_id
      where m.tenant_id = $1 and m.need_key = need.value->>''key''))';
begin
  if to_regnamespace('antes') is not null then
    execute 'select (select string_agg(need.value->>''have'', '' '' order by need.value->>''key'') from jsonb_array_elements(nueva.r) f, jsonb_array_elements(f->''data''->''needs'') need
                      where f->>''kind'' = ''stock_short'' and need.value->>''key'' in (''cosa:1'', ''cosa:2'')),
                    (select string_agg(x.u::text, '' '' order by x.need_key) from (select m.need_key, sum(greatest(p.stock_quantity, 0)) as u from public.stock_need_products m
                       join public.products p on p.id = m.product_id where m.tenant_id = $1 and m.need_key in (''cosa:1'', ''cosa:2'') group by 1) x),
                    vieja.r = nueva.r, md5(nueva.r::text), ' || v_calza || '
               from (select antes.agent_today_rows_internal($1, $2, $3) as r offset 0) vieja, (select public.agent_today_rows_internal($1, $2, $3) as r offset 0) nueva'
       into dice, hay, igual, huella, calza using pg_temp.id('t'), pg_temp.id('r'), v_hoy;
  else
    execute 'select (select string_agg(need.value->>''have'', '' '' order by need.value->>''key'') from jsonb_array_elements(nueva.r) f, jsonb_array_elements(f->''data''->''needs'') need
                      where f->>''kind'' = ''stock_short'' and need.value->>''key'' in (''cosa:1'', ''cosa:2'')),
                    (select string_agg(x.u::text, '' '' order by x.need_key) from (select m.need_key, sum(greatest(p.stock_quantity, 0)) as u from public.stock_need_products m
                       join public.products p on p.id = m.product_id where m.tenant_id = $1 and m.need_key in (''cosa:1'', ''cosa:2'') group by 1) x),
                    true, md5(nueva.r::text), ' || v_calza || '
               from (select public.agent_today_rows_internal($1, $2, $3) as r offset 0) nueva'
       into dice, hay, igual, huella, calza using pg_temp.id('t'), pg_temp.id('r'), v_hoy;
  end if;
  ms := round((extract(epoch from clock_timestamp() - t0) * 1000)::numeric, 1);
  return next;
end $$;
create function pg_temp.mueve(p_quien text, p_cosa integer, p_cuanto integer) returns text language sql as $$
  select x.t from public.dblink(p_quien, format('select left(public.apply_manual_stock_adjustment(%L, %s, %L, ''Carrera'', ''manual_service'')::text, 40)',
    pg_temp.p(p_cosa), abs(p_cuanto), case when p_cuanto < 0 then 'OUT' else 'IN' end)) x(t text)
$$;
-- Nada puede quedar esperando para siempre: si algo espera de más, la prueba falla y lo dice.
set lock_timeout = '300ms';
set statement_timeout = '120s';
select public.dblink_exec(c, 'set lock_timeout = ''15s'''), public.dblink_exec(c, 'set statement_timeout = ''60s''') from unnest(array['a', 'b', 'r']) c;

select no_plan();
-- 1. Una persona tiene un movimiento a medio guardar --------------------------------------------------------------------------
select is((select dice from pg_temp.lee()), null, 'con 10 de cada una no falta ninguna');
select ok(pg_temp.mueve('b', 1, -4) is not null, 'la segunda persona saca 4 de la cosa 1');
select is((select dice || ' | ' || hay || ' | ' || igual from pg_temp.lee()), '6 | 6 10 | true', 'y la lectura siguiente ya lo dice');
select public.dblink_exec('a', 'begin');
select ok(pg_temp.mueve('a', 2, -5) is not null, 'la primera saca 5 de la cosa 2 y todavía no confirma');
select is((select dice || ' | ' || hay || ' | ' || igual from pg_temp.lee()), '6 | 6 10 | true', '«Hoy» no la espera: muestra lo confirmado');
-- El número del ajuste es uno solo por taller: la segunda hace fila detrás de la primera. Quien lee no.
select is(public.dblink_send_query('b', format('select left(public.apply_manual_stock_adjustment(%L, 1, ''IN'', ''Carrera'', ''manual_service'')::text, 40)', pg_temp.p(1))), 1,
  'la segunda mueve otra cosa y queda en la fila del número');
select pg_sleep(0.5);
select is((select count(*)::integer from pg_stat_activity where datname = current_database() and wait_event_type = 'Lock'), 1, 'está esperando a la primera');
select is((select dice || ' | ' || hay || ' | ' || igual from pg_temp.lee()), '6 | 6 10 | true', 'y «Hoy» no espera a ninguna de las dos');
select public.dblink_exec('a', 'commit');
select isnt((select x.t from public.dblink_get_result('b', true) x(t text)), null, 'confirmada la primera, pasa la segunda');
select is((select count(*)::integer from public.dblink_get_result('b', true) x(t text)), 0, 'y termina');
select is((select dice || ' | ' || hay || ' | ' || igual from pg_temp.lee()), '7 5 | 7 5 | true', 'la lectura siguiente trae las dos');
-- 2. Dos leen a la vez --------------------------------------------------------------------------------------------------------
begin;
select ok(jsonb_typeof(public.agent_today_v1()) = 'object', 'una persona abre «Hoy» y anota lo que vio');
select is((select x.t from public.dblink('r', 'select jsonb_typeof(public.agent_today_v1())') x(t text)), 'object', 'la otra no espera a que termine');
select ok(pg_temp.mueve('a', 3, -3) is not null, 'ni quien mueve stock');
commit;
-- 3. Los tres a la vez --------------------------------------------------------------------------------------------------------
create temp table lecturas (n serial, dice text, hay text, igual boolean, huella text, ms numeric, calza boolean);
select public.dblink_send_query('a', $q$do $x$ begin for i in 0..79 loop
  perform public.apply_manual_stock_adjustment(('e3330000-0000-4000-8000-0000000001' || lpad((1 + (i / 2) % 3)::text, 2, '0'))::uuid, 1, case when i % 2 = 0 then 'IN' else 'OUT' end, 'Carrera A', 'manual_service');
  commit; perform pg_sleep(0.01); end loop; end $x$$q$);
select public.dblink_send_query('b', $q$do $x$ begin for i in 0..79 loop
  perform public.apply_manual_stock_adjustment(('e3330000-0000-4000-8000-0000000001' || lpad((1 + (i / 2) % 3)::text, 2, '0'))::uuid, 1, case when i % 2 = 0 or i > 77 then 'IN' else 'OUT' end, 'Carrera B', 'manual_service');
  commit; perform pg_sleep(0.007); end loop; end $x$$q$);
do $$
begin
  while public.dblink_is_busy('a') = 1 or public.dblink_is_busy('b') = 1 loop
    insert into lecturas (dice, hay, igual, huella, ms, calza) select l.dice, l.hay, l.igual, l.huella, l.ms, l.calza from pg_temp.lee() l;
    commit;
  end loop;
end $$;
select is((select string_agg(x.r, ' ') from unnest(array['a', 'b']) c cross join lateral public.dblink_get_result(c, true) x(r text)), 'DO DO', 'las dos terminaron sus 160 movimientos sin error');
select cmp_ok((select count(*)::integer from lecturas), '>', 10, 'y entretanto se leyó «Hoy» muchas veces');
select cmp_ok((select count(distinct huella)::integer from lecturas), '>', 3, 'con respuestas distintas: el stock se movía de verdad');
select is((select count(*)::integer from lecturas where igual is not true), 0, 'cada lectura contesta lo mismo que la forma antigua en ese instante');
select is((select count(*)::integer from lecturas where calza is not true), 0, 'y lo que dice que hay es lo que dicen las fichas en ese instante');
select is((select hay || ' | ' || calza || ' | ' || igual from pg_temp.lee()), '9 5 | true | true', 'al final queda lo último, sin atraso');
select is((select count(*)::integer from public.stock_movements where tenant_id = pg_temp.id('t') and created_at > now() - interval '1 hour'),
  4 + 160, 'ningún movimiento se perdió');
select is((select count(*)::integer from pg_locks l join pg_stat_activity a on a.pid = l.pid where not l.granted and a.datname = current_database()), 0, 'nadie quedó esperando');
select is((select deadlocks::integer from pg_stat_database where datname = current_database()), 0, 'y ninguno se trabó con otro');
select diag(format('%s lecturas, %s respuestas distintas; la más lenta %s ms, la del medio %s ms', count(*), count(distinct huella), max(ms), percentile_cont(0.5) within group (order by ms))) from lecturas;
select public.dblink_disconnect(c) from unnest(array['a', 'b', 'r']) c;
select * from finish();
