-- Claude actúa en los chats del taller (dueño, 2026-12-02: «dale, constrúyelo
-- y déjalo actuando solo»).
--
-- La sombra (20261202230000) sólo proponía. Desde aquí cada taller elige un
-- modo en `company_settings.chat_review_mode`:
--
--   «act»     Claude registra solo lo que quedó claro en el chat;
--   «shadow»  sólo propone, y una persona aplica o descarta;
--   «off»     no lee los chats.
--
-- Qué registra solo, en «act»:
--   * el sí escrito a un presupuesto, sólo con seguridad «alta»: queda en la
--     historia del trabajo con las palabras del cliente y, si el trabajo
--     estaba esperando la aprobación, pasa al estado de partida del taller
--     (`chat_review_approved_status`) por el comando canónico de estado. No
--     cierra el presupuesto (`quotation_status`), que congela el trabajo hasta
--     facturarlo, ni le escribe al cliente;
--   * la entrega acordada, con seguridad «alta» o «media», en un trabajo que
--     sigue abierto y con una fecha que todavía no pasó;
--   * las tareas, con seguridad «alta» o «media», en la bandeja del equipo y
--     sin responsable.
-- Lo demás queda «proposed» («Por revisar») para que alguien decida.
--
-- Cada acción aplicada guarda lo que había antes y se deshace: el trabajo
-- vuelve al estado en que esperaba si nadie lo movió después, la entrega
-- vuelve a la anterior si nadie la cambió, y la tarea se cancela si no se
-- completó.
--
-- Un adicional con precio («el caliper a $10.000») nunca entra solo al
-- trabajo: queda como tarea con sus líneas, y el mecánico las agrega desde el
-- formulario del trabajo, por el guardado de siempre.
--
-- Las tablas siguen cerradas: el ERP lee y actúa sólo por las funciones
-- `chat_review_*_v1`, que exigen ser del equipo del taller.

alter table public.chat_review_actions
  add column if not exists applied_at timestamptz,
  add column if not exists applied_by uuid
    references auth.users(id) on delete set null,
  add column if not exists applied_auto boolean not null default false,
  add column if not exists undone_at timestamptz,
  add column if not exists undone_by uuid
    references auth.users(id) on delete set null,
  add column if not exists dismissed_at timestamptz,
  add column if not exists dismissed_by uuid
    references auth.users(id) on delete set null,
  add column if not exists before jsonb,
  add column if not exists result jsonb not null default '{}'::jsonb,
  add column if not exists apply_error text;

comment on column public.chat_review_actions.before is
  'Lo que había antes de aplicar (estado del presupuesto, entrega anterior), para deshacer.';
comment on column public.chat_review_actions.result is
  'Lo que aplicar dejó: la tarea creada, la entrega puesta, el total aprobado, y las notas de deshacer.';

-- El tope mensual es el del espacio de trabajo en la Consola de Claude; aquí
-- sólo se muestra al lado de lo gastado.
alter table public.chat_review_runtime
  add column if not exists monthly_cap_usd numeric(8, 2) not null default 60
    check (monthly_cap_usd > 0);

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
      when 'act' then 'act'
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

-- La agenda gana un tercer argumento («volver a leer desde el principio»),
-- así que la firma anterior se retira: con dos firmas, la llamada sin
-- argumentos de la agenda sería ambigua.
drop function if exists public.dispatch_chat_reviews(uuid[], boolean);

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
                else coalesce(previous.to_sequence, 0) end as from_sequence,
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
     where last_message.max_inbound_sequence
             > case when p_restart then 0
                    else coalesce(previous.to_sequence, 0) end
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
  'Agenda: manda a chat-review un boleto de un solo uso por cada conversación de WhatsApp con mensajes nuevos del cliente y 10 minutos de calma, en el modo del taller. Forzar y volver a leer desde el principio, sólo desde la base.';

create or replace function public.chat_review_money_internal(p_amount numeric)
returns text
language sql
immutable
set search_path = pg_catalog
as $$
  select case when p_amount is null then null else
    '$' || regexp_replace(round(p_amount)::bigint::text,
                          '(\d)(?=(\d{3})+$)', '\1.', 'g')
  end;
$$;

revoke all on function public.chat_review_money_internal(numeric)
  from public, anon, authenticated, service_role;

-- «sáb 05-12, 11:00», en hora de Chile.
create or replace function public.chat_review_when_internal(p_at timestamptz)
returns text
language sql
immutable
set search_path = pg_catalog
as $$
  select case when p_at is null then null else
    (array['dom', 'lun', 'mar', 'mié', 'jue', 'vie', 'sáb'])
      [extract(dow from p_at at time zone 'America/Santiago')::int + 1]
    || ' ' || to_char(p_at at time zone 'America/Santiago', 'DD-MM, HH24:MI')
  end;
$$;

revoke all on function public.chat_review_when_internal(timestamptz)
  from public, anon, authenticated, service_role;

-- «2026-12-05 11:00» en hora de Chile; nulo si no es una fecha de verdad
-- (un 31 de febrero pasa el formato y no existe).
create or replace function public.chat_review_local_time_internal(p_text text)
returns timestamptz
language plpgsql
stable
set search_path = pg_catalog
as $$
begin
  if p_text is null or p_text !~ '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$' then
    return null;
  end if;
  return p_text::timestamp at time zone 'America/Santiago';
