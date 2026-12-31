begin;
select no_plan();
set local client_min_messages = error;

-- La pregunta del manual le llega a quien sabe y se puede contestar hablando (20261231600000). Necesita la
-- forma de producción: scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('5e7e0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
create function pg_temp.a() returns uuid language sql immutable as $$ select pg_temp.id(1) $$;
-- Un miércoles de Chile, con el taller abierto de 10:30 a 19:00.
create function pg_temp.at(p_clock text, p_day date default '2026-12-16') returns timestamptz language sql immutable as
$$ select (p_day + p_clock::time) at time zone 'America/Santiago' $$;
create function pg_temp.be(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', p_user, 'role', 'authenticated')::text end, true),
         set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true) $$;
select pg_temp.be(null);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Pregunta', 'pregunta@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Taller Vecino', 'vecino-pregunta@example.invalid', 'America/Santiago', true);
insert into public.employees (id, tenant_id, first_name, last_name, status) values
  (pg_temp.id(41), pg_temp.a(), 'Quien', 'Sabe', 'active'), (pg_temp.id(42), pg_temp.a(), 'Recién', 'Llegada', 'active');
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-pregunta@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(91, 95) n;
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(91, 95) n);
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.id(91), pg_temp.a(), 'admin', '{}', true, pg_temp.id(41)),
  (pg_temp.id(92), pg_temp.a(), 'admin', '{}', true, null),
  (pg_temp.id(93), pg_temp.a(), 'mechanic', '{}', true, pg_temp.id(42)),
  (pg_temp.id(94), pg_temp.id(2), 'admin', '{}', true, null);
insert into public.company_settings (tenant_id, key, value) values
  (pg_temp.a(), 'agent_today_owner', pg_temp.id(92)::text), (pg_temp.a(), 'shop_manual_teacher', pg_temp.id(41)::text);
insert into public.website_settings (tenant_id, key, value)
select pg_temp.a(), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', day, 'time', '10:30'), 'close', jsonb_build_object('day', day, 'time', '19:00'))))::text
  from generate_series(1, 5) day;
insert into public.shop_manual_questions (id, tenant_id, area, question, title, priority, moment) values
  (pg_temp.id(21), pg_temp.a(), 'local', '¿Qué se hace al abrir?', 'Abrir', 94, 'opening'),
  (pg_temp.id(22), pg_temp.a(), 'local', '¿Qué se hace al cerrar?', 'Cerrar', 93, 'closing'),
  (pg_temp.id(23), pg_temp.a(), 'caja', '¿Cómo se envuelve un regalo?', 'Envolver', 50, null);

-- Seis días marcados de quien sabe, los seis con la entrada escrita al irse; de la recién llegada, tres.
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status)
select pg_temp.a(), pg_temp.id(41), pg_temp.at('10:45', '2026-12-16'::date - n), pg_temp.at('19:00', '2026-12-16'::date - n), 'completed' from generate_series(1, 6) n
union all
select pg_temp.a(), pg_temp.id(42), pg_temp.at('10:45', '2026-12-16'::date - n), pg_temp.at('19:00', '2026-12-16'::date - n), 'completed' from generate_series(1, 3) n;

create function pg_temp.toca(p_user integer, p_clock text default '15:00') returns text language sql as $$
  select coalesce((select (n.ask->>'short') || ' ' || (n.ask->>'done') || '/' || (n.ask->>'total') || coalesce(' hablando ' || (n.ask->>'speak'), '')
                     from public.shop_manual_next_internal(pg_temp.a(), pg_temp.id(p_user), pg_temp.at(p_clock)) n), 'nada') $$;

-- 1. Apagado, como siempre: la entrada de hoy está sin escribir y a nadie más que la dueña se le pregunta.
select is(pg_temp.toca(91), 'nada', 'apagado: quien sabe está, y sin su entrada puesta no se le pregunta');
select is(pg_temp.toca(92), 'Envolver 0/3', 'apagado: a la dueña, siempre');

