-- Claude fuera de horario: lo que enseñó el ensayo con 25 mensajes reales
-- (2026-12-11, migración 20261211234457).
--
-- Los 25 tramos cerrados de los 60 días anteriores se ensayaron en sombra
-- (`chat_after_hours_replay_v1`): US$0,027 por respuesta en promedio, seis
-- «no responder» bien vistos. Corrige tres cosas:
-- - Un toque en un botón (aprobar un presupuesto, la respuesta rápida de una
--   plantilla) lo contesta el ERP solo: ya no despierta a Claude.
-- - Una hora se escribe con dos puntos: la revisión leía «1.75-2.40», la
--   medida de una cámara, como las 2:40 y dejaba sin salir una respuesta
--   correcta.
-- - Por Instagram se saluda sin nombre: el nombre visible suele ser un apodo
--   o el nombre de una tienda.
-- - El resumen del ERP muestra lo último de cada tramo: los ensayos repetidos
--   con el mismo mensaje no se suman a la lista.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

create or replace function public.chat_after_hours_is_tap_internal(p_metadata jsonb)
returns boolean
language sql
immutable
set search_path = pg_catalog
as $$
  select coalesce(p_metadata ? 'whatsapp_job_action', false)
      or coalesce(p_metadata->'raw_payload'->'message'->>'type', '') in ('button', 'interactive');
$$;

revoke all on function public.chat_after_hours_is_tap_internal(jsonb) from public, anon, authenticated, service_role;

create or replace function public.chat_after_hours_pending_internal(p_now timestamptz)
returns table (
  tenant_id uuid,
  mode text,
  conversation_id uuid,
  channel text,
  closed_from timestamptz,
  opens_at timestamptz,
  first_inbound_at timestamptz,
  last_inbound_at timestamptz,
  last_inbound_id uuid,
  from_sequence bigint,
  to_sequence bigint,
  staff_replied boolean,
  due_at timestamptz
)
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  with runtime as (
    select runtime.quiet_minutes
      from public.chat_after_hours_runtime runtime
     where runtime.singleton and runtime.enabled
  ), workshops as (
    select distinct setting.tenant_id
      from public.company_settings setting
     where setting.key = 'chat_after_hours_mode'
       and lower(btrim(coalesce(setting.value, ''))) in ('shadow', 'on')
  ), stretch as (
    select workshops.tenant_id,
           public.chat_after_hours_mode_internal(workshops.tenant_id) as mode,
           span.closed_from, span.opens_at
      from workshops
      cross join lateral public.chat_after_hours_stretch_internal(workshops.tenant_id, p_now) span
     where span.has_hours and not span.is_open
  ), inbound as (
    select stretch.tenant_id, stretch.mode, stretch.closed_from, stretch.opens_at,
           message.conversation_id, conversation.channel,
           min(message.created_at) as first_at,
           max(message.created_at) as last_at,
           max(message.message_sequence) as last_sequence,
           (array_agg(message.id order by message.message_sequence desc))[1] as last_id
      from stretch
      join public.messages message
        on message.tenant_id = stretch.tenant_id
       and message.created_at >= greatest(stretch.closed_from, p_now - interval '23 hours')
       and message.created_at <= p_now
       and message.message_direction = 'inbound'
       -- Un toque en un botón de una tarjeta o de una plantilla lo contesta el
       -- ERP solo (la respuesta de la tarjeta): no es un mensaje que responder.
       and not public.chat_after_hours_is_tap_internal(message.metadata)
      join public.conversations conversation
        on conversation.id = message.conversation_id
       and conversation.tenant_id = stretch.tenant_id
       and conversation.channel in ('whatsapp', 'instagram')
       and conversation.counterparty_type = 'customer'
       and not coalesce(conversation.is_group, false)
       and conversation.status in ('active', 'pending')
     where stretch.mode in ('shadow', 'on')
     group by stretch.tenant_id, stretch.mode, stretch.closed_from, stretch.opens_at,
              message.conversation_id, conversation.channel
  )
  select inbound.tenant_id, inbound.mode, inbound.conversation_id, inbound.channel,
         inbound.closed_from, inbound.opens_at, inbound.first_at, inbound.last_at, inbound.last_id,
         coalesce((
           select max(previous.message_sequence)
             from public.messages previous
            where previous.conversation_id = inbound.conversation_id
              and previous.created_at < inbound.first_at), 0),
         inbound.last_sequence,
         exists (
           select 1
             from public.messages answer
            where answer.conversation_id = inbound.conversation_id
              and answer.message_direction = 'outbound'
              and answer.created_at > inbound.first_at
              and not public.chat_after_hours_is_automatic_internal(answer.metadata)),
         inbound.last_at + make_interval(mins => (select runtime.quiet_minutes from runtime))
    from inbound
   where exists (select 1 from runtime)
     and not exists (
       select 1
         from public.chat_after_hours_replies reply
        where reply.conversation_id = inbound.conversation_id
          and reply.closed_from = inbound.closed_from
          and not reply.replay);
