begin;
select no_plan();

-- «Hoy» oye el chat de «Mi cuenta» como los demás, y dice quién está con la regla de todo el ERP (20261231006000).
-- Necesita la forma de producción. Todo inventado.

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

insert into public.tenants (id, shop_name, owner_email, timezone, is_active) values
  ('5e810000-0000-4000-8000-000000000001', 'Taller Web', 'web@example.invalid', 'America/Santiago', true);
delete from public.workshop_calendar_days where tenant_id = '5e810000-0000-4000-8000-000000000001';
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select v.id::uuid, 'authenticated', 'authenticated', v.mail, '', now(), '{}', '{}', now(), now()
  from (values ('5e810000-0000-4000-8000-000000000091', 'marta-web@example.invalid'), ('5e810000-0000-4000-8000-000000000093', 'beto-web@example.invalid'),
               ('5e810000-0000-4000-8000-000000000096', 'ana-web@example.invalid'), ('5e810000-0000-4000-8000-000000000097', 'iris-web@example.invalid')) v(id, mail);
delete from public.user_profiles where user_id::text like '5e810000-0000-4000-8000-00000000009%';
set local session_replication_role = replica;
insert into public.employees (id, tenant_id, first_name, last_name) values
  ('5e810000-0000-4000-8000-000000000081', '5e810000-0000-4000-8000-000000000001', 'Marta', 'Mesón'),
  ('5e810000-0000-4000-8000-000000000083', '5e810000-0000-4000-8000-000000000001', 'Beto', 'Banco');
set local session_replication_role = origin;
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active, employee_id) values
  ('5e810000-0000-4000-8000-000000000091', '5e810000-0000-4000-8000-000000000001', 'admin', '{}', true, '5e810000-0000-4000-8000-000000000081'),
  ('5e810000-0000-4000-8000-000000000093', '5e810000-0000-4000-8000-000000000001', 'mechanic', '{}', true, '5e810000-0000-4000-8000-000000000083');
insert into public.company_settings (tenant_id, key, value) values
  ('5e810000-0000-4000-8000-000000000001', 'stock_count_daily', 'off'), ('5e810000-0000-4000-8000-000000000001', 'agent_today_weight_mode', 'on');
insert into public.website_settings (tenant_id, key, value)
select '5e810000-0000-4000-8000-000000000001', 'business_hours_json', jsonb_build_object('periods', jsonb_agg(jsonb_build_object(
         'open', jsonb_build_object('day', d, 'time', '1030'), 'close', jsonb_build_object('day', d, 'time', '1900'))))::text from generate_series(0, 6) d on conflict do nothing;

-- Dos clientas con cuenta en la web: Ana tiene su bici lista; Iris no tiene nada en el taller.
insert into public.customers (id, tenant_id, name, phone, is_active, auth_user_id) values
  ('5e810000-0000-4000-8000-000000000101', '5e810000-0000-4000-8000-000000000001', 'Ana Web', '+56 9 1000 0101', true, '5e810000-0000-4000-8000-000000000096'),
  ('5e810000-0000-4000-8000-000000000102', '5e810000-0000-4000-8000-000000000001', 'Iris Web', '+56 9 1000 0102', true, '5e810000-0000-4000-8000-000000000097');
insert into public.bikes (id, tenant_id, customer_id, brand, model) values
  ('5e810000-0000-4000-8000-000000000301', '5e810000-0000-4000-8000-000000000001', '5e810000-0000-4000-8000-000000000101', 'Marca', 'Uno');
insert into public.mechanic_jobs (id, tenant_id, job_number, customer_id, bike_id, job_type, status, status_id, priority, client_request, total_cost, created_by)
select '5e810000-0000-4000-8000-000000000201', '5e810000-0000-4000-8000-000000000001', 'PG-W-1', '5e810000-0000-4000-8000-000000000101',
       '5e810000-0000-4000-8000-000000000301', 'service', 'FINALIZADO',
       (select id from public.job_statuses s where s.tenant_id = '5e810000-0000-4000-8000-000000000001' and upper(s.code) = 'FINALIZADO' limit 1),
       'NORMAL', 'Mantención', 20000, '5e810000-0000-4000-8000-000000000091';

insert into public.conversations (id, tenant_id, type, channel, status, created_by, counterparty_type, last_message_at)
select ('5e810000-0000-4000-8000-00000000040' || v.n)::uuid, '5e810000-0000-4000-8000-000000000001', 'support', 'website_portal', 'active', v.who::uuid, 'customer', now()
  from (values (1, '5e810000-0000-4000-8000-000000000096'), (2, '5e810000-0000-4000-8000-000000000097')) v(n, who);
