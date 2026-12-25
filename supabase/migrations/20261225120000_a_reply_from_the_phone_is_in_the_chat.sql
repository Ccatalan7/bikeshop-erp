-- Lo que el taller contesta desde la app de Instagram o de Messenger queda en
-- el chat del ERP (R-203).
--
-- Meta avisa cada respuesta con un «eco» y el ERP lo guardaba, pero sólo lo
-- unía a un mensaje cuando había salido del ERP. En 45 días llegaron 35 y 15
-- quedaron sin mensaje: el chat decía que nadie había contestado, y de noche
-- Claude podía contestarle otra vez a la misma persona.
--
-- Ahora el eco crea el mensaje, firmado por el taller y sin persona porque
-- Meta no dice quién lo escribió, y el chat queda leído.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Un cambio puntual en una función que ya existe: el texto que reemplaza tiene
-- que estar una vez, o la migración se detiene.
create function pg_temp.patch(p_function regprocedure, p_anchor text, p_next text)
returns void
language plpgsql
as $$
declare
  v_source text := pg_get_functiondef(p_function);
begin
  if cardinality(string_to_array(v_source, p_anchor)) <> 2 then
    raise exception 'El texto que se reemplaza en % no está una sola vez', p_function;
  end if;
  execute replace(v_source, p_anchor, p_next);
end;
$$;

-- 1. La escribió una persona: contesta y lee el chat.
select pg_temp.patch('public.chat_message_class_internal(jsonb)',
$a$    when p_metadata ->> 'source' = 'flutter_erp' then 'elsewhere'
$a$,
$b$    when p_metadata ->> 'source' = 'flutter_erp' then 'elsewhere'
    -- Una persona desde la app de Instagram o de Messenger (R-203).
    when p_metadata ->> 'source' = 'meta_app' then 'chat'
$b$);

select pg_temp.patch('public.update_conversation_timestamp()',
$a$    ) into v_sender_is_staff;
  end if;
$a$,
$b$    ) into v_sender_is_staff;
  end if;
  -- Lo contestado desde la app de Instagram o de Messenger no dice quién lo
  -- escribió, pero fue alguien del taller (R-203).
  if new.sender_id is null and v_message_direction = 'outbound'
     and new.metadata ->> 'source' = 'meta_app' then
    v_sender_is_staff := true;
  end if;
$b$);

select pg_temp.patch('public.counter_cover_waits_internal(uuid,timestamptz,timestamptz)',
$a$               and o.sender_id is not null and o.created_at > m.created_at
$a$,
$b$               and (o.sender_id is not null or o.metadata ->> 'source' = 'meta_app')
               and o.created_at > m.created_at
$b$);

-- 2. El eco guardado es la prueba de que salió de la cuenta del taller.
select pg_temp.patch('public.enforce_messaging_tenant_consistency()',
$a$    if not (v_is_trusted_meta_inbound or v_is_trusted_meta_outbound) then
$a$,
$b$    v_is_trusted_meta_outbound := v_is_trusted_meta_outbound or coalesce(
      coalesce(auth.jwt()->>'role', auth.role(), '') = 'service_role'
      and v_parent_type = 'support'
      and new.sender_id is null
      and new.type = 'text'
      and new.external_provider = v_parent_channel
      and new.message_direction = 'outbound'
      and coalesce(new.metadata, '{}'::jsonb) ->> 'source' = 'meta_app'
      and exists (
        select 1
        from public.meta_webhook_events event
        join public.meta_conversation_bindings binding
          on binding.channel_id = event.channel_id
         and binding.tenant_id = event.tenant_id
         and binding.external_user_id = event.external_user_id
         and binding.conversation_id = new.conversation_id
        where event.tenant_id = new.tenant_id
          and event.event_type = 'message_echo'
          and event.direction = 'outbound'
          and event.external_message_id is not null
          and new.external_message_id =
            event.channel_id::text || ':' || event.external_message_id
      ),
      false
    );
    if not (v_is_trusted_meta_inbound or v_is_trusted_meta_outbound) then
$b$);

-- 3. Del eco al mensaje.
create or replace function public.store_meta_app_reply_internal(p_event_id uuid)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_event public.meta_webhook_events%rowtype;
  v_channel public.meta_channels%rowtype;
  v_text text;
  v_type text;
  v_binding jsonb;
  v_conversation_id uuid;
  v_message_id uuid;
