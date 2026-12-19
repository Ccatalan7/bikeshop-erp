-- R-133 (20261219050000): los permisos de la mensajería guardan su plan, y responden lo de siempre.
--
-- Cada mensaje que se lee pregunta dos veces si la persona puede verlo. PostgreSQL 17 planifica una
-- función `language sql` que no puede embeber cada vez que otra función la llama, así que una
-- pregunta de 0,03 ms costaba 0,20, y abrir una conversación, 46. Si una vuelve a `language sql`,
-- la app vuelve a pagarlo y ninguna otra prueba lo nota, porque la respuesta es la misma.
-- Desde PostgreSQL 18 esas funciones guardan su plan: la regla del lenguaje deja de exigirse.
--
-- Un plan guardado es de la conexión, y por una conexión pasan muchas personas: aquí se alternan
-- seis en la misma, con los planes ya hechos, y se quita un permiso entre una lectura y la otra.
-- Datos sintéticos, con rollback.
begin;
select plan(23);

select set_config('request.jwt.claims', '{}', true);
select set_config('request.jwt.claim.sub', '', true);

create temp table asked(fn text) on commit drop;
insert into asked values
  ('public.messaging_attachment_storage_can_delete(text,text)'),
  ('public.messaging_attachment_storage_can_insert(text,text)'),
  ('public.messaging_attachment_storage_can_read(text,text)'),
  ('public.messaging_can_access_conversation(uuid)'),
  ('public.messaging_can_add_participant(uuid,uuid,uuid)'),
  ('public.messaging_can_manage_conversation(uuid)'),
  ('public.messaging_can_read_conversation_messages(uuid)'),
  ('public.messaging_can_write_conversation(uuid)'),
  ('public.messaging_context_belongs_to_tenant(text,uuid,uuid)'),
  ('public.messaging_context_customer_id(text,uuid,uuid)'),
  ('public.messaging_context_customer_user_id(text,uuid,uuid)'),
  ('public.messaging_context_entity_exists_any_tenant(text,uuid)'),
  ('public.messaging_customer_can_reference_context(text,uuid,uuid)'),
  ('public.messaging_is_conversation_participant(uuid)'),
  ('public.messaging_is_customer_counterparty(uuid,uuid,uuid)'),
  ('public.messaging_is_customer_in_tenant(uuid)'),
  ('public.messaging_is_staff_in_tenant(uuid)'),
  ('public.messaging_user_belongs_to_tenant(uuid,uuid)');

select is(
  (select coalesce(string_agg(a.fn, ', ' order by a.fn), '')
     from asked a
     join pg_proc p on p.oid = a.fn::regprocedure
     join pg_language l on l.oid = p.prolang
    where current_setting('server_version_num')::integer < 180000 and l.lanname = 'sql'),
  '', 'ninguna pregunta de permiso de la mensajería se planifica de nuevo en cada fila');
select ok(
  (select bool_and(p.prosecdef and p.provolatile = 's' and not p.proleakproof and p.proparallel = 'u' and p.proconfig is not null)
     from asked a join pg_proc p on p.oid = a.fn::regprocedure),
  'siguen corriendo como su dueña, estables y con su ruta de búsqueda fija');
select ok(
  (select bool_and(not has_function_privilege(r.role, f.fn, 'EXECUTE'))
     from (values ('anon'), ('authenticated'), ('service_role')) r(role)
    cross join (values
      ('public.messaging_context_customer_id(text,uuid,uuid)'),
      ('public.messaging_context_customer_user_id(text,uuid,uuid)'),
      ('public.messaging_context_entity_exists_any_tenant(text,uuid)'),
      ('public.messaging_is_customer_counterparty(uuid,uuid,uuid)')) f(fn)),
  'y las cuatro que son sólo de la base siguen cerradas');

-- Dos talleres activos y uno apagado -------------------------------------------------------
--
-- En A: 91 y 97 del taller, 92 con el perfil apagado, 94 y 95 clientes con cuenta. En B: 93.
-- En el apagado: 96.
insert into public.tenants (id, shop_name, is_active) values
  ('13305000-0000-4000-8000-000000000001', 'Permisos A', true),
  ('13305000-0000-4000-8000-000000000002', 'Permisos B', true),
  ('13305000-0000-4000-8000-000000000003', 'Permisos apagado', false);
