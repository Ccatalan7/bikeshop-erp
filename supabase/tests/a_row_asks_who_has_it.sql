begin;
select no_plan();
set local client_min_messages = error;

-- Desde una fila de «Hoy» se le pregunta a quien la tiene, y la respuesta queda ahí (20261231215000). Necesita la forma de
-- producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('7c7c0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
select set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  (pg_temp.id(1), 'Taller Pregunta', 'duenio-pregunta@example.invalid', 'America/Santiago', true),
  (pg_temp.id(2), 'Otro Taller', 'otro-pregunta@example.invalid', 'America/Santiago', true);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select pg_temp.id(n), 'authenticated', 'authenticated', 'persona' || n || '-pregunta@example.invalid', '', now(), '{"account_type": "erp_staff"}', '{}', now(), now()
  from generate_series(11, 14) n;
delete from public.user_profiles where user_id in (select pg_temp.id(n) from generate_series(11, 14) n);
insert into public.employees (id, tenant_id, first_name, last_name, status, hire_date)
select pg_temp.id(100 + n), pg_temp.id(case when n = 14 then 2 else 1 end), (array['Aurora', 'Benito', 'Camila', 'Dario'])[n - 10], 'Inventada', 'active', current_date - 200
  from generate_series(11, 14) n;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  (pg_temp.id(11), pg_temp.id(1), 'admin', '{}', true, pg_temp.id(111)),
  (pg_temp.id(12), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(112)),
  (pg_temp.id(13), pg_temp.id(1), 'mechanic', '{}', true, pg_temp.id(113)),
  (pg_temp.id(14), pg_temp.id(2), 'admin', '{}', true, pg_temp.id(114));
insert into public.customers (id, tenant_id, name) values (pg_temp.id(51), pg_temp.id(1), 'Sebastián Inventado');
insert into public.bikes (id, tenant_id, customer_id, brand, model) values (pg_temp.id(52), pg_temp.id(1), pg_temp.id(51), 'Crown', 'Aro 20');
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, status, arrival_date)
values (pg_temp.id(54), pg_temp.id(1), pg_temp.id(51), pg_temp.id(52), 'PG-90001', 'pendiente', now());
-- Lo que alguien vio hoy en la lista.
insert into public.agent_today_items (tenant_id, day, item_key, kind, audience, snapshot) values
  (pg_temp.id(1), current_date, 'job:diagnose:' || pg_temp.id(54), 'job_diagnose', 'shop',
   jsonb_build_object('title', 'Sebastián · Crown Aro 20', 'job_id', pg_temp.id(54), 'thing', jsonb_build_object('subject', 'job:' || pg_temp.id(54), 'work', 'diagnose'))),
  (pg_temp.id(1), current_date, 'cash:2026-12-30', 'cash_count', 'shop', '{"title": "Contar la caja", "thing": {"subject": "cash_count", "work": "cash_count"}}'),
  (pg_temp.id(1), current_date, 'bill:iva', 'bill_due', 'owner', '{"title": "IVA inventado", "thing": {"subject": "bill:iva", "work": "bill_due"}}');

create function pg_temp.as_person(p_who integer, p_sql text) returns jsonb language plpgsql as $$
declare answer jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', pg_temp.id(p_who), 'role', 'authenticated')::text, true),
          set_config('request.jwt.claim.sub', pg_temp.id(p_who)::text, true);
  set local role authenticated;
  execute p_sql into answer;
  reset role;
  perform set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
  return answer;
exception when others then
  reset role;
  raise;
end $$;
create function pg_temp.asks(p_who integer, p_n integer, p_key text, p_to integer, p_text text) returns jsonb language sql as $$
  select pg_temp.as_person(p_who, format('select public.today_ask_v1(%L, %L, %L, %L)', pg_temp.id(p_n), p_key, pg_temp.id(p_to), p_text)) $$;
create function pg_temp.reads(p_who integer) returns jsonb language sql as $$ select pg_temp.as_person(p_who, 'select public.today_asks_v1()') $$;
create function pg_temp.one(p_who integer, p_n integer) returns jsonb language sql as $$
  select ask from jsonb_array_elements(pg_temp.reads(p_who) -> 'asks') ask where ask ->> 'id' = pg_temp.id(p_n)::text $$;
create function pg_temp.says(p_n integer, p_from integer, p_text text, p_answers integer default null, p_metadata jsonb default '{}') returns void language sql as $$
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata, created_at)
  select pg_temp.id(p_n), ask.conversation_id, pg_temp.id(p_from), pg_temp.id(1), p_text, 'text',
         '{"awaits_reply": false}'::jsonb || case when p_answers is not null then jsonb_build_object('reply_to', jsonb_build_object('message_id', pg_temp.id(p_answers))) else '{}' end || p_metadata,
         clock_timestamp()
    from public.today_asks ask limit 1 $$;

-- Apagado.
select is(pg_temp.asks(11, 31, 'job:diagnose:' || pg_temp.id(54), 12, '¿Qué le falta?'), '{"mode": "off"}', 'apagado no pregunta');
select is(pg_temp.reads(11), '{"mode": "off"}', 'ni lee');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'team_chat_mode', 'on');

