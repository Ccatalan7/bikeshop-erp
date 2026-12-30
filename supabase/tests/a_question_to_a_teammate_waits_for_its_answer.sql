begin;
select no_plan();
set local client_min_messages = error;

-- Una pregunta a un compañero espera su respuesta (20261231046000). Necesita la forma de producción:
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

-- Apagado, nada.
select pg_temp.says(30, 11, 21, '¿Y esto?', '{"awaits_reply": true}');
select is((select count(*) from public.team_questions), 0::bigint, 'apagado no se anota');
select is(pg_temp.chat(11, 21), '{"mode": "off"}', 'ni se muestra');
select is(pg_temp.as_person(11, 'select public.team_inbox_v1()'), '{"mode": "off"}', 'ni en la lista');
select is(pg_temp.does(11, 30, 'ask'), '{"mode": "off"}', 'ni se puede poner');
select is(pg_temp.as_person(11, 'select public.team_people_v1()') -> 'chat', 'false', 'y la app lo sabe');
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'team_chat_mode', 'on');
select is(pg_temp.as_person(11, 'select public.team_people_v1()') -> 'chat', 'true', 'encendido, también');

-- Nace, y se contesta citándola.
select pg_temp.says(31, 11, 21, '¿Quedó lista la bici?', '{"awaits_reply": true}');
select pg_temp.says(32, 11, 21, 'Mañana llega una caja');
select is(pg_temp.questions(11, 21), '31 mía espera', 'espera sólo lo que se marcó');
select is(pg_temp.questions(12, 21), '31 suya espera', 'y la otra persona lo ve');
select is(pg_temp.chat(12, 21) #>> '{questions,0,words}', '¿Quedó lista la bici?', 'con sus palabras');
select pg_temp.says(33, 12, 21, 'Lo reviso', pg_temp.answering(31) || '{"team_quick": "on_it"}');
select is(pg_temp.questions(11, 21), '31 mía viene', '«Lo reviso» no la contesta');
-- La app dice siempre si espera respuesta; quien no lo dice es una versión anterior (20261231214000).
select pg_temp.says(34, 12, 21, 'Otra cosa', '{"awaits_reply": false}');
select is(pg_temp.questions(11, 21), '31 mía viene', 'ni un mensaje suelto');
select pg_temp.says(35, 11, 21, 'Me acordé', pg_temp.answering(31));
select is(pg_temp.questions(11, 21), '31 mía viene', 'ni quien preguntó');
select pg_temp.says(36, 12, 21, 'Sí, quedó lista', pg_temp.answering(31));
select is(pg_temp.questions(11, 21), '31 mía contestada', 'la contesta quien la tenía');
select is(pg_temp.chat(11, 21) #>> '{questions,0,answer_id}', pg_temp.id(36)::text, 'y se sabe con cuál mensaje');

-- Quien preguntó decide.
select is(pg_temp.does(11, 31, 'again') #>> '{question,answered_at}', null, 'falta: vuelve a esperar');
select is(pg_temp.questions(12, 21), '31 suya espera', 'desde cero');
select is(pg_temp.does(11, 31, 'drop'), '{"mode": "on"}', 'ya no hace falta');
select is(pg_temp.questions(12, 21), null, 'y desaparece');
select is(pg_temp.does(11, 32, 'ask') #>> '{question,words}', 'Mañana llega una caja', 'se puede poner después, en cualquiera');
select throws_ok($$ select pg_temp.does(12, 32, 'drop') $$, '42501', null, 'la otra persona no la quita');
reset role;
select throws_ok($$ select pg_temp.does(11, 32, 'borrar') $$, '22023', null, 'sólo lo que existe');
reset role;
select is(pg_temp.does(11, 32, 'drop'), '{"mode": "on"}', 'la suelta');

-- Lo de cada uno queda con cada uno.
select pg_temp.says(41, 13, 22, '¿Dónde quedó la llave?', '{"awaits_reply": true}');
select is(pg_temp.chat(11, 22), '{"mode": "off"}', 'un chat ajeno no se mira');
select pg_temp.says(42, 11, 23, '¿Quién abre mañana?', '{"awaits_reply": true}');
select is((select count(*) from public.team_questions where message_id = pg_temp.id(42)), 0::bigint, 'en un grupo no hay a quién esperar');
select pg_temp.says(43, 12, 21, '¿Compro cámaras?', '{"awaits_reply": true}');

-- La lista.
select is(pg_temp.row_of(12, 'Camila') #>> '{asks_me,0,words}', '¿Dónde quedó la llave?', 'lo que me espera, con quien pregunta');
select is(pg_temp.row_of(12, 'Aurora') #>> '{i_ask,0,words}', '¿Compro cámaras?', 'lo que espero, con quien lo tiene');
select is(pg_temp.row_of(12, 'Aurora') ->> 'chat_id', pg_temp.id(21)::text, 'cada uno con su chat');
select is(pg_temp.row_of(12, 'Aurora') #>> '{last,words}', '¿Compro cámaras?', 'lo último que se escribió');
select is(pg_temp.row_of(12, 'Aurora') -> 'last' ? 'mine', true, 'y de quién');
select is((select p ->> 'name' from jsonb_array_elements(pg_temp.as_person(12, 'select public.team_inbox_v1()') -> 'people') with ordinality t(p, n) order by n limit 1),
  'Camila', 'quien espera va primero');
select is(pg_temp.row_of(11, 'Camila') ->> 'chat_id', null, 'con quien no hay chat, ninguno');
select is(pg_temp.row_of(12, 'Aurora') -> 'unread', '4', 'sin leer');
select is(pg_temp.row_of(11, 'Benito') -> 'unread', '4', 'cada quien los suyos');

-- Quien está en el taller y no ha visto lo que le escribieron.
select is(pg_temp.row_of(13, 'Benito') -> 'unseen', null, 'si no está, no se dice');
insert into public.attendances (tenant_id, employee_id, check_in, check_out) values (pg_temp.id(1), pg_temp.id(112), now() - interval '2 hours', null);
select is((pg_temp.row_of(13, 'Benito') -> 'unseen') - 'at', '{"from": "Aurora", "count": 5}', 'de quién y cuántos, nunca qué dicen');

-- Aviso, visto.
select public.team_message_rang_v1(array[pg_temp.id(43)], array[pg_temp.id(11)]);
select ok((select s ? 'rang_at' and not s ? 'seen_at' from jsonb_array_elements(pg_temp.chat(12, 21) -> 'sent') s where s ->> 'id' = pg_temp.id(43)::text), 'aviso enviado');
select pg_temp.as_person(11, format('select public.mark_conversation_read(%L, %L)', pg_temp.id(21), pg_temp.id(43)));
select ok((select s ? 'seen_at' from jsonb_array_elements(pg_temp.chat(12, 21) -> 'sent') s where s ->> 'id' = pg_temp.id(43)::text), 'visto, con su hora');
select ok(not exists (select from jsonb_array_elements(pg_temp.chat(12, 21) -> 'sent') s where s ->> 'id' = pg_temp.id(31)::text), 'de lo que escribió la otra persona no se dice');

-- Vuelve a sonar una vez.
create function pg_temp.again(p_after interval) returns text language sql as $$
  select string_agg(right(user_id::text, 2) || case when due_at <= clock_timestamp() + p_after then ' ya' else ' después' end, ', ' order by user_id)
    from public.team_question_again_internal(clock_timestamp() + p_after) again where again.tenant_id = pg_temp.id(1) $$;
select is(pg_temp.again('0'), '11 después', 'recién avisada, espera');
select is(pg_temp.again('11 minutes'), '11 ya', 'a los diez minutos le toca');
select ok(public.team_message_next_due_internal(clock_timestamp()) <= clock_timestamp() + interval '10 minutes', 'y la pasada lo sabe');
select pg_temp.says(44, 11, 21, 'Estoy atendiendo', pg_temp.answering(43) || '{"team_quick": "on_it"}');
select is(pg_temp.again('11 minutes'), null, 'si dijo que viene, no');
update public.team_questions set on_it_at = null where message_id = pg_temp.id(43);
update public.team_message_notices set rang_at = clock_timestamp() - interval '11 minutes' where message_id = pg_temp.id(43);
select is((public.team_message_run_internal(clock_timestamp()) ->> 'again')::integer is not null, public.bike_portrait_host_internal() is not null
  and exists (select from vault.decrypted_secrets where name = 'push_notification_webhook_secret' and nullif(decrypted_secret, '') is not null), 'la pasada la manda');
select isnt((select rang_again_at from public.team_questions where message_id = pg_temp.id(43)), null, 'queda anotado');
select is(pg_temp.again('30 minutes'), null, 'y no vuelve a insistir');

-- En vivo: quien tiene el chat a la vista se entera, sin que la señal diga nada de lo escrito.
select is((select count(*) from pg_trigger t where t.tgname in ('trg_team_questions_broadcast', 'trg_team_message_notices_broadcast')
  and t.tgfoid = 'public.broadcast_messaging_change()'::regprocedure), 2::bigint, 'la señal de siempre');

-- Nadie de afuera.
select is(pg_temp.as_person(14, 'select public.team_inbox_v1()'), '{"mode": "off"}', 'el otro taller tiene lo suyo');
select throws_ok($$ select public.team_inbox_v1() $$, '42501', null, 'sin sesión, nada');
select throws_ok($$ select pg_temp.as_person(11, 'select to_jsonb(count(*)) from public.team_questions') $$, '42501', null, 'la tabla no se lee');
reset role;

select * from finish();
rollback;
