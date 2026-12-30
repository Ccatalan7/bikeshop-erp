begin;
select no_plan();
set local client_min_messages = error;

-- Una pregunta dicha también espera, y lo citado tiene cara (20261231047000). Necesita la forma de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('4f4f0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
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
-- 21: Aurora y Benito. 22: Benito y Camila. 23: los tres, de grupo.
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, status, is_group, created_by, title) values
  (pg_temp.id(21), pg_temp.id(1), 'internal', 'internal', 'internal', 'active', false, pg_temp.id(11), null),
  (pg_temp.id(22), pg_temp.id(1), 'internal', 'internal', 'internal', 'active', false, pg_temp.id(12), null),
  (pg_temp.id(23), pg_temp.id(1), 'internal', 'internal', 'internal', 'active', true, pg_temp.id(11), 'Equipo');
insert into public.conversation_participants (conversation_id, user_id, tenant_id, role)
select pg_temp.id(chat), pg_temp.id(who), pg_temp.id(1), 'member'
  from (values (21, 11), (21, 12), (22, 12), (22, 13), (23, 11), (23, 12), (23, 13)) v(chat, who);
insert into public.user_fcm_tokens (user_id, fcm_token, device_type, device_name, updated_at) values
  (pg_temp.id(11), 'pregunta-11', 'android', 'Galaxy', now()), (pg_temp.id(12), 'pregunta-12', 'android', 'Honor', now());
insert into public.website_settings (tenant_id, key, value)
select pg_temp.id(1), 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', day, 'time', '0000'), 'close', jsonb_build_object('day', (day + 1) % 7, 'time', '0000'))))::text
  from generate_series(0, 6) day;

create function pg_temp.says(p_n integer, p_from integer, p_chat integer, p_text text, p_metadata jsonb default '{}') returns void language sql as $$
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata)
  values (pg_temp.id(p_n), pg_temp.id(p_chat), pg_temp.id(p_from), pg_temp.id(1), p_text, 'text', p_metadata) $$;
create function pg_temp.answering(p_n integer) returns jsonb language sql as $$
  select jsonb_build_object('reply_to', jsonb_build_object('message_id', pg_temp.id(p_n))) $$;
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
end $$;
create function pg_temp.chat(p_who integer, p_chat integer) returns jsonb language sql as $$
  select pg_temp.as_person(p_who, format('select public.team_chat_v1(%L)', pg_temp.id(p_chat))) $$;
create function pg_temp.questions(p_who integer, p_chat integer) returns text language sql as $$
  select string_agg(right(q ->> 'id', 2) || case when q ? 'mine' then ' mía' else ' suya' end
           || case when q ? 'answered_at' then ' contestada' when q ? 'on_it_at' then ' viene' else ' espera' end, ', ')
    from jsonb_array_elements(pg_temp.chat(p_who, p_chat) -> 'questions') q $$;
create function pg_temp.does(p_who integer, p_n integer, p_action text) returns jsonb language sql as $$
  select pg_temp.as_person(p_who, format('select public.team_question_v1(%L, %L)', pg_temp.id(p_n), p_action)) $$;
create function pg_temp.row_of(p_who integer, p_name text) returns jsonb language sql as $$
  select p from jsonb_array_elements(pg_temp.as_person(p_who, 'select public.team_inbox_v1()') -> 'people') p where p ->> 'name' = p_name $$;

insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'team_chat_mode', 'on');

-- Qué palabras piden respuesta: las mismas que en la caja de escribir (test/unit/team_asks_test.dart).
select is(public.team_asks_internal(words), asks, coalesce(nullif(words, ''), 'nada'))
  from (values
    ('¿Quedó lista?', true), ('Quedó lista la verde?', true), ('cuanto le falta a la roja', true), ('Cuánto le falta a la roja', true),
    ('Oye cuándo llega la caja', true), ('Hola, dónde quedó la llave', true), ('Ya. Quién abre mañana', true), ('como va la crown', true),
    ('puedes revisar los frenos de la verde', true), ('Mándame una foto del piñón', true), ('avísame quién lo retiró', true),
    (E'La verde está en el pasillo.\ncuál es la otra', true),
    ('Mañana llega una caja', false), ('Cuando llegue la caja, revísala', false), ('Hay que pedirle dos cámaras', false),
    ('me avisas cuando llegue', false), ('Revísala apenas llegue y me dices si falta algo', false), ('Como te dije, la roja va primero', false),
    ('Quedó en cualquier parte', false), ('', false)) v(words, asks);