-- Aurora le pregunta a Benito desde la fila de la bici.
select is(pg_temp.asks(11, 31, 'job:diagnose:' || pg_temp.id(54), 12, '  ¿Qué le falta a ésta?  ') ->> 'mode', 'on', 'pregunta');
select is(pg_temp.one(11, 31) ->> 'subject', 'job:' || pg_temp.id(54), 'queda en la bici, no en la llave de hoy');
select is(pg_temp.one(11, 31) ->> 'words', '¿Qué le falta a ésta?', 'con sus palabras');
select is(pg_temp.one(11, 31) ->> 'to_name', 'Benito', 'a quién');
select ok(pg_temp.one(11, 31) ? 'mine' and not pg_temp.one(11, 31) ? 'answer', 'espera');
select ok(pg_temp.one(12, 31) ? 'for_me' and not pg_temp.one(12, 31) ? 'mine', 'a Benito le toca contestarla');
select is((select metadata -> 'about' from public.messages where id = pg_temp.id(31)),
  jsonb_build_object('kind', 'workshopJob', 'id', pg_temp.id(54), 'label', 'Sebastián · Crown Aro 20'), 'el mensaje dice de cuál bici habla');
select is((select count(*) from public.team_questions where message_id = pg_temp.id(31)), 1::bigint, 'es una pregunta del chat, como cualquiera');
select is(pg_temp.as_person(12, 'select public.team_inbox_v1()') #>> '{people,0,asks_me,0,words}', 'Sebastián · Crown Aro 20 · ¿Qué le falta a ésta?', 'y le sale en su bandeja');

-- El mismo envío, dos veces.
select pg_temp.asks(11, 31, 'job:diagnose:' || pg_temp.id(54), 12, '¿Qué le falta a ésta?');
select is((select count(*) from public.messages where tenant_id = pg_temp.id(1)), 1::bigint, 'un reintento no pregunta de nuevo');
select throws_ok($$ select pg_temp.asks(12, 31, 'cash:2026-12-30', 11, 'x y') $$, '23505', null, 'ni usa el mensaje de otro');

-- Otra persona del taller, que ve la misma fila.
select is(pg_temp.one(13, 31) ->> 'by_name', 'Aurora', 'quien ve la fila ve lo que se preguntó');
select ok(not pg_temp.one(13, 31) ?| array['mine', 'for_me', 'rang_at', 'seen_at'], 'sin ser suya');
select is(jsonb_array_length(coalesce(pg_temp.as_person(14, 'select public.today_asks_v1()') -> 'asks', '[]')), 0, 'otro taller no');

-- Contesta por el chat.
select pg_temp.says(32, 12, 'Lo reviso', 31, '{"team_quick": "on_it"}');
select is(pg_temp.one(11, 31) ->> 'answer', 'Lo reviso', 'lo que dijo se ve');
select ok(not pg_temp.one(11, 31) ? 'answered', 'y sigue esperando');
select pg_temp.says(33, 12, 'La cadena. Llega mañana.', 31);
select is(pg_temp.one(11, 31) ->> 'answer', 'La cadena. Llega mañana.', 'y la respuesta queda en la fila');
select is(pg_temp.one(11, 31) ->> 'answered', 'true', 'contestada');
select is(pg_temp.one(13, 31) ->> 'answer', 'La cadena. Llega mañana.', 'también para quien la abra después');

-- «Entendido» es de quien preguntó.
select throws_ok($$ select pg_temp.as_person(12, format('select public.today_ask_read_v1(%L)', pg_temp.id(31))) $$, '42501', null, 'no de otro');
select isnt(pg_temp.as_person(11, format('select public.today_ask_read_v1(%L)', pg_temp.id(31))) #>> '{asks,0,read_at}', null, 'la leyó');

-- Lo que no tiene ficha se nombra igual.
select pg_temp.asks(11, 41, 'cash:2026-12-30', 12, '¿Cuadró?');
select is((select metadata -> 'about' from public.messages where id = pg_temp.id(41)), '{"label": "Contar la caja"}', 'contar la caja');
select is((select conversation_id from public.today_asks where message_id = pg_temp.id(41)), (select conversation_id from public.today_asks where message_id = pg_temp.id(31)), 'en la misma conversación');
select is(pg_temp.one(13, 41), null, 'quien no ve esa fila no ve lo que se habló');

-- Lo que es sólo de quien manda.
select pg_temp.asks(11, 42, 'bill:iva', 12, '¿Te llegó el correo?');
select is(pg_temp.one(12, 42) ->> 'words', '¿Te llegó el correo?', 'a quien se le preguntó, sí');
select is(pg_temp.one(13, 42), null, 'a los demás no');
select throws_ok($$ select pg_temp.asks(13, 43, 'bill:iva', 12, '¿Se pagó?') $$, 'P0002', null, 'quien no la ve no pregunta por ella');
select throws_ok($$ select pg_temp.asks(11, 44, 'no:existe', 12, '¿Y esto?') $$, 'P0002', null, 'de algo que está en Hoy');
select throws_ok($$ select pg_temp.asks(11, 45, 'cash:2026-12-30', 11, '¿Yo?') $$, '22023', null, 'a otra persona');
select throws_ok($$ select pg_temp.asks(11, 46, 'cash:2026-12-30', 14, '¿Y tú?') $$, '42501', null, 'del mismo taller');
select throws_ok($$ select pg_temp.asks(11, 47, 'cash:2026-12-30', 12, '   ') $$, '22023', null, 'con algo escrito');

select * from finish();
rollback;