insert into public.conversation_participants (conversation_id, user_id, tenant_id, role) values
  -- Quien atiende entra a la conversación antes de que ella vuelva a escribir: no es la clienta.
  ('5e810000-0000-4000-8000-000000000401', '5e810000-0000-4000-8000-000000000091', '5e810000-0000-4000-8000-000000000001', 'admin'),
  ('5e810000-0000-4000-8000-000000000401', '5e810000-0000-4000-8000-000000000096', '5e810000-0000-4000-8000-000000000001', 'member'),
  ('5e810000-0000-4000-8000-000000000402', '5e810000-0000-4000-8000-000000000097', '5e810000-0000-4000-8000-000000000001', 'member');
-- Como llegan: el primero lleva de quién es; los demás, no. Lo que el equipo escribe en el chat lleva la llave de su caja de texto.
create function pg_temp.escribe(p_chat integer, p_who text, p_text text, p_ago interval, p_direction text default null, p_type text default 'text')
returns void language sql as $$
  insert into public.messages (conversation_id, sender_id, tenant_id, content, type, message_direction, created_at, metadata)
  values (('5e810000-0000-4000-8000-00000000040' || p_chat)::uuid, p_who::uuid, '5e810000-0000-4000-8000-000000000001', p_text, p_type, p_direction, now() - p_ago,
          case when p_who like '%091' or p_who like '%093' then jsonb_build_object('client_message_id', 'temp-' || md5(p_text)) else '{}'::jsonb end) $$;
