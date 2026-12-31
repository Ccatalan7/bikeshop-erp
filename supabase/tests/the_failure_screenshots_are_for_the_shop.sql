begin;

select plan(5);

-- Las capturas de fallas son del taller (20261231730000). Las cuentas son inventadas: alguien del equipo y un
-- cliente de la tienda.
set local session_replication_role = replica;
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5443b130-cc28-45af-a420-cd500b288890', 'Viñabike', 'taller@example.invalid', 'America/Santiago', true)
on conflict (id) do nothing;
insert into auth.users (id, email, aud, role) values
  ('f3780000-0000-4000-8000-0000000000a1', 'equipo@example.invalid', 'authenticated', 'authenticated'),
  ('f3780000-0000-4000-8000-0000000000a2', 'cliente@example.invalid', 'authenticated', 'authenticated');
insert into public.user_profiles (user_id, tenant_id, role, is_active) values
  ('f3780000-0000-4000-8000-0000000000a1', '5443b130-cc28-45af-a420-cd500b288890', 'mechanic', true);
insert into storage.buckets (id, name, public) values ('bug-screenshots', 'bug-screenshots', false) on conflict (id) do nothing;
insert into storage.objects (bucket_id, name) values
  ('bug-screenshots', '5443b130-cc28-45af-a420-cd500b288890/r378-falla.png');
set local session_replication_role = origin;

create function pg_temp.como(p_user uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', p_user::text, true);
end;
$$;
create function pg_temp.ve() returns bigint language sql as $$
  select count(*) from storage.objects where name like '%r378-%'
$$;

select is((select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and permissive = 'PERMISSIVE'
              and roles && array['anon', 'public']::name[]), 0::bigint, 'ninguna regla de archivos deja entrar sin cuenta');
select ok(not (select public from storage.buckets where id = 'bug-screenshots'), 'el espacio es privado');

set local role anon;
select is(pg_temp.ve(), 0::bigint, 'sin cuenta no se ve la lista');
reset role;

select pg_temp.como('f3780000-0000-4000-8000-0000000000a2');
set local role authenticated;
select is(pg_temp.ve(), 0::bigint, 'un cliente tampoco');
reset role;

select pg_temp.como('f3780000-0000-4000-8000-0000000000a1');
set local role authenticated;
select is(pg_temp.ve(), 1::bigint, 'el equipo sí');
reset role;

select * from finish();
rollback;