exception
  when others then
    return null;
end;
$$;

revoke all on function public.chat_review_local_time_internal(text)
  from public, anon, authenticated, service_role;

-- A qué estado pasa un trabajo cuando el cliente da su sí, y desde cuáles.
-- Cada taller tiene sus estados: el destino sale de
-- `company_settings.chat_review_approved_status` (un código de sus
-- `job_statuses`, activo) y los de espera, de `chat_review_waiting_statuses`
-- (códigos separados por coma; sin la clave, «ESPERANDO_APROBACION»). Sin
-- destino configurado, el sí queda registrado y el estado no se mueve.
create or replace function public.chat_review_approved_status_internal(
  p_tenant_id uuid
)
returns public.job_statuses
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select status
    from public.job_statuses status
   where status.tenant_id = p_tenant_id
     and status.is_active
     and upper(btrim(status.code)) = (
       select upper(btrim(setting.value))
         from public.company_settings setting
        where setting.tenant_id = p_tenant_id
          and setting.key = 'chat_review_approved_status'
        order by setting.updated_at desc nulls last
        limit 1
     )
   order by status.sort_order
   limit 1;
$$;

revoke all on function public.chat_review_approved_status_internal(uuid)
  from public, anon, authenticated, service_role;

create or replace function public.chat_review_waiting_statuses_internal(
  p_tenant_id uuid
)
returns text[]
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce((
    select array_agg(upper(btrim(code))) filter (where btrim(code) <> '')
      from regexp_split_to_table((
        select setting.value
          from public.company_settings setting
         where setting.tenant_id = p_tenant_id
           and setting.key = 'chat_review_waiting_statuses'
         order by setting.updated_at desc nulls last
         limit 1
      ), ',') as code
  ), array['ESPERANDO_APROBACION']);
$$;

revoke all on function public.chat_review_waiting_statuses_internal(uuid)
  from public, anon, authenticated, service_role;

-- Aplica una acción. `p_auto` es Claude por su cuenta: respeta las reglas de
-- seguridad y deja «proposed» lo que no las cumple. Una persona (`p_auto`
-- falso) aplica lo que decidió. Un error al aplicar no se pierde ni bota la
-- revisión: la acción queda «failed» con su motivo.
--
-- El sí escrito no cierra el presupuesto (`quotation_status`): en este ERP un
-- presupuesto aprobado deja el trabajo en sólo lectura hasta facturarlo, y el
-- taller lo aprueba y factura en un solo paso al final. Lo que el taller hace
-- cuando el cliente dice que sí es pasar el trabajo de «Esperando aprobación»
-- al estado de partida («ponerlo en la tabla»): eso es lo que se automatiza,
-- por el comando canónico de estado, y el sí queda en la historia del trabajo
-- con las palabras del cliente.
create or replace function public.chat_review_apply_action_internal(
  p_action_id uuid,
  p_actor uuid,
  p_auto boolean
)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_action public.chat_review_actions%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_target public.job_statuses%rowtype;
  v_customer_id uuid;
  v_deadline timestamptz;
  v_due timestamptz;
  v_task_id uuid;
  v_before jsonb := null;
  v_result jsonb := '{}'::jsonb;
  v_state text := 'applied';
  v_closed boolean := false;
  v_moves boolean := false;
  v_already boolean := false;
  v_error text;