$$;

create or replace function public.chat_after_hours_check_internal(
  p_reply public.chat_after_hours_replies, p_text text)
returns text
language plpgsql
stable
security definer
set search_path = pg_catalog, public, private, pg_temp
as $$
declare
  v_words text;
  v_link text;
  v_host text;
  v_store_host text;
  v_price text;
  v_amount numeric;
  v_time text;
  v_hour text;
begin
  -- Nunca un proveedor: las mismas palabras que se limpian del catálogo.
  v_words := private.supplier_words_v1(p_reply.tenant_id, null);
  if v_words is not null and p_text ~* v_words then
    return 'nombra_proveedor';
  end if;

  -- Sólo enlaces del taller: su tienda y su mapa.
  select lower(regexp_replace(setting.value, '^https?://([^/]+).*$', '\1'))
    into v_store_host
    from public.website_settings setting
   where setting.tenant_id = p_reply.tenant_id
     and setting.key = 'store_url';
  -- Con o sin «https://»: un dominio escrito suelto también es un enlace.
  for v_link in
    select match[1] from regexp_matches(p_text, '(https?://[^\s)>\]]+)', 'gi') match
    union all
    select match[1]
      from regexp_matches(p_text,
        '(?:^|[^a-z0-9/.-])([a-z0-9][a-z0-9-]*(?:\.[a-z0-9-]+)*\.(?:com|cl|net|org|io|app|link|ly|me|co|info|store|shop|xyz)\M)',
        'gi') match
  loop
    v_host := lower(regexp_replace(v_link, '^(https?://)?([^/:?#]+).*$', '\2'));
    if not (
         v_host = coalesce(v_store_host, '-')
         or v_host = 'www.' || coalesce(v_store_host, '-')
         or v_host in ('maps.google.com', 'www.google.com', 'google.com', 'maps.app.goo.gl', 'goo.gl')
       ) then
      return 'enlace_no_permitido';
    end if;
  end loop;

  -- Cada precio, uno que Claude vio en el catálogo.
  for v_price in
    select match[1] from regexp_matches(p_text, '\$\s?([0-9]{1,3}(?:\.[0-9]{3})+|[0-9]+)', 'g') match
  loop
    v_amount := replace(v_price, '.', '')::numeric;
    if not exists (
      select 1
        from jsonb_array_elements(coalesce(p_reply.facts->'catalogo', '[]'::jsonb)) entry
       where case when jsonb_typeof(entry->'precio') = 'number'
                  then (entry->>'precio')::numeric = v_amount else false end
    ) then
      return 'precio_no_verificado';
    end if;
  end loop;

  -- Cada hora, una del horario que Claude vio (se calcula igual que al
  -- canjear el boleto).
  for v_time in
    -- «10:30», o «10.30 hrs»; una medida como «1.75-2.40» no es una hora.
    select match[1] || ':' || match[2]
      from regexp_matches(p_text, '\m([0-9]{1,2}):([0-5][0-9])\M', 'g') match
    union all
    select match[1] || ':' || match[2]
      from regexp_matches(p_text, '\m([0-9]{1,2})\.([0-5][0-9])\s*(?:hrs?|h)\M', 'gi') match
  loop
    v_hour := lpad(split_part(v_time, ':', 1), 2, '0') || ':' || split_part(v_time, ':', 2);
    if not (v_hour = any (public.chat_after_hours_allowed_times_internal(p_reply.id))) then
      return 'hora_no_verificada';
    end if;
  end loop;

  return null;
end;
$$;

