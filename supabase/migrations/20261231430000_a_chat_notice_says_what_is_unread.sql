-- El aviso de un chat dice todo lo que falta por leer, como el de WhatsApp (R-354).
--
-- El dueño, 2026-12-30: «que los mensajes se acumulen como por una capa por debajo. Que siempre la notificación muestre el último
-- mensaje, pero si uno aprieta el drop down que muestre toda la historia de los mensajes nuevos hacia atrás». El aviso llevaba sólo el
-- mensaje que lo hizo sonar, y en el teléfono cada uno pisaba al anterior.
--
-- 1. `chat_notice_v1`: lo que le falta por leer de ese chat a cada persona, hasta el mensaje que se avisa. Con la misma marca con que la
--    bandeja cuenta lo no leído (`inbox_unread_counts_internal`): con clientes y proveedores lo leído es de todo el taller; en un chat del
--    equipo, de cada uno. Dice también cómo se llama el chat y su cara: el proveedor con su logo, o el grupo.
--
-- 2. `user_fcm_tokens.app_build`: la app de Android que dice su versión dibuja ella sus avisos (`ChatNotice.kt`, `BankTransferReceiver.kt`)
--    y recibe sólo los datos. La que no la dice sigue recibiendo el aviso de siempre. La devuelven las dos funciones que dicen a quién le
--    suena.
--
-- 3. Leído en un aparato, leído en los demás, también en un chat del equipo. La señal existía sólo para clientes y proveedores
--    (20261008160000): lo que alguien leía en el computador se quedaba en su teléfono. Va sólo a los teléfonos de esa persona.
--
-- 4. Una pregunta que vuelve a sonar dice «espera respuesta» en su propio campo: el teléfono pone el nombre del chat donde va.
--
-- La función push-notification de antes sigue andando igual con esta base; la nueva, sin ella, avisa con el mensaje solo.
--
-- Prueba: supabase/tests/a_chat_notice_says_what_is_unread.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231430000_a_chat_notice_says_what_is_unread.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '30s';

create function pg_temp.patch_function(p_function regprocedure, p_edits jsonb)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
  v_edit jsonb;
begin
  for v_edit in select value from jsonb_array_elements(p_edits)
  loop
    if (length(v_source) - length(replace(v_source, v_edit->>0, ''))) / length(v_edit->>0) <> 1 then
      raise exception 'patch_function: % no calza una vez con «%»', p_function, left(v_edit->>0, 80);
    end if;
    v_source := replace(v_source, v_edit->>0, v_edit->>1);
  end loop;
  execute v_source;
end;
$$;

