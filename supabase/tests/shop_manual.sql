begin;
select no_plan();

-- El manual del taller (20261216130000): se busca como habla la gente, corregir
-- no pierde lo anterior, se pregunta poco por día y cada taller ve lo suyo. Todo
-- inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

select is((select string_agg(t || ' ' || r || ' ' || p, ', ' order by t, r, p)
     from unnest(array['shop_manual_entries', 'shop_manual_questions']) t
    cross join unnest(array['anon', 'authenticated']) r
    cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) p
    where has_table_privilege(r, 'public.' || t, p)),
  'shop_manual_entries authenticated SELECT, shop_manual_questions authenticated SELECT',
  'el equipo lee; se escribe sólo por los comandos');
select is((select string_agg(f || ': ' || r, ', ' order by f, r)
     from unnest(array['shop_manual_words_internal(text)', 'shop_manual_search_internal(uuid, text, text, integer)',
       'shop_manual_tenant_internal()',
       'shop_manual_entry_json_internal(public.shop_manual_entries)', 'shop_manual_v1(text, text)',
       'save_shop_manual_entry_v1(jsonb, uuid, text)', 'review_shop_manual_entry_v1(uuid, text)',
       'shop_manual_questions_today_v1()', 'answer_shop_manual_question_v1(uuid, text)',
       'assistant_search_shop_manual_v1(text, integer)']) f
    cross join unnest(array['anon', 'authenticated']) r
    where has_function_privilege(r, ('public.' || f)::regprocedure, 'execute')),
  'answer_shop_manual_question_v1(uuid, text): authenticated, assistant_search_shop_manual_v1(text, integer): authenticated, review_shop_manual_entry_v1(uuid, text): authenticated, save_shop_manual_entry_v1(jsonb, uuid, text): authenticated, shop_manual_questions_today_v1(): authenticated, shop_manual_v1(text, text): authenticated',
  'seis comandos para el equipo, nada sin sesión');