begin
  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id
   for update;
  if not found then
    raise exception 'chat_review_action_not_found' using errcode = 'P0002';
  end if;
  if v_action.state not in ('proposed', 'failed') then
    return v_action.state;
  end if;

  -- Sin tomar la fila del trabajo: el cambio de estado canónico toma primero
  -- la factura y después el trabajo, y tomarlo aquí antes invertiría ese
  -- orden frente a un pago que se esté registrando.
  if v_action.job_id is not null then
    select * into v_job
      from public.mechanic_jobs job
     where job.id = v_action.job_id
       and job.tenant_id = v_action.tenant_id
       and job.deleted_at is null;
    v_closed := coalesce(
      v_job.status in ('ENTREGADO', 'CANCELADO', 'RETIRO_SIN_SERVICIO'),
      false);
  end if;

  begin
    if v_action.kind = 'quote_approval' then
      if v_job.id is null then
        raise exception 'El trabajo ya no existe.';
      end if;
      v_target := public.chat_review_approved_status_internal(
        v_action.tenant_id);
      v_moves := v_target.id is not null
        and v_job.status_id is distinct from v_target.id
        and upper(btrim(v_job.status)) = any (
          public.chat_review_waiting_statuses_internal(v_action.tenant_id));
      -- Ya consta: el cliente aprobó con el botón, o este mismo sí ya se
      -- registró desde otro mensaje.
      v_already := v_job.quotation_status = 'approved'
        or exists (
          select 1
            from public.chat_review_actions other
           where other.tenant_id = v_action.tenant_id
             and other.job_id = v_job.id
             and other.kind = 'quote_approval'
             and other.state = 'applied'
             and other.id <> v_action.id
        );
      if v_already and not v_moves then
        v_state := 'skipped';
        v_result := jsonb_build_object('skip_reason', 'already_approved');
      elsif p_auto and (
              v_action.confidence <> 'alta'
              or v_closed
              or coalesce(v_job.quotation_status, 'pending')
                   not in ('pending', 'approved')
            ) then
        return 'proposed';
      else
        v_before := jsonb_build_object(
          'status', v_job.status,
          'status_id', v_job.status_id
        );
        if v_moves then
          perform public.transition_mechanic_job_status(
            v_job.id, v_target.id,
            'chat-review-approval:' || v_action.id::text);
        end if;
        if not v_already then
          perform public.log_mechanic_job_timeline(
            v_job.id, 'approved', null, null,
            left('El cliente aprobó por escrito en WhatsApp: «'
                 || v_action.quote || '»', 500));
        end if;
        v_result := jsonb_strip_nulls(jsonb_build_object(
          'total', public.workshop_notice_quote_total_internal(v_job),
          'job_status', v_job.status,
          'moved_to', case when v_moves then upper(btrim(v_target.code)) end,
          'moved_to_id', case when v_moves then v_target.id end,
          'moved_to_name', case when v_moves then v_target.name end,
          'by_button', case when v_already then true end
        ));
      end if;

    elsif v_action.kind = 'deadline' then
      if v_job.id is null then
        raise exception 'El trabajo ya no existe.';
      end if;
      v_deadline := public.chat_review_local_time_internal(
        v_action.payload->>'plazo');
      if v_deadline is null then
        raise exception 'La fecha de entrega no se entiende.';
      end if;
      if v_job.deadline is not distinct from v_deadline then
        v_state := 'skipped';
        v_result := jsonb_build_object('skip_reason', 'same_deadline');
      elsif p_auto and (
              v_action.confidence not in ('alta', 'media')
              or v_closed
              or v_job.status = 'FINALIZADO'
              or v_deadline < clock_timestamp()
            ) then
        return 'proposed';
      else
        v_before := jsonb_build_object('deadline', v_job.deadline);
        update public.mechanic_jobs job
           set deadline = v_deadline
         where job.id = v_job.id
           and job.tenant_id = v_action.tenant_id;
        v_result := jsonb_build_object('deadline', v_deadline);
      end if;

    elsif v_action.kind = 'task' then
      if p_auto and v_action.confidence not in ('alta', 'media') then
        return 'proposed';
      end if;
      -- Una tarea tiene un solo contexto: el trabajo, o el cliente cuando no
      -- hay trabajo.
      if v_job.id is null then
        select binding.customer_id into v_customer_id
          from public.whatsapp_conversation_bindings binding
         where binding.tenant_id = v_action.tenant_id
           and binding.conversation_id = v_action.conversation_id
           and binding.customer_id is not null
         order by binding.last_inbound_at desc nulls last
         limit 1;
      end if;
      v_due := public.chat_review_local_time_internal(
        (v_action.payload->>'tarea_vence') || ' 18:00');
      insert into public.smart_tasks (
        tenant_id, title, description, task_kind, visibility, status,
        priority, due_date, created_by, linked_job_id, linked_customer_id
      ) values (
        v_action.tenant_id,
        left(v_action.payload->>'tarea_titulo', 200),
        left(concat_ws(
          E'\n\n',
          nullif(v_action.payload->>'tarea_detalle', ''),
          'Del chat de WhatsApp: «' || v_action.quote || '»',
          'La dejó Claude al leer el chat.'
        ), 2000),
        'task',
        'team',
        'pending',
        'normal',
        v_due,
        p_actor,
        v_job.id,
        v_customer_id
      )
      returning id into v_task_id;
      v_result := jsonb_build_object('task_id', v_task_id);

    else
      raise exception 'Tipo de acción desconocido.';
    end if;
  exception
    when others then
      get stacked diagnostics v_error = message_text;
      update public.chat_review_actions action
         set state = 'failed',
             apply_error = left(v_error, 400)
       where action.id = v_action.id;
      return 'failed';
  end;

  update public.chat_review_actions action
     set state = v_state,
         applied_at = case when v_state = 'applied'
           then clock_timestamp() end,
         applied_by = case when v_state = 'applied' then p_actor end,
         applied_auto = v_state = 'applied' and p_auto,
         dismissed_at = case when v_state = 'skipped'
           then clock_timestamp() end,
         before = v_before,
         result = v_result,
         apply_error = null
   where action.id = v_action.id;
  return v_state;
end;
$$;

revoke all on function public.chat_review_apply_action_internal(uuid, uuid, boolean)
  from public, anon, authenticated, service_role;

-- Deshace una acción aplicada. Nunca pisa lo que una persona cambió después:
-- un trabajo que ya siguió avanzando no vuelve atrás, una entrega editada a
-- mano queda como está, y una tarea ya completada no se cancela.
create or replace function public.chat_review_undo_action_internal(
  p_action_id uuid,
  p_actor uuid
)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_action public.chat_review_actions%rowtype;
  v_job public.mechanic_jobs%rowtype;
  v_task public.smart_tasks%rowtype;
  v_back_status_id uuid;
  v_note text := null;