-- 2. Encendido.
insert into public.company_settings (tenant_id, key, value) values (pg_temp.a(), 'shop_manual_asks', 'shop');
select is(pg_temp.toca(91), 'Envolver 0/3', 'a quien trabaja hace rato en el local, sin mirar si ya marcó');
select is(pg_temp.toca(92), 'nada', 'la dueña no trabaja en el local: no es quien sabe');
select is(pg_temp.toca(93), 'nada', 'la recién llegada lleva tres días');
select is(pg_temp.toca(94), 'nada', 'alguien de otro taller, nunca');
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status)
select pg_temp.a(), pg_temp.id(42), pg_temp.at('10:45', '2026-12-16'::date - n), pg_temp.at('19:00', '2026-12-16'::date - n), 'completed' from generate_series(4, 5) n;
select is(pg_temp.toca(93), 'Envolver 0/3', 'a la segunda semana ya sabe');
update public.user_profiles set is_active = false where user_id = pg_temp.id(93);
select is(pg_temp.toca(93), 'nada', 'una cuenta cerrada, no');
update public.user_profiles set is_active = true where user_id = pg_temp.id(93);
update public.company_settings set value = 'nadie' where tenant_id = pg_temp.a() and key = 'shop_manual_asks';
select is(pg_temp.toca(91), 'nada', 'otro valor es apagado');
update public.company_settings set value = ' Shop ' where tenant_id = pg_temp.a() and key = 'shop_manual_asks';

-- 3. Cada una en su rato.
select is(pg_temp.toca(91, '10:10'), 'Abrir 0/3', 'llegando, la de abrir');
select is(pg_temp.toca(91, '12:20'), 'Abrir 0/3', 'y toda la primera parte de la mañana');
select is(pg_temp.toca(91, '12:40'), 'Envolver 0/3', 'después, la que no tiene hora');
select is(pg_temp.toca(91, '17:50'), 'Cerrar 0/3', 'antes de cerrar, la de cerrar');
select is(pg_temp.toca(91, '20:30'), 'Cerrar 0/3', 'y un rato después');
select is(pg_temp.toca(91, '22:00'), 'Envolver 0/3', 'de noche, la que no tiene hora');
update public.shop_manual_questions set asked_on = '2026-12-16' where id = pg_temp.id(22);
select is(pg_temp.toca(91, '17:50'), 'Envolver 0/3', '«Otra» no la trae de vuelta el mismo día');
select is((select n.ask->>'short' from public.shop_manual_next_internal(pg_temp.a(), pg_temp.id(91), pg_temp.at('17:50', '2026-12-17')) n), 'Cerrar', 'al otro cierre, sí');
update public.shop_manual_questions set asked_on = null where id = pg_temp.id(22);
update public.shop_manual_questions set dropped_at = now() where id = pg_temp.id(23);
select is(pg_temp.toca(91, '15:00'), 'Abrir 0/2', 'si sólo quedan las de su rato, igual se preguntan');
update public.shop_manual_questions set dropped_at = null where id = pg_temp.id(23);
-- Un domingo no abre: no hay rato, y nada se cae.
select is((select n.ask->>'short' from public.shop_manual_next_internal(pg_temp.a(), pg_temp.id(91), pg_temp.at('11:00', '2026-12-20')) n), 'Envolver', 'un día cerrado tampoco se cae');
select throws_ok($$update public.shop_manual_questions set moment = 'almuerzo' where id = pg_temp.id(23)$$, '23514', null, 'un rato que no existe no entra');

-- 4. Donde nadie marca, contesta quien manda.
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(2), 'shop_manual_asks', 'shop'), (pg_temp.id(2), 'agent_today_owner', pg_temp.id(94)::text);
insert into public.shop_manual_questions (tenant_id, area, question, title) values (pg_temp.id(2), 'local', '¿Dónde están las llaves?', 'Llaves');
select is((select n.ask->>'short' from public.shop_manual_next_internal(pg_temp.id(2), pg_temp.id(94), pg_temp.at('15:00')) n), 'Llaves', 'un taller sin reloj control también pregunta');
select is((select count(*)::integer from public.shop_manual_next_internal(pg_temp.id(2), pg_temp.id(95), pg_temp.at('15:00'))), 0, 'y sólo a quien manda');

