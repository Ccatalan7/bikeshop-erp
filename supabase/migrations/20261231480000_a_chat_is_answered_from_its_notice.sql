-- Un chat se contesta desde su aviso, sin abrir la app (R-354, segunda parte).
--
-- El dueño, 2026-12-30, por las notificaciones del chat: «Igual de la misma forma que lo hace WhatsApp». Ahí el aviso trae «Responder» y
-- «Marcar como leído».
--
-- El teléfono contesta sin la sesión de la persona: renovarla desde ahí cerraría la de la app (`ErpServer.kt`). Cada aviso trae una clave
-- por persona; acá queda sólo su huella. Sirve para ese chat, vence a los cinco días y no da más permiso que el que su dueño tenga ese
-- día. El modelo es `bank_notice_keys` (20261231420000).
--
-- La respuesta sale por el mismo camino que usa la app y a nombre de esa persona: WhatsApp por su cola (`enqueue_whatsapp_message_v1`),
-- Instagram y Messenger por `begin_meta_outbound_send`, y un chat del equipo o de la página como un mensaje más. Tocarla dos veces es un
-- solo mensaje. Pasadas las 24 horas de WhatsApp no se manda, y se dice.
--
-- Las tres las llama la función `chat-notice-answer`; nadie más. Sin ella, y con la función que avisa de antes, no cambia nada: el
-- teléfono muestra los botones sólo si su aviso trae la clave.
--
-- Prueba: supabase/tests/a_chat_is_answered_from_its_notice.sql
-- Vuelta atrás: supabase/manual_checks/recovery/rollback_20261231480000_a_chat_is_answered_from_its_notice.sql

begin;

set local lock_timeout = '3s';
set local statement_timeout = '30s';

-- 1. La clave ----------------------------------------------------------------------------------------------------------------------------
create table public.chat_notice_keys (
  key_hash text primary key check (key_hash ~ '^[0-9a-f]{64}$'),
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  -- Las respuestas que se intentaron con ella: una clave que se filtre no puede escribir sin parar.
  replies smallint not null default 0 check (replies between 0 and 5),
  created_at timestamptz not null default now()
);
create index chat_notice_keys_message on public.chat_notice_keys (message_id);
create index chat_notice_keys_user on public.chat_notice_keys (user_id);
create index chat_notice_keys_created on public.chat_notice_keys (created_at);
comment on table public.chat_notice_keys is
  'La clave de «Responder» y «Marcar como leído» de una persona, para el aviso de un mensaje. Vive en el teléfono; acá, su huella, por cinco días (20261231480000).';
alter table public.chat_notice_keys enable row level security;
revoke all on table public.chat_notice_keys from public, anon, authenticated, service_role;

create function public.chat_notice_key_v1(p_message_id uuid, p_user_id uuid, p_hash text)
returns boolean
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
begin
  delete from public.chat_notice_keys kept where kept.created_at < clock_timestamp() - interval '5 days';
  insert into public.chat_notice_keys (key_hash, message_id, user_id)
  select p_hash, message.id, person.user_id
    from public.messages message
    join public.conversations chat on chat.id = message.conversation_id and chat.tenant_id = message.tenant_id
    join public.user_profiles person on person.user_id = p_user_id and person.tenant_id = message.tenant_id and person.is_active is true
   where message.id = p_message_id and p_hash ~ '^[0-9a-f]{64}$'
     and (chat.type = 'support'
          or exists (select from public.conversation_participants member
                      where member.conversation_id = chat.id and member.user_id = person.user_id and member.tenant_id = chat.tenant_id))
  on conflict (key_hash) do nothing;
  return found;
end
$$;
comment on function public.chat_notice_key_v1(uuid, uuid, text) is
  'Guarda la huella de la clave con que esa persona contesta desde el aviso de ese mensaje (20261231480000).';

-- De quién es una clave y para qué chat. Desde aquí la base trabaja como esa persona, con los permisos que tenga hoy.
create function public.chat_notice_use_internal(p_key text, p_replies boolean)
returns table (user_id uuid, tenant_id uuid, conversation_id uuid, message_id uuid, channel text)
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_kept record;
begin
  if coalesce(p_key, '') !~ '^[0-9a-f]{64}$' then
    return;
  end if;
  -- La fila queda tomada: dos toques seguidos pasan de a uno.
  update public.chat_notice_keys kept set replies = kept.replies + case when p_replies then 1 else 0 end
   where kept.key_hash = encode(sha256(convert_to(p_key, 'UTF8')), 'hex')
     and kept.created_at > clock_timestamp() - interval '5 days'
     and (not p_replies or kept.replies < 5)
  returning kept.user_id, kept.message_id into v_kept;
  if not found then
    return;
  end if;
  perform set_config('request.jwt.claim.sub', v_kept.user_id::text, true),
          set_config('request.jwt.claims', jsonb_build_object('sub', v_kept.user_id, 'role', 'authenticated')::text, true);
  return query
    select v_kept.user_id, chat.tenant_id, chat.id, message.id, chat.channel
      from public.messages message
      join public.conversations chat on chat.id = message.conversation_id and chat.tenant_id = message.tenant_id
     where message.id = v_kept.message_id and chat.tenant_id = public.erp_member_tenant_id()
       and public.messaging_can_read_conversation_messages(chat.id);
