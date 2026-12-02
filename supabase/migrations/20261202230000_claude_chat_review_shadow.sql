-- Claude revisa los chats de WhatsApp del taller, en sombra (dueño,
-- 2026-12-02).
--
-- «Los trabajadores… a veces no están ni ahí con ponerlo en la tabla, son
-- flojos, se les olvida»: el «dale» escrito, el plazo acordado por chat y lo
-- que se prometió quedan sólo en la conversación. Esta migración deja la
-- revisión en sombra: Claude lee cada conversación que se calmó y propone
-- acciones, cada una con la cita y los mensajes que la justifican. Todavía no
-- cambia nada del ERP; aplicar (aprobar, poner el plazo, crear la tarea) llega
-- en otra migración, con su deshacer.
--
-- * chat_review_runtime: el interruptor general y la dirección de la función.
--   Nace apagado.
-- * company_settings.chat_review_mode: el modo de cada taller («off» o
--   «shadow»). Sin la clave, apagado.
-- * chat_reviews: una revisión por conversación y tanda, con su boleto de un
--   solo uso (sólo el hash), hasta qué mensaje leyó, el uso de tokens y el
--   costo. Una revisión fallida queda con su código («sin_saldo»…), para que
--   el ERP lo diga en vez de callarse.
-- * chat_review_actions: lo que Claude propone. En sombra queda «proposed».
-- * dispatch_chat_reviews(): la agenda (cada 5 minutos, de 9 a 21 h de Chile)
--   manda a la función las conversaciones con mensajes nuevos del cliente y
--   10 minutos de calma.
-- * redeem_chat_review(): la función canjea el boleto y recibe el contexto
--   (mensajes, trabajos, tareas abiertas y lo ya propuesto).
-- * finish_chat_review(): guarda el resultado, valida cada acción contra la
--   conversación y los trabajos del cliente, y avanza la marca de lectura.

create table if not exists public.chat_review_runtime (
  singleton boolean primary key default true check (singleton),
  enabled boolean not null default false,
  endpoint text not null
    check (endpoint ~ '^https://[^/]+/functions/v1/chat-review$'),
  quiet_minutes integer not null default 10
    check (quiet_minutes between 1 and 240),
  max_per_run integer not null default 6
    check (max_per_run between 1 and 30),
  updated_at timestamptz not null default now()
);

insert into public.chat_review_runtime (singleton, endpoint)
values (
  true,
  'https://xzdvtzdqjeyqxnkqprtf.supabase.co/functions/v1/chat-review'
)
on conflict (singleton) do nothing;

alter table public.chat_review_runtime enable row level security;
revoke all on public.chat_review_runtime from public, anon, authenticated;
grant all on public.chat_review_runtime to service_role;

comment on table public.chat_review_runtime is
  'Interruptor general y dirección de la función chat-review. Nace apagado.';

create table if not exists public.chat_reviews (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  conversation_id uuid not null
    references public.conversations(id) on delete cascade,
  mode text not null default 'shadow' check (mode in ('shadow', 'act')),
  state text not null default 'dispatched'
    check (state in ('dispatched', 'running', 'done', 'failed')),
  token_hash text,
  lease_until timestamptz,
  from_sequence bigint not null default 0,
  to_sequence bigint not null,
  model text,
  summary text,
  usage jsonb not null default '{}'::jsonb,
  cost_usd numeric(10, 4),
  error_code text,
  dispatched_at timestamptz not null default clock_timestamp(),
  started_at timestamptz,
  finished_at timestamptz,
  check (to_sequence >= from_sequence)
);

create index if not exists chat_reviews_conversation_idx
  on public.chat_reviews (tenant_id, conversation_id, to_sequence desc);
create unique index if not exists chat_reviews_one_open_per_conversation
  on public.chat_reviews (conversation_id)
  where state in ('dispatched', 'running');
create index if not exists chat_reviews_recent_idx
  on public.chat_reviews (tenant_id, dispatched_at desc);

alter table public.chat_reviews enable row level security;
revoke all on public.chat_reviews from public, anon, authenticated;
grant all on public.chat_reviews to service_role;