-- 1. Lo que falta por leer ------------------------------------------------------------------------------------------------------------
create function public.chat_notice_v1(p_message_id uuid, p_user_ids uuid[])
returns jsonb
language sql
stable
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
  with told as (
    select message.id, message.tenant_id, message.conversation_id, message.message_sequence, message.sender_id,
           chat.type, chat.title, chat.type = 'internal' and coalesce(chat.is_group, false) as is_group,
           chat.staff_last_read_message_sequence, chat.staff_last_read_at
      from public.messages message
      join public.conversations chat on chat.id = message.conversation_id and chat.tenant_id = message.tenant_id
     where message.id = p_message_id
  ), people as (
    -- Hasta dónde leyó cada quien.
    select asked.user_id, person.user_id is not null as of_the_shop,
           case when told.type = 'support' and person.user_id is not null
                then greatest(member.last_read_message_sequence, told.staff_last_read_message_sequence)
                else member.last_read_message_sequence end as read_sequence,
           case when told.type = 'support' and person.user_id is not null
                then greatest(member.last_read_at, told.staff_last_read_at)
                else member.last_read_at end as read_at
      from told
      cross join (select distinct listed.user_id from unnest(p_user_ids) listed(user_id)) asked
      left join public.user_profiles person on person.user_id = asked.user_id and person.tenant_id = told.tenant_id and person.is_active is true
      left join public.conversation_participants member
        on member.conversation_id = told.conversation_id and member.user_id = asked.user_id and member.tenant_id = told.tenant_id
     -- El taller ve sus chats de atención; a los demás, sólo quien está adentro.
     where member.user_id is not null or (told.type = 'support' and person.user_id is not null)
  ), unread as (
    select people.user_id, message.id, message.message_sequence, message.created_at, message.sender_id, message.type, message.content,
           case when jsonb_typeof(message.metadata) = 'object' then message.metadata else '{}'::jsonb end as metadata,
           row_number() over (partition by people.user_id order by message.message_sequence desc) as back,
           count(*) over (partition by people.user_id) as total
      from told
      cross join people
      join public.messages message
        on message.conversation_id = told.conversation_id and message.tenant_id = told.tenant_id
       and message.message_sequence <= told.message_sequence
       -- El que se avisa va siempre, aunque alguien lo haya leído en este instante.
       and (message.id = told.id
            or case when people.read_sequence is null then message.created_at > coalesce(people.read_at, '-infinity')
                    else message.message_sequence > people.read_sequence end)
     where coalesce(message.type, 'text') <> 'system'
       and case when told.type = 'support' and people.of_the_shop
                then message.message_direction = 'inbound'
                     or (message.message_direction is null
                         and (message.sender_id is null
                              or exists (select from public.customers client
                                          where client.auth_user_id = message.sender_id and client.tenant_id = told.tenant_id)))
                else message.sender_id is distinct from people.user_id end
  )
  select jsonb_build_object(
    'group', told.is_group,
    -- El proveedor y la persona, como en la bandeja. El de un cliente lo pone la función: es quien escribe.
    'title', case when told.is_group then nullif(btrim(told.title), '')
                  else concat_ws(' · ', supplier.name, supplier.person) end,
    'photo', case when told.type = 'support' then coalesce(supplier.photo, client.photo)
                  when not told.is_group then mate.photo end,
    'people', coalesce((
      select jsonb_agg(jsonb_build_object('user_id', one.user_id, 'unread', one.total, 'messages', one.messages) order by one.user_id)
        from (select unread.user_id, max(unread.total) as total,
                     jsonb_agg(jsonb_build_object(
                       'id', unread.id, 'message_sequence', unread.message_sequence, 'created_at', unread.created_at,
                       'sender_id', unread.sender_id, 'type', unread.type, 'content', left(unread.content, 1000),
                       'who', case when told.type = 'internal' then public.erp_actor_display_name(unread.sender_id, told.tenant_id) end,
                       -- Lo justo para decir qué es: sin lo que mandó el canal, que pesa.
                       'metadata', coalesce((select jsonb_object_agg(kept.key, kept.value) from jsonb_each(unread.metadata) kept
                                              where kept.key in ('caption', 'filename', 'file_name', 'content_type', 'mime_type', 'message_type',
                                                'provider_message_type', 'about', 'suppress_notification', 'notification_silent', 'is_companion', 'companion')),
                                            '{}'::jsonb)
                         || case when unread.metadata #>> '{transcript,text}' is null then '{}'::jsonb
                                 else jsonb_build_object('transcript', jsonb_build_object('text', left(unread.metadata #>> '{transcript,text}', 1000))) end
                         || case when unread.metadata #>> '{raw_payload,message,type}' is null then '{}'::jsonb
                                 else jsonb_build_object('raw_payload', jsonb_build_object('message', jsonb_build_object('type', unread.metadata #> '{raw_payload,message,type}'))) end
                     ) order by unread.message_sequence) as messages
                from unread where unread.back <= 20 group by unread.user_id) one), '[]'::jsonb))
    from told
    left join public.whatsapp_conversation_bindings linked on linked.conversation_id = told.conversation_id and linked.tenant_id = told.tenant_id
    left join lateral (
      select nullif(btrim(sells.name), '') as name, nullif(btrim(sells.image_url), '') as photo,
             nullif(btrim(contact.name), '') || case when contact.is_active is false then ' (anterior)' else '' end as person
        from public.suppliers sells
        left join public.supplier_contacts contact on contact.id = linked.supplier_contact_id and contact.tenant_id = told.tenant_id
       where told.type = 'support' and sells.id = public.conversation_supplier_id(told.conversation_id) and sells.tenant_id = told.tenant_id) supplier on true
    left join lateral (
      select nullif(btrim(buys.image_url), '') as photo from public.customers buys
       where buys.id = linked.customer_id and buys.tenant_id = told.tenant_id) client on true
    left join lateral (
      select nullif(btrim(worker.photo_url), '') as photo
        from public.user_profiles profile
        join public.employees worker on worker.id = profile.employee_id and worker.tenant_id = profile.tenant_id
       where profile.user_id = told.sender_id and profile.tenant_id = told.tenant_id limit 1) mate on true
   limit 1
$$;
comment on function public.chat_notice_v1(uuid, uuid[]) is
  'Lo que dice el aviso de un chat: a cada persona, lo que le falta por leer hasta ese mensaje, cuántos son, cómo se llama el chat y su cara (20261231430000).';
revoke all on function public.chat_notice_v1(uuid, uuid[]) from public, anon, authenticated;
grant execute on function public.chat_notice_v1(uuid, uuid[]) to service_role;

-- 2. Qué versión tiene cada teléfono ----------------------------------------------------------------------------------------------------
alter table public.user_fcm_tokens add column app_build integer check (app_build > 0);
comment on column public.user_fcm_tokens.app_build is
  'La versión de la app en ese teléfono, si la dice: desde la que dibuja sus avisos y les pone botones (20261231430000).';

-- Cambia lo que devuelven, así que se rehacen: lo demás queda letra por letra.
do $$
declare
  v_internal text := pg_get_functiondef('public.notice_devices_internal(uuid, uuid[], text, timestamptz, boolean)'::regprocedure);
  v_notices text := pg_get_functiondef('public.notice_devices_v1(uuid, uuid[], text)'::regprocedure);
  v_team text := pg_get_functiondef('public.team_message_devices_v1(uuid, uuid[])'::regprocedure);
  v_returns constant text := 'updated_at timestamp with time zone, rings_until timestamp with time zone)';
  v_row constant text := 'token.updated_at, people.rings_until';
  v_browser constant text := 'device.updated_at, people.rings_until';
begin
  if cardinality(string_to_array(v_internal, v_returns)) <> 2 or cardinality(string_to_array(v_notices, v_returns)) <> 2
     or cardinality(string_to_array(v_team, v_returns)) <> 2 or cardinality(string_to_array(v_internal, v_row)) <> 2
     or cardinality(string_to_array(v_internal, v_browser)) <> 2 then
    raise exception 'Revisar quién dice a quién le suena: cambió desde 20261231044000';
  end if;
  drop function public.notice_devices_v1(uuid, uuid[], text);
  drop function public.team_message_devices_v1(uuid, uuid[]);
  drop function public.notice_devices_internal(uuid, uuid[], text, timestamptz, boolean);
  execute replace(replace(replace(v_internal, v_returns, replace(v_returns, ')', ', app_build integer)')),
                  v_row, v_row || ', token.app_build'), v_browser, v_browser || ', null');
  execute replace(v_notices, v_returns, replace(v_returns, ')', ', app_build integer)'));
  execute replace(v_team, v_returns, replace(v_returns, ')', ', app_build integer)'));
end
$$;
comment on function public.notice_devices_v1(uuid, uuid[], text) is
  'Los aparatos a los que les suena ahora un aviso, y qué versión de la app tiene cada teléfono (20261226200000, 20261231430000).';
comment on function public.team_message_devices_v1(uuid, uuid[]) is
  'Los aparatos a los que les suena ahora un mensaje del equipo (20261231044000, 20261231430000).';
revoke all on function public.notice_devices_internal(uuid, uuid[], text, timestamptz, boolean) from public, anon, authenticated, service_role;
revoke all on function public.notice_devices_v1(uuid, uuid[], text) from public, anon, authenticated;
revoke all on function public.team_message_devices_v1(uuid, uuid[]) from public, anon, authenticated;
grant execute on function public.notice_devices_v1(uuid, uuid[], text) to service_role;
grant execute on function public.team_message_devices_v1(uuid, uuid[]) to service_role;

-- 3. Leído en uno, leído en todos los suyos -----------------------------------------------------------------------------------------------
create function public.invoke_push_notification_for_team_read()
returns trigger
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_secret text;
  v_host text;
begin
  if not exists (select from public.conversations chat where chat.id = new.conversation_id and chat.type = 'internal')
     or not exists (select from public.user_fcm_tokens token where token.user_id = new.user_id and token.device_type in ('android', 'ios')) then
    return null;
  end if;
  v_host := public.bike_portrait_host_internal();
  select kept.decrypted_secret into v_secret from vault.decrypted_secrets kept
   where kept.name = 'push_notification_webhook_secret' and nullif(kept.decrypted_secret, '') is not null
   order by kept.created_at desc limit 1;
  if v_secret is null or v_host is null then
    return null;
  end if;
  perform net.http_post(
    url := v_host || '/functions/v1/push-notification',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-webhook-secret', v_secret),
    body := jsonb_build_object('type', 'READ', 'table', 'conversation_participants', 'schema', 'public',
      'record', jsonb_build_object('conversation_id', new.conversation_id, 'user_id', new.user_id, 'tenant_id', new.tenant_id,
        'last_read_message_sequence', new.last_read_message_sequence)),
    timeout_milliseconds := 5000);
  return null;
exception when others then
  -- El aviso es aparte: nunca impide marcar leído.
  raise warning 'team read signal: %', sqlstate;
  return null;
end
$$;
comment on function public.invoke_push_notification_for_team_read() is
  'Quien leyó un chat del equipo en un aparato: sus teléfonos sueltan ese aviso (20261231430000).';
revoke all on function public.invoke_push_notification_for_team_read() from public, anon, authenticated, service_role;

create trigger trg_conversation_participants_read_signal after update of last_read_message_sequence on public.conversation_participants
  for each row when (coalesce(new.last_read_message_sequence, 0) > coalesce(old.last_read_message_sequence, 0))
  execute function public.invoke_push_notification_for_team_read();

-- 4. Lo que vuelve a sonar ------------------------------------------------------------------------------------------------------------------
select pg_temp.patch_function('public.team_message_post_internal(uuid, uuid, uuid[], text)'::regprocedure, jsonb_build_array(
  jsonb_build_array($a$'route', v_words.route, 'tag', v_words.tag)),$a$,
                    $b$'route', v_words.route, 'tag', v_words.tag, 'note', nullif(ltrim(p_prefix, ' ·'), ''))),$b$)));

commit;
