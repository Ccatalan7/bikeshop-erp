begin;

select plan(19);

-- Las fotos de un taller las guarda y las cambia su equipo (20261231720000). Las cuentas son inventadas: dos
-- personas de talleres distintos, un cliente de la tienda y alguien que ya no trabaja.
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5443b130-cc28-45af-a420-cd500b288890', 'Viñabike', 'taller@example.invalid', 'America/Santiago', true),
  ('f3770000-0000-4000-8000-000000000002', 'Otro taller', 'otro@example.invalid', 'America/Santiago', true)
on conflict (id) do nothing;
insert into auth.users (id, email, aud, role) values
  ('f3770000-0000-4000-8000-0000000000a1', 'equipo@example.invalid', 'authenticated', 'authenticated'),
  ('f3770000-0000-4000-8000-0000000000a2', 'otro-equipo@example.invalid', 'authenticated', 'authenticated'),
  ('f3770000-0000-4000-8000-0000000000a3', 'cliente@example.invalid', 'authenticated', 'authenticated'),
  ('f3770000-0000-4000-8000-0000000000a4', 'ya-no-trabaja@example.invalid', 'authenticated', 'authenticated');
insert into public.user_profiles (user_id, tenant_id, role, is_active) values
  ('f3770000-0000-4000-8000-0000000000a1', '5443b130-cc28-45af-a420-cd500b288890', 'mechanic', true),
  ('f3770000-0000-4000-8000-0000000000a2', 'f3770000-0000-4000-8000-000000000002', 'admin', true),
  ('f3770000-0000-4000-8000-0000000000a4', '5443b130-cc28-45af-a420-cd500b288890', 'mechanic', false);
insert into storage.buckets (id, name, public) values ('vinabike-assets', 'vinabike-assets', true), ('bug-screenshots', 'bug-screenshots', true)
on conflict (id) do nothing;
insert into storage.objects (bucket_id, name) values
  ('vinabike-assets', 'inventory/products/main/r377-antigua.jpg'),
  ('vinabike-assets', 'public/thumbs/5443b130-cc28-45af-a420-cd500b288890/r377-propia.webp'),
  ('vinabike-assets', 'public/thumbs/f3770000-0000-4000-8000-000000000002/r377-ajena.webp'),
  ('bug-screenshots', 'r377-falla.png');
set local session_replication_role = origin;

create function pg_temp.como(p_user uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', p_user::text, true);
end;
$$;
create function pg_temp.ve() returns bigint language sql as $$
  select count(*) from storage.objects where name like '%r377-%'
$$;
create function pg_temp.cambia(p_name text) returns bigint language plpgsql as $$
declare v_n bigint;
begin
  update storage.objects set metadata = '{"r377": true}'::jsonb where name = p_name;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;
create function pg_temp.borra(p_name text) returns bigint language plpgsql as $$
declare v_n bigint;
begin
  perform set_config('storage.allow_delete_query', 'true', true);
  delete from storage.objects where name = p_name;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

-- El equipo del taller, igual que siempre.
select pg_temp.como('f3770000-0000-4000-8000-0000000000a1');
set local role authenticated;
select is(pg_temp.ve(), 3::bigint, 'el equipo ve lo suyo y no lo del otro taller');
select lives_ok($$insert into storage.objects (bucket_id, name) values ('vinabike-assets', 'inventory/products/main/r377-nueva.jpg')$$, 'guarda una foto sin el número, como hoy la app');
select lives_ok($$insert into storage.objects (bucket_id, name) values ('vinabike-assets', 'suppliers/5443b130-cc28-45af-a420-cd500b288890/r377-logo.png')$$, 'y con el número del taller');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('vinabike-assets', 'suppliers/f3770000-0000-4000-8000-000000000002/r377-x.png')$$, '42501', null, 'no en la carpeta de otro');
select is(pg_temp.cambia('inventory/products/main/r377-antigua.jpg'), 1::bigint, 'cambia una antigua');
select is(pg_temp.borra('inventory/products/main/r377-nueva.jpg'), 1::bigint, 'y borra la que subió');
reset role;

-- El otro taller: lo suyo, y nada de lo que no lleva número.
select pg_temp.como('f3770000-0000-4000-8000-0000000000a2');
set local role authenticated;
select is(pg_temp.ve(), 1::bigint, 'otro taller ve sólo lo suyo');
select is(pg_temp.cambia('inventory/products/main/r377-antigua.jpg'), 0::bigint, 'no cambia una antigua');
select is(pg_temp.borra('public/thumbs/5443b130-cc28-45af-a420-cd500b288890/r377-propia.webp'), 0::bigint, 'ni borra la de otro');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('vinabike-assets', 'inventory/products/main/r377-otro.jpg')$$, '42501', null, 'ni guarda sin su número');
select lives_ok($$insert into storage.objects (bucket_id, name) values ('vinabike-assets', 'inventory/products/main/f3770000-0000-4000-8000-000000000002/r377-otro.jpg')$$, 'con su número, sí');
reset role;

-- Un cliente de la tienda.
select pg_temp.como('f3770000-0000-4000-8000-0000000000a3');
set local role authenticated;
select is(pg_temp.ve(), 0::bigint, 'un cliente no ve la lista');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('vinabike-assets', 'inventory/products/main/r377-cliente.jpg')$$, '42501', null, 'no guarda');
select is(pg_temp.cambia('inventory/products/main/r377-antigua.jpg'), 0::bigint, 'no cambia');
select is(pg_temp.borra('inventory/products/main/r377-antigua.jpg'), 0::bigint, 'no borra');
select throws_ok($$insert into storage.objects (bucket_id, name) values ('bug-screenshots', 'r377-cliente.png')$$, '42501', null, 'tampoco en las capturas de fallas');
select is(pg_temp.borra('r377-falla.png'), 0::bigint, 'ni las borra');
reset role;

-- Quien ya no trabaja.
select pg_temp.como('f3770000-0000-4000-8000-0000000000a4');
set local role authenticated;
select is(pg_temp.ve() + pg_temp.borra('inventory/products/main/r377-antigua.jpg'), 0::bigint, 'quien ya no trabaja no ve ni borra');
reset role;

select is((select count(*) from storage.objects where name in ('inventory/products/main/r377-antigua.jpg', 'public/thumbs/5443b130-cc28-45af-a420-cd500b288890/r377-propia.webp', 'r377-falla.png')),
          3::bigint, 'y las tres siguen ahí');

select * from finish();
rollback;
