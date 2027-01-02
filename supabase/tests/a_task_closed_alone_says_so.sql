begin;
select no_plan();

-- El aviso de una tarea terminada dice quién la terminó (20270102170000). Decía
-- «Alguien completó» cuando la cerraba una regla o Claude. Todo es sintético y
-- se deshace al final.
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.path', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('c1700000-0000-4000-8000-000000000001', 'Cierra sola', 'cierra-sola@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('c1700000-0000-4000-8000-000000000011', 'authenticated', 'authenticated',
   'autora@example.invalid', '', now(), '{}', '{"full_name": "Autora Inventada"}', now(), now()),
  ('c1700000-0000-4000-8000-000000000012', 'authenticated', 'authenticated',
   'otra@example.invalid', '', now(), '{}', '{"full_name": "Otra Inventada"}', now(), now());
delete from public.user_profiles where user_id in
  ('c1700000-0000-4000-8000-000000000011', 'c1700000-0000-4000-8000-000000000012');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('c1700000-0000-4000-8000-000000000011', 'c1700000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('c1700000-0000-4000-8000-000000000012', 'c1700000-0000-4000-8000-000000000001', 'admin', '{}', true);

insert into public.smart_tasks (id, tenant_id, title, created_by)
select ('c1700000-0000-4000-8000-00000000010' || n)::uuid, 'c1700000-0000-4000-8000-000000000001',
       'Tarea ' || n, 'c1700000-0000-4000-8000-000000000011'
  from generate_series(1, 3) n;

create function pg_temp.aviso(p_n integer) returns text language sql as $$
  select notice.body from public.erp_notifications notice
   where notice.entity_id = ('c1700000-0000-4000-8000-00000000010' || p_n)::uuid
     and notice.type = 'smart_task_completed'
$$;

-- 1. Una regla, sin nadie detrás.
update public.smart_tasks set status = 'completed' where id = 'c1700000-0000-4000-8000-000000000101';
select is(pg_temp.aviso(1), 'Se cerró sola: Tarea 1', 'lo que cierra una regla no lo completó nadie');

-- 2. Claude, al ver que ya estaba hecha.
select set_config('request.path', '/rest/v1/rpc/finish_agent_open_check', true);
update public.smart_tasks set status = 'completed' where id = 'c1700000-0000-4000-8000-000000000102';
select is(pg_temp.aviso(2), 'Claude la dio por hecha: Tarea 2', 'lo que cierra Claude dice Claude');
select set_config('request.path', '', true);

-- 3. Una persona, con su nombre.
select set_config('request.jwt.claims',
  '{"sub": "c1700000-0000-4000-8000-000000000012", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', 'c1700000-0000-4000-8000-000000000012', true);
update public.smart_tasks set status = 'completed' where id = 'c1700000-0000-4000-8000-000000000103';
select is(pg_temp.aviso(3), 'Otra Inventada completó: Tarea 3', 'una persona sigue con su nombre');

select * from finish();
rollback;