begin
  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id
   for update;
  if not found then
    raise exception 'chat_review_action_not_found' using errcode = 'P0002';
  end if;
  if v_action.state <> 'applied' then
    return v_action.state;
  end if;

  if v_action.job_id is not null then
    select * into v_job
      from public.mechanic_jobs job
     where job.id = v_action.job_id
       and job.tenant_id = v_action.tenant_id
       and job.deleted_at is null;
  end if;

  if v_action.kind = 'quote_approval' then
    if v_action.result->>'moved_to_id' is not null then
      -- El estado en que esperaba: por su id, o por su código si el trabajo
      -- no lo tenía enlazado.
      select status.id into v_back_status_id
        from public.job_statuses status
       where status.tenant_id = v_action.tenant_id
         and status.is_active
         and (status.id::text = v_action.before->>'status_id'
              or (v_action.before->>'status_id' is null
                  and upper(btrim(status.code))
                        = upper(btrim(v_action.before->>'status'))))
       order by status.sort_order
       limit 1;
      if v_job.id is not null
         and v_job.status_id::text = v_action.result->>'moved_to_id'
         and v_back_status_id is not null then
        perform public.transition_mechanic_job_status(
          v_job.id,
          v_back_status_id,
          'chat-review-approval-undo:' || v_action.id::text);
      else
        v_note := 'estado_cambiado_despues';
      end if;
    end if;
    if v_job.id is not null then
      perform public.log_mechanic_job_timeline(
        v_job.id, 'note_added', null, null,
        'Se deshizo el sí que Claude registró desde el chat de WhatsApp');
    end if;

  elsif v_action.kind = 'deadline' then
    if v_job.id is not null
       and v_job.deadline is not distinct from
             (v_action.result->>'deadline')::timestamptz then
      update public.mechanic_jobs job
         set deadline = (v_action.before->>'deadline')::timestamptz
       where job.id = v_job.id
         and job.tenant_id = v_action.tenant_id;
    else
      v_note := 'entrega_cambiada_despues';
    end if;

  elsif v_action.kind = 'task' then
    select * into v_task
      from public.smart_tasks task
     where task.tenant_id = v_action.tenant_id
       and task.id = (v_action.result->>'task_id')::uuid
     for update;
    if found then
      if v_task.status = 'completed' then
        raise exception 'La tarea ya está completada: no hay nada que deshacer.'
          using errcode = 'P0001';
      elsif v_task.status <> 'cancelled' then
        update public.smart_tasks task
           set status = 'cancelled'
         where task.id = v_task.id
           and task.tenant_id = v_action.tenant_id;
      end if;
    end if;
  end if;

  update public.chat_review_actions action
     set state = 'undone',
         undone_at = clock_timestamp(),
         undone_by = p_actor,
         result = action.result
           || jsonb_strip_nulls(jsonb_build_object('undo_note', v_note))
   where action.id = v_action.id;
  return 'undone';
end;
$$;

revoke all on function public.chat_review_undo_action_internal(uuid, uuid)
  from public, anon, authenticated, service_role;

-- Una acción como la lee el ERP: con su trabajo, su cliente, el mensaje que
-- la prueba y, si es una tarea, en qué va.
create or replace function public.chat_review_action_json_internal(
  p_action public.chat_review_actions
)
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', p_action.id,
    'kind', p_action.kind,
    'confidence', p_action.confidence,
    'state', p_action.state,
    'quote', p_action.quote,
    'reason', p_action.reason,
    'payload', p_action.payload,
    'result', p_action.result,
    'before', p_action.before,
    'conversation_id', p_action.conversation_id,
    'created_at', p_action.created_at,
    'applied_at', p_action.applied_at,
    'applied_auto', p_action.applied_auto,
    'applied_by_name', case when p_action.applied_by is not null then
      public.erp_actor_display_name(p_action.applied_by, p_action.tenant_id)
    end,
    'undone_at', p_action.undone_at,
    'dismissed_at', p_action.dismissed_at,
    'apply_error', p_action.apply_error,
    'job', (
      select jsonb_strip_nulls(jsonb_build_object(
               'id', job.id,
               'number', job.job_number,
               'status', job.status,
               'bike', nullif(btrim(concat_ws(' ', bike.brand, bike.model)), ''),
               'deadline', job.deadline,
               'quotation_status', job.quotation_status,
               'total', public.workshop_notice_quote_total_internal(job)
             ))
        from public.mechanic_jobs job
        left join public.bikes bike
          on bike.id = job.bike_id
         and bike.tenant_id = job.tenant_id
       where job.tenant_id = p_action.tenant_id
         and job.id = p_action.job_id
    ),
    'customer', (
      select jsonb_build_object('id', customer.id, 'name', customer.name)
        from public.whatsapp_conversation_bindings binding
        join public.customers customer
          on customer.id = binding.customer_id
         and customer.tenant_id = binding.tenant_id
       where binding.tenant_id = p_action.tenant_id
         and binding.conversation_id = p_action.conversation_id
       order by binding.last_inbound_at desc nulls last
       limit 1
    ),
    'evidence', (
      select jsonb_build_object(
               'message_id', message.id,
               'at', message.created_at,
               'from', case message.message_direction
                 when 'inbound' then 'cliente' else 'taller' end
             )
        from public.messages message
       where message.tenant_id = p_action.tenant_id
         and message.id = p_action.evidence_message_ids[
               cardinality(p_action.evidence_message_ids)]
    ),
    'task', (
      select jsonb_build_object('id', task.id, 'status', task.status)
        from public.smart_tasks task
       where task.tenant_id = p_action.tenant_id
         and p_action.kind = 'task'
         and task.id::text = p_action.result->>'task_id'
    )
  ));