-- 5. Hablar.
select is((select string_agg(r || ' ' || p, ', ') from unnest(array['anon', 'authenticated', 'service_role']) r cross join unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE']) p
            where has_table_privilege(r, 'public.spoken_texts', p)), null, 'lo hablado no se lee ni se escribe desde afuera');
select pg_temp.be(null);
set local role authenticated;
select throws_ok($$select public.spoken_text_begin_v1('manual')$$, '42501', 'spoken_text_forbidden', 'sin sesión, no');
reset role;
select pg_temp.be(pg_temp.id(95));
set local role authenticated;
select throws_ok($$select public.spoken_text_begin_v1('manual')$$, '42501', 'spoken_text_forbidden', 'una cuenta sin taller, no');
reset role;
select pg_temp.be(pg_temp.id(91));
set local role authenticated;
select is(public.spoken_text_begin_v1('manual'), '{"error": "off"}'::jsonb, 'apagado lo dice');
select is(public.shop_manual_v1()->'speak', null, 'y la pantalla del manual no ofrece hablar');
reset role;
select is(pg_temp.toca(91), 'Envolver 0/3', 'ni «Hoy»');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.a(), 'spoken_text_mode', 'on');
select is(pg_temp.toca(91), 'Envolver 0/3 hablando true', 'encendido, «Hoy» lo ofrece');
set local role authenticated;
select is(public.shop_manual_v1()->'speak', 'true'::jsonb, 'y la pantalla del manual');
create temp table hablo as select (public.spoken_text_begin_v1('manual')->>'id')::uuid as id;
select isnt((select id from hablo), null, 'autoriza la grabación');
select throws_ok($$select public.spoken_text_begin_v1('El Manual')$$, '23514', null, 'el lugar es una palabra de la app');
select throws_ok(format('select public.spoken_text_finish_v1(%L, %L, 12)', (select id from hablo), 'usable'), '42501', null, 'la persona no la termina');
reset role;
select set_config('request.jwt.claims', '{"role": "service_role"}', true), set_config('request.jwt.claim.sub', '', true);
grant select on hablo to service_role;
set local role service_role;
select lives_ok(format('select public.spoken_text_finish_v1(%L, %L, 12.5)', (select id from hablo), 'usable'), 'la termina el servidor');
select lives_ok(format('select public.spoken_text_finish_v1(%L, %L, 1)', (select id from hablo), 'network'), 'repetirlo');
reset role;
select is((select place || ' ' || outcome || ' ' || seconds || ' ' || (user_id = pg_temp.id(91)) from public.spoken_texts where id = (select id from hablo)),
  'manual usable 12.5 true', 'no cambia cómo salió: queda dónde, cuánto y de quién');
select is((select string_agg(column_name, ',' order by ordinal_position) from information_schema.columns where table_schema = 'public' and table_name = 'spoken_texts'),
  'id,tenant_id,user_id,place,asked_at,finished_at,seconds,outcome', 'y no hay dónde guardar lo que se dijo');
insert into public.spoken_texts (tenant_id, user_id, place) select pg_temp.a(), pg_temp.id(91), 'manual' from generate_series(1, 119);
select pg_temp.be(pg_temp.id(91));
set local role authenticated;
select is(public.spoken_text_begin_v1('manual'), '{"error": "too_many"}'::jsonb, 'con el tope del día, lo dice');
reset role;

