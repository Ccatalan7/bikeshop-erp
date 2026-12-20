begin;
select no_plan();

-- Los números con año o mes usan el día del taller (20261220050000). Todo inventado.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e7e0000-0000-4000-8000-000000000001', 'Taller Números', 'numeros@example.invalid', 'America/Santiago', true),
  ('5e7e0000-0000-4000-8000-000000000002', 'Taller Adelante', 'adelante@example.invalid', 'Pacific/Auckland', true);
create function pg_temp.pedido(p_at timestamptz, p_shop int default 1) returns text language sql as $$
  select public.generate_online_order_number(('5e7e0000-0000-4000-8000-00000000000' || p_shop)::uuid, p_at) $$;

select is(pg_temp.pedido('2030-12-31 21:30-03'), 'WEB-30-00001', 'la última noche del año sigue siendo de ese año');
select is(pg_temp.pedido('2030-12-31 23:59:59-03'), 'WEB-30-00001', 'hasta el último segundo');
select is(pg_temp.pedido('2031-01-01 00:00:01-03'), 'WEB-31-00001', 'y desde el primero, del siguiente');
select is(pg_temp.pedido('2030-12-31 12:00+00', 2), 'WEB-31-00001', 'cada taller con su hora');
select is(pg_temp.pedido('2030-07-01 15:00-04'), 'WEB-30-00001', 'un día cualquiera no cambia');

-- Nadie saca el año o el mes de un número con la hora de la sesión.
select is((
  select string_agg(distinct p.proname, ', ' order by p.proname)
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    cross join lateral regexp_split_to_table(p.prosrc, E'\n') linea
   where n.nspname in ('public', 'private') and p.prosrc ~* 'number'
     and linea ~* 'to_char\s*\(.*''(YY|YYYY|YYYYMM|YYMM|YYYYMMDD)''' and linea !~* 'at time zone'
     -- Comparan o muestran una fecha ya sacada; no numeran.
     and linea ~* '(now\(\)|clock_timestamp\(\)|statement_timestamp\(\)|current_timestamp|v_invoice_date)'
), null, 'un número nuevo toma el año del taller');

select * from finish();
rollback;
