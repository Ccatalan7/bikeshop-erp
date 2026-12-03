-- La primera lectura de un chat parte en sus últimas dos semanas (2026-12-03).
--
-- Una conversación que Claude nunca ha leído se despachaba desde su primer
-- mensaje. Con el taller en «actúa solo» eso deja que un chat antiguo que
-- recién se enlaza a un cliente, o el historial entero de un taller que
-- enciende la revisión por primera vez, termine en tareas por cosas de hace
-- meses. Desde ahora la primera lectura mira lo de las últimas dos semanas;
-- lo anterior viaja como contexto. Una conversación cuyos mensajes del
-- cliente son todos más viejos no se despacha. Volver a leer desde el
-- principio sigue siendo a mano (`p_restart`), conversación por conversación.

create or replace function public.dispatch_chat_reviews(
  p_conversation_ids uuid[] default null,
  p_force boolean default false,
  p_restart boolean default false
)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_runtime public.chat_review_runtime%rowtype;
  v_local timestamp := clock_timestamp() at time zone 'America/Santiago';
  v_row record;
  v_token text;
  v_review_id uuid;
  v_mode text;
  v_count integer := 0;
begin
  select * into v_runtime
    from public.chat_review_runtime runtime
   where runtime.singleton;
  if not found then
    return 0;
  end if;
  -- Volver a leer desde el principio es a mano y conversación por
  -- conversación: nunca un barrido.
  if p_restart and (not p_force or p_conversation_ids is null) then
    raise exception 'chat_review_restart_needs_force_and_conversations'
      using errcode = '22023';
  end if;

  -- Cada vuelta de la agenda, a cualquier hora y con la revisión encendida o
  -- no: lo que Claude dejó pendiente se pone al día con el ERP.
  if not p_force then
    perform public.chat_review_settle_internal(pending.tenant_id)
       from (
         select distinct action.tenant_id
           from public.chat_review_actions action
          where action.state in ('proposed', 'applied')
            and action.created_at > clock_timestamp() - interval '60 days'
       ) pending;
  end if;

  -- La agenda sólo corre encendida y en horario de atención. Forzar (para
  -- revisar a mano unas conversaciones) se salta el interruptor, el horario y
  -- la calma, pero nunca el boleto ni la validación.
  if not p_force and (
       not v_runtime.enabled
       or extract(hour from v_local) < 9
       or extract(hour from v_local) >= 21
     ) then
    return 0;
  end if;

  -- Una revisión que no terminó en su plazo se da por fallida, para que la
  -- conversación vuelva a la fila.
  update public.chat_reviews review
     set state = 'failed',
         error_code = coalesce(review.error_code, 'timeout'),
         token_hash = null,
         lease_until = null,
         finished_at = clock_timestamp()
   where review.state in ('dispatched', 'running')
     and review.lease_until < clock_timestamp();

  for v_row in
    select binding.tenant_id,
           binding.conversation_id,
           last_message.max_sequence,
           case when p_restart then 0
                else coalesce(previous.to_sequence, old.before_sequence, 0)
           end as from_sequence,
           public.chat_review_tenant_mode_internal(binding.tenant_id)
             as tenant_mode
      from (
        select distinct on (b.conversation_id)
               b.tenant_id, b.conversation_id
          from public.whatsapp_conversation_bindings b
         where b.customer_id is not null
           and (p_conversation_ids is null
                or b.conversation_id = any (p_conversation_ids))
         order by b.conversation_id, b.last_inbound_at desc nulls last
      ) binding
      join lateral (
        select max(m.message_sequence) as max_sequence,
               max(m.created_at) as last_at,
               max(m.message_sequence)
                 filter (where m.message_direction = 'inbound')
                 as max_inbound_sequence
          from public.messages m
         where m.tenant_id = binding.tenant_id
           and m.conversation_id = binding.conversation_id
      ) last_message on true
      left join lateral (
        select review.to_sequence
          from public.chat_reviews review
         where review.tenant_id = binding.tenant_id
           and review.conversation_id = binding.conversation_id
           and review.state = 'done'
         order by review.to_sequence desc
         limit 1
      ) previous on true
      -- Una conversación que se lee por primera vez parte en sus últimas dos
      -- semanas: lo anterior es contexto, no algo que registrar hoy.
      left join lateral (
        select max(m.message_sequence) as before_sequence
          from public.messages m
         where m.tenant_id = binding.tenant_id
           and m.conversation_id = binding.conversation_id
           and m.created_at < clock_timestamp() - interval '14 days'
      ) old on true
     where last_message.max_inbound_sequence
             > case when p_restart then 0
                    else coalesce(previous.to_sequence, old.before_sequence, 0)
               end
       and (p_force
            or public.chat_review_tenant_mode_internal(binding.tenant_id)
                 in ('shadow', 'act'))
       and (p_force
            or last_message.last_at < clock_timestamp()
                 - make_interval(mins => v_runtime.quiet_minutes))
       and not exists (
         select 1
           from public.chat_reviews open_review
          where open_review.conversation_id = binding.conversation_id
            and open_review.state in ('dispatched', 'running')
       )
       -- Tras una falla (sin saldo, proveedor caído) se espera media hora
       -- antes de reintentar la misma conversación.
       and (p_force or not exists (
         select 1
           from public.chat_reviews failed_review
          where failed_review.tenant_id = binding.tenant_id
            and failed_review.conversation_id = binding.conversation_id
            and failed_review.state = 'failed'
            and failed_review.finished_at
                  > clock_timestamp() - interval '30 minutes'
       ))
     order by last_message.last_at
     limit case when p_force then 30 else v_runtime.max_per_run end
  loop
    -- Una revisión forzada en un taller apagado sólo propone.
    v_mode := case when v_row.tenant_mode = 'act' then 'act' else 'shadow' end;
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    insert into public.chat_reviews (
      tenant_id, conversation_id, mode, state, token_hash, lease_until,
      from_sequence, to_sequence
    ) values (
      v_row.tenant_id,
      v_row.conversation_id,
      v_mode,
      'dispatched',
      encode(extensions.digest(v_token, 'sha256'), 'hex'),
      clock_timestamp() + interval '2 minutes',
      least(v_row.from_sequence, v_row.max_sequence),
      v_row.max_sequence
    )
    returning id into v_review_id;

    perform net.http_post(
      url := v_runtime.endpoint,
      headers := '{"Content-Type":"application/json"}'::jsonb,
      body := jsonb_build_object('review_id', v_review_id, 'token', v_token),
      timeout_milliseconds := 10000
    );
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

revoke all on function public.dispatch_chat_reviews(uuid[], boolean, boolean)
  from public, anon, authenticated, service_role;

comment on function public.dispatch_chat_reviews(uuid[], boolean, boolean) is
  'Agenda: pone al día con el ERP lo que Claude dejó pendiente y manda a chat-review un boleto de un solo uso por cada conversación de WhatsApp con mensajes nuevos del cliente y 10 minutos de calma, en el modo del taller. Una conversación nunca leída parte en sus últimas dos semanas. Forzar y volver a leer desde el principio, sólo desde la base.';