create or replace function public.chat_after_hours_context_internal(p_reply_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_reply public.chat_after_hours_replies%rowtype;
  v_zone text;
  v_local timestamp;
  v_today date;
  v_hour integer;
  v_days jsonb;
  v_closures jsonb;
  v_messages jsonb;
  v_greeting text;
  v_name text;
  v_address text;
  v_map text;
  v_web text;
begin
  select * into v_reply from public.chat_after_hours_replies reply where reply.id = p_reply_id;
  if not found then
    return null;
  end if;
  v_zone := public.workshop_time_zone_internal(v_reply.tenant_id);
  v_local := v_reply.as_of at time zone v_zone;
  v_today := v_local::date;
  v_hour := extract(hour from v_local)::integer;

  -- La semana que viene, día por día, como la dice el calendario del taller.
  with days as (
    select v_today + step as day from generate_series(0, 6) step
  ), periods as (
    select period.open_day, period.opens_at, period.closes_at
      from public.workshop_open_periods_internal(v_reply.tenant_id, v_today, v_today + 6) period
  ), per_day as (
    select days.day,
           jsonb_agg(jsonb_build_object(
               'abre', to_char(periods.opens_at at time zone v_zone, 'HH24:MI'),
               'cierra', to_char(periods.closes_at at time zone v_zone, 'HH24:MI'))
             order by periods.opens_at)
             filter (where periods.open_day is not null) as turnos,
           (select calendar.name
              from public.workshop_calendar_days calendar
             where calendar.tenant_id = v_reply.tenant_id
               and calendar.day = days.day
               and calendar.closed) as cierre
      from days
      left join periods on periods.open_day = days.day
     group by days.day
  )
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'dia', public.chat_after_hours_day_label_internal(per_day.day, v_today),
           'turnos', per_day.turnos,
           'cerrado', case when per_day.turnos is null
                           then coalesce('cerrado: ' || per_day.cierre, 'cerrado') end))
           order by per_day.day)
    into v_days
    from per_day;

  select jsonb_agg(jsonb_build_object(
           'dia', public.chat_after_hours_day_label_internal(calendar.day, v_today),
           'motivo', calendar.name) order by calendar.day)
    into v_closures
    from public.workshop_calendar_days calendar
   where calendar.tenant_id = v_reply.tenant_id
     and calendar.closed
     and calendar.day between v_today + 7 and v_today + 45;

  -- La conversación hasta el último mensaje del cliente que se responde.
  select jsonb_agg(item.message order by item.sequence)
    into v_messages
    from (
      select message.message_sequence as sequence,
             jsonb_strip_nulls(jsonb_build_object(
               'n', message.message_sequence,
               'de', case when message.message_direction = 'inbound' then 'cliente' else 'taller' end,
               'quien', case when message.message_direction <> 'inbound' then
                 case when public.chat_after_hours_is_automatic_internal(message.metadata)
                        then 'el ERP, automático'
                      else coalesce(public.erp_actor_display_name(message.sender_id, message.tenant_id),
                                    'alguien del taller') end end,
               'cuando', public.chat_after_hours_moment_label_internal(message.created_at, v_today, v_zone),
               'tipo', case
                 when message.metadata->'raw_payload'->'message'->>'type' = 'sticker' then 'sticker'
                 when message.type = 'image' then 'foto'
                 when message.type = 'file' and coalesce(message.metadata->>'content_type', '') like 'audio/%' then 'audio'
                 when message.type = 'file' then 'archivo'
                 when message.type = 'action_request' then 'tarjeta'
                 when message.type = 'video' then 'video'
                 else 'texto' end,
               'boton', case when public.chat_after_hours_is_tap_internal(message.metadata)
                             then true end,
               'texto', case when message.type in ('text', 'action_request')
                             then nullif(left(btrim(coalesce(message.content, '')), 1200), '') end
             )) as message
        from public.messages message
       where message.conversation_id = v_reply.conversation_id
         and message.message_sequence <= v_reply.to_sequence
       order by message.message_sequence desc
       limit 20
    ) item;

  -- Con quién se habla: el saludo que eligió el cliente por WhatsApp.
  if v_reply.channel = 'whatsapp' then
    select public.customer_greeting_internal(customer)
      into v_greeting
      from public.whatsapp_conversation_bindings binding
      join public.customers customer
        on customer.id = binding.customer_id
       and customer.tenant_id = binding.tenant_id
     where binding.conversation_id = v_reply.conversation_id
     order by binding.created_at
     limit 1;
  end if;
  -- Por Instagram el nombre visible suele ser un apodo, una marca o un
  -- usuario («Bici…»): se saluda sin nombre (2026-12-11, ensayo con 25 casos).

  select coalesce(
           (select nullif(btrim(setting.value), '') from public.website_settings setting
             where setting.tenant_id = v_reply.tenant_id and setting.key = 'business_name'),
           (select tenant.shop_name from public.tenants tenant where tenant.id = v_reply.tenant_id)),
         (select nullif(btrim(setting.value), '') from public.website_settings setting
           where setting.tenant_id = v_reply.tenant_id and setting.key = 'contact_address'),
         coalesce(
           (select nullif(btrim(setting.value), '') from public.website_settings setting
             where setting.tenant_id = v_reply.tenant_id and setting.key = 'business_google_maps_url'),
           (select nullif(btrim(setting.value), '') from public.website_settings setting
             where setting.tenant_id = v_reply.tenant_id and setting.key = 'google_maps_url')),
         (select nullif(btrim(setting.value), '') from public.website_settings setting
           where setting.tenant_id = v_reply.tenant_id and setting.key = 'store_url')
    into v_name, v_address, v_map, v_web;

  return jsonb_strip_nulls(jsonb_build_object(
    'ahora', public.chat_after_hours_day_label_internal(v_today, v_today) || ', '
             || to_char(v_local, 'HH24:MI'),
    'canal', case v_reply.channel when 'whatsapp' then 'WhatsApp' else 'Instagram' end,
    'saludo', jsonb_strip_nulls(jsonb_build_object(
      'nombre', v_greeting,
      'hora', case when v_hour between 5 and 11 then 'buenos días'
                   when v_hour between 12 and 19 then 'buenas tardes'
                   else 'buenas noches' end)),
    'taller', jsonb_strip_nulls(jsonb_build_object(
      'nombre', v_name, 'direccion', v_address, 'mapa', v_map, 'web', v_web)),
    'horario', jsonb_strip_nulls(jsonb_build_object(
      'estado', 'cerrado',
      'cerro', public.chat_after_hours_moment_label_internal(v_reply.closed_from, v_today, v_zone),
      'abre', public.chat_after_hours_moment_label_internal(v_reply.opens_at, v_today, v_zone),
      'proximos_dias', v_days,
      'otros_dias_cerrados', v_closures)),
    'mensajes', coalesce(v_messages, '[]'::jsonb),
    'responder_desde_n', v_reply.from_sequence
  ));