select is(public.team_asks_internal(null), false, 'sin palabras, nada');
select is(public.team_asks_back_internal(words), back, words)
  from (values ('¿Cuál?', true), ('la verde?', true), ('Lista, ¿le aviso?', false), ('Sí. ¿Le cobro ahora?', false), ('Sí, quedó lista', false)) v(words, back);

-- Una versión anterior no dice si espera: lo dicen las palabras.
select pg_temp.says(31, 11, 21, '¿Quedó lista la bici?');
select pg_temp.says(32, 11, 21, 'Mañana llega una caja');
select is(pg_temp.questions(12, 21), '31 suya espera', 'lo que pregunta, espera');
select pg_temp.says(33, 11, 21, '¿Viste el partido?', '{"awaits_reply": false}');
select is(pg_temp.questions(12, 21), '31 suya espera', 'si quien escribe dijo que no, no');

-- Preguntar de vuelta no contesta.
select pg_temp.says(34, 12, 21, '¿Cuál?', pg_temp.answering(31) || '{"awaits_reply": true}');
select is(pg_temp.questions(12, 21), '31 suya viene, 34 mía espera', 'la primera sigue, y hay otra de vuelta');
select pg_temp.says(35, 11, 21, 'La verde', pg_temp.answering(34) || '{"awaits_reply": false}');
select pg_temp.says(36, 12, 21, 'Lista, ¿le aviso?', pg_temp.answering(31) || '{"awaits_reply": true}');
select is(pg_temp.questions(12, 21), '31 suya contestada, 34 mía contestada, 36 mía espera', 'contestar y además preguntar sí contesta');
select pg_temp.does(12, 36, 'drop');

-- Una nota de voz se lee después.
create function pg_temp.voice(p_n integer, p_from integer, p_metadata jsonb default '{}') returns void language sql as $$
  insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata, created_at)
  values (pg_temp.id(p_n), pg_temp.id(21), pg_temp.id(p_from), pg_temp.id(1), 'nota.m4a', 'file', '{"content_type": "audio/mp4"}' || p_metadata, now()) $$;
create function pg_temp.heard(p_n integer, p_text text) returns void language sql as $$
  insert into public.message_transcripts (message_id, tenant_id, conversation_id, state, text)
  values (pg_temp.id(p_n), pg_temp.id(1), pg_temp.id(21), 'done', p_text)
  on conflict (message_id) do update set state = excluded.state, text = excluded.text;
  update public.messages set metadata = metadata || jsonb_build_object('transcript', jsonb_build_object('text', p_text)) where id = pg_temp.id(p_n) $$;
select pg_temp.voice(41, 11);
select is((select count(*) from public.team_questions where message_id = pg_temp.id(41)), 0::bigint, 'el nombre del archivo no pregunta');
select pg_temp.heard(41, 'oye cuanto le falta a la roja');
select is((select q ->> 'words' from jsonb_array_elements(pg_temp.chat(12, 21) -> 'questions') q where q ->> 'id' = pg_temp.id(41)::text),
  'oye cuanto le falta a la roja', 'apenas se lee, espera respuesta, con lo que dice');