create function pg_temp.veo() returns text language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"sub": "5e810000-0000-4000-8000-000000000091", "role": "authenticated"}', true),
          set_config('request.jwt.claim.sub', '5e810000-0000-4000-8000-000000000091', true);
  return (select string_agg(concat_ws(' ', i.value->>'kind', i.value#>>'{customer,name}', i.value#>>'{job,number}'), ' | ' order by i.value->>'kind', i.value#>>'{customer,name}')
            from jsonb_array_elements(public.agent_today_v1()->'items') i where i.value->>'kind' like 'job%' or i.value->>'kind' = 'chat_reply');
end $$;

select pg_temp.escribe(1, '5e810000-0000-4000-8000-000000000096', 'Buenas tardes, quisiera saber si la bicicleta está lista', interval '3 days', 'inbound');
select is(pg_temp.veo(), 'job_reply Ana Web PG-W-1', 'pregunta por la web: con su nombre y unida a su bici');
select pg_temp.escribe(1, '5e810000-0000-4000-8000-000000000091', 'Está lista, puedes pasar', interval '71 hours');
select is(pg_temp.veo(), 'job_pickup Ana Web PG-W-1', 'se le contestó: la pregunta sale, aunque el mensaje no diga de quién es');
select is((select chat.last_from_customer from public.agent_today_chats_internal('5e810000-0000-4000-8000-000000000001', now()) chat
            where chat.conversation_id = '5e810000-0000-4000-8000-000000000401'), false, 'lo último lo escribió el taller');
select pg_temp.escribe(1, '5e810000-0000-4000-8000-000000000096', 'Gracias, nos vemos en un rato', interval '70 hours');
select is(pg_temp.veo(), 'job_pickup Ana Web PG-W-1', '«nos vemos en un rato» no espera nada: nadie más lee ese chat');
select pg_temp.escribe(1, null, 'Se unió a la conversación', interval '2 hours', null, 'system');
select is(pg_temp.veo(), 'job_pickup Ana Web PG-W-1', 'lo que escribe el sistema no es una pregunta');
select pg_temp.escribe(1, '5e810000-0000-4000-8000-000000000096', 'Hola, ¿la bicicleta está lista para el retiro?', interval '28 minutes');
select is(pg_temp.veo(), 'job_reply Ana Web PG-W-1', 'volvió a preguntar: se ve, aunque sólo el primer mensaje llevara de quién es');
select is((select (i.value->'chat') - 'at' from jsonb_array_elements(public.agent_today_v1()->'items') i where i.value->>'kind' = 'job_reply'),
  '{"text": "Hola, ¿la bicicleta está lista para el retiro?", "channel": "website_portal", "from_customer": true}'::jsonb, 'con lo que preguntó y por dónde');
select ok((select (i.value->>'top')::boolean and i.value#>'{weight,why}' @> '[{"c": "waits"}, {"c": "inside"}]' from jsonb_array_elements(public.agent_today_v1()->'items') i
            where i.value->>'kind' = 'job_reply'), 'entra a las cinco: espera respuesta y su bici está aquí');
select pg_temp.escribe(1, '5e810000-0000-4000-8000-000000000093', 'Sí, ven nomás', interval '5 minutes');
select is(pg_temp.veo(), 'job_pickup Ana Web PG-W-1', 'contestó otra persona del equipo: sale para todos');

select pg_temp.escribe(2, '5e810000-0000-4000-8000-000000000097', 'Hola', interval '2 hours', 'inbound');
select pg_temp.escribe(2, '5e810000-0000-4000-8000-000000000091', 'Hola, dime', interval '110 minutes');
select pg_temp.escribe(2, '5e810000-0000-4000-8000-000000000097', '¿Tienen cámaras aro 29?', interval '100 minutes');
select is(pg_temp.veo(), 'chat_reply Iris Web | job_pickup Ana Web PG-W-1', 'sin bici en el taller: igual sale con su nombre');

-- En los otros canales el mensaje siempre dice de quién es: uno que no lo dice no se adivina.
update public.conversations set channel = 'whatsapp' where id = '5e810000-0000-4000-8000-000000000402';
select is(pg_temp.veo(), 'chat_reply | job_pickup Ana Web PG-W-1', 'por WhatsApp cuenta sólo el que dice que es de ella (y su nombre lo da el número)');
update public.messages set message_direction = 'outbound', metadata = '{"client_message_id": "temp-2"}'
 where conversation_id = '5e810000-0000-4000-8000-000000000402' and content = 'Hola, dime';
select is(pg_temp.veo(), 'job_pickup Ana Web PG-W-1', 'y uno sin decirlo no se toma por una pregunta');
update public.conversations set channel = 'website_portal' where id = '5e810000-0000-4000-8000-000000000402';

-- 2. Quién está: la regla es la de todo el ERP.
insert into public.attendances (tenant_id, employee_id, check_in, check_out, status) values
  ('5e810000-0000-4000-8000-000000000001', '5e810000-0000-4000-8000-000000000081', now() - interval '5 hours', now() - interval '1 hour', 'completed'),
  ('5e810000-0000-4000-8000-000000000001', '5e810000-0000-4000-8000-000000000083', now() - interval '4 hours', null, 'ongoing');
select is((select string_agg(coalesce(public.agent_today_person_internal('5e810000-0000-4000-8000-000000000001', v.id::uuid, now()), 'nadie'), ' ' order by v.n)
             from (values (1, '5e810000-0000-4000-8000-000000000093'), (2, '5e810000-0000-4000-8000-000000000091')) v(n, id)),
  'Beto Beto', 'Marta ya se fue: con su cuenta abierta está Beto');
select is(public.agent_today_weights_internal('5e810000-0000-4000-8000-000000000001', '5e810000-0000-4000-8000-000000000091', now(), '[]'::jsonb)->'people',
  '["5e810000-0000-4000-8000-000000000093"]'::jsonb, 'y la foto guarda a quien estaba');

-- 3. Qué espera respuesta y qué no.
select is((select string_agg(t.texto, ' | ' order by t.n) from unnest(array['¿Tienen cámaras aro 29?', 'quisiera saber si la bici ya está', 'estará lista la bicicleta', 'alguna novedad de la mía',
      'hasta que hora puedo pasar', 'estoy afuera', 'les escribo por esta corona', 'necesito cambiar la cadena']) with ordinality t(texto, n) where public.agent_today_asks_internal(t.texto) <> 1),
  null, 'preguntan, con signo o sin él');
select is((select string_agg(t.texto, ' | ' order by t.n) from unnest(array['👌', 'Muchas gracias Marta', 'ya, ok gracias', 'Hola, gracias', 'está súper', 'bacán, saludos',
      'okok dale', 'Hola! Gracias por comunicarte con el gimnasio, ¿cómo te podemos ayudar?']) with ordinality t(texto, n) where public.agent_today_asks_internal(t.texto) <> 0),
  null, 'no esperan nada');
select is((select string_agg(t.texto, ' | ' order by t.n) from unnest(array['nos vemos en un rato', 'gracias, paso mañana en la tarde', 'estaré ahí a las seis', 'apenas pueda la voy a buscar']) with ordinality t(texto, n)
    where public.agent_today_asks_internal(t.texto) <> 0.2), null, 'avisan que vienen');
select is((select string_agg(t.texto, ' | ' order by t.n) from unnest(array['Hola', 'hola!', 'Buenos días', 'es para una bici de niño', 'aprobado entonces', 'ok, démosle']) with ordinality t(texto, n)
    where public.agent_today_asks_internal(t.texto) <> 0.6), null, 'no se sabe, o hay que hacer algo: queda a la vista');

select * from finish();
rollback;
