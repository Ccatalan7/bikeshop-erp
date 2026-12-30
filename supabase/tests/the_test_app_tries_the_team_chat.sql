begin;
select no_plan();
set local client_min_messages = error;

-- La app de prueba ve el chat del equipo apagado, y una respuesta sin citar también contesta (20261231214000). Necesita la forma
-- de producción:
-- scripts/db/test_production_shape.sh. Todo inventado.

create function pg_temp.id(p_n integer) returns uuid language sql immutable as
$$ select ('6b6b0000-0000-4000-8000-' || lpad(p_n::text, 12, '0'))::uuid $$;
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

create function pg_temp.trying(p_on boolean) returns void language sql as $$
  select set_config('request.headers', case when p_on then '{"x-vinabike-trying": "on"}' else '{}' end, true) $$;
create function pg_temp.mode(p_who integer) returns text language sql as $$
  select pg_temp.as_person(p_who, format('select public.team_chat_v1(%L)', pg_temp.id(21))) ->> 'mode' $$;
-- Escribe esa persona, con su propio pedido.
create function pg_temp.writes(p_n integer, p_from integer, p_text text, p_trying boolean default false, p_metadata jsonb default '{}') returns void language plpgsql as $$
begin
  perform pg_temp.trying(p_trying);
  perform set_config('request.jwt.claims', json_build_object('sub', pg_temp.id(p_from), 'role', 'authenticated')::text, true),
          set_config('request.jwt.claim.sub', pg_temp.id(p_from)::text, true);
  perform pg_temp.says(p_n, p_from, 21, p_text, p_metadata);
  perform set_config('request.jwt.claims', '{}', true), set_config('request.jwt.claim.sub', '', true);
  perform pg_temp.trying(false);
end $$;
create function pg_temp.sees(p_who integer) returns text language plpgsql as $$
declare v_seen text;
begin
  perform pg_temp.trying(true);
  v_seen := pg_temp.questions(p_who, 21);
  perform pg_temp.trying(false);
  return v_seen;
end $$;

-- Apagado: nadie lo ve, salvo quien administra y en la app de prueba.
select is(pg_temp.mode(11), 'off', 'apagado en el taller');
select pg_temp.trying(true);
select is(pg_temp.mode(11), 'on', 'quien administra, en la app de prueba, lo ve');
select is(pg_temp.mode(12), 'off', 'un mecánico no, aunque mande el encabezado');
select pg_temp.trying(false);
select is(public.team_chat_mode_internal(pg_temp.id(1)), 'off', 'y un reloj de la base tampoco');

-- Lo que se pregunta probando queda anotado; lo demás, no.
select pg_temp.writes(31, 11, '¿Quedó lista la verde?');
select is((select count(*) from public.team_questions), 0::bigint, 'desde la app instalada no se anota');
select pg_temp.writes(32, 11, '¿Quedó lista la verde?', true, '{"awaits_reply": true}');
select is(pg_temp.sees(11), '32 mía espera', 'probando, espera');
select pg_temp.writes(33, 11, '¿Y la roja?', true, '{"awaits_reply": true}');

-- El otro contesta con la app de siempre, que no cita.
select pg_temp.writes(34, 12, '¿Cuál?');
select is(pg_temp.sees(11), '32 mía viene, 33 mía espera', 'preguntar de vuelta no contesta');
select is((select count(*) from public.team_questions where asked_by = pg_temp.id(12)), 0::bigint, 'y con el chat apagado no abre otra');
select pg_temp.writes(35, 12, 'Lista, la dejé en la vitrina');
select is(pg_temp.sees(11), '32 mía contestada, 33 mía espera', 'contesta la más antigua');
select is((select answer_id from public.team_questions where message_id = pg_temp.id(32)), pg_temp.id(35), 'con ese mensaje');
select pg_temp.writes(36, 11, 'Gracias', true, '{"awaits_reply": false}');
select is(pg_temp.sees(11), '32 mía contestada, 33 mía espera', 'lo que escribe quien preguntó no contesta');
select pg_temp.writes(37, 12, 'Le falta la cadena');
select is(pg_temp.sees(11), '32 mía contestada, 33 mía contestada', 'y la otra');

-- Encendido: la app nueva dice a cuál contesta, y sin citar no contesta ninguna.
insert into public.company_settings (tenant_id, key, value) values (pg_temp.id(1), 'team_chat_mode', 'on');
select is(pg_temp.mode(12), 'on', 'encendido lo ven todos');
select pg_temp.writes(41, 11, '¿Abres mañana?', false, '{"awaits_reply": true}');
select pg_temp.writes(42, 12, 'Llegó la caja', false, '{"awaits_reply": false}');
select is(pg_temp.questions(12, 21), '32 suya contestada, 33 suya contestada, 41 suya espera', 'habló de otra cosa: la pregunta sigue');
select pg_temp.writes(43, 12, 'Sí', false, pg_temp.answering(41) || '{"awaits_reply": false}');
select is(pg_temp.questions(12, 21), '32 suya contestada, 33 suya contestada, 41 suya contestada', 'citándola, contesta');

select * from finish();
rollback;