end
$$;

-- 2. «Marcar como leído» --------------------------------------------------------------------------------------------------------------------
create function public.chat_notice_read_v1(p_key text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_use record;
begin
  select used.* into v_use from public.chat_notice_use_internal(p_key, false) used;
  if not found then
    return '{"state": "gone", "words": "El aviso venció"}'::jsonb;
  end if;
  -- Hasta el mensaje que se avisó: uno que entró después sigue sin leer.
  perform public.mark_conversation_read(v_use.conversation_id, v_use.message_id);
  return '{"state": "read"}'::jsonb;
end
$$;
comment on function public.chat_notice_read_v1(text) is
  'Marca leído un chat desde su aviso, a nombre del dueño de la clave (20261231480000).';

-- 3. «Responder» ----------------------------------------------------------------------------------------------------------------------------
-- `sent`: ya está en el chat. `meta`: la manda la función, con lo que devuelve. `closed`, `gone` y `failed`: no salió, y [words] dice por qué.
create function public.chat_notice_reply_v1(p_key text, p_reply_id uuid, p_text text)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  v_text constant text := btrim(coalesce(p_text, ''), E' \t\r\n');
  v_failed constant jsonb := '{"state": "failed", "words": "No se envió"}';
  v_use record;
  v_client text;
  v_phone text;
  v_name text;
  v_said_at timestamptz;
begin
  if p_reply_id is null or v_text = '' or length(v_text) > 4000 then
    return v_failed;
  end if;
  select used.* into v_use from public.chat_notice_use_internal(p_key, true) used;
  if not found then
    return '{"state": "gone", "words": "El aviso venció: contéstale desde el chat"}'::jsonb;
  end if;
  -- Empieza como las del chat: por ella la base sabe que la escribió una persona (`chat_message_class_internal`).
  v_client := 'temp-' || case v_use.channel when 'whatsapp' then 'wa-' when 'instagram' then 'meta-' when 'facebook_messenger' then 'meta-' else '' end
              || p_reply_id;
  -- Ya había salido, y lo que se perdió fue la respuesta.
  if exists (select from public.messages message
              where message.conversation_id = v_use.conversation_id and message.sender_id = v_use.user_id
                and message.metadata ? 'client_message_id' and message.metadata ->> 'client_message_id' = v_client) then
    return '{"state": "sent"}'::jsonb;
  end if;
  if not public.messaging_can_write_conversation(v_use.conversation_id) then
    return '{"state": "closed", "words": "Este chat está cerrado"}'::jsonb;
  end if;

  if v_use.channel in ('instagram', 'facebook_messenger') then
    return jsonb_build_object('state', 'meta', 'actor_id', v_use.user_id, 'conversation_id', v_use.conversation_id, 'client_message_id', v_client, 'text', v_text);
  end if;

  if v_use.channel = 'whatsapp' then
    select linked.external_wa_id, linked.contact_name into v_phone, v_name
      from public.whatsapp_conversation_bindings linked
     where linked.tenant_id = v_use.tenant_id and linked.conversation_id = v_use.conversation_id
     order by linked.last_inbound_at desc nulls last, linked.created_at limit 1;
    select max(message.created_at) into v_said_at from public.messages message
     where message.conversation_id = v_use.conversation_id and message.tenant_id = v_use.tenant_id and message.message_direction = 'inbound';
    if v_said_at is null or v_said_at <= clock_timestamp() - interval '24 hours' then
      return '{"state": "closed", "words": "Pasaron 24 horas: contéstale desde el chat"}'::jsonb;
    end if;
    begin
      perform public.enqueue_whatsapp_message_v1(jsonb_build_object(
        'type', 'text', 'text', v_text, 'conversationId', v_use.conversation_id, 'phoneNumber', v_phone, 'contactName', v_name,
        'metadata', jsonb_build_object('source', 'flutter_erp', 'client_message_id', v_client)));
    exception when others then
      raise warning 'chat notice reply: %', sqlstate;
      return v_failed;
    end;
  else
    insert into public.messages (conversation_id, tenant_id, sender_id, content, type, metadata)
    values (v_use.conversation_id, v_use.tenant_id, v_use.user_id, v_text, 'text', jsonb_build_object('client_message_id', v_client));
  end if;
  -- Contestar es haberlo leído, igual que al abrir el chat.
  perform public.mark_conversation_read(v_use.conversation_id, v_use.message_id);
  return '{"state": "sent"}'::jsonb;
end
$$;
comment on function public.chat_notice_reply_v1(text, uuid, text) is
  'Contesta un chat desde su aviso, a nombre del dueño de la clave y una sola vez por respuesta (20261231480000).';

revoke all on function public.chat_notice_key_v1(uuid, uuid, text), public.chat_notice_use_internal(text, boolean),
  public.chat_notice_read_v1(text), public.chat_notice_reply_v1(text, uuid, text) from public, anon, authenticated, service_role;
grant execute on function public.chat_notice_key_v1(uuid, uuid, text), public.chat_notice_read_v1(text),
  public.chat_notice_reply_v1(text, uuid, text) to service_role;

commit;