select pg_temp.voice(42, 11);
select pg_temp.heard(42, 'mañana llega una caja');
select is((select count(*) from public.team_questions where message_id = pg_temp.id(42)), 0::bigint, 'si no pregunta, no');
select pg_temp.voice(43, 11);
select is(pg_temp.does(11, 43, 'drop'), '{"mode": "on"}', 'la persona dijo que no antes de que se leyera');
select pg_temp.heard(43, 'viste el partido');
select isnt((select dropped_at from public.team_questions where message_id = pg_temp.id(43)), null, 'y no se le contradice');
select is(pg_temp.does(11, 43, 'ask') #>> '{question,words}', 'viste el partido', 'puede ponerla después');
-- Una foto con su texto.
insert into public.messages (id, conversation_id, sender_id, tenant_id, content, type, metadata)
values (pg_temp.id(44), pg_temp.id(21), pg_temp.id(12), pg_temp.id(1), 'foto.jpg', 'image', '{"caption": "¿Sirve ésta?"}');
select is((select q ->> 'words' from jsonb_array_elements(pg_temp.chat(11, 21) -> 'questions') q where q ->> 'id' = pg_temp.id(44)::text), '¿Sirve ésta?', 'una foto que pregunta');

-- Lo citado.
insert into public.customers (id, tenant_id, name) values (pg_temp.id(51), pg_temp.id(1), 'Elena Inventada');
insert into public.bikes (id, tenant_id, customer_id, brand, model, color, image_urls) values
  (pg_temp.id(52), pg_temp.id(1), pg_temp.id(51), 'Crown', null, 'Verde', array['https://example.invalid/crown.jpg']),
  (pg_temp.id(53), pg_temp.id(1), pg_temp.id(51), 'Trek', 'Marlin 5', null, '{}');
insert into public.mechanic_jobs (id, tenant_id, customer_id, bike_id, job_number, status, arrival_date)
values (pg_temp.id(54), pg_temp.id(1), pg_temp.id(51), pg_temp.id(52), 'PG-90001', 'pendiente', now());
insert into public.mechanic_job_bikes (tenant_id, job_id, bike_id, order_index) values
  (pg_temp.id(1), pg_temp.id(54), pg_temp.id(52), 0), (pg_temp.id(1), pg_temp.id(54), pg_temp.id(53), 1) on conflict do nothing;
create function pg_temp.card(p_who integer, p_kind text, p_n integer) returns jsonb language sql as $$
  select pg_temp.as_person(p_who, format('select public.team_cards_v1(%L)', jsonb_build_array(jsonb_build_object('kind', p_kind, 'id', pg_temp.id(p_n))))) -> 0 $$;
select is(pg_temp.card(12, 'workshopJob', 54) ->> 'title', 'Crown verde y 1 más', 'un trabajo se nombra por su bici');
select is(pg_temp.card(12, 'workshopJob', 54) ->> 'photo', 'https://example.invalid/crown.jpg', 'con su foto');
select ok(pg_temp.card(12, 'workshopJob', 54) ->> 'sub' like 'Elena Inventada · %', 'de quién es y en qué está');
select is(pg_temp.card(12, 'workshopJob', 54) ->> 'number', 'PG-90001', 'y su número');
select is(pg_temp.card(12, 'bike', 53) ->> 'title', 'Trek Marlin 5', 'una bici');
select is(pg_temp.card(14, 'workshopJob', 54), null, 'otro taller no la ve');
select throws_ok($$ select pg_temp.as_person(12, 'select public.team_cards_v1(''[{"kind": "banco", "id": "x"}]'')') $$, '22023', null, 'sólo lo que se puede citar');
reset role;
select pg_temp.says(61, 11, 21, '¿Quedó lista?', '{"about": {"kind": "workshopJob", "id": "4f4f0000-0000-4000-8000-000000000054", "label": "Crown verde"}}');
select is((select q ->> 'words' from jsonb_array_elements(pg_temp.chat(12, 21) -> 'questions') q where q ->> 'id' = pg_temp.id(61)::text),
  'Crown verde · ¿Quedó lista?', 'la pregunta dice de cuál bici');
select is(pg_temp.row_of(12, 'Aurora') #>> '{last,words}', 'Crown verde · ¿Quedó lista?', 'la lista también');
select is((select body from public.team_message_words_internal(pg_temp.id(1), array[pg_temp.id(61)])), 'Crown verde · ¿Quedó lista?', 'y el aviso que esperó');
select is((select body from public.team_message_words_internal(pg_temp.id(1), array[pg_temp.id(41)])), 'oye cuanto le falta a la roja', 'una nota de voz avisa con lo que dice');

select * from finish();
rollback;