end;
$$;

create or replace function public.chat_after_hours_replay_v1(p_conversation_id uuid, p_at timestamptz)
returns uuid
language plpgsql
volatile
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_conversation public.conversations%rowtype;
  v_span record;
  v_first timestamptz;
  v_last record;
  v_from bigint;
  v_reply uuid;
begin
  select * into v_conversation from public.conversations conversation where conversation.id = p_conversation_id;
  if not found or v_conversation.channel not in ('whatsapp', 'instagram') then
    raise exception 'chat_after_hours_replay_needs_a_customer_chat' using errcode = '22023';
  end if;
  select * into v_span from public.chat_after_hours_stretch_internal(v_conversation.tenant_id, p_at) span;
  if not v_span.has_hours or v_span.is_open then
    raise exception 'chat_after_hours_replay_needs_a_closed_moment' using errcode = '22023';
  end if;
  select min(message.created_at) into v_first
    from public.messages message
   where message.conversation_id = p_conversation_id
     and message.message_direction = 'inbound'
     and not public.chat_after_hours_is_tap_internal(message.metadata)
     and message.created_at >= greatest(v_span.closed_from, p_at - interval '23 hours')
     and message.created_at <= p_at;
  if v_first is null then
    raise exception 'chat_after_hours_replay_needs_a_message' using errcode = '22023';
  end if;
  select message.id, message.message_sequence into v_last
    from public.messages message
   where message.conversation_id = p_conversation_id
     and message.message_direction = 'inbound'
     and message.created_at <= p_at
   order by message.message_sequence desc
   limit 1;
  select coalesce(max(previous.message_sequence), 0) into v_from
    from public.messages previous
   where previous.conversation_id = p_conversation_id
     and previous.created_at < v_first;
  insert into public.chat_after_hours_replies (
    tenant_id, conversation_id, channel, mode, replay, as_of, closed_from, opens_at,
    from_sequence, to_sequence, trigger_message_id, state)
  values (
    v_conversation.tenant_id, p_conversation_id, v_conversation.channel, 'shadow', true, p_at,
    v_span.closed_from, v_span.opens_at, v_from, v_last.message_sequence, v_last.id, 'dispatched')
  returning id into v_reply;
  perform public.chat_after_hours_dispatch_internal(v_reply);
  return v_reply;
end;
$$;