$$;

revoke all on function public.chat_review_action_json_internal(public.chat_review_actions)
  from public, anon, authenticated, service_role;

-- La campana del ERP: un aviso por revisión con lo que Claude registró y lo
-- que dejó por revisar. Sin acciones, sin aviso.
create or replace function public.chat_review_notify_internal(p_review_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_review public.chat_reviews%rowtype;
  v_customer text;
  v_applied integer;
  v_pending integer;
  v_lines text;
begin
  select * into v_review
    from public.chat_reviews review
   where review.id = p_review_id;
  if not found then
    return;
  end if;

  select count(*) filter (where action.state = 'applied'),
         count(*) filter (where action.state in ('proposed', 'failed')),
         string_agg(
           case
             when action.state = 'applied' then '' else 'Por revisar: ' end
           || case action.kind
             when 'quote_approval' then
               coalesce(job.job_number || ' · ', '') || 'sí al presupuesto'
               || coalesce(' · ' || public.chat_review_money_internal(
                    (action.result->>'total')::numeric), '')
             when 'deadline' then
               coalesce(job.job_number || ' · ', '') || 'entrega '
               || coalesce(public.chat_review_when_internal(
                    public.chat_review_local_time_internal(
                      action.payload->>'plazo')), '')
             else 'tarea: ' || (action.payload->>'tarea_titulo')
           end,
           E'\n' order by action.created_at, action.id
         )
    into v_applied, v_pending, v_lines
    from public.chat_review_actions action
    left join public.mechanic_jobs job
      on job.id = action.job_id
     and job.tenant_id = action.tenant_id
   where action.review_id = v_review.id
     and action.state in ('applied', 'proposed', 'failed');

  if coalesce(v_applied, 0) + coalesce(v_pending, 0) = 0 then
    return;
  end if;
  -- En sombra todo queda propuesto: avisar cada revisión sería ruido. La
  -- pantalla «Claude en los chats» las junta.
  if v_review.mode <> 'act' then
    return;
  end if;

  select customer.name into v_customer
    from public.whatsapp_conversation_bindings binding
    join public.customers customer
      on customer.id = binding.customer_id
     and customer.tenant_id = binding.tenant_id
   where binding.tenant_id = v_review.tenant_id
     and binding.conversation_id = v_review.conversation_id
   order by binding.last_inbound_at desc nulls last
   limit 1;

  insert into public.erp_notifications (
    tenant_id, type, title, body, route, entity_type, entity_id, severity, data
  ) values (
    v_review.tenant_id,
    'chat_review_actions',
    case
      when v_applied = 0 then 'Claude dejó algo por revisar'
      when v_applied = 1 then 'Claude registró algo del chat'
      else 'Claude registró ' || v_applied || ' cosas del chat'
    end || coalesce(' con ' || v_customer, ''),
    left(v_lines, 600),
    '/taller/claude',
    'chat_review',
    v_review.id,
    case when v_pending > 0 then 'warning' else 'info' end,
    jsonb_build_object('applied', v_applied, 'pending', v_pending)
  )
  on conflict (tenant_id, type, entity_type, entity_id) do nothing;
end;
$$;

revoke all on function public.chat_review_notify_internal(uuid)
  from public, anon, authenticated, service_role;

-- Claude dejó de revisar por algo que sólo una persona arregla (saldo, clave,
-- permiso, configuración): un aviso al día por motivo, no uno por intento.
create or replace function public.chat_review_notify_failure_internal(
  p_tenant_id uuid,
  p_error_code text
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_body text;
  v_day text := to_char(clock_timestamp() at time zone 'America/Santiago',
                        'YYYY-MM-DD');
begin
  v_body := case p_error_code
    when 'sin_saldo' then
      'La cuenta de Claude se quedó sin saldo. Los chats siguen guardados; mientras tanto, el sí escrito y las entregas hay que anotarlos a mano.'
    when 'clave_invalida' then
      'La clave de Claude dejó de servir. Hay que crear una nueva en la Consola y guardarla en Supabase.'
    when 'sin_permiso' then
      'La clave de Claude no tiene permiso para este modelo o este espacio de trabajo.'
    when 'sin_configuracion' then
      'Falta guardar la clave de Claude en Supabase.'
    when 'modelo_no_disponible' then
      'El modelo de Claude configurado ya no está disponible.'
  end;
  if v_body is null then
    return;
  end if;
  insert into public.erp_notifications (
    tenant_id, type, title, body, route, entity_type, entity_id, severity, data
  ) values (
    p_tenant_id,
    'chat_review_stopped',
    'Claude dejó de revisar los chats',
    v_body,
    '/taller/claude',
    'chat_review_failure',
    md5(p_tenant_id::text || ':' || p_error_code || ':' || v_day)::uuid,
    'warning',
    jsonb_build_object('code', p_error_code)
  )
  on conflict (tenant_id, type, entity_type, entity_id) do nothing;
end;
$$;

revoke all on function public.chat_review_notify_failure_internal(uuid, text)
  from public, anon, authenticated, service_role;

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
  v_action_id uuid;
  v_kind text;
  v_job_id uuid;
  v_evidence uuid[];
  v_lines jsonb;
  v_applied_state text;
  v_saved integer := 0;
  v_dropped integer := 0;
  v_repeated integer := 0;
  v_applied integer := 0;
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
    perform public.chat_review_notify_failure_internal(
      v_review.tenant_id, left(p_error_code, 80));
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
       or (v_kind = 'deadline'
           and public.chat_review_local_time_internal(v_action->>'plazo')
                 is null)
       or (v_kind = 'task' and nullif(btrim(v_action->>'tarea_titulo'), '') is null)
    then
      v_dropped := v_dropped + 1;
      continue;
    end if;

    -- Lo mismo, del mismo mensaje y para el mismo trabajo, ya se propuso en
    -- otra revisión: no se repite (ni vuelve lo que alguien deshizo).
    if exists (
      select 1
        from public.chat_review_actions previous
       where previous.tenant_id = v_review.tenant_id
         and previous.conversation_id = v_review.conversation_id
         and previous.review_id <> v_review.id
         and previous.kind = v_kind
         and previous.job_id is not distinct from v_job_id
         and previous.evidence_message_ids && v_evidence
    ) then
      v_repeated := v_repeated + 1;
      continue;
    end if;

    -- Las líneas de un adicional: nombre, cantidad y precio unitario. Sólo
    -- con trabajo, y sólo las que se entienden.
    v_lines := null;
    if v_kind = 'task' and v_job_id is not null
       and jsonb_typeof(v_action->'lineas') = 'array' then
      select jsonb_agg(jsonb_build_object(
               'nombre', left(btrim(line.value->>'nombre'), 160),
               'cantidad', (line.value->>'cantidad')::numeric,
               'precio', round((line.value->>'precio')::numeric)
             ) order by line.ordinality)
        into v_lines
        from jsonb_array_elements(v_action->'lineas')
               with ordinality as line(value, ordinality)
       where line.ordinality <= 8
         and jsonb_typeof(line.value) = 'object'
         and nullif(btrim(line.value->>'nombre'), '') is not null
         and case
               when coalesce(line.value->>'cantidad', '')
                      ~ '^\d{1,2}(\.\d{1,2})?$'
               then (line.value->>'cantidad')::numeric > 0
               else false
             end
         and coalesce(line.value->>'precio', '') ~ '^\d{1,8}(\.\d{1,2})?$';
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
          then nullif(left(btrim(v_action->>'tarea_detalle'), 1000), '') end,
        'tarea_vence', case when v_kind = 'task'
          and public.chat_review_local_time_internal(
                (v_action->>'tarea_vence') || ' 18:00') is not null
          then v_action->>'tarea_vence' end,
        'lineas', v_lines
      )),
      'proposed'
    )
    returning id into v_action_id;
    v_saved := v_saved + 1;

    if v_review.mode = 'act' then
      v_applied_state := public.chat_review_apply_action_internal(
        v_action_id, null, true);
      if v_applied_state = 'applied' then
        v_applied := v_applied + 1;
      end if;
    end if;
  end loop;

  update public.chat_reviews review
     set state = 'done',
         summary = nullif(left(btrim(coalesce(p_result->>'resumen', '')), 600), ''),
         usage = coalesce(p_usage, '{}'::jsonb)
           || jsonb_build_object('acciones_guardadas', v_saved,
                                 'acciones_descartadas', v_dropped,
                                 'acciones_repetidas', v_repeated,
                                 'acciones_aplicadas', v_applied),
         model = left(p_model, 80),
         cost_usd = p_cost_usd,
         lease_until = null,
         finished_at = clock_timestamp()
   where review.id = v_review.id;

  perform public.chat_review_notify_internal(v_review.id);

  return jsonb_build_object('ok', true, 'state', 'done',
                            'saved', v_saved, 'dropped', v_dropped,
                            'applied', v_applied);
