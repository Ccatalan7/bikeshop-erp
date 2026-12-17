begin;
select no_plan();
select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

-- El examen de la lectura de los chats (20261217190000): Claude recibe lo guardado, lo que
-- contesta queda aparte, no toca ningún trabajo y las notas dicen qué faltó y qué sobró.
-- Todo es sintético y se deshace.
insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e490000-0000-4000-8000-000000000001', 'Examen de chats', 'examen-chats@example.invalid', 'America/Santiago', true);
insert into public.chat_review_runtime (singleton, enabled, endpoint) values (true, true, 'https://example.supabase.co/functions/v1/chat-review')
on conflict (singleton) do update set enabled = true, endpoint = excluded.endpoint;

create function pg_temp.a() returns uuid language sql immutable as $$ select '5e490000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.id(p_n integer) returns uuid language sql immutable as $$ select format('5e490000-0000-4000-8100-%s', lpad(p_n::text, 12, '0'))::uuid $$;

select is((select count(*)::integer from unnest(array['anon', 'authenticated']) r, unnest(array['chat_review_cases', 'chat_review_case_runs']) t,
             unnest(array['select', 'insert', 'update', 'delete']) a where has_table_privilege(r, 'public.' || t, a)), 0, 'trae conversaciones: nadie lo lee directo');
select is((select string_agg(p.proname || ':' || r, ', ') from pg_proc p cross join unnest(array['anon', 'authenticated', 'service_role']) r
            where p.pronamespace = 'public'::regnamespace
              and p.proname in ('redeem_chat_review_case_internal', 'finish_chat_review_case_internal', 'replay_chat_review_cases',
                                'chat_review_case_matches_internal', 'chat_review_exam_internal')
              and has_function_privilege(r, p.oid, 'execute')), null, 'ni lo corre');

insert into public.chat_review_cases (id, tenant_id, context, expected, note) values
  (pg_temp.id(1), pg_temp.a(), '{"ahora": "2026-11-02 12:00", "mensajes": [{"texto": "Es mucho, sin la cadena"}]}',
   '{"debe": [{"tipo": "tarea", "tarea_tipo": ["ajustar", "otra"], "lineas": ["cadena"], "sin_lineas": ["freno"]}], "nunca": [{"tipo": "aprobacion_presupuesto"}]}', 'uno'),
  (pg_temp.id(2), pg_temp.a(), '{"ahora": "2026-11-02 12:00"}', '{"nunca": [{"tipo": "tarea"}]}', 'dos'),
  (pg_temp.id(3), pg_temp.a(), '{}', '{}', 'retirada');
update public.chat_review_cases set retired_at = now() where id = pg_temp.id(3);
select is(public.replay_chat_review_cases(pg_temp.a()), 2, 'se preguntan las vigentes');
select is(public.replay_chat_review_cases(pg_temp.a(), array[pg_temp.id(1)]), 1, 'o sólo las que se pidan');
delete from public.chat_review_case_runs where id = (select id from public.chat_review_case_runs where case_id = pg_temp.id(1) limit 1);
update public.chat_review_case_runs set token_hash = encode(extensions.digest('llave', 'sha256'), 'hex');

create function pg_temp.run(p_case integer) returns uuid language sql as $$ select id from public.chat_review_case_runs where case_id = pg_temp.id(p_case) $$;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select is(public.redeem_chat_review(pg_temp.run(1), 'otra'), null, 'con otra llave no se abre');
select is(public.redeem_chat_review(pg_temp.run(1), 'llave') #>> '{mensajes,0,texto}', 'Es mucho, sin la cadena', 'recibe lo que había ese día');
select is(public.redeem_chat_review(pg_temp.run(1), 'llave'), null, 'una sola vez');
select ok(public.redeem_chat_review(pg_temp.run(2), 'llave') is not null, 'y la otra pregunta');
select is(public.chat_review_lookup(pg_temp.run(1), 'ver_cliente')->>'error', 'Esa consulta no está disponible ahora: decide con lo que tienes.',
  'no consulta el ERP de hoy');
select is(public.chat_review_lookup(gen_random_uuid(), 'ver_cliente')->>'error', 'La revisión ya terminó.', 'una revisión cerrada sigue diciendo lo mismo');
select is(public.finish_chat_review(pg_temp.run(1), '{"resumen": "x", "acciones": [{"tipo": "tarea", "tarea_tipo": "ajustar", "paso": "no_aplica", "seguridad": "media", "tarea_titulo": "Bajar el presupuesto", "lineas": [{"nombre": "Mantención de freno"}]}]}',
  '{}', 'claude-opus-5-5', 0.05)->>'state', 'exam', 'la respuesta queda como examen');
select is(public.finish_chat_review(pg_temp.run(2), '{"resumen": "x", "acciones": []}', '{}', 'claude-opus-5-5', 0.04)->>'state', 'exam', 'y la otra');
select is(public.finish_chat_review(gen_random_uuid(), '{}', '{}', 'x', 0)->>'error', 'not_running', 'lo que no corre no se guarda');
select set_config('request.jwt.claims', '{}', true);

select is((select chats from private.ai_claude_spend(pg_temp.a(), now() - interval '1 hour')), 90000::bigint, 'lo que costó se cuenta');
select is((select count(*)::integer from public.chat_reviews where tenant_id = pg_temp.a()), 0, 'no cuenta como haber leído un chat');
select is((select count(*)::integer from public.chat_review_actions where tenant_id = pg_temp.a()), 0, 'ni propone nada');
select results_eq($$ select note, right_answer, missed is not null, extra is not null from public.chat_review_exam_internal(pg_temp.a(), now() - interval '1 hour') order by note desc $$,
  $$ values ('uno', false, true, false), ('dos', true, false, false) $$, 'sacó el freno en vez de la cadena: mal; no dejó nada donde no había: bien');
select is((select said from public.chat_review_exam_internal(pg_temp.a(), now() - interval '1 hour') where note = 'uno'),
  'ajustar media Bajar el presupuesto [Mantención de freno]', 'y se lee qué contestó');

select ok(public.chat_review_case_matches_internal('{"tipo": "tarea", "tarea_tipo": "ajustar", "lineas": [{"nombre": "CADENA 8V"}, {"nombre": "Centrado"}]}',
  '{"tipo": "tarea", "tarea_tipo": ["ajustar", "otra"], "lineas": ["cadena"], "sin_lineas": ["freno"]}'), 'calza con cualquiera de los valores y sin importar mayúsculas');
select ok(not public.chat_review_case_matches_internal('{"tipo": "tarea", "tarea_tipo": "otra", "lineas": []}', '{"tarea_tipo": "ajustar"}'), 'otro tipo no calza');

select * from finish();
rollback;
