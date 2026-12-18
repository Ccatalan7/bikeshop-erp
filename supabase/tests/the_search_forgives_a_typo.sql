-- El buscador perdona una letra mal puesta (20261218203000). Datos
-- sintéticos, con rollback.
--   * Dos letras vecinas al revés, una de más, de menos o cambiada encuentran
--     lo mismo que lo bien escrito, y la respuesta dice qué se buscó.
--   * Lo último escrito a medias se compara con el comienzo de las palabras.
--   * «por pagar», un mes o una clase quedan donde estaban; una palabra del
--     buscador nunca se cambia por un dato, y mal escrita se corrige hacia
--     ella («provedores», «noviembe»).
--   * Lo bien escrito se contesta igual que antes, sin corrección.
--   * Un código con números no se corrige; lo que no se parece a nada, tampoco.
--   * Las palabras salen de lo que esa persona ve: sin finanzas, un gasto no
--     corrige nada; las de otro taller, nunca.
begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5ea71000-0000-4000-8000-000000000001', 'Taller Letras', 'letras@example.invalid', 'America/Santiago', true),
  ('5ea71000-0000-4000-8000-000000000002', 'Otro Letras', 'otro-letras@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('5ea71000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'admin-letras@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()),
  ('5ea71000-0000-4000-8000-000000000092', 'authenticated', 'authenticated', 'mecanico-letras@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now());
delete from public.user_profiles where user_id::text like '5ea71000-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5ea71000-0000-4000-8000-000000000091', '5ea71000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5ea71000-0000-4000-8000-000000000092', '5ea71000-0000-4000-8000-000000000001', 'mechanic', '{}', true);

create function pg_temp.entra(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', '5ea71000-0000-4000-8000-0000000000' || p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce('5ea71000-0000-4000-8000-0000000000' || p_user, ''), true);
$$;
create function pg_temp.t(n text default '1') returns uuid language sql immutable as $$ select ('5ea71000-0000-4000-8000-00000000000' || n)::uuid $$;
create function pg_temp.id(p text, n text) returns uuid language sql immutable as $$ select ('5ea71000-0000-4000-8000-00000000' || p || n)::uuid $$;
create function pg_temp.busca(q text) returns jsonb language sql as $$
  select public.global_search_v1('5ea71000-0000-4000-8000-000000000001', q, 8, null) $$;
create function pg_temp.clases(q text) returns text language sql as $$
  select coalesce(string_agg(k, ' ' order by k), '') from jsonb_object_keys(pg_temp.busca(q)->'kinds') k $$;

set local session_replication_role = replica;
insert into public.suppliers (id, tenant_id, name, is_active) values
  (pg_temp.id('10', '01'), pg_temp.t(), 'Arrendadora Ejemplo', true),
  (pg_temp.id('10', '02'), pg_temp.t('2'), 'Zapateria Lejana', true);
-- Un gasto que llegó sólo con el nombre de la contraparte, por pagar: esa
-- palabra existe sólo para quien ve finanzas.
insert into public.expenses (id, tenant_id, expense_number, supplier_id, supplier_name,
  notes, issue_date, total_amount, balance, payment_status, posting_status) values
  (pg_temp.id('12', '01'), pg_temp.t(), 'GTO-91001', pg_temp.id('10', '01'), 'Arrendadora Ejemplo',
   null, '2026-11-05 12:00-03', 400000, 0, 'paid', 'posted'),
  (pg_temp.id('12', '02'), pg_temp.t(), 'GTO-91002', null, 'Inmobiliaria Prueba',
   null, '2026-12-05 12:00-03', 250000, 250000, 'pending', 'posted');
insert into public.customers (id, tenant_id, name, is_active) values
  (pg_temp.id('15', '01'), pg_temp.t(), 'Ana Ejemplo', true);
insert into public.products (id, tenant_id, name, sku, is_service, is_active, stock_quantity) values
  (pg_temp.id('17', '01'), pg_temp.t(), 'Cadena Prueba 11v', 'CP11', false, true, 4);
set local session_replication_role = origin;

-- 1. Quién puede ----------------------------------------------------------------------

select ok(has_function_privilege('authenticated', 'public.global_search_v1(uuid, text, integer, text[])', 'execute'),
  'una sesión sigue buscando con la misma firma');
select ok(not has_function_privilege('anon', 'public.global_search_v1(uuid, text, integer, text[])', 'execute'),
  'sin sesión no se llama');
select ok(not has_function_privilege('authenticated', 'public.global_search_records_v1(uuid, text, integer, text[])', 'execute'),
  'la búsqueda de adentro no se llama suelta');
select ok(not has_function_privilege('authenticated', 'public.global_search_words_v1(uuid, boolean, boolean)', 'execute'),
  'las palabras del taller no se piden sueltas');
select ok(not has_function_privilege('authenticated', 'public.global_search_correct_v1(uuid, jsonb, boolean, boolean)', 'execute'),
  'la corrección no se pide suelta');
select throws_ok($$ select pg_temp.busca('arrendadroa') $$, '42501', null, 'sin sesión no se lee ni se corrige');

-- 2. La distancia, como la del cliente ------------------------------------------------

select is(public.global_search_typo_distance_v1('ejmeplo', 'ejemplo', 1), 1, 'dos vecinas al revés: una');
select is(public.global_search_typo_distance_v1('ejemplx', 'ejemplo', 1), 1, 'una cambiada: una');
select is(public.global_search_typo_distance_v1('ejempl', 'ejemplo', 1), 1, 'una de menos: una');
select is(public.global_search_typo_distance_v1('ejemplo', 'ejemplo', 1), 0, 'igual: cero');
select is(public.global_search_typo_distance_v1('zzzzzzz', 'ejemplo', 1), 2, 'pasado el tope corta en tope + 1');

-- 3. Lo mal escrito encuentra lo mismo ------------------------------------------------

select pg_temp.entra('91');
select is(pg_temp.busca('arrendadroa')->>'corrected', 'arrendadora', 'dice qué buscó');
select is(pg_temp.clases('arrendadroa'), pg_temp.clases('arrendadora'), 'y encuentra lo mismo que lo bien escrito');
select is(pg_temp.busca('ejmeplo')->>'corrected', 'ejemplo', 'siete letras: una al revés');
select ok(pg_temp.busca('ejmeplo')->'kinds' ? 'customer', 'trae al cliente');
select is(pg_temp.busca('cadnea')->>'corrected', 'cadena', 'un producto');
select ok(pg_temp.busca('cadnea')->'kinds' ? 'product', 'y lo trae');
select is(pg_temp.busca('arern')->>'corrected', 'arrendadora', 'lo último a medias se compara con el comienzo');

-- 4. Lo demás de la consulta queda donde estaba ---------------------------------------

select is(pg_temp.busca('gastos inmobilaria')->>'corrected', 'gastos inmobiliaria', 'la clase se queda');
select is(pg_temp.clases('gastos inmobilaria'), 'expense', 'y filtra');
select is(pg_temp.busca('inmobilaria por pagar')->>'corrected', 'inmobiliaria por pagar', '«por pagar» se queda');
select is((pg_temp.busca('inmobilaria por pagar')#>>'{kinds,expense,total}')::int, 1, 'y pide saldo');

-- Las palabras del buscador: mal escritas se corrigen hacia ellas, y la consulta
-- vuelve a entenderse entera.
select is(pg_temp.busca('provedores arrendadora')->>'corrected', 'proveedores arrendadora',
  'una clase mal escrita');
select is(pg_temp.clases('provedores arrendadora'), 'supplier', 'y vuelve a filtrar');
select is(pg_temp.busca('arrendadora noviembe')->>'corrected', 'arrendadora noviembre', 'un mes mal escrito');
select is((pg_temp.busca('arrendadora noviembe')#>>'{kinds,expense,total}')::int, 1, 'y vuelve a filtrar');
select ok((select bool_and(
             (q.parsed->'tokens'->0 ? 'kind') or (q.parsed->'tokens'->0 ? 'month')
             or (q.parsed->>'payable')::boolean or (q.parsed->>'receivable')::boolean
             or q.parsed->>'stock' is not null)
             from unnest(public.global_search_grammar_words_v1()) as g(word),
                  lateral (select public.global_search_parse_v1('por ' || g.word || ' zz') as parsed) q),
  'cada palabra del buscador la sigue entendiendo el parser');

-- 5. Lo que no se toca -----------------------------------------------------------------

select ok(not pg_temp.busca('gastos') ? 'corrected', 'una palabra del buscador no se cambia por un dato');

select ok(not pg_temp.busca('arrendadora') ? 'corrected', 'lo bien escrito no se corrige');
select ok(pg_temp.busca('arrendadora')->'kinds' ? 'supplier', 'y se contesta como antes');
select ok(not pg_temp.busca('cp12') ? 'corrected', 'un código con números no se corrige');
select is(pg_temp.busca('qwertyuiop')->'kinds', '{}'::jsonb, 'lo que no se parece a nada no trae nada');
select ok(not pg_temp.busca('qwertyuiop') ? 'corrected', 'ni dice que corrigió');

-- 6. Las palabras salen de lo que esa persona ve ---------------------------------------

select ok(not pg_temp.busca('zapateira') ? 'corrected', 'las de otro taller nunca');
select pg_temp.entra('92');
select ok(not pg_temp.busca('inmobilaria') ? 'corrected', 'sin finanzas, un gasto no corrige nada');
select is(pg_temp.busca('inmobilaria')->'kinds', '{}'::jsonb, 'ni aparece');
select is(pg_temp.busca('arrendadroa')->>'corrected', 'arrendadora', 'lo que sí ve se corrige igual');
select ok(not pg_temp.busca('arrendadroa')->'kinds' ? 'expense', 'sin mostrarle los gastos');

select * from finish();
rollback;