-- 6. «Hoy» la lleva entera, y contestarla deja la regla en el manual.
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status)
select pg_temp.a(), pg_temp.id(41), clock_timestamp() - n * interval '1 day', clock_timestamp() - n * interval '1 day' + interval '8 hours', 'completed' from generate_series(1, 6) n;
set local role authenticated;
create temp table fila as select i.value as f from jsonb_array_elements(public.agent_today_v1()->'items') i where i.value->>'kind' = 'questions';
select is((select count(*)::integer from fila), 1, 'una sola fila');
select ok((select f#>>'{ask,short}' in ('Abrir', 'Cerrar', 'Envolver') and (f#>>'{ask,speak}')::boolean from fila), 'con el nombre corto y si se puede hablar');
select is(public.answer_shop_manual_question_v1((select (f#>>'{ask,id}')::uuid from fila), 'Se hace así.')->>'answered', 'true', 'se contesta');
reset role;
select is((select count(*)::integer from public.shop_manual_entries e where e.tenant_id = pg_temp.a() and e.body = 'Se hace así.' and e.reviewed_by = pg_temp.id(91)), 1, 'y queda en el manual, dicha por esa persona');

-- 7. Entera: lo que se dice de corrido no se corta al guardarlo ni cuando el asistente lo lee.
create function pg_temp.dicho(p_lines integer, p_words integer) returns text language sql immutable as $$
  select string_agg('Paso ' || l || ': ' || rpad('', p_words * 7, 'ñandú, ') || 'y listo.', E'\n' order by l) from generate_series(1, p_lines) l $$;
create function pg_temp.lee(p_body text) returns text language sql immutable as $$
  select cardinality(p) || ' textos, el mayor de ' || (select max(octet_length(x)) <= 500 from unnest(p) x)::text || ', igual ' ||
         (regexp_replace(array_to_string(p, ' '), '\s+', ' ', 'g') = regexp_replace(btrim(p_body), '\s+', ' ', 'g'))::text
    from (select public.shop_manual_body_parts_internal(p_body) as p) x $$;
select is(public.shop_manual_body_parts_internal(E'Uno.\n\n  Dos.  \nTres.'), array['Uno.', 'Dos.', 'Tres.'], 'una regla corta va línea por línea, como siempre');
select is(pg_temp.lee(pg_temp.dicho(14, 3)), '2 textos, el mayor de true, igual true', 'catorce líneas llegan todas, juntas');
select is(pg_temp.lee(pg_temp.dicho(1, 150)), '3 textos, el mayor de true, igual true', 'una sola línea larga se parte entre palabras');
select is(pg_temp.lee(E'Corta.\n' || pg_temp.dicho(1, 80) || E'\nOtra corta.'), '3 textos, el mayor de true, igual true', 'mezcladas, en su orden');
select is(cardinality(public.shop_manual_body_parts_internal(pg_temp.dicho(60, 9))), 8, 'nunca más de los ocho que acepta el asistente');
select is(public.shop_manual_body_parts_internal(repeat('x', 1200)), array[repeat('x', 500), repeat('x', 500), repeat('x', 200)], 'una palabra sin fin no lo deja dando vueltas');
select pg_temp.be(pg_temp.id(91));
set local role authenticated;
select is(public.answer_shop_manual_question_v1(pg_temp.id(23), pg_temp.dicho(40, 11))->>'answered', 'true', 'cuatro mil letras se guardan')
 where exists (select 1 from public.shop_manual_questions where id = pg_temp.id(23) and answered_at is null)
union all
select is(public.answer_shop_manual_question_v1(pg_temp.id(22), pg_temp.dicho(40, 11))->>'answered', 'true', 'cuatro mil letras se guardan')
 where not exists (select 1 from public.shop_manual_questions where id = pg_temp.id(23) and answered_at is null);
reset role;
select is((select length(e.body) from public.shop_manual_entries e where e.tenant_id = pg_temp.a() and e.body like 'Paso 1:%'), length(pg_temp.dicho(40, 11)), 'enteras en el manual');
select throws_ok(format($$insert into public.shop_manual_entries (tenant_id, area, title, body, source_kind) values (%L, 'local', 'Larguísima', repeat('a', 4001), 'team')$$, pg_temp.a()), '23514', null, 'más de eso, no');

select * from finish();
rollback;