create or replace function public.chat_after_hours_overview_v1(p_tenant_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  v_runtime public.chat_after_hours_runtime%rowtype;
  v_span record;
  v_month_start timestamptz := date_trunc('month', clock_timestamp() at time zone 'UTC') at time zone 'UTC';
begin
  if not public.messaging_is_staff_in_tenant(p_tenant_id) then
    raise exception 'chat_after_hours_not_allowed' using errcode = '42501';
  end if;
  select * into v_runtime from public.chat_after_hours_runtime runtime where runtime.singleton;
  select * into v_span from public.chat_after_hours_stretch_internal(p_tenant_id, clock_timestamp()) span;

  return jsonb_strip_nulls(jsonb_build_object(
    'mode', public.chat_after_hours_mode_internal(p_tenant_id),
    'can_edit', public.can_edit_tenant_settings(p_tenant_id),
    'enabled', coalesce(v_runtime.enabled, false),
    'quiet_minutes', coalesce(v_runtime.quiet_minutes, 2),
    'has_hours', coalesce(v_span.has_hours, false),
    'open_now', coalesce(v_span.is_open, false),
    'closed_from', case when not v_span.is_open then v_span.closed_from end,
    'opens_at', case when not v_span.is_open then v_span.opens_at end,
    'month_cost_usd', (
      select round(coalesce(sum(reply.cost_usd), 0), 2)
        from public.chat_after_hours_replies reply
       where reply.tenant_id = p_tenant_id
         and reply.created_at >= v_month_start),
    'items', coalesce((
      select jsonb_agg(item.entry order by item.created_at desc, item.id)
        from (
          select reply.created_at, reply.id,
                 jsonb_strip_nulls(jsonb_build_object(
                   'id', reply.id,
                   'conversation_id', reply.conversation_id,
                   'channel', reply.channel,
                   'contact', coalesce(
                     (select nullif(btrim(binding.contact_name), '')
                        from public.whatsapp_conversation_bindings binding
                       where binding.conversation_id = reply.conversation_id
                       order by binding.created_at limit 1),
                     (select nullif(btrim(binding.contact_name), '')
                        from public.meta_conversation_bindings binding
                       where binding.conversation_id = reply.conversation_id limit 1),
                     (select nullif(btrim(conversation.title), '')
                        from public.conversations conversation
                       where conversation.id = reply.conversation_id)),
                   'state', reply.state,
                   'mode', reply.mode,
                   'replay', reply.replay,
                   'skip_reason', reply.skip_reason,
                   'kind', reply.kind,
                   'reply_text', reply.reply_text,
                   'reason', reply.reason,
                   'error_code', reply.error_code,
                   'cost_usd', reply.cost_usd,
                   'as_of', reply.as_of,
                   'created_at', reply.created_at,
                   'finished_at', reply.finished_at,
                   'sent_at', reply.sent_at,
                   'opens_at', reply.opens_at,
                   'message_id', reply.message_id,
                   'products', (
                     select jsonb_agg(distinct entry->>'nombre')
                       from jsonb_array_elements(coalesce(reply.facts->'catalogo', '[]'::jsonb)) entry
                      where reply.reply_text is not null
                        and position(lower(coalesce(entry->>'nombre', '-')) in lower(reply.reply_text)) > 0),
                   'customer_messages', (
                     select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                              'text', case when message.type = 'text'
                                           then left(btrim(coalesce(message.content, '')), 400) end,
                              'kind', case when message.type = 'image' then 'foto'
                                           when message.type = 'file' then 'archivo'
                                           when message.type = 'text' then 'texto'
                                           else message.type end,
                              'at', message.created_at)) order by message.message_sequence)
                       from (
                         select inbound.*
                           from public.messages inbound
                          where inbound.conversation_id = reply.conversation_id
                            and inbound.message_direction = 'inbound'
                            and inbound.message_sequence > reply.from_sequence
                            and inbound.message_sequence <= reply.to_sequence
                          order by inbound.message_sequence desc
                          limit 4
                       ) message)
                 )) as entry
            from (
              -- De cada tramo, lo último: un ensayo repetido con el mismo
              -- mensaje no se suma a la lista.
              select distinct on (latest.conversation_id, latest.closed_from, latest.replay) latest.*
                from public.chat_after_hours_replies latest
               where latest.tenant_id = p_tenant_id
                 and latest.created_at > clock_timestamp() - interval '45 days'
               order by latest.conversation_id, latest.closed_from, latest.replay, latest.created_at desc
            ) reply
           order by reply.created_at desc
           limit 120
        ) item
    ), '[]'::jsonb)
  ));
end;
$$;

do $$
declare
  v_function text;
begin
  foreach v_function in array array[
    'public.chat_after_hours_pending_internal(timestamptz)',
    'public.chat_after_hours_check_internal(public.chat_after_hours_replies, text)',
    'public.chat_after_hours_context_internal(uuid)',
    'public.chat_after_hours_replay_v1(uuid, timestamptz)',
    'public.chat_after_hours_overview_v1(uuid)'
  ]
  loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', v_function);
  end loop;
end;
$$;

grant execute on function public.chat_after_hours_overview_v1(uuid) to authenticated;

commit;