insert into auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
select ('13305000-0000-4000-8000-0000000000' || n)::uuid, 'authenticated', 'authenticated',
       'permisos-' || n || '@example.invalid', '', now(), '{}', '{}', now(), now()
  from unnest(array['91', '92', '93', '94', '95', '96', '97']) n;
delete from public.user_profiles where user_id::text like '13305000-%';
insert into public.user_profiles (user_id, tenant_id, role, permissions, is_active) values
  ('13305000-0000-4000-8000-000000000091', '13305000-0000-4000-8000-000000000001', 'admin', '{}', true),
  ('13305000-0000-4000-8000-000000000092', '13305000-0000-4000-8000-000000000001', 'mechanic', '{}', false),
  ('13305000-0000-4000-8000-000000000093', '13305000-0000-4000-8000-000000000002', 'admin', '{}', true),
  ('13305000-0000-4000-8000-000000000096', '13305000-0000-4000-8000-000000000003', 'admin', '{}', true),
  ('13305000-0000-4000-8000-000000000097', '13305000-0000-4000-8000-000000000001', 'mechanic', '{}', true);

set local session_replication_role = replica;
insert into public.customers (id, tenant_id, name, email, auth_user_id, is_active) values
  ('13305000-0000-4000-8000-000000000011', '13305000-0000-4000-8000-000000000001', 'Cliente Uno', 'permisos-94@example.invalid', '13305000-0000-4000-8000-000000000094', true),
  ('13305000-0000-4000-8000-000000000012', '13305000-0000-4000-8000-000000000001', 'Cliente Dos', 'permisos-95@example.invalid', '13305000-0000-4000-8000-000000000095', true);
insert into public.conversations (id, tenant_id, type, channel, counterparty_type, title, status, created_by) values
  -- De atención: el cliente 94 participa; el 95 la abrió pero no participa; por WhatsApp; proveedor.
  ('13305000-0000-4000-8000-000000000041', '13305000-0000-4000-8000-000000000001', 'support', 'website_portal', 'customer', 'Del 94', 'active', '13305000-0000-4000-8000-000000000094'),
  ('13305000-0000-4000-8000-000000000042', '13305000-0000-4000-8000-000000000001', 'support', 'website_portal', 'customer', 'Del 95', 'active', '13305000-0000-4000-8000-000000000095'),
  ('13305000-0000-4000-8000-000000000043', '13305000-0000-4000-8000-000000000001', 'support', 'whatsapp', 'customer', 'WhatsApp', 'active', null),
  ('13305000-0000-4000-8000-000000000048', '13305000-0000-4000-8000-000000000001', 'support', 'whatsapp', 'supplier', 'Proveedor', 'active', null),
  -- Un chat interno, la de B y la del taller apagado.
  ('13305000-0000-4000-8000-000000000045', '13305000-0000-4000-8000-000000000001', 'internal', 'internal', 'internal', 'Interno', 'active', '13305000-0000-4000-8000-000000000091'),
  ('13305000-0000-4000-8000-000000000046', '13305000-0000-4000-8000-000000000002', 'support', 'whatsapp', 'customer', 'De B', 'active', null),
  ('13305000-0000-4000-8000-000000000047', '13305000-0000-4000-8000-000000000003', 'support', 'whatsapp', 'customer', 'Del apagado', 'active', null);
insert into public.conversation_participants (conversation_id, user_id, tenant_id, role) values
  ('13305000-0000-4000-8000-000000000041', '13305000-0000-4000-8000-000000000094', '13305000-0000-4000-8000-000000000001', 'member'),
  ('13305000-0000-4000-8000-000000000045', '13305000-0000-4000-8000-000000000091', '13305000-0000-4000-8000-000000000001', 'admin'),
  -- Un cliente puesto en la conversación de un proveedor no la ve.
  ('13305000-0000-4000-8000-000000000048', '13305000-0000-4000-8000-000000000095', '13305000-0000-4000-8000-000000000001', 'member');