comment on table public.chat_reviews is
  'Cada revisión de Claude de una conversación de WhatsApp: hasta qué mensaje leyó, uso, costo y, si falló, por qué. El boleto sólo se guarda como hash.';

create table if not exists public.chat_review_actions (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants(id) on delete cascade,
  review_id uuid not null references public.chat_reviews(id) on delete cascade,
  conversation_id uuid not null
    references public.conversations(id) on delete cascade,
  job_id uuid references public.mechanic_jobs(id) on delete set null,
  kind text not null check (kind in ('quote_approval', 'deadline', 'task')),
  confidence text not null check (confidence in ('alta', 'media', 'baja')),
  quote text not null check (length(quote) between 1 and 600),
  reason text not null check (length(reason) between 1 and 600),
  evidence_message_ids uuid[] not null
    check (cardinality(evidence_message_ids) between 1 and 10),
  payload jsonb not null default '{}'::jsonb,
  state text not null default 'proposed'
    check (state in ('proposed', 'applied', 'skipped', 'undone', 'failed')),
  created_at timestamptz not null default clock_timestamp()
);

create index if not exists chat_review_actions_conversation_idx
  on public.chat_review_actions (tenant_id, conversation_id, created_at desc);
create index if not exists chat_review_actions_job_idx
  on public.chat_review_actions (tenant_id, job_id)
  where job_id is not null;
create index if not exists chat_review_actions_review_idx
  on public.chat_review_actions (review_id);

alter table public.chat_review_actions enable row level security;
revoke all on public.chat_review_actions from public, anon, authenticated;
grant all on public.chat_review_actions to service_role;

comment on table public.chat_review_actions is
  'Lo que Claude propone registrar desde un chat (aprobación escrita, plazo acordado, tarea), con la cita y los mensajes que lo justifican.';

-- El modo de un taller: «shadow» revisa y propone; cualquier otro valor, o la
-- clave ausente, es apagado.
create or replace function public.chat_review_tenant_mode_internal(
  p_tenant_id uuid
)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce((
    select case lower(btrim(coalesce(setting.value, '')))
      when 'shadow' then 'shadow'
      else 'off'
    end
      from public.company_settings setting
     where setting.tenant_id = p_tenant_id
       and setting.key = 'chat_review_mode'
     order by setting.updated_at desc nulls last
     limit 1
  ), 'off');
$$;

revoke all on function public.chat_review_tenant_mode_internal(uuid)
  from public, anon, authenticated, service_role;