select is((select risk || ' ' || max_result_count from assistant_runtime.assistant_tool_receipt_contract_internal_v1('search_shop_manual')),
  'read 10', 'la herramienta puede anotar su recibo');

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e7c0000-0000-4000-8000-000000000001', 'Taller Manual', 'manual@example.invalid', 'America/Santiago', true),
  ('5e7c0000-0000-4000-8000-000000000002', 'Taller Ajeno', 'ajeno-manual@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values
  ('5e7c0000-0000-4000-8000-000000000091', 'authenticated', 'authenticated', 'equipo-manual@example.invalid', '', now(), '{}', '{}', now(), now()),
  ('5e7c0000-0000-4000-8000-000000000092', 'authenticated', 'authenticated', 'equipo-manual-b@example.invalid', '', now(), '{}', '{}', now(), now());
delete from public.user_profiles where user_id in (
  '5e7c0000-0000-4000-8000-000000000091', '5e7c0000-0000-4000-8000-000000000092');
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('5e7c0000-0000-4000-8000-000000000091', '5e7c0000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('5e7c0000-0000-4000-8000-000000000092', '5e7c0000-0000-4000-8000-000000000002', 'admin', '{}', true);

insert into public.shop_manual_entries (id, tenant_id, area, title, body, why, keywords, source_kind, said_on) values
  ('5e7c0000-0000-4000-8000-000000000011', '5e7c0000-0000-4000-8000-000000000001', 'compras', 'Dónde comprar cadenas',
   'Las cadenas de 6 a 8 velocidades se piden a Distribuidora Valle.', 'Salen mil pesos menos y se usan muchas.', '{kmc,transmisión}', 'team', '2026-11-30'),
  ('5e7c0000-0000-4000-8000-000000000012', '5e7c0000-0000-4000-8000-000000000001', 'clientes', 'Cuándo pedir abono',
   E'Se pide abono cuando hay que comprar algo que no se usa en otra bici.\nEn un presupuesto alto, también.', null, '{adelanto,seña}', 'owner', '2026-09-28'),
  ('5e7c0000-0000-4000-8000-000000000013', '5e7c0000-0000-4000-8000-000000000001', 'taller', 'Frenos que no se sangran aquí',
   'Los que piden una jeringa propia de la marca se derivan.', null, '{}', 'records', null),
  ('5e7c0000-0000-4000-8000-000000000014', '5e7c0000-0000-4000-8000-000000000001', 'caja', 'Cuánta plata dejar en la caja',
   'Veinte mil pesos para dar vuelto.', null, '{}', 'team', '2026-10-01');
insert into public.shop_manual_questions (id, tenant_id, area, question, priority) values
  ('5e7c0000-0000-4000-8000-000000000021', '5e7c0000-0000-4000-8000-000000000001', 'compras', '¿Por qué se compran tantas cámaras de 26?', 90),
  ('5e7c0000-0000-4000-8000-000000000022', '5e7c0000-0000-4000-8000-000000000001', 'precios', '¿Cuándo se le baja el precio a alguien?', 80),
  ('5e7c0000-0000-4000-8000-000000000023', '5e7c0000-0000-4000-8000-000000000001', 'local', '¿Dónde se guardan las llaves del portón?', 70),
  ('5e7c0000-0000-4000-8000-000000000024', '5e7c0000-0000-4000-8000-000000000001', 'envios', '¿Qué hacer si un flete llega cobrado de más?', 60);

select set_config('request.jwt.claims', '{"sub": "5e7c0000-0000-4000-8000-000000000091", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7c0000-0000-4000-8000-000000000091', true);
set local role authenticated;

-- Buscar.
select is(public.shop_manual_v1('donde compro la cadena')#>>'{entries,0,title}', 'Dónde comprar cadenas',
  'sin acentos y en singular encuentra lo mismo');
select is(public.shop_manual_v1('una seña')#>>'{entries,0,title}', 'Cuándo pedir abono', 'por la palabra que usa la gente');
select is(jsonb_array_length(public.shop_manual_v1('horóscopo')->'entries'), 0, 'lo que no está, no aparece');
select is(public.shop_manual_v1('el cliente pregunta por un presupuesto alto')#>>'{entries,0,title}', 'Cuándo pedir abono',
  'la palabra rara pesa más que la que está en todas partes');
select is((select string_agg(i->>'title', ', ') from jsonb_array_elements(public.shop_manual_v1('el plato')->'entries') i), null,
  'un plato no es plata');
select is(public.shop_manual_v1('treinta lucas')#>>'{entries,0,title}', 'Cuánta plata dejar en la caja', 'y las lucas sí');
select is(jsonb_array_length(public.shop_manual_v1(null, 'taller')->'entries'), 1, 'por área');
select is((public.shop_manual_v1()->>'open_questions')::integer, 4, 'y cuántas preguntas faltan');

-- Corregir.
create temp table corregida as select public.save_shop_manual_entry_v1(
  '{"body": "Se pide abono desde $50.000."}', '5e7c0000-0000-4000-8000-000000000012') as r;
select is((select (r->>'title') || ' | ' || (r->>'area') || ' | ' || (r->>'body') from corregida),
  'Cuándo pedir abono | clientes | Se pide abono desde $50.000.', 'corregir cambia sólo lo que se escribió');
select is((select string_agg(left(i->>'body', 20), ', ') from jsonb_array_elements(public.shop_manual_v1('abono')->'entries') i),
  'Se pide abono desde ', 'y queda una sola vigente');
select throws_ok($$select public.review_shop_manual_entry_v1('5e7c0000-0000-4000-8000-000000000012', 'restore')$$,
  'P0002', 'shop_manual_entry_not_found', 'la reemplazada no vuelve mientras haya otra en su lugar');
reset role;
select is((select body from public.shop_manual_entries where id = '5e7c0000-0000-4000-8000-000000000012' and retired_at is not null),
  E'Se pide abono cuando hay que comprar algo que no se usa en otra bici.\nEn un presupuesto alto, también.',
  'la anterior sigue guardada');
set local role authenticated;
select isnt(public.review_shop_manual_entry_v1('5e7c0000-0000-4000-8000-000000000011', 'confirm')->>'reviewed_at', null, '«está bien» queda anotado');
select is((select count(*)::integer from jsonb_array_elements(public.shop_manual_v1('cadena')->'entries')), 1, 'sigue vigente');
select lives_ok($$select public.review_shop_manual_entry_v1('5e7c0000-0000-4000-8000-000000000013', 'retire')$$, '«ya no es así» la retira');
select is(jsonb_array_length(public.shop_manual_v1('sangran')->'entries'), 0, 'y deja de salir');
select lives_ok($$select public.review_shop_manual_entry_v1('5e7c0000-0000-4000-8000-000000000013', 'restore')$$, 'se puede devolver');
select throws_ok($$select public.save_shop_manual_entry_v1('{"area": "chismes", "title": "Algo que pasó", "body": "Algo"}')$$,
  '23514', null, 'un área que no existe no entra');

-- Preguntar.
select is((select string_agg(left(i->>'question', 14), ' / ') from jsonb_array_elements(public.shop_manual_questions_today_v1()) i),
  '¿Por qué se co / ¿Cuándo se le  / ¿Dónde se guar', 'tres por día, las que más importan');
select is(public.answer_shop_manual_question_v1('5e7c0000-0000-4000-8000-000000000021', ' Porque un mayorista las vendía en caja ')->>'answered', 'true', 'se contesta');
select is(public.answer_shop_manual_question_v1('5e7c0000-0000-4000-8000-000000000022', '')->>'answered', 'false', 'o se deja pasar');
select is(jsonb_array_length(public.shop_manual_questions_today_v1()), 1, 'contestar no trae más: el tope es por día');
select throws_ok($$select public.answer_shop_manual_question_v1('5e7c0000-0000-4000-8000-000000000021', 'otra')$$,
  'P0002', 'shop_manual_question_not_found', 'una respuesta no se pisa');
reset role;
select is((select answer || ' ' || (answered_by = '5e7c0000-0000-4000-8000-000000000091')::text
     from public.shop_manual_questions where id = '5e7c0000-0000-4000-8000-000000000021'),
  'Porque un mayorista las vendía en caja true', 'queda lo que dijo y quién');
update public.shop_manual_questions set asked_on = asked_on - 1 where tenant_id = '5e7c0000-0000-4000-8000-000000000001' and asked_on is not null;
set local role authenticated;
select is((select string_agg(left(i->>'question', 14), ' / ') from jsonb_array_elements(public.shop_manual_questions_today_v1()) i),
  '¿Dónde se guar / ¿Qué hacer si ', 'al otro día, la que quedó y la siguiente');

-- El asistente.
create temp table dice as select public.assistant_search_shop_manual_v1('¿a quién le compramos cadenas?', 6) as r;
select is((select (r#>'{items,0}') - 'entityId' from dice), jsonb_build_object('area', 'compras', 'title', 'Dónde comprar cadenas',
    'body', jsonb_build_array('Las cadenas de 6 a 8 velocidades se piden a Distribuidora Valle.'),
    'why', 'Salen mil pesos menos y se usan muchas.', 'saidBy', 'el equipo del taller', 'saidOn', '2026-11-30', 'confirmed', true),
  'el asistente recibe qué se hace, por qué, quién lo dijo y si alguien lo revisó');
select is(public.assistant_search_shop_manual_v1('horóscopo', 6)->>'status', 'verifiedEmpty', 'si el manual no lo dice, no lo dice');
select throws_ok($$select public.assistant_search_shop_manual_v1('  ', 6)$$, '22023', 'Invalid AI tool arguments', 'sin pregunta no busca');

reset role;
select set_config('request.jwt.claims', '{"sub": "5e7c0000-0000-4000-8000-000000000092", "role": "authenticated"}', true);
select set_config('request.jwt.claim.sub', '5e7c0000-0000-4000-8000-000000000092', true);
set local role authenticated;
select is(public.shop_manual_v1(), '{"entries": [], "questions": [], "open_questions": 0}'::jsonb, 'otro taller no ve nada');
select is((select count(*)::integer from public.shop_manual_entries), 0, 'ni por la tabla');
select is((select count(*)::integer from public.shop_manual_questions), 0, 'ni las preguntas');
select throws_ok($$select public.save_shop_manual_entry_v1('{"body": "pisada"}', '5e7c0000-0000-4000-8000-000000000011')$$,
  'P0002', 'shop_manual_entry_not_found', 'ni puede corregir lo ajeno');
select throws_ok($$select public.answer_shop_manual_question_v1('5e7c0000-0000-4000-8000-000000000023', 'x')$$,
  'P0002', 'shop_manual_question_not_found', 'ni contestar lo ajeno');
reset role;
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);
select throws_ok('select public.shop_manual_v1()', '42501', 'shop_manual_forbidden', 'sin sesión, nada');

select * from finish();
rollback;
