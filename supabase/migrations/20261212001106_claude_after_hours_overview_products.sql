-- Claude fuera de horario: cada producto que nombra una respuesta llega a la
-- pantalla con el precio y el stock que leyó Claude al buscarlo (2026-12-12).
--
-- Antes llegaba sólo el nombre; el precio estaba en el texto, pero no se veía
-- de dónde salía. `facts.catalogo` guarda lo que devolvió cada búsqueda.

begin;

set local lock_timeout = '5s';
set local statement_timeout = '60s';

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
                     -- El nombre de la ficha del cliente; si no tiene, el de
                     -- su perfil de WhatsApp o Instagram.
                     (select nullif(btrim(customer.name), '')
                        from public.whatsapp_conversation_bindings binding
                        join public.customers customer
                          on customer.id = binding.customer_id
                         and customer.tenant_id = binding.tenant_id
                       where binding.conversation_id = reply.conversation_id
                       order by binding.created_at limit 1),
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
                     -- Lo nombrado en la respuesta, una vez cada uno y en el
                     -- orden en que lo encontró, con su precio y su stock.
                     select jsonb_agg(product.entry order by product.pos)
                       from (
                         select distinct on (lower(catalog.entry->>'nombre'))
                                jsonb_strip_nulls(jsonb_build_object(
                                  'nombre', catalog.entry->>'nombre',
                                  'precio', catalog.entry->'precio',
                                  'hay_stock', catalog.entry->'hay_stock')) as entry,
                                catalog.pos
                           from jsonb_array_elements(coalesce(reply.facts->'catalogo', '[]'::jsonb))
                                  with ordinality as catalog(entry, pos)
                          where reply.reply_text is not null
                            and nullif(btrim(coalesce(catalog.entry->>'nombre', '')), '') is not null
                            and position(lower(catalog.entry->>'nombre') in lower(reply.reply_text)) > 0
                          order by lower(catalog.entry->>'nombre'), catalog.pos
                       ) product),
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
              -- Los ensayos con mensajes anteriores son de los agentes: el
              -- ERP muestra lo que pasó con los mensajes de verdad.
              select distinct on (latest.conversation_id, latest.closed_from) latest.*
                from public.chat_after_hours_replies latest
               where latest.tenant_id = p_tenant_id
                 and not latest.replay
                 and latest.created_at > clock_timestamp() - interval '45 days'
               order by latest.conversation_id, latest.closed_from, latest.created_at desc
            ) reply
           order by reply.created_at desc
           limit 120
        ) item
    ), '[]'::jsonb)
  ));
end;
$$;

revoke all on function public.chat_after_hours_overview_v1(uuid) from public, anon, authenticated, service_role;
grant execute on function public.chat_after_hours_overview_v1(uuid) to authenticated;

commit;