create or replace function public.dispatch_chat_reviews(
  p_conversation_ids uuid[] default null,
  p_force boolean default false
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
  v_count integer := 0;
begin
  select * into v_runtime
    from public.chat_review_runtime runtime
   where runtime.singleton;
  if not found then
    return 0;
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
           coalesce(previous.to_sequence, 0) as from_sequence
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
     where last_message.max_inbound_sequence
             > coalesce(previous.to_sequence, 0)
       and (p_force
            or public.chat_review_tenant_mode_internal(binding.tenant_id)
                 = 'shadow')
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
    v_token := encode(extensions.gen_random_bytes(32), 'hex');
    insert into public.chat_reviews (
      tenant_id, conversation_id, mode, state, token_hash, lease_until,
      from_sequence, to_sequence
    ) values (
      v_row.tenant_id,
      v_row.conversation_id,
      'shadow',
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

revoke all on function public.dispatch_chat_reviews(uuid[], boolean)
  from public, anon, authenticated, service_role;

comment on function public.dispatch_chat_reviews(uuid[], boolean) is
  'Agenda: manda a chat-review un boleto de un solo uso por cada conversación de WhatsApp con mensajes nuevos del cliente y 10 minutos de calma. Forzar sólo desde la base, para revisar a mano.';

create or replace function public.redeem_chat_review(
  p_review_id uuid,
  p_token text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_role text := coalesce(auth.jwt()->>'role', auth.role(), '');
  v_review public.chat_reviews%rowtype;
  v_customer_id uuid;
  v_job_ids uuid[];
  v_local timestamp := clock_timestamp() at time zone 'America/Santiago';
begin
  if v_role <> 'service_role' then
    raise exception 'chat-review requiere service role'
      using errcode = '42501';
  end if;

  -- Un solo uso: el boleto se borra al canjearlo.
  update public.chat_reviews review
     set state = 'running',
         token_hash = null,
         started_at = clock_timestamp(),
         lease_until = clock_timestamp() + interval '4 minutes'
   where review.id = p_review_id
     and review.state = 'dispatched'
     and review.lease_until > clock_timestamp()
     and review.token_hash
       = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex')
  returning review.* into v_review;
  if not found then
    return null;
  end if;

  select binding.customer_id into v_customer_id
    from public.whatsapp_conversation_bindings binding
   where binding.tenant_id = v_review.tenant_id
     and binding.conversation_id = v_review.conversation_id
     and binding.customer_id is not null
   order by binding.last_inbound_at desc nulls last
   limit 1;

  -- Trabajos abiertos del cliente, y los entregados o cerrados en las dos
  -- últimas semanas (un «dale» puede llegar tarde).
  select coalesce(array_agg(job.id), '{}') into v_job_ids
    from (
      select j.id
        from public.mechanic_jobs j
       where j.tenant_id = v_review.tenant_id
         and j.customer_id = v_customer_id
         and (j.status not in ('ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO')
              or j.updated_at > clock_timestamp() - interval '14 days')
       order by j.created_at desc
       limit 8
    ) job;

  return jsonb_build_object(
    'review_id', v_review.id,
    'ahora', to_char(v_local, 'YYYY-MM-DD HH24:MI'),
    'dia', (array['domingo', 'lunes', 'martes', 'miércoles', 'jueves',
                  'viernes', 'sábado'])[extract(dow from v_local)::int + 1],
    'desde_secuencia', v_review.from_sequence,
    'cliente', (
      select jsonb_build_object('nombre', customer.name)
        from public.customers customer
       where customer.tenant_id = v_review.tenant_id
         and customer.id = v_customer_id
    ),
    'mensajes', coalesce((
      select jsonb_agg(message.item order by message.sequence)
        from (
          select m.message_sequence as sequence,
                 jsonb_strip_nulls(jsonb_build_object(
                   'id', m.id,
                   'n', m.message_sequence,
                   'cuando', to_char(m.created_at at time zone 'America/Santiago',
                                     'YYYY-MM-DD HH24:MI'),
                   'de', case m.message_direction
                     when 'inbound' then 'cliente' else 'taller' end,
                   'tipo', m.type,
                   'texto', nullif(left(coalesce(m.content, ''), 1500), ''),
                   'archivo', case when m.type in ('file', 'image')
                     then nullif(m.metadata->>'filename', '') end,
                   'tarjeta', case when m.type = 'action_request' then
                     jsonb_strip_nulls(jsonb_build_object(
                       'accion', m.metadata->>'action_type',
                       'estado', m.metadata->>'status',
                       'monto', m.metadata->>'amount',
                       'trabajo', (
                         select card_job.job_number
                           from public.mechanic_jobs card_job
                          where card_job.tenant_id = v_review.tenant_id
                            and (m.metadata->>'jobId') ~*
                              '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                            and card_job.id = (m.metadata->>'jobId')::uuid
                       )
                     )) end
                 )) as item
            from public.messages m
           where m.tenant_id = v_review.tenant_id
             and m.conversation_id = v_review.conversation_id
             and m.message_sequence <= v_review.to_sequence
           order by m.message_sequence desc
           limit 60
        ) message
    ), '[]'::jsonb),
    'trabajos', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'numero', j.job_number,
               'estado', j.status,
               'bici', nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''),
               'plazo', to_char(j.deadline at time zone 'America/Santiago',
                                'YYYY-MM-DD HH24:MI'),
               'presupuesto', j.quotation_status,
               'aprobado_por_cliente', j.approved_by_customer,
               'creado', to_char(j.created_at at time zone 'America/Santiago',
                                 'YYYY-MM-DD'),
               'total', public.workshop_notice_quote_total_internal(j),
               'lineas', (
                 select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                          'nombre', item.product_name,
                          'cantidad', item.quantity,
                          'precio', item.unit_price,
                          'total', item.total_price,
                          'lado', nullif(item.location_key, 'none')
                        )) order by item.created_at, item.id)
                   from public.mechanic_job_items item
                  where item.tenant_id = j.tenant_id
                    and item.job_id = j.id
               )
             )) order by j.created_at desc)
        from public.mechanic_jobs j
        left join public.bikes bike
          on bike.id = j.bike_id
         and bike.tenant_id = j.tenant_id
       where j.tenant_id = v_review.tenant_id
         and j.id = any (v_job_ids)
    ), '[]'::jsonb),
    'tareas_abiertas', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'titulo', task.title,
               'vence', to_char(task.due_date, 'YYYY-MM-DD'),
               'trabajo', (
                 select task_job.job_number
                   from public.mechanic_jobs task_job
                  where task_job.tenant_id = task.tenant_id
                    and task_job.id = task.linked_job_id
               )
             )) order by task.created_at desc)
        from public.smart_tasks task
       where task.tenant_id = v_review.tenant_id
         and task.status = 'pending'
         and (task.linked_customer_id = v_customer_id
              or task.linked_job_id = any (v_job_ids))
    ), '[]'::jsonb),
    'propuestas_previas', coalesce((
      select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
               'tipo', action.kind,
               'trabajo', (
                 select action_job.job_number
                   from public.mechanic_jobs action_job
                  where action_job.tenant_id = action.tenant_id
                    and action_job.id = action.job_id
               ),
               'cita', action.quote,
               'detalle', action.payload,
               'estado', action.state
             )) order by action.created_at desc)
        from (
          select previous_action.*
            from public.chat_review_actions previous_action
           where previous_action.tenant_id = v_review.tenant_id
             and previous_action.conversation_id = v_review.conversation_id
           order by previous_action.created_at desc
           limit 20
        ) action
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.redeem_chat_review(uuid, text)
  from public, anon, authenticated;