insert into public.messages (id, conversation_id, tenant_id, content, type, metadata, message_direction)
select gen_random_uuid(), c.id, c.tenant_id, 'mensaje ' || n, 'text', '{}'::jsonb, 'inbound'
  from public.conversations c cross join generate_series(1, 3) n
 where c.id::text like '13305000-%';
-- Un audio de la conversación del 94, con su copia en WAV, y uno reservado por el 94.
insert into public.messaging_attachments (
  id, tenant_id, conversation_id, message_id, storage_path, original_filename, extension,
  declared_mime_type, size_bytes, status, created_by, attached_at
)
values
  ('13305000-0000-4000-8000-000000000071', '13305000-0000-4000-8000-000000000001', '13305000-0000-4000-8000-000000000041',
   (select m.id from public.messages m where m.conversation_id = '13305000-0000-4000-8000-000000000041' order by m.id limit 1),
   '13305000-0000-4000-8000-000000000001/13305000-0000-4000-8000-000000000041/13305000-0000-4000-8000-000000000071.ogg',
   'audio.ogg', 'ogg', 'audio/ogg', 1000, 'attached', null, now()),
  ('13305000-0000-4000-8000-000000000072', '13305000-0000-4000-8000-000000000001', '13305000-0000-4000-8000-000000000041', null,
   '13305000-0000-4000-8000-000000000001/13305000-0000-4000-8000-000000000041/13305000-0000-4000-8000-000000000072.png',
   'foto.png', 'png', 'image/png', 1000, 'reserved', '13305000-0000-4000-8000-000000000094', null);
set local session_replication_role = origin;