end;
$$;

revoke all on function public.finish_chat_review(uuid, jsonb, jsonb, text, numeric, text)
  from public, anon, authenticated;
grant execute on function public.finish_chat_review(uuid, jsonb, jsonb, text, numeric, text)
  to service_role;

comment on function public.finish_chat_review(uuid, jsonb, jsonb, text, numeric, text) is
  'chat-review entrega el resultado: cada acción se valida contra la conversación (la prueba es un mensaje leído) y los trabajos del cliente; lo inválido y lo repetido se descarta y se cuenta. En modo «act», lo que cumple las reglas de seguridad se aplica en el mismo paso.';

-- ---------------------------------------------------------------------------
-- Lo que usa el ERP
-- ---------------------------------------------------------------------------

-- La pantalla «Claude en los chats», en un solo viaje: el modo, cómo va, lo
-- gastado en el mes, si dejó de revisar y por qué, y las acciones.
create or replace function public.chat_review_overview_v1(p_tenant_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_runtime public.chat_review_runtime%rowtype;
  v_month_start timestamptz := date_trunc(
    'month', clock_timestamp() at time zone 'America/Santiago'
  ) at time zone 'America/Santiago';
  v_last_done timestamptz;
  v_failure jsonb;
begin
  if not public.messaging_is_staff_in_tenant(p_tenant_id) then
    raise exception 'chat_review_not_allowed' using errcode = '42501';
  end if;

  select * into v_runtime
    from public.chat_review_runtime runtime
   where runtime.singleton;

  select max(review.finished_at) into v_last_done
    from public.chat_reviews review
   where review.tenant_id = p_tenant_id
     and review.state = 'done';

  -- Dejó de revisar: desde la última revisión buena sólo hay fallas. Una
  -- falla que arregla una persona se dice a la primera; una pasajera
  -- (proveedor caído, límite), recién a la tercera seguida.
  select case
           when count(*) = 0 then null
           when bool_or(review.error_code in (
                  'sin_saldo', 'clave_invalida', 'sin_permiso',
                  'sin_configuracion', 'modelo_no_disponible'))
                or count(*) >= 3
           then jsonb_build_object(
                  'code', (array_agg(review.error_code
                                     order by review.finished_at desc))[1],
                  'since', min(review.finished_at),
                  'count', count(*))
         end
    into v_failure
    from public.chat_reviews review
   where review.tenant_id = p_tenant_id
     and review.state = 'failed'
     and review.finished_at > coalesce(v_last_done, '-infinity'::timestamptz)
     and review.finished_at > clock_timestamp() - interval '7 days';

  return jsonb_strip_nulls(jsonb_build_object(
    'mode', public.chat_review_tenant_mode_internal(p_tenant_id),
    'can_edit', public.can_edit_tenant_settings(p_tenant_id),
    'enabled', coalesce(v_runtime.enabled, false),
    'quiet_minutes', coalesce(v_runtime.quiet_minutes, 10),
    'last_review_at', v_last_done,
    'month_cost_usd', coalesce((
      select round(sum(review.cost_usd), 2)
        from public.chat_reviews review
       where review.tenant_id = p_tenant_id
         and review.dispatched_at >= v_month_start
    ), 0),
    'month_cap_usd', coalesce(v_runtime.monthly_cap_usd, 60),
    'failure', v_failure,
    'items', coalesce((
      select jsonb_agg(
               public.chat_review_action_json_internal(recent.action)
               order by (recent.action).created_at desc, (recent.action).id)
        from (
          select action
            from public.chat_review_actions action
           where action.tenant_id = p_tenant_id
             and action.created_at > clock_timestamp() - interval '60 days'
           order by action.created_at desc
           limit 200
        ) recent
    ), '[]'::jsonb)
  ));
end;
$$;

revoke all on function public.chat_review_overview_v1(uuid)
  from public, anon;
grant execute on function public.chat_review_overview_v1(uuid) to authenticated;

-- Lo que Claude registró o propone en una conversación o en un trabajo, para
-- mostrarlo ahí mismo: bajo el mensaje que lo prueba, y en el formulario.
create or replace function public.chat_review_notes_v1(
  p_tenant_id uuid,
  p_conversation_id uuid default null,
  p_job_id uuid default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.messaging_is_staff_in_tenant(p_tenant_id) then
    raise exception 'chat_review_not_allowed' using errcode = '42501';
  end if;
  if p_conversation_id is null and p_job_id is null then
    raise exception 'chat_review_notes_need_a_scope' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'items', coalesce((
      select jsonb_agg(
               public.chat_review_action_json_internal(recent.action)
               order by (recent.action).created_at, (recent.action).id)
        from (
          select action
            from public.chat_review_actions action
           where action.tenant_id = p_tenant_id
             and (p_conversation_id is null
                  or action.conversation_id = p_conversation_id)
             and (p_job_id is null or action.job_id = p_job_id)
             and action.state in ('applied', 'proposed', 'failed')
             and action.created_at > clock_timestamp() - interval '90 days'
           order by action.created_at desc
           limit 60
        ) recent
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.chat_review_notes_v1(uuid, uuid, uuid)
  from public, anon;
grant execute on function public.chat_review_notes_v1(uuid, uuid, uuid)
  to authenticated;

create or replace function public.chat_review_set_mode_v1(
  p_tenant_id uuid,
  p_mode text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.can_edit_tenant_settings(p_tenant_id) then
    raise exception 'chat_review_not_allowed' using errcode = '42501';
  end if;
  if p_mode is null or p_mode not in ('off', 'shadow', 'act') then
    raise exception 'chat_review_invalid_mode' using errcode = '22023';
  end if;
  insert into public.company_settings (tenant_id, key, value, updated_at)
  values (p_tenant_id, 'chat_review_mode', p_mode, clock_timestamp())
  on conflict (tenant_id, key) do update
     set value = excluded.value, updated_at = excluded.updated_at;
  return public.chat_review_overview_v1(p_tenant_id);
end;
$$;

revoke all on function public.chat_review_set_mode_v1(uuid, text)
  from public, anon;
grant execute on function public.chat_review_set_mode_v1(uuid, text)
  to authenticated;

-- Una persona aplica, descarta o deshace. Las tres devuelven la acción como
-- quedó.
create or replace function public.chat_review_action_command_v1(
  p_tenant_id uuid,
  p_action_id uuid,
  p_command text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid := auth.uid();
  v_action public.chat_review_actions%rowtype;
  v_task public.smart_tasks%rowtype;
begin
  if v_actor is null
     or not public.messaging_is_staff_in_tenant(p_tenant_id) then
    raise exception 'chat_review_not_allowed' using errcode = '42501';
  end if;
  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id
     and action.tenant_id = p_tenant_id
   for update;
  if not found then
    raise exception 'chat_review_action_not_found' using errcode = 'P0002';
  end if;

  if p_command = 'apply' then
    perform public.chat_review_apply_action_internal(v_action.id, v_actor, false);

  elsif p_command = 'dismiss' then
    update public.chat_review_actions action
       set state = 'skipped',
           dismissed_at = clock_timestamp(),
           dismissed_by = v_actor
     where action.id = v_action.id
       and action.state in ('proposed', 'failed');

  elsif p_command = 'undo' then
    perform public.chat_review_undo_action_internal(v_action.id, v_actor);

  elsif p_command = 'reopen_for_lines' then
    -- El adicional va a un trabajo cuyo presupuesto el cliente ya aprobó con
    -- el botón: sus líneas están cerradas. Se reabre por el comando canónico,
    -- con el motivo, para que el mecánico las agregue; al guardarlas
    -- («lines_added») vuelve a quedar aprobado.
    if v_action.kind <> 'task' or v_action.state <> 'applied'
       or v_action.payload->'lineas' is null or v_action.job_id is null then
      raise exception 'chat_review_action_has_no_lines' using errcode = '22023';
    end if;
    if exists (
      select 1
        from public.mechanic_jobs job
       where job.id = v_action.job_id
         and job.tenant_id = p_tenant_id
         and job.deleted_at is null
         and job.workflow_kind = 'quotation'
         and job.quotation_status = 'approved'
    ) then
      perform public.transition_mechanic_job_quotation(
        v_action.job_id,
        'pending',
        left('Adicional acordado por WhatsApp: «' || v_action.quote || '»', 500),
        md5('chat-review-lines-reopen:' || v_action.id::text)::uuid
      );
      update public.chat_review_actions action
         set result = action.result || jsonb_build_object(
               'reopened_for_lines_at', clock_timestamp(),
               'reopened_for_lines_by', v_actor)
       where action.id = v_action.id;
    end if;

  elsif p_command = 'lines_added' then
    -- El mecánico guardó en el trabajo las líneas del adicional: la tarea
    -- queda hecha, y un presupuesto que se reabrió para eso vuelve a quedar
    -- aprobado, con lo que el cliente aceptó por chat.
    if v_action.kind <> 'task' or v_action.state <> 'applied'
       or v_action.payload->'lineas' is null then
      raise exception 'chat_review_action_has_no_lines' using errcode = '22023';
    end if;
    if v_action.result->>'lines_added_at' is null then
      update public.chat_review_actions action
         set result = action.result || jsonb_build_object(
               'lines_added_at', clock_timestamp(),
               'lines_added_by', v_actor)
       where action.id = v_action.id;
      if v_action.result->>'reopened_for_lines_at' is not null and exists (
        select 1
          from public.mechanic_jobs job
         where job.id = v_action.job_id
           and job.tenant_id = p_tenant_id
           and job.deleted_at is null
           and job.workflow_kind = 'quotation'
           and job.quotation_status = 'pending'
      ) then
        perform public.transition_mechanic_job_quotation(
          v_action.job_id,
          'approved',
          left('Adicional aceptado por escrito en WhatsApp: «'
               || v_action.quote || '»', 500),
          md5('chat-review-lines-approve:' || v_action.id::text)::uuid
        );
      end if;
      select * into v_task
        from public.smart_tasks task
       where task.tenant_id = p_tenant_id
         and task.id::text = v_action.result->>'task_id'
       for update;
      if found and v_task.status in ('pending', 'in_progress', 'blocked') then
        update public.smart_tasks task
           set status = 'completed'
         where task.id = v_task.id
           and task.tenant_id = p_tenant_id;
      end if;
    end if;

  else
    raise exception 'chat_review_invalid_command' using errcode = '22023';
  end if;

  select * into v_action
    from public.chat_review_actions action
   where action.id = p_action_id;
  return jsonb_build_object(
    'item', public.chat_review_action_json_internal(v_action));
end;
$$;

revoke all on function public.chat_review_action_command_v1(uuid, uuid, text)
  from public, anon;
grant execute on function public.chat_review_action_command_v1(uuid, uuid, text)
  to authenticated;

comment on function public.chat_review_action_command_v1(uuid, uuid, text) is
  'El equipo del taller aplica («apply»), descarta («dismiss») o deshace («undo») una acción de Claude; reabre un presupuesto aprobado para agregarle un adicional («reopen_for_lines») y avisa que guardó sus líneas en el trabajo («lines_added»).';
