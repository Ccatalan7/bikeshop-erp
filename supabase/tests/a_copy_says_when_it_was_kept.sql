-- Cada copia de toda la base deja dicho cuándo quedó (20261231227000). Inventado, con rollback.
begin;
select plan(11);
insert into public.tenants (id, shop_name) values ('ac227000-0000-4000-8000-000000000001', 'Taller inventado');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('ac227000-0000-4000-8000-00000000000' || n)::uuid, 'authenticated', 'authenticated', 'copia-' || n || '@example.invalid', '', now(),
       '{"account_type": "erp_staff"}', '{}', now(), now() from generate_series(2, 3) n;
delete from public.user_profiles where user_id::text like 'ac227000-%';
insert into public.user_profiles (user_id, tenant_id, role) values
  ('ac227000-0000-4000-8000-000000000002', 'ac227000-0000-4000-8000-000000000001', 'admin'),
  ('ac227000-0000-4000-8000-000000000003', 'ac227000-0000-4000-8000-000000000001', 'mechanic');
create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', 'ac227000-0000-4000-8000-00000000000' || p_user, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', 'ac227000-0000-4000-8000-00000000000' || p_user, true) $$;
create function pg_temp.lee() returns jsonb language sql as $$ select public.whole_base_copies_v1() $$;
grant execute on all functions in schema pg_temp to authenticated;

select ok((select count(*) = 10 and bool_and(kept) from public.whole_base_copies), 'parten las diez que ya estaban guardadas');
delete from public.whole_base_copies;
select pg_temp.entra('2');
set local role authenticated;
select is(pg_temp.lee(), '{}'::jsonb, 'sin ninguna, no inventa');
select throws_ok($$ select public.whole_base_copy_note_internal(true, 5) $$, '42501', null, 'una persona no anota copias');
select throws_ok($$ select * from public.whole_base_copies $$, '42501', null, 'ni lee la tabla');
reset role;

insert into public.whole_base_copies (at, kept, kilobytes) values ('2026-12-25 15:00+00', true, 68000), ('2026-12-28 18:00+00', true, 69000);
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
select ok(public.whole_base_copy_note_internal(false, 7) is not null, 'la que no salió también se anota');
select is((select kilobytes from public.whole_base_copies where not kept), null::integer, 'y no pesa nada');
select pg_temp.entra('2');
set local role authenticated;
select is(pg_temp.lee() ->> 'last', '2026-12-28T18:00:00+00:00', 'la última es la que quedó');
select ok(pg_temp.lee() ? 'failed', 'y se dice que la siguiente no salió');
reset role;
select public.whole_base_copy_note_internal(true, 71000);
set local role authenticated;
select is(pg_temp.lee() - 'last', '{"kilobytes": 71000}'::jsonb, 'con una buena después, ya no');
reset role;
select pg_temp.entra('3');
set local role authenticated;
select throws_ok($$ select public.whole_base_copies_v1() $$, '42501', 'whole_base_copies_forbidden', 'quien no maneja la configuración no la ve');
reset role;
select set_config('request.jwt.claims', '{"role": "anon"}', true), set_config('request.jwt.claim.sub', '', true);
set local role anon;
select throws_ok($$ select public.whole_base_copies_v1() $$, '42501', null, 'ni nadie de afuera');
reset role;
select * from finish();
rollback;