grant execute on function public.redeem_chat_review(uuid, text) to service_role;

comment on function public.redeem_chat_review(uuid, text) is
  'chat-review canjea su boleto de un solo uso y recibe el contexto de la conversación: mensajes, trabajos del cliente, tareas abiertas y lo ya propuesto.';

create or replace function public.finish_chat_review(
  p_review_id uuid,
  p_result jsonb,
  p_usage jsonb,
  p_model text,
  p_cost_usd numeric,
  p_error_code text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_role text := coalesce(auth.jwt()->>'role', auth.role(), '');
  v_review public.chat_reviews%rowtype;
  v_customer_id uuid;
  v_action jsonb;
  v_kind text;
  v_job_id uuid;
  v_evidence uuid[];
  v_saved integer := 0;
  v_dropped integer := 0;
begin
  if v_role <> 'service_role' then
    raise exception 'chat-review requiere service role'
      using errcode = '42501';
  end if;

  select * into v_review
    from public.chat_reviews review
   where review.id = p_review_id
     and review.state = 'running'
   for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_running');
  end if;

  if p_error_code is not null then
    update public.chat_reviews review
       set state = 'failed',
           error_code = left(p_error_code, 80),
           usage = coalesce(p_usage, '{}'::jsonb),
           model = left(p_model, 80),
           cost_usd = p_cost_usd,
           lease_until = null,
           finished_at = clock_timestamp()
     where review.id = v_review.id;
    return jsonb_build_object('ok', true, 'state', 'failed');
  end if;

  select binding.customer_id into v_customer_id
    from public.whatsapp_conversation_bindings binding
   where binding.tenant_id = v_review.tenant_id
     and binding.conversation_id = v_review.conversation_id
     and binding.customer_id is not null
   order by binding.last_inbound_at desc nulls last
   limit 1;

  for v_action in
    select value
      from jsonb_array_elements(
        case when jsonb_typeof(p_result->'acciones') = 'array'
          then p_result->'acciones' else '[]'::jsonb end
      )
     limit 12
  loop
    v_kind := case v_action->>'tipo'
      when 'aprobacion_presupuesto' then 'quote_approval'
      when 'plazo' then 'deadline'
      when 'tarea' then 'task'
    end;

    -- La prueba tiene que ser un mensaje de esta conversación, de lo leído.
    select array_agg(m.id order by m.message_sequence) into v_evidence
      from public.messages m
     where m.tenant_id = v_review.tenant_id
       and m.conversation_id = v_review.conversation_id
       and m.message_sequence <= v_review.to_sequence
       and m.id::text in (
         select jsonb_array_elements_text(
           case when jsonb_typeof(v_action->'mensajes_evidencia') = 'array'
             then v_action->'mensajes_evidencia' else '[]'::jsonb end
         )
       );

    v_job_id := null;
    if nullif(btrim(v_action->>'trabajo'), '') is not null then
      select j.id into v_job_id
        from public.mechanic_jobs j
       where j.tenant_id = v_review.tenant_id
         and j.customer_id = v_customer_id
         and j.job_number = btrim(v_action->>'trabajo');
    end if;

    if v_kind is null
       or coalesce(cardinality(v_evidence), 0) = 0
       or nullif(btrim(v_action->>'cita'), '') is null
       or nullif(btrim(v_action->>'motivo'), '') is null
       or coalesce(v_action->>'seguridad', '') not in ('alta', 'media', 'baja')
       or (v_kind in ('quote_approval', 'deadline') and v_job_id is null)
       or (v_kind = 'deadline' and coalesce(v_action->>'plazo', '')
             !~ '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$')
       or (v_kind = 'task' and nullif(btrim(v_action->>'tarea_titulo'), '') is null)
    then
      v_dropped := v_dropped + 1;
      continue;
    end if;

    insert into public.chat_review_actions (
      tenant_id, review_id, conversation_id, job_id, kind, confidence,
      quote, reason, evidence_message_ids, payload, state
    ) values (
      v_review.tenant_id,
      v_review.id,
      v_review.conversation_id,
      v_job_id,
      v_kind,
      v_action->>'seguridad',
      left(btrim(v_action->>'cita'), 600),
      left(btrim(v_action->>'motivo'), 600),
      v_evidence[1:10],
      jsonb_strip_nulls(jsonb_build_object(
        'plazo', case when v_kind = 'deadline' then v_action->>'plazo' end,
        'plazo_acordado', case when v_kind = 'deadline'
          then nullif(left(btrim(v_action->>'plazo_acordado'), 200), '') end,
        'tarea_titulo', case when v_kind = 'task'
          then left(btrim(v_action->>'tarea_titulo'), 200) end,
        'tarea_detalle', case when v_kind = 'task'
          then nullif(left(btrim(v_action->>'tarea_detalle'), 1000), '') end
      )),
      'proposed'
    );
    v_saved := v_saved + 1;
  end loop;

  update public.chat_reviews review
     set state = 'done',
         summary = nullif(left(btrim(coalesce(p_result->>'resumen', '')), 600), ''),
         usage = coalesce(p_usage, '{}'::jsonb)
           || jsonb_build_object('acciones_guardadas', v_saved,
                                 'acciones_descartadas', v_dropped),
         model = left(p_model, 80),
         cost_usd = p_cost_usd,
         lease_until = null,
         finished_at = clock_timestamp()
   where review.id = v_review.id;

  return jsonb_build_object('ok', true, 'state', 'done',
                            'saved', v_saved, 'dropped', v_dropped);
end;
$$;

revoke all on function public.finish_chat_review(uuid, jsonb, jsonb, text, numeric, text)
  from public, anon, authenticated;
grant execute on function public.finish_chat_review(uuid, jsonb, jsonb, text, numeric, text)
  to service_role;

comment on function public.finish_chat_review(uuid, jsonb, jsonb, text, numeric, text) is
  'chat-review entrega el resultado: cada acción se valida contra la conversación (la prueba es un mensaje leído) y los trabajos del cliente; lo inválido se descarta y se cuenta.';

-- La agenda corre siempre; con el interruptor apagado no hace nada más que
-- leer una fila.
do $$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is null then
    raise notice 'pg_cron unavailable; the chat review was not scheduled';
    return;
  end if;
  if exists (select 1 from cron.job where jobname = 'vinabike_chat_reviews') then
    perform cron.unschedule('vinabike_chat_reviews');
  end if;
  perform cron.schedule(
    'vinabike_chat_reviews',
    '*/5 * * * *',
    'select public.dispatch_chat_reviews();'
  );
end $$;