create function pg_temp.be(p_last text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', case when p_last is null then '' else '13305000-0000-4000-8000-0000000000' || p_last end, true);
  perform set_config('request.jwt.claims', case when p_last is null then '{}'
    else json_build_object('sub', '13305000-0000-4000-8000-0000000000' || p_last, 'role', 'authenticated')::text end, true);
end $$;
-- Lo que una persona lee de verdad, por las políticas: conversaciones | con mensajes | audio.
create function pg_temp.sees(p_last text) returns text language plpgsql as $$
declare
  v_path constant text := '13305000-0000-4000-8000-000000000001/13305000-0000-4000-8000-000000000041/13305000-0000-4000-8000-000000000071.ogg';
  v_answer text;
begin
  perform pg_temp.be(p_last);
  select coalesce((select string_agg(right(c.id::text, 2), ' ' order by c.id) from public.conversations c where c.id::text like '13305000-%'), '')
         || '|' ||
         coalesce((select string_agg(distinct right(m.conversation_id::text, 2), ' ') from public.messages m where m.conversation_id::text like '13305000-%'), '')
         || '|' ||
         concat_ws(',', public.messaging_attachment_storage_can_read('chat-attachments', v_path),
                        public.messaging_attachment_storage_can_read('chat-attachments', v_path || '.wav'))
    into v_answer;
  return v_answer;
end $$;
grant execute on all functions in schema pg_temp to authenticated;

set local role authenticated;

select is(pg_temp.sees('91'), '41 42 43 45 48|41 42 43 45 48|t,t', 'el taller lee lo suyo y el chat interno donde participa');
select is(pg_temp.sees('97'), '41 42 43 48|41 42 43 48|t,t', 'quien no participa en el chat interno no lo ve');
select is(pg_temp.sees('92'), '||f,f', 'con el perfil apagado, nada');
select is(pg_temp.sees('93'), '46|46|f,f', 'el otro taller, sólo lo suyo');
select is(pg_temp.sees('94'), '41|41|t,t', 'un cliente, la conversación en que participa, con su audio y la copia');
select is(pg_temp.sees('95'), '42||f,f', 'quien la abrió sin participar la ve, pero no lee sus mensajes');
select is(pg_temp.sees('96'), '||f,f', 'un taller apagado no decide nada');
select is(pg_temp.sees(null), '||f,f', 'y sin cuenta, nada');

-- Seis personas por la misma conexión, con los planes ya hechos.
do $alternate$
declare
  v_person record;
  v_answer text;
begin
  for i in 1..12 loop
    for v_person in select * from (values
      ('91', '41 42 43 45 48|41 42 43 45 48|t,t'), ('93', '46|46|f,f'), ('94', '41|41|t,t'),
      (null, '||f,f'), ('95', '42||f,f'), ('97', '41 42 43 48|41 42 43 48|t,t')) p(who, expected) loop
      v_answer := pg_temp.sees(v_person.who);
      if v_answer is distinct from v_person.expected then
        raise exception 'vuelta %, persona %: %', i, coalesce(v_person.who, 'sin cuenta'), v_answer;
      end if;
    end loop;
  end loop;
end;
$alternate$;
select pass('doce vueltas de seis personas en la misma conexión: cada una ve lo suyo');

-- Escribir, administrar, adjuntar y sumar a alguien.
select pg_temp.be('94');
select ok(public.messaging_can_write_conversation('13305000-0000-4000-8000-000000000041')
          and not public.messaging_can_write_conversation('13305000-0000-4000-8000-000000000042'),
  'un cliente escribe en la suya y no en la de otro');
select ok(public.messaging_attachment_storage_can_insert('chat-attachments', '13305000-0000-4000-8000-000000000001/13305000-0000-4000-8000-000000000041/13305000-0000-4000-8000-000000000072.png')
          and not public.messaging_attachment_storage_can_insert('otro-lugar', '13305000-0000-4000-8000-000000000001/13305000-0000-4000-8000-000000000041/13305000-0000-4000-8000-000000000072.png'),
  'sube el archivo que reservó, y sólo a su lugar');
select ok(not public.messaging_can_manage_conversation('13305000-0000-4000-8000-000000000041'), 'pero no la administra');
select pg_temp.be('91');
select ok(public.messaging_can_manage_conversation('13305000-0000-4000-8000-000000000041')
          and not public.messaging_can_manage_conversation('13305000-0000-4000-8000-000000000046'),
  'el taller administra las suyas y no las del otro');
select ok(not public.messaging_attachment_storage_can_insert('chat-attachments', '13305000-0000-4000-8000-000000000001/13305000-0000-4000-8000-000000000041/13305000-0000-4000-8000-000000000072.png'),
  'ni sube lo que reservó otra persona');

-- Un permiso quitado vale desde la lectura siguiente, aunque el plan ya esté hecho ----------

reset role;
update public.user_profiles set is_active = false where user_id = '13305000-0000-4000-8000-000000000097';
set local role authenticated;
select is(pg_temp.sees('97'), '||f,f', 'quien sale del taller deja de leer al tiro');
select is(pg_temp.sees('91'), '41 42 43 45 48|41 42 43 45 48|t,t', 'y su colega sigue igual');
reset role;
set local session_replication_role = replica;
delete from public.conversation_participants
 where conversation_id = '13305000-0000-4000-8000-000000000041' and user_id = '13305000-0000-4000-8000-000000000094';
set local session_replication_role = origin;
set local role authenticated;
select is(pg_temp.sees('94'), '41||f,f', 'un cliente que deja de participar ya no lee los mensajes ni su audio');
reset role;
update public.tenants set is_active = false where id = '13305000-0000-4000-8000-000000000001';
set local role authenticated;
select is(pg_temp.sees('91'), '||f,f', 'con el taller apagado no lee nadie');
select is(pg_temp.sees('93'), '46|46|f,f', 'salvo el otro taller, lo suyo');
reset role;
update public.tenants set is_active = true where id = '13305000-0000-4000-8000-000000000001';
update public.user_profiles set is_active = true where user_id = '13305000-0000-4000-8000-000000000097';
set local role authenticated;
select is(pg_temp.sees('97'), '41 42 43 48|41 42 43 48|t,t', 'y al volver, vuelve a leer');
reset role;

select * from finish();
rollback;