begin
  select * into v_event
    from public.meta_webhook_events event
   where event.id = p_event_id
     and event.event_type = 'message_echo'
     and event.message_id is null
   for update;
  if not found or nullif(btrim(v_event.external_user_id), '') is null then
    return null;
  end if;
  select * into v_channel
    from public.meta_channels channel
   where channel.id = v_event.channel_id and channel.is_active;
  if not found then
    return null;
  end if;
  v_type := coalesce(v_event.payload ->> 'message_type', 'text');
  v_text := nullif(btrim(coalesce(v_event.payload ->> 'text', '')), '');

  -- Un envío del ERP que todavía no termina de guardarse: el mensaje lo escribe
  -- él, con su autor (finalize_meta_outbound_send).
  if exists (
    select 1
      from public.meta_outbound_send_attempts attempt
     where attempt.channel_id = v_event.channel_id
       and (attempt.external_message_id = v_event.external_message_id
            or (attempt.state in ('prepared', 'provider_accepted')
                and attempt.created_at > clock_timestamp() - interval '10 minutes'
                and (attempt.attachment_id is not null or btrim(attempt.message_text) = v_text)))
       and attempt.state not in ('preflight_failed', 'provider_rejected')
  ) then
    return null;
  end if;

  v_binding := public.ensure_meta_conversation_binding(v_channel.id, v_event.external_user_id);
  v_conversation_id := (v_binding ->> 'conversation_id')::uuid;
  update public.meta_webhook_events event
     set conversation_id = v_conversation_id
   where event.id = v_event.id;

  insert into public.messages (
    conversation_id, sender_id, tenant_id, content, type, metadata,
    external_provider, external_message_id, message_direction, external_status, created_at
  ) values (
    v_conversation_id, null, v_channel.tenant_id,
    left(case v_type
      when 'text' then coalesce(v_text, 'Mensaje enviado')
      when 'image' then 'Imagen enviada'
      when 'video' then 'Video enviado'
      when 'audio' then 'Audio enviado'
      when 'file' then 'Archivo enviado'
      else 'Mensaje enviado'
    end, 4000),
    'text',
    jsonb_build_object(
      'provider', v_channel.provider,
      'meta_channel_id', v_channel.id,
      'meta_event_id', v_event.id,
      'source', 'meta_app',
      'message_type', v_type),
    v_channel.provider,
    v_channel.id::text || ':' || v_event.external_message_id,
    'outbound', 'sent', v_event.occurred_at
  ) returning id into v_message_id;

  update public.meta_webhook_events event
     set message_id = v_message_id
   where event.id = v_event.id;
  update public.meta_conversation_bindings binding
     set last_outbound_at = greatest(coalesce(binding.last_outbound_at, '-infinity'::timestamptz), v_event.occurred_at),
         updated_at = clock_timestamp()
   where binding.id = (v_binding ->> 'binding_id')::uuid;
  update public.conversations conversation
     set status = 'active', updated_at = clock_timestamp()
   where conversation.id = v_conversation_id and conversation.status = 'pending';
  return v_message_id;
end;
$$;
revoke all on function public.store_meta_app_reply_internal(uuid) from public, anon, authenticated, service_role;

select pg_temp.patch('public.record_meta_echo_event(text,text,text,text,text,timestamptz,jsonb)',
$a$  return jsonb_build_object(
    'duplicate', false,
$a$,
$b$  if v_message.id is null then
    v_message.id := public.store_meta_app_reply_internal(v_event_id);
    select message.* into v_message
      from public.messages message
     where message.id = v_message.id;
  end if;

  return jsonb_build_object(
    'duplicate', false,
$b$);

-- Si el eco alcanzó a guardarlo antes de que terminara el envío del ERP, el
-- mensaje pasa a ser de quien lo mandó.
select pg_temp.patch('public.finalize_meta_outbound_send(uuid,text,jsonb)',
$a$      raise exception 'Meta provider message id conflicts with another message'
        using errcode = '23514';
    end if;
$a$,
$b$      raise exception 'Meta provider message id conflicts with another message'
        using errcode = '23514';
    end if;
    if v_message.sender_id is null then
      update public.messages message
         set sender_id = v_attempt.actor_id,
             metadata = (message.metadata - 'source') || jsonb_build_object(
               'meta_attempt_id', v_attempt.id,
               'client_message_id', v_attempt.idempotency_key) || v_reference
       where message.id = v_message.id
      returning message.* into v_message;
    end if;
$b$);

-- 4. Las que faltan. Sólo donde nadie escribió después: el chat se ordena por
-- llegada, y una respuesta antigua al final parecería la última.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
with pending as materialized (
    select event.id
      from public.meta_webhook_events event
      join public.meta_conversation_bindings binding
        on binding.channel_id = event.channel_id and binding.external_user_id = event.external_user_id
      join public.conversations conversation
        on conversation.id = binding.conversation_id and conversation.status in ('pending', 'active')
     where event.event_type = 'message_echo'
       and event.message_id is null
       and not exists (
         select 1 from public.messages message
          where message.conversation_id = binding.conversation_id
            and message.created_at > event.occurred_at)
     order by event.occurred_at
)
select count(public.store_meta_app_reply_internal(pending.id)) as recuperadas from pending;
select set_config('request.jwt.claims', '{}', true);

commit;
